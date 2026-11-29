import json
import os
import secrets
import sys
import tempfile
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, quote, urlsplit

from test_backend import run_server


class Ark(BaseHTTPRequestHandler):
    last_request = None
    search_queries = []
    fail_automatic = False
    started = threading.Event()
    release = threading.Event()
    hold_automatic = False
    bad_output = False
    weather_unavailable = False
    automatic_inputs = []
    oslo = dict(id=3143244, name="奥斯陆", admin1="奥斯陆", country="挪威",
                latitude=59.91, longitude=10.75, timezone="Europe/Oslo")

    def reply(self, data, status=200):
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps(data).encode())

    def do_GET(self):
        url = urlsplit(self.path)
        if url.path == "/v1/search":
            return self.reply({"results": [self.oslo]})
        if url.path == "/v1/get" and parse_qs(url.query)["id"] == [str(self.oslo["id"])]:
            return self.reply(self.oslo)
        if url.path != "/v1/forecast":
            return self.reply({}, 404)
        if self.weather_unavailable:
            return self.reply({}, 503)
        oslo = parse_qs(url.query)["timezone"] == ["Europe/Oslo"]
        self.reply(dict(utc_offset_seconds=3600 if oslo else 28800,
                        current=dict(temperature_2m=2 if oslo else 28, weather_code=61 if oslo else 0)))

    def do_POST(self):
        data = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path == "/global_search":
            assert self.headers["Authorization"] == "Bearer fixture-search-secret"
            assert data["SearchType"] == "web" and 0 < len(data["Query"]) <= 100
            self.search_queries.append(data["Query"])
            if data["Query"] == "搜索服务错误":
                return self.reply({"Result": {"ErrorCode": 10403}})
            return self.reply({"Result": {"ErrorCode": 0, "Documents": [{
                "Title": "官方测试来源", "Url": "https://example.test/source",
                "Snippet": [{"Type": "text", "Text": "搜索测试摘要"}],
            }]}})
        assert self.headers["Authorization"] == "Bearer fixture-ark-secret"
        Ark.last_request = data
        prompt = " ".join(row["content"] for row in data["messages"])
        assert "private hidden text" not in prompt
        assert "撤回前的内容" not in prompt
        automatic = "exactly one object per slot" in prompt
        if automatic and self.hold_automatic:
            self.started.set()
            assert self.release.wait(3)
        if automatic:
            context = json.loads(data["messages"][-1]["content"])
            self.automatic_inputs.append(context)
            recipient = context["recipient"]
            weather = ("路上慢点" if not recipient["weather"] else
                       "带上伞" if recipient["weather"]["code"] else "多喝水")
            care = next(item for item in context["candidates"]["care"] if item["label"] == "照顾好自己")
            assert care["index"] >= 30
            answer = json.dumps([
                dict(slot="time", emoji="🕰️", label="起床啦" if "挪威" in recipient["city"] else "忙完没"),
                dict(slot="weather", emoji="☂️", label=weather + ("！" if self.bad_output and "云南" in recipient["city"] else "")),
                dict(slot="chat", emoji="💬", label="接着聊"),
                dict(slot="care", index=care["index"]),
            ])
        else:
            answer = '["建议一","建议二"]' if "JSON array" in prompt else "已回复"
            if "公开搜索问题" in data["messages"][-1]["content"]:
                if data.get("thinking", {}).get("type") == "enabled" and "max_completion_tokens" in data:
                    return self.reply({"choices": [{"finish_reason": "length", "message": {
                        "content": "", "reasoning_content": "fixture",
                    }}], "usage": {"completion_tokens": data["max_completion_tokens"]}})
                answer = "搜索回答[1]。\n\n搜索来源\nhttps://example.test/source"
        self.reply({"choices": [{"message": {"content": answer}}],
                    "usage": {"prompt_tokens": 11, "completion_tokens": 8}},
                   502 if automatic and self.fail_automatic else 200)

    def log_message(self, *args):
        pass


