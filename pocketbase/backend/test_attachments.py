"""Upload/download and access control in an isolated PocketBase instance."""
import base64
import io
import json
import secrets
import sys
import tempfile
import uuid
import wave
from pathlib import Path
from urllib.request import Request, urlopen
from urllib.error import HTTPError
from test_backend import run_server


def upload(api, token, space, name, content, client=None, endpoint='two/messages', extra_files=(), **overrides):
    boundary = 'two' + uuid.uuid4().hex
    fields = dict(space=space, kind='attachment', body=name,
                  client_message_id=client or str(uuid.uuid4()))
    fields.update(overrides)
    parts = []
    for key, value in fields.items():
        parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{key}"\r\n\r\n{value}\r\n'.encode())
    for filename, data in [(name, content), *extra_files]:
        parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="attachment"; filename="{filename}"\r\nContent-Type: application/octet-stream\r\n\r\n'.encode() + data + b'\r\n')
    parts.append(f'--{boundary}--\r\n'.encode())
    req = Request(f'http://{api.host}:{api.port}/api/{endpoint}', b''.join(parts),
                  {'Authorization': token, 'Content-Type': f'multipart/form-data; boundary={boundary}'})
    try:
        response = urlopen(req, timeout=8)
    except HTTPError as error:
        response = error
    with response:
        return response.status, json.loads(response.read())


def check(api, credentials):
    admin = api.login('_superusers', *credentials)['token']
    tokens = []
    for name in ['a', 'b', 'outsider']:
        password = secrets.token_urlsafe(18)
        email = name + '@example.test'
        api.request('collections/users/records', 200, admin, 'POST',
                    dict(email=email, password=password, passwordConfirm=password))
        tokens.append(api.login('users', email, password)['token'])
    a, b, outsider = tokens
    code = api.request('two/invites', 201, a, 'POST')['code']
    space = api.request('two/invites/redeem', 201, b, 'POST', {'code': code})['id']
    image = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aX1cAAAAASUVORK5CYII=')
    audio = io.BytesIO()
    with wave.open(audio, 'wb') as sound:
        sound.setparams((1, 2, 8000, 0, 'NONE', 'not compressed'))
        sound.writeframes(b'\0' * 1600)
    video = b'\0\0\0\x18ftypisom\0\0\0\0isommp42'
    for name, content in [('image.png', image), ('sound.wav', audio.getvalue()), ('video.mp4', video)]:
        key = str(uuid.uuid4())
        status, row = upload(api, a, space, name, content, key)
        assert status == 201, (status, row)
        assert upload(api, a, space, name, content, key)[0] == 200
        assert row['attachment_name'] == name and row['attachment']
        cards = api.request('two/chat?space=' + space, 200, b)['items']
        assert any(card['id'] == row['id'] and card['attachment'] for card in cards)
        def download(token):
            file_token = api.request('files/token', 200, token, 'POST', {})['token']
            url = f'http://{api.host}:{api.port}/api/files/{row["collectionId"]}/{row["id"]}/{row["attachment"]}?token={file_token}&download=1'
            try:
                with urlopen(url) as response:
                    return response.status, response.read()
            except HTTPError as error:
                return error.code, b''
        assert download(b) == (200, content)
        assert download(outsider)[0] in (403, 404)
        api.request('two/chat/recall', 204, a, 'POST', {'space': space, 'message': row['id']})
        assert download(b)[0] in (403, 404)
    assert upload(api, a, space, 'document.html', b'<p>attachment fixture</p>')[0] == 201
    assert upload(api, a, space, 'empty.bin', b'')[0] == 201
    large = b'\0' * (34 * 1024 * 1024)
    status, large_row = upload(api, a, space, 'large.bin', large)
    assert status == 201, (status, large_row)
    assert upload(api, outsider, space, 'image.png', image)[0] in (400, 404)
    api.request('two/spaces/close', 204, a, 'POST', {'space': space})
    assert upload(api, a, space, 'image.png', image)[0] in (400, 404)


if __name__ == '__main__':
    with tempfile.TemporaryDirectory(prefix='two-files-') as folder:
        credentials = ('admin@example.test', secrets.token_urlsafe(24))
        with run_server(Path(sys.argv[1]), Path(folder), credentials) as api:
            check(api, credentials)
    print('Media upload/download, retry deduplication, recall and space isolation passed.')
