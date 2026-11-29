"""Voice, usernames, send time, retention and space-scoped administration."""
import io
import json
import os
import secrets
import shutil
import sys
import tempfile
import time
import uuid
import wave
import zipfile
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import urlopen

import test_backend
from test_attachments import upload


def download(api, token, row):
    access = api.request('files/token', 200, token, 'POST', {})['token']
    url = (f'http://{api.host}:{api.port}/api/files/{row["collectionId"]}/'
           f'{row["id"]}/{row["attachment"]}?' + urlencode({'token': access, 'download': '1'}))
    try:
        response = urlopen(url, timeout=8)
    except HTTPError as error:
        response = error
    with response:
        return response.status, response.read()


def check(api, credentials, data_dir):
    admin = api.login('_superusers', *credentials)['token']
    accounts = []
    for index, name in enumerate(['alice', 'bob', 'outsider']):
        password = secrets.token_urlsafe(18)
        fields = dict(email=name + '@example.test', password=password, passwordConfirm=password)
        if index == 0:
            fields['id'] = os.environ['TWO_ADMIN_USER_ID']
        api.request('collections/users/records', 200, admin, 'POST', fields)
        account = api.login('users', fields['email'], password)
        accounts.append((account['token'], account['record']['id'], password))
    (a, a_id, password), (b, b_id, _), (outsider, _, _) = accounts
    assert api.request('two/profile', 200, a) == {'username': ''}
    for username in ['ab', '1234', 'bad-name', 'with space', 'x' * 33, '汉字x']:
        api.request('two/profile', 400, a, 'POST', {'username': username})
    assert api.request('two/profile', 200, a, 'POST', {'username': 'Alpha_One'}) == {'username': 'alpha_one'}
    assert api.login('users', 'ALPHA_ONE', password)['record']['id'] == a_id
    assert api.login('users', 'alice@example.test', password)['record']['id'] == a_id
    api.request('two/profile', 409, b, 'POST', {'username': 'aLPHA_oNE'})
    api.request('two/profile', 200, b, 'POST', {'username': 'Bob_Two', 'id': a_id, 'space': 'bad'})
    assert api.request('two/profile', 200, a)['username'] == 'alpha_one'
    api.request(f'collections/users/records/{a_id}', 403, b, 'PATCH', {'username': 'hijacked'})
    invite = api.request('two/invites', 201, a, 'POST')['code']
    space = api.request('two/invites/redeem', 201, b, 'POST', {'code': invite})['id']
    cursor = api.request('two/notifications?' + urlencode({'space': space}), 200, b)['cursor']
    time.sleep(0.02)
    audio = io.BytesIO()
    with wave.open(audio, 'wb') as sound:
        sound.setparams((1, 2, 16000, 0, 'NONE', 'not compressed'))
        sound.writeframes(b'\0' * 38400)
    wav = audio.getvalue()
    voice = dict(kind='voice', body='not trusted voice description', voice_duration_ms='1200',
                 voice_waveform=json.dumps([0, 0.25, 0.5, 1]), chat_epoch='0', sent_at='2020-01-02T03:04:05Z')
    client = str(uuid.uuid4())
    status, row = upload(api, a, space, 'voice.wav', wav, client, **voice)
    assert status == 201, (status, row)
    assert row['body'] == '[语音]' and row['voice_duration_ms'] == 1200
    assert row['voice_waveform'] == [0, 0.25, 0.5, 1]
    assert row['sent_at'].startswith('2020-01-02 03:04:05')
    assert row['attachment_size'] == len(wav)
    duplicate = upload(api, a, space, 'voice.wav', wav, client, **voice)
    assert duplicate[0] == 200 and duplicate[1]['id'] == row['id']
    assert download(api, b, row) == (200, wav)
    assert download(api, outsider, row)[0] in (403, 404)
    chat = api.request('two/chat?space=' + space, 200, b)
    assert chat['epoch'] == 0 and chat['unread'] == 1 and chat['preview'] == '[语音]'
    assert chat['items'][0]['cursor'] == row['created'] + '|' + row['id']
    notification = api.request('two/notifications?' + urlencode({'space': space, 'since': cursor}), 200, b)
    assert notification['items'] == [{'id': row['id'], 'body': '[语音]'}]
    for change in [dict(voice_duration_ms='999'), dict(voice_duration_ms='1.2'), dict(voice_duration_ms='NaN'),
                   *[dict(voice_waveform=value) for value in ['[]', 'null', '[1.1]', '[-0.1]', '["0.2"]', '[NaN]', '{bad', json.dumps([0.2] * 65)]]]:
        assert upload(api, a, space, 'bad.wav', wav, **dict(voice, **change))[0] == 400, change
    assert upload(api, a, space, 'bad.wav', b'not an audio recording', **voice)[0] == 400
    assert upload(api, a, space, 'bad.mp3', wav, **voice)[0] == 400
    assert upload(api, a, space, 'voice.wav', wav, extra_files=[('second.wav', wav)], **voice)[0] == 400
    for field in ['voice_duration_ms', 'voice_waveform']:
        missing = dict(voice)
        del missing[field]
        assert upload(api, a, space, 'voice.wav', wav, **missing)[0] == 400
    no_file = dict(voice, space=space, client_message_id=str(uuid.uuid4()), voice_waveform=[0.2])
    api.request('two/messages', 400, a, 'POST', no_file)
    assert upload(api, outsider, space, 'voice.wav', wav, **voice)[0] in (403, 404)
    status, long_voice = upload(api, a, space, 'voice.m4a', b'\0\0\0\x18ftypM4A \0\0\0\0M4A isom',
                                **dict(voice, voice_duration_ms='86400000'))
    assert status == 201, (status, long_voice)
    status, attachment = upload(api, a, space, 'document.bin', b'file fixture')
    assert status == 201
    status, old = upload(api, a, space, 'old.wav', wav, **voice)
    assert status == 201
    old_date = (datetime.now(timezone.utc) - timedelta(days=8)).isoformat()
    api.request('two/test/age', 204, admin, 'POST', {'id': old['id'], 'created': old_date.replace('T', ' ').replace('+00:00', 'Z')})
    aged = api.request('collections/messages/records/' + old['id'], 200, admin)
    assert aged['created'].startswith(old_date[:10]), aged['created']
    denied = download(api, b, old)[0]
    assert denied in (403, 404), (denied, aged['created'])
    cards = api.request('two/chat?space=' + space, 200, b)['items']
    old_card = next(card for card in cards if card['id'] == old['id'])
    assert old_card['attachment_expired'] and not old_card['attachment'] and old_card['voice_duration_ms'] == 1200
    for sent in ['not a timestamp', (datetime.now(timezone.utc) + timedelta(days=2)).isoformat()]:
        assert upload(api, a, space, 'voice.wav', wav, **dict(voice, sent_at=sent))[0] == 400
    def manage(token=a, **query):
        return api.request('two/admin/messages?' + urlencode(dict(space=space, **query)), 200, token)
    api.request('two/admin/messages?space=' + space, 403, b)
    api.request('two/admin/messages?space=' + space, 403, outsider)
    assert {item['id'] for item in manage(type='attachment')['items']} == {attachment['id']}
    assert {item['id'] for item in manage(type='voice')['items']} == {row['id'], old['id'], long_voice['id']}
    expected_size = row['attachment_size'] + long_voice['attachment_size'] + attachment['attachment_size']
    statistics = manage()['stats']
    assert statistics == dict(activeAttachmentBytes=expected_size, activeAttachmentCount=3, unknownAttachmentCount=0, retentionDays=7), statistics
    api.request('two/admin/messages/export', 403, b, 'POST', {'space': space})
    exported = api.request('two/admin/messages/export', 201, a, 'POST', dict(space=space, type='all', q=''))
    code, zipped = download(api, a, exported)
    assert code == 200
    assert download(api, b, exported)[0] in (403, 404)
    assert download(api, outsider, exported)[0] in (403, 404)
    with zipfile.ZipFile(io.BytesIO(zipped)) as archive:
        exported_rows = json.loads(archive.read('messages.json'))
        assert {message['id'] for message in exported_rows} == {row['id'], old['id'], long_voice['id'], attachment['id']}
        assert len([name for name in archive.namelist() if name.startswith('files/')]) == 3
        voice_metadata = next(message for message in exported_rows if message['id'] == row['id'])
        assert archive.read(voice_metadata['export_file']) == wav
        assert not next(message for message in exported_rows if message['id'] == old['id']).get('export_file')
    api.request('two/test/prune', 200, admin, 'POST', {})
    pruned = api.request('collections/messages/records/' + old['id'], 200, b)
    assert pruned['attachment_expired'] and pruned['attachment_size'] == 0 and not pruned['attachment']
    assert pruned['voice_duration_ms'] == 1200
    assert not (data_dir / 'storage' / old['collectionId'] / old['id'] / old['attachment']).exists()
    api.request('two/chat/recall', 204, a, 'POST', {'space': space, 'message': row['id']})
    assert download(api, b, row)[0] in (403, 404)
    assert download(api, a, exported)[0] in (403, 404)
    recalled = next(card for card in api.request('two/chat?space=' + space, 200, b)['items'] if card['id'] == row['id'])
    assert not recalled['attachment'] and 'voice_duration_ms' not in recalled and 'voice_waveform' not in recalled
    api.request('two/chat/read', 204, b, 'POST', {'space': space, 'message': long_voice['id']})
    api.request('two/chat/react', 204, b, 'POST', {'space': space, 'message': long_voice['id'], 'emoji': '❤️'})
    thread = api.request('collections/ai_threads/records', 200, admin, 'POST', dict(space=space, owner=a_id))
    api.request('collections/ai_turns/records', 200, admin, 'POST', dict(thread=thread['id'], request_id=str(uuid.uuid4()), question='fixture', answer='answer', state='ok'))
    before_clear = api.request('two/chat?space=' + space, 200, b)
    before_config = api.request('two/admin/config', 200, a)['revision']
    api.request('two/admin/messages/clear', 403, b, 'POST', dict(space=space, epoch=0, confirmation='清空聊天'))
    api.request('two/admin/messages/clear', 400, a, 'POST', dict(space=space, epoch=0, confirmation=''))
    cleared = api.request('two/admin/messages/clear', 200, a, 'POST', dict(space=space, epoch=0, confirmation='清空聊天'))
    assert cleared['epoch'] == 1 and cleared['revision'] > before_clear['revision']
    assert api.request('two/admin/config', 200, a)['revision'] > before_config
    for name in ['messages', 'message_reactions', 'chat_reads', 'ai_threads', 'ai_turns', 'chat_exports']:
        assert not api.request('collections/' + name + '/records', 200, admin)['items'], name
    assert api.request('collections/spaces/records/' + space, 200, a)['closed'] is False
    assert api.request('collections/users/records/' + a_id, 200, a)['space'] == space
    assert not any((data_dir / 'storage' / row['collectionId']).rglob('*.*'))
    updated = api.request('two/chat?' + urlencode(dict(space=space, since=before_clear['revision'], epoch=0)), 200, b)
    assert updated['reset'] and updated['epoch'] == 1 and not updated['items'] and updated['unread'] == 0
    assert upload(api, a, space, 'voice.wav', wav, **voice)[0] == 409
    assert upload(api, a, space, 'voice.wav', wav, **dict(voice, chat_epoch='1'))[0] == 201
    assert upload(api, a, space, 'legacy.bin', b'legacy without epoch')[0] == 409
    api.request('two/admin/messages/clear', 409, a, 'POST', dict(space=space, epoch=0, confirmation='清空聊天'))
    api.request('two/spaces/close', 204, a, 'POST', dict(space=space))
    api.request('two/admin/messages/export', 404, a, 'POST', dict(space=space))


