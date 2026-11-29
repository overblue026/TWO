import http.client
import json
import os
import secrets
import socket
import subprocess
import sys
import tempfile
import time
import uuid
import zipfile
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen


ROOT = Path(__file__).resolve().parent
FLAGS = subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0


class Backend:
    def __init__(self, host, port):
        self.host = host
        self.port = port

    def request(self, path, expected=None, token=None, method="GET", body=None):
        headers = {"Content-Type": "application/json"}
        if token:
            headers["Authorization"] = token
        data = None if body is None else json.dumps(body).encode()
        url = f"http://{self.host}:{self.port}/api/{path}"
        try:
            response = urlopen(Request(url, data, headers, method=method), timeout=8)
        except HTTPError as error:
            response = error
        with response:
            raw = response.read()
            result = json.loads(raw) if raw else None
        if expected is not None:
            assert response.status == expected, (method, path, response.status, result)
            return result
        return response.status, result

    def login(self, collection, email, password):
        return self.request(f"collections/{collection}/auth-with-password", 200,
                            method="POST", body={"identity": email, "password": password})

    @contextmanager
    def subscribe(self, token, subscriptions):
        connection = http.client.HTTPConnection(self.host, self.port, timeout=3)
        try:
            connection.request("GET", "/api/realtime")
            response = connection.getresponse()
            assert response.status == 200
            connection_id, event = read_event(response)
            assert event == "PB_CONNECT"
            self.request("realtime", 204, token, "POST",
                         {"clientId": connection_id["clientId"], "subscriptions": subscriptions})
            yield response
        finally:
            connection.close()


def read_event(response):
    event = None
    data = None
    while True:
        line = response.readline()
        if not line:
            raise EOFError("Realtime stream closed")
        if line.startswith(b"event:"):
            event = line[6:].strip().decode()
        elif line.startswith(b"data:"):
            data = json.loads(line[5:])
        elif line in (b"\r\n", b"\n") and data is not None:
            return data, event


@contextmanager
def run_server(executable, data_dir, admin=None):
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        host, port = listener.getsockname()
    flags = [
        "--dev=true" if os.environ.get("TWO_TEST_DEBUG") == "1" else "--dev=false",
        "--encryptionEnv=TWO_TEST_SETTINGS_KEY",
        f"--dir={data_dir}",
        f"--hooksDir={ROOT / 'pb_hooks'}",
        f"--migrationsDir={ROOT / 'pb_migrations'}",
        f"--publicDir={ROOT / 'pb_public'}",
    ]
    if admin:
        subprocess.run([str(executable), "superuser", "create", *admin, *flags],
                       stdout=subprocess.DEVNULL, check=True, creationflags=FLAGS)
    app = subprocess.Popen([str(executable), "serve", f"--http={host}:{port}", *flags],
                           stdout=None if os.environ.get("TWO_TEST_DEBUG") == "1" else subprocess.DEVNULL,
                           creationflags=FLAGS)
    try:
        backend = Backend(host, port)
        for _ in range(50):
            try:
                backend.request("health", 200)
                break
            except URLError:
                if app.poll() is not None:
                    raise RuntimeError(f"PocketBase exited with code {app.returncode}")
                time.sleep(0.1)
        else:
            raise TimeoutError("PocketBase did not start")
        yield backend
    finally:
        app.terminate()
        app.wait(timeout=5)