def check(api, credentials):
    admin = api.login("_superusers", *credentials)["token"]
    people = []
    for name in ["alice", "bob", "outsider"]:
        email = name + "@example.test"
        password = secrets.token_urlsafe(18)
        fields = dict(email=email, password=password, passwordConfirm=password)
        if name == "alice":
            fields["id"] = os.environ["TWO_ADMIN_USER_ID"]
        api.request("collections/users/records", 200, admin, "POST", fields)
        people.append(api.login("users", email, password)["token"])
    a, b, outsider = people
    invite = api.request("two/invites", 201, a, "POST")["code"]
    space = api.request("two/invites/redeem", 201, b, "POST", {"code": invite})["id"]
    api.request("two/chat", 404, outsider)
    api.request("two/admin/config", 403, b)
    assert api.request("two/features", 200, a)["admin"]
    assert not api.request("two/features", 200, b)["admin"]
    new_user = dict(email="New_User@Example.test", password="Admin-Test-123", space=space, verified=True)
    api.request("two/admin/users", 401, None, "POST", new_user)
    api.request("two/admin/users", 403, b, "POST", new_user)
    api.request("two/admin/users", 400, a, "POST", dict(new_user, password="short"))
    created = api.request("two/admin/users", 201, a, "POST", new_user)
    assert created == {"email": "new_user@example.test"}
    api.request("two/admin/users", 409, a, "POST", dict(new_user, email=created["email"]))
    account = api.login("users", created["email"], new_user["password"])
    assert not account["record"]["space"] and not account["record"]["verified"]
    assert not api.request("two/features", 200, account["token"])["admin"]

    def send(body, kind="text", **extra):
        return api.request("two/messages", 201, a, "POST", dict(
            space=space, kind=kind, body=body, client_message_id=str(uuid.uuid4()), **extra
        ))["id"]

    old = send("撤回前的内容")
    send("👍", "reaction", reply_to=old)
    send("😊", "reaction", reply_to=old)
    for i in range(42):
        send("history " + str(i))
    hidden = send("private hidden text")
    page = api.request("two/chat", 200, b)
    assert len(page["items"]) == 40 and page["unread"] == 44 and page["more"]
    older = api.request("two/chat?before=" + quote(page["items"][-1]["cursor"]), 200, b)
    assert older["items"][-1]["reactions"][0]["emoji"] == "😊"
    fields = dict(space=space, message=old, emoji="❤️")
    api.request("two/chat/react", 204, b, "POST", fields)
    api.request("two/chat/react", 204, b, "POST", {**fields, "emoji": ""})
    api.request("two/chat/read", 204, b, "POST", dict(space=space, message=hidden))
    api.request("two/chat/read", 204, b, "POST", dict(space=space, message=old))
    assert api.request("two/chat", 200, b)["unread"] == 0
    assert api.request("two/chat", 200, a)["partnerRead"]
    api.request("two/chat/recall", 403, b, "POST", fields)
    api.request("two/chat/recall", 204, a, "POST", fields)
    api.request("two/chat/hide", 403, b, "POST", dict(space=space, message=hidden, hidden=True))
    api.request("two/chat/hide", 204, a, "POST", dict(space=space, message=hidden, hidden=True))
    delta = api.request("two/chat?since=" + str(page["revision"]), 200, b)
    assert {"id": hidden, "hidden": True} in delta["items"]
    assert next(row for row in delta["items"] if row["id"] == old)["body"] == "消息已撤回"
    api.request("collections/messages/records/" + hidden, 404, b)
    assert api.request("two/admin/messages?q=hidden", 200, a)["items"][0]["id"] == hidden

    config = api.request("two/admin/config", 200, a)
    assert [person["city"]["label"] for person in config["people"]] == ["云南文山"] * 2
    assert "people" not in api.request("two/features", 200, b)
    api.request("two/admin/cities?q=Oslo", 403, b)
    city = api.request("two/admin/cities?q=Oslo", 200, a)["items"][0]
    assert city["id"] == Ark.oslo["id"]
    fields = dict(section="city", revision=config["revision"], city=city["id"])
    api.request("two/admin/config", 404, a, "POST", {**fields, "user": "notfounduser001"})
    api.request("two/admin/user-locations", 403, b)
    locations = api.request("two/admin/user-locations", 200, a)["items"]
    unbound = next(row for row in locations if row["email"] == "new_user@example.test")
    api.request("two/admin/config", 403, b, "POST", {**fields, "user": unbound["id"]})
    assert api.request("two/admin/config", 200, a, "POST", {**fields, "user": unbound["id"]})["city"] == city
    assert "city" not in api.login("users", created["email"], new_user["password"])["record"]
    assert any(row["id"] == unbound["id"] and row["city"] == city
               for row in api.request("two/admin/user-locations", 200, a)["items"])
    fields["revision"] = api.request("two/admin/config", 200, a)["revision"]
    bob = next(row for row in config["people"] if row["email"] == "bob@example.test")
    assert api.request("two/admin/config", 200, a, "POST", {**fields, "user": bob["id"]})["city"] == city
    config = api.request("two/admin/config", 200, a)
    partial = dict(section="published", revision=config["revision"],
                   published=config["published"], candidates=[])
    api.request("two/admin/config", 403, b, "POST", partial)
    published = [dict(item) for item in config["published"]]
    published[0]["label"] += "呀"
    partial["published"] = published
    result = api.request("two/admin/config", 200, a, "POST", partial)
    api.request("two/admin/config", 409, a, "POST", partial)
    assert api.request("two/features", 200, b)["actions"] == published
    updated = api.request("two/admin/config", 200, a)
    assert updated["candidates"] == config["candidates"] and updated["ai"] == config["ai"]
    assert result["revision"] == updated["revision"]
    invalid = dict(section="candidates", revision=result["revision"], candidates=[])
    assert "候选库" in api.request("two/admin/config", 400, a, "POST", invalid)["message"]
    config["revision"] = result["revision"]
    config["ai"].update(enabled=True, model="fixture-model", auto=True)
    config["key"] = "fixture-ark-secret"
    api.request("two/admin/config", 204, a, "POST", config)
    api.request("two/admin/config", 409, a, "POST", config)
    configured = api.request("two/admin/config", 200, a)
    assert "fixture-ark-secret" not in json.dumps(configured)
    large_pool = configured["candidates"] + [
        dict(emoji="📌", label=f"测试候选{i}") for i in range(128)
    ] + [dict(emoji="🌙", label="照顾好自己")]
    saved = api.request("two/admin/config", 200, a, "POST", dict(
        section="candidates", revision=configured["revision"],
        candidates=large_pool,
    ))
    assert saved["nextRun"] == configured["nextRun"] and saved["hasKey"]
    api.request("two/admin/config", 200, a, "POST", dict(
        section="ai", revision=saved["revision"], ai=configured["ai"],
    ))
    current = api.request("two/admin/config", 200, a)
    assert current["candidates"] == large_pool
    assert current["published"] == config["published"]
    oversized = [dict(emoji="📌", label=f"{i}超出总大小限制的测试文案字段") for i in range(4000)]
    error = api.request("two/admin/config", 400, a, "POST", dict(
        section="candidates", revision=current["revision"], candidates=oversized,
    ))
    assert "256 KiB" in error["message"]
    api.request("two/admin/test-ai", 204, a, "POST", {})
    suggestions = api.request("two/ai/suggest", 200, b, "POST", dict(space=space, target="status", text=""))
    assert len(suggestions["items"]) == 2
    req = dict(space=space, text="在吗", requestId=str(uuid.uuid4()))
    first = api.request("two/ai/chat", 200, a, "POST", req)
    assert first["answer"] and api.request("two/ai/chat", 200, a, "POST", req)["id"] == first["id"]
    assert not api.request("two/ai", 200, b)["items"]
    assert api.request("two/ai", 200, a)["items"][0]["answer"] == "已回复"
    chronological = [first['id']]
    for question in ['第二问', '第三问', '第二问']:
        result = api.request('two/ai/chat', 200, a, 'POST', dict(space=space, text=question, requestId=str(uuid.uuid4())))
        chronological.append(result['id'])
    history = api.request('two/ai',200,a)['items']
    assert [turn['id'] for turn in history] == chronological, (chronological, [(t['id'],t['created'],t['question']) for t in history])
    current = api.request('two/admin/config',200,a)
    ai = dict(current['ai'], thinking=True, search=True)
    api.request('two/admin/config',200,a,'POST',dict(section='ai',revision=current['revision'],ai=ai))
    flags = api.request('two/features',200,a)
    assert flags['aiThinking'] and not flags['aiSearch']
    api.request('two/admin/test-search', 400, a, 'POST', {})
    current = api.request('two/admin/config',200,a)
    saved = api.request('two/admin/config',200,a,'POST',dict(
        section='ai',revision=current['revision'],ai=ai,searchKey='fixture-search-secret'))
    assert saved['hasSearchKey'] and api.request('two/features',200,b)['aiSearch']
    assert 'fixture-search-secret' not in json.dumps(api.request('two/admin/config',200,a))
    api.request('two/admin/test-search', 403, b, 'POST', {})
    assert api.request('two/admin/test-search', 200, a, 'POST', {})['count'] == 1
    api.request('two/ai/chat',200,a,'POST',dict(space=space,text='深入思考',requestId=str(uuid.uuid4()),thinking=True))
    assert Ark.last_request['thinking']['type'] == 'enabled' and 'web_search_options' not in Ark.last_request
    assert Ark.search_queries == ['火山引擎 豆包搜索']
    req = dict(space=space,text='公开搜索问题',requestId=str(uuid.uuid4()),search=True,thinking=True)
    turn = api.request('two/ai/chat', 200, a, 'POST', req)
    assert turn['answer'] == '搜索回答。'
    assert Ark.last_request['max_tokens'] == ai['max_tokens'] and 'max_completion_tokens' not in Ark.last_request
    assert '搜索测试摘要' in Ark.last_request['messages'][-1]['content']
    api.request('collections/ai_turns/records/' + turn['id'], 200, admin, 'PATCH',
                {'answer': '旧回答[1]。\n\n搜索来源\nhttps://example.test/source'})
    assert api.request('two/ai', 200, a)['items'][-1]['answer'] == '旧回答。'
    api.request('two/ai/chat', 200, a, 'POST', req)
    assert Ark.search_queries == ['火山引擎 豆包搜索', '公开搜索问题']
    error = api.request('two/ai/chat', 502, a, 'POST', dict(req, text='搜索服务错误', requestId=str(uuid.uuid4())))
    assert '鉴权失败' in error['message']
    before_count = len(api.request('two/ai',200,a)['items'])
    api.request('two/ai/chat',400,a,'POST',dict(space=space,text='非法选项',requestId=str(uuid.uuid4()),thinking='true'))
    assert len(api.request('two/ai',200,a)['items']) == before_count
    api.request("two/ai/reset", 204, a, "POST", {"space": space})
    assert not api.request("two/ai", 200, a)["items"]

    react_message = send('表情目录测试')
    for emoji in ['👍', '😊', '🥹', '🫶🏽', '👩🏽‍💻', '🇨🇳']:
        api.request('two/chat/react',204,b,'POST',dict(space=space,message=react_message,emoji=emoji))
    api.request('two/chat/react',400,b,'POST',dict(space=space,message=react_message,emoji='not emoji'))

    def due():
        api.request("collections/two_config/records/twoappsettings1", 200, admin, "PATCH",
                    {"next_run": "2000-01-01 00:00:00.000Z"})
        api.request("crons/two-quick-publish", 204, admin, "POST", {})

    def wait_actions(token, phrase):
        for _ in range(30):
            actions = api.request("two/features", 200, token)["actions"]
            if actions[1]["label"] == phrase:
                return actions
            time.sleep(0.1)
        raise AssertionError((phrase, actions, api.request("two/admin/config", 200, a)["usage"]))

    due()
    mine, auto = wait_actions(a, "带上伞"), wait_actions(b, "多喝水")
    assert mine != auto and mine[3]["label"] == auto[3]["label"] == "照顾好自己"
    assert api.request("two/chat", 200, b)["features"]["actions"] == auto
    assert api.request("two/features", 200, outsider)["actions"] == config["published"]
    for item in Ark.automatic_inputs:
        assert item["sender"]["local"] != item["recipient"]["local"]
        assert item["conversation"]["chat"]
    Ark.bad_output = True
    due()
    time.sleep(0.5)
    assert api.request("two/features", 200, a)["actions"] == mine
    assert api.request("two/features", 200, b)["actions"] == auto
    Ark.bad_output = False
    Ark.weather_unavailable = True
    due()
    auto = wait_actions(b, "路上慢点")
    Ark.weather_unavailable = False
    Ark.fail_automatic = True
    due()
    assert api.request("two/features", 200, b)["actions"] == auto
    for _ in range(30):
        if any(entry["failed"] for entry in api.request("two/admin/config", 200, a)["usage"]):
            break
        time.sleep(0.1)
    else:
        raise AssertionError("Scheduled failures were not accounted for")
    Ark.fail_automatic = False
    Ark.hold_automatic = True
    due()
    assert Ark.started.wait(3)
    current = api.request("two/admin/config", 200, a)
    api.request("two/admin/config", 200, a, "POST", dict(
        section="published", revision=current["revision"], published=published,
    ))
    Ark.release.set()
    time.sleep(0.3)
    assert api.request("two/features", 200, b)["actions"] == auto
    api.request("two/chat/hide", 204, a, "POST", dict(space=space, message=hidden, hidden=False))
    api.request("collections/messages/records/" + hidden, 200, b)
    current = api.request("two/admin/config", 200, a)
    api.request("two/admin/config", 200, a, "POST", dict(
        section="ai", revision=current["revision"], ai={**current["ai"], "auto": False},
    ))
    assert all(api.request("two/features", 200, token)["actions"] == published for token in (a, b))
    current = api.request("two/admin/config", 200, a)
    api.request("two/admin/config", 200, a, "POST", dict(
        section="ai", revision=current["revision"], ai={**current["ai"], "auto": True},
    ))
    api.request("two/spaces/close", 204, a, "POST", {"space": space})
    api.request("two/chat", 404, b)
    api.request("two/ai", 404, b)
    assert api.request("two/features", 200, b)["actions"] == published
    invite = api.request("two/invites", 201, a, "POST")["code"]
    api.request("two/invites/redeem", 201, outsider, "POST", {"code": invite})
    assert api.request("two/features", 200, a)["actions"] == published
    assert api.request("two/features", 200, outsider)["actions"] == published


if __name__ == "__main__":
    os.environ["TWO_TEST_SETTINGS_KEY"] = secrets.token_hex(16)
    os.environ["TWO_AI_ENCRYPTION_KEY"] = secrets.token_hex(16)
    os.environ["TWO_ADMIN_USER_ID"] = "v4testadminusr1"
    with ThreadingHTTPServer(("127.0.0.1", 0), Ark) as mock:
        os.environ["TWO_ARK_TEST_URL"] = f"http://127.0.0.1:{mock.server_port}/chat/completions"
        os.environ["TWO_SEARCH_TEST_URL"] = f"http://127.0.0.1:{mock.server_port}/global_search"
        os.environ["TWO_WEATHER_TEST_URL"] = f"http://127.0.0.1:{mock.server_port}"
        threading.Thread(target=mock.serve_forever, daemon=True).start()
        credentials = ("v4admin@example.test", "Two-" + secrets.token_urlsafe(18))
        try:
            with tempfile.TemporaryDirectory(prefix="two-v4-") as folder:
                with run_server(Path(sys.argv[1]).resolve(strict=True), Path(folder), credentials) as api:
                    check(api, credentials)
        finally:
            mock.shutdown()
    print("TWO timeline, AI and personalized quick actions integration passed.")
