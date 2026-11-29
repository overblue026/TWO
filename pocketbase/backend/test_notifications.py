"""Isolated inbox and SMTP notification regression; never sends external mail."""
import json
import os
import secrets
import socketserver
import sqlite3
import sys
import tempfile
import threading
import time
import uuid
from datetime import datetime, timedelta, timezone
from email import policy
from email.parser import BytesParser
from pathlib import Path
from urllib.parse import urlencode
from test_backend import run_server


class Mail(socketserver.StreamRequestHandler):
    received = []

    def handle(self):
        self.wfile.write(b'220 fixture SMTP\r\n')
        while line := self.rfile.readline():
            command = line.upper()
            if command.startswith(b'EHLO'):
                self.wfile.write(b'250 fixture\r\n')
            elif command.startswith(b'DATA'):
                self.wfile.write(b'354 data\r\n')
                content = b''
                while (line := self.rfile.readline()) not in (b'.\r\n', b''):
                    content += line
                Mail.received.append(content)
                self.wfile.write(b'250 accepted\r\n')
            elif command.startswith(b'QUIT'):
                self.wfile.write(b'221 bye\r\n')
                return
            else:
                self.wfile.write(b'250 OK\r\n')


def check(api, credentials, port, folder):
    def age(message, date):
        with sqlite3.connect(Path(folder) / 'data.db') as db:
            db.execute('UPDATE messages SET created = ? WHERE id = ?', (date.replace('T', ' '), message))
    admin = api.login('_superusers', *credentials)['token']
    accounts = []
    for who in ['a', 'b', 'outsider']:
        password = secrets.token_urlsafe(18)
        email = who + '@example.test'
        user = api.request('collections/users/records', 200, admin, 'POST',
                           dict(email=email, password=password, passwordConfirm=password))
        accounts.append((user['id'], api.login('users', email, password)['token']))
    (_, a), (recipient, b), (_, outsider) = accounts
    invitation = api.request('two/invites', 201, a, 'POST')['code']
    space = api.request('two/invites/redeem', 201, b, 'POST', {'code': invitation})['id']
    assert not api.request('two/preferences', 200, b)['email']
    api.request('two/preferences', 400, b, 'POST', {'email': True})
    api.request('settings', 200, admin, 'PATCH', {
        'smtp': {'enabled': True, 'host': '127.0.0.1', 'port': port, 'tls': False,
                 'authMethod': 'PLAIN', 'username': '', 'password': ''},
        'meta': {'senderAddress': 'two@example.test', 'senderName': 'TWO'},
    })
    assert api.request('two/preferences', 200, b, 'POST', {'email': True})['email']
    assert not api.request('two/preferences', 200, a)['email']
    api.request('two/preferences', 400, b, 'POST', {'email': 'true'})
    cursor = api.request('two/notifications?' + urlencode({'space': space}), 200, b)['cursor']
    data = dict(space=space, kind='text', body='fixture private content', client_message_id=str(uuid.uuid4()))
    message = api.request('two/messages', 201, a, 'POST', data)['id']
    assert api.request('two/messages', 200, a, 'POST', data)['id'] == message
    queue = api.request('collections/notification_mail/records', 200, admin)['items']
    assert len(queue) == 1 and queue[0]['recipient'] == recipient
    api.request('collections/notification_mail/records', 403, b)
    inbox = 'two/notifications?' + urlencode({'space': space, 'since': cursor})
    assert api.request(inbox, 200, b)['items'][0]['id'] == message
    assert not api.request(inbox, 200, a)['items']
    api.request(inbox, 404, outsider)
    api.request('crons/two-mail-notifications', 204, admin, 'POST', {})
    time.sleep(.3)
    assert not Mail.received, 'Email must wait for two minutes of silence'
    second = dict(data, client_message_id=str(uuid.uuid4()))
    second_id = api.request('two/messages', 201, a, 'POST', second)['id']
    old = (datetime.now(timezone.utc) - timedelta(seconds=125)).isoformat(timespec='milliseconds').replace('+00:00', 'Z')
    age(message, old)
    api.request('crons/two-mail-notifications', 204, admin, 'POST', {})
    time.sleep(.3)
    assert not Mail.received, 'A later message must extend the silence window'
    age(second_id, old)
    api.request('crons/two-mail-notifications', 204, admin, 'POST', {})
    for _ in range(40):
        if not api.request('collections/notification_mail/records', 200, admin)['items']:
            break
        time.sleep(.1)
    else:
        dates = [(row['id'], row['created']) for row in api.request('collections/messages/records', 200, admin)['items']]
        raise AssertionError(('SMTP queue was not delivered', dates, old))
    assert len(Mail.received) == 1 and b'b@example.test' in Mail.received[0]
    received = BytesParser(policy=policy.default).parsebytes(Mail.received[0])
    for preference in ['plain', 'html']:
        body = received.get_body(preferencelist=(preference,)).get_content()
        assert '对方向你发送了 2 条新消息。' in body and 'https://two.example.test/' in body
        assert 'fixture private content' not in body
    api.request('crons/two-mail-notifications', 204, admin, 'POST', {})
    time.sleep(.2)
    assert len(Mail.received) == 1
    # Recalled and unbound content must never appear in the inbox or email.
    data['client_message_id'] = str(uuid.uuid4())
    recalled = api.request('two/messages', 201, a, 'POST', data)['id']
    api.request('two/chat/recall', 204, a, 'POST', {'space': space, 'message': recalled})
    assert all(row['id'] != recalled for row in api.request(inbox, 200, b)['items'])
    api.request('two/spaces/close', 204, a, 'POST', {'space': space})
    api.request(inbox, 404, b)
    api.request('crons/two-mail-notifications', 204, admin, 'POST', {})
    time.sleep(.3)
    assert len(Mail.received) == 1
    assert not api.request('collections/notification_mail/records', 200, admin)['items']


if __name__ == '__main__':
    os.environ['TWO_WEB_URL'] = 'https://two.example.test/'
    with socketserver.ThreadingTCPServer(('127.0.0.1', 0), Mail) as smtp:
        threading.Thread(target=smtp.serve_forever, daemon=True).start()
        try:
            with tempfile.TemporaryDirectory(prefix='two-notify-') as folder:
                credentials = ('admin@example.test', secrets.token_urlsafe(24))
                with run_server(Path(sys.argv[1]), Path(folder), credentials) as api:
                    check(api, credentials, smtp.server_address[1], folder)
        finally:
            smtp.shutdown()
    print('Notification authorization, deduplication, SMTP, recall and unbinding passed.')
