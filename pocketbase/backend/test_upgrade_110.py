"""Upgrade a populated pre-1.1 database without losing files or email login."""
import os
import secrets
import shutil
import sys
import tempfile
import uuid
from pathlib import Path

import test_backend
from test_attachments import upload
from test_voice_management import download


if __name__ == '__main__':
    os.environ['TWO_TEST_SETTINGS_KEY'] = secrets.token_hex(16)
    source = test_backend.ROOT
    credentials = ('admin@example.test', secrets.token_urlsafe(24))
    account = ('legacy@example.test', secrets.token_urlsafe(24))
    partner = ('partner@example.test', secrets.token_urlsafe(24))
    with tempfile.TemporaryDirectory(prefix='two-upgrade-110-') as temp:
        root = Path(temp)
        runtime = root / 'runtime'
        for name in ['pb_hooks', 'pb_migrations', 'pb_public']:
            shutil.copytree(source / name, runtime / name)
        for migration in (runtime / 'pb_migrations').glob('179590*.js'):
            migration.unlink()
        test_backend.ROOT = runtime
        data = root / 'data'
        with test_backend.run_server(Path(sys.argv[1]), data, credentials) as api:
            superuser = api.login('_superusers', *credentials)['token']
            users = []
            for email, password in [account, partner]:
                created = api.request('collections/users/records', 200, superuser, 'POST', dict(email=email, password=password, passwordConfirm=password))
                logged_in = api.login('users', email, password)
                users.append((logged_in['token'], created['id']))
            (a, a_id), (b, _) = users
            invite = api.request('two/invites', 201, a, 'POST')['code']
            space = api.request('two/invites/redeem', 201, b, 'POST', {'code': invite})['id']
            status, row = upload(api, superuser, space, 'legacy.bin', b'old attachment content', endpoint='collections/messages/records', sender=a_id)
            assert status == 200, (status, row)
            assert download(api, b, row) == (200, b'old attachment content')
        for migration in (source / 'pb_migrations').glob('179590*.js'):
            shutil.copy2(migration, runtime / 'pb_migrations' / migration.name)
        with test_backend.run_server(Path(sys.argv[1]), data) as api:
            a = api.login('users', *account)['token']
            b = api.login('users', *partner)['token']
            upgraded = api.request('collections/messages/records/' + row['id'], 200, a)
            assert upgraded['sent_at'] == upgraded['created']
            assert upgraded['attachment_size'] == len(b'old attachment content'), upgraded
            assert not upgraded['attachment_expired']
            assert download(api, b, upgraded) == (200, b'old attachment content')
            assert api.request('two/chat?space=' + space, 200, a)['epoch'] == 0
            api.request('two/profile', 200, a, 'POST', {'username': 'Legacy_Account'})
            assert api.login('users', 'LEGACY_ACCOUNT', account[1])['record']['id'] == a_id
            assert upload(api, a, space, 'legacy-client.bin', b'epoch zero compatibility')[0] == 201
    print('Populated database upgrade passed: attachment sizes, send time, email/username login, files and epoch-zero compatibility.')