def test_backend(api, admin_account):
    admin = api.login("_superusers", *admin_account)["token"]
    users_schema = api.request("collections/users", 200, admin)
    assert "{APP_URL}/reset-password.html#{TOKEN}" in users_schema["resetPasswordTemplate"]["body"]
    with urlopen(f"http://{api.host}:{api.port}/reset-password.html", timeout=3) as reset_page:
        assert reset_page.status == 200
        assert b'src="/reset-password.js"' in reset_page.read()
    users = []
    first_account = ("user0@example.test", secrets.token_urlsafe(18))
    for i in range(3):
        email = f"user{i}@example.test"
        password = first_account[1] if i == 0 else secrets.token_urlsafe(18)
        fields = {"email": email, "password": password, "passwordConfirm": password, "name": f"User {i}"}
        api.request("collections/users/records", 403, method="POST", body=fields)
        api.request("collections/users/records", 200, admin, "POST", fields)
        users.append(api.login("users", email, password))

    a, b, c = (account["token"] for account in users)
    second_session = api.login("users", *first_account)
    assert second_session["record"]["id"] == users[0]["record"]["id"]
    same_account = second_session["token"]
    api.request("two/invites", 401, method="POST")
    invite = api.request("two/invites", 201, a, "POST")["code"]
    stored = api.request("collections/space_invites/records", 200, admin)["items"][0]
    api.request(f"collections/space_invites/records/{stored['id']}", 200, admin, "PATCH",
                {"expires_at": "2020-01-01T00:00:00Z"})
    api.request("two/invites/redeem", 400, b, "POST", {"code": invite})
    invite = api.request("two/invites", 201, a, "POST")["code"]
    api.request("two/invites/redeem", 400, a, "POST", {"code": invite})

    with ThreadPoolExecutor(2) as concurrency:
        outcomes = list(concurrency.map(
            lambda token: api.request("two/invites/redeem", token=token, method="POST", body={"code": invite}),
            (b, c),
        ))
    assert sorted(status for status, _ in outcomes) == [201, 400], outcomes
    winner = 0 if outcomes[0][0] == 201 else 1
    paired, outsider = (b, c) if winner == 0 else (c, b)
    member_id = users[winner + 1]["record"]["id"]
    space = outcomes[winner][1]["id"]
    api.request("two/invites/redeem", 400, outsider, "POST", {"code": invite})
    api.request("two/invites", 400, paired, "POST")
    assert not api.request("collections/spaces/records", 200, outsider)["items"]
    api.request(f"collections/spaces/records/{space}", 404, outsider)

    profile_status = {"space": space, "emoji": "😊", "body": "正在学习", "hours": 2}
    first_status = api.request("two/status", 200, a, "POST", profile_status)
    second_status = api.request("two/status", 200, a, "POST", {**profile_status, "hours": 0})
    assert first_status["id"] == second_status["id"] and first_status["expires_at"]
    assert second_status["expires_at"] == ""
    assert len(api.request("collections/statuses/records", 200, paired)["items"]) == 1
    assert not api.request("collections/statuses/records", 200, outsider)["items"]
    api.request("two/status", 404, outsider, "POST", profile_status)
    api.request("two/status", 400, paired, "POST", {**profile_status, "hours": 7})
    actions = [{"emoji": "🌙", "label": f"晚安 {i}", "enabled": i != 0} for i in range(6)]
    api.request("two/quick-actions", 204, a, "POST", {"actions": actions})
    account_id = users[0]["record"]["id"]
    assert api.request(f"collections/users/records/{account_id}", 200, a)["quick_actions"] == actions
    same_profile = api.request(f"collections/users/records/{account_id}", 200, same_account)
    assert (same_profile["space"], same_profile["quick_actions"]) == (space, actions)
    api.request(f"collections/users/records/{account_id}", 404, paired)
    api.request("two/quick-actions", 400, a, "POST", {"actions": actions[:1]})

    message = {"space": space, "client_message_id": str(uuid.uuid4()), "kind": "text", "body": "测试消息"}
    api.request("collections/messages/records", 403, paired, "POST", {**message, "sender": member_id})
    api.request("two/messages", 404, outsider, "POST", message)
    with api.subscribe(paired, ["messages/*", f"users/{member_id}"]) as member_events, \
         api.subscribe(same_account, ["messages/*"]) as same_account_events, \
         api.subscribe(outsider, ["messages/*"]) as outsider_events:
        with ThreadPoolExecutor(2) as concurrency:
            sends = list(concurrency.map(
                lambda _: api.request("two/messages", token=a, method="POST", body=message),
                range(2),
            ))
        assert sorted(status for status, _ in sends) == [200, 201], sends
        sent_id = sends[0][1]["id"]
        assert sends[1][1]["id"] == sent_id
        event, _ = read_event(member_events)
        assert event["action"] == "create" and event["record"]["id"] == sent_id
        event, _ = read_event(same_account_events)
        assert event["action"] == "create" and event["record"]["id"] == sent_id
        try:
            event, _ = read_event(outsider_events)
        except TimeoutError:
            pass
        else:
            raise AssertionError("Outsider received a private message")

        history = api.request("collections/messages/records", 200, paired)["items"]
        assert [item["id"] for item in history] == [sent_id]
        assert not api.request("collections/messages/records", 200, outsider)["items"]
        api.request(f"collections/messages/records/{sent_id}", 404, outsider)
        api.request("two/spaces/close", 204, a, "POST", {"space": space})
        event, _ = read_event(member_events)
        assert event["action"] == "update" and event["record"]["space"] == ""

    api.request("two/messages", 404, a, "POST", message)
    api.request("two/status", 404, a, "POST", profile_status)
    api.request(f"collections/statuses/records/{first_status['id']}", 404, paired)
    api.request(f"collections/messages/records/{sent_id}", 404, paired)
    api.request(f"collections/messages/records/{sent_id}", 200, admin)
    invite = api.request("two/invites", 201, a, "POST")["code"]
    new_space = api.request("two/invites/redeem", 201, paired, "POST", {"code": invite})["id"]
    assert new_space != space
    assert not api.request("collections/messages/records", 200, paired)["items"]
    api.request("two/messages", 400, a, "POST", {**message, "space": new_space, "reply_to": sent_id})
    api.request("backups", 403, a)
    api.request("backups", 204, admin, "POST", {"name": "restore-test.zip"})
    return sent_id, paired


if __name__ == "__main__":
    pocketbase = Path(sys.argv[1]).resolve(strict=True)
    os.environ["TWO_TEST_SETTINGS_KEY"] = secrets.token_hex(16)
    admin_account = ("admin@example.test", secrets.token_urlsafe(18))
    with tempfile.TemporaryDirectory(prefix="two-backend-") as test_dir:
        data_dir = Path(test_dir) / "live"
        with run_server(pocketbase, data_dir, admin_account) as backend:
            sent_id, paired = test_backend(backend, admin_account)
        restored = Path(test_dir) / "restored"
        with zipfile.ZipFile(data_dir / "backups" / "restore-test.zip") as archive:
            archive.extractall(restored)
        with run_server(pocketbase, restored) as backend:
            admin = backend.login("_superusers", *admin_account)["token"]
            backend.request(f"collections/messages/records/{sent_id}", 200, admin)
            backend.request(f"collections/messages/records/{sent_id}", 404, paired)
    print("PocketBase integration passed: accounts, invites, concurrency, REST, SSE, unpairing and backup restore")