if __name__ == '__main__':
    os.environ['TWO_TEST_SETTINGS_KEY'] = secrets.token_hex(16)
    os.environ['TWO_ADMIN_USER_ID'] = 'voicetestadmin1'
    with tempfile.TemporaryDirectory(prefix='two-voice-management-') as temp:
        root = Path(temp)
        runtime = root / 'runtime'
        for name in ['pb_hooks', 'pb_migrations', 'pb_public']:
            shutil.copytree(test_backend.ROOT / name, runtime / name)
        (runtime / 'pb_hooks' / 'voice_tests.pb.js').write_text(
            'routerAdd("POST", "/api/two/test/prune", e => e.json(200, {count:require(__hooks + "/retention.js").prune(e.app)}), $apis.requireAuth("_superusers"));\n'
            'routerAdd("POST", "/api/two/test/age", e => {e.app.db().newQuery("UPDATE messages SET created = {:created} WHERE id = {:id}").bind(e.requestInfo().body).execute();return e.noContent(204);}, $apis.requireAuth("_superusers"));', encoding='utf-8')
        test_backend.ROOT = runtime
        credentials = ('admin@example.test', secrets.token_urlsafe(24))
        with test_backend.run_server(Path(sys.argv[1]).resolve(strict=True), root / 'data', credentials) as api:
            check(api, credentials, root / 'data')
    print('Voice validation/privacy/deduplication, username login, send time, retention, export and clear passed.')
