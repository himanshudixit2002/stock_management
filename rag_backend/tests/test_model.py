"""The only door to Google. It is slow, busy, switched off and garbled here, and costs nothing."""

import asyncio
import json
import time

import httpx
import model
import pytest
from conftest import Talk, everything, stock, words_of

PARTS = [{"text": "hello"}]


def says(text, **usage):
    return httpx.Response(200, json={"candidates": [{"content": {"parts": [{"text": text}]}}], "usageMetadata": {"promptTokenCount": 100, "candidatesTokenCount": 7, **usage}})


def written(*words):
    """The same, word by word."""
    return httpx.Response(200, text="".join(f"data: {json.dumps(says(w).json())}\n\n" for w in words))


class Google:
    """Answers one request after another with [replies]; the last one again and again."""

    def __init__(self, *replies):
        self.replies, self.asked = list(replies), []

    def __call__(self, request):
        self.asked.append(request)
        reply = self.replies.pop(0) if len(self.replies) > 1 else self.replies[0]
        if isinstance(reply, Exception):
            raise reply
        return httpx.Response(reply.status_code, content=reply.content)

    @property
    def models(self):
        return [str(r.url).split("/models/")[1].split(":")[0] for r in self.asked]


@pytest.fixture
def google(monkeypatch):
    """Puts a made-up Google behind the door."""
    model.stand_in(None)
    monkeypatch.setenv("GEMINI_API_KEY", "a-key-for-tests-that-opens-nothing")

    def put(*replies):
        made = Google(*replies)
        transport = httpx.MockTransport(made)
        monkeypatch.setattr(model, "_async_client", lambda: httpx.AsyncClient(transport=transport))
        monkeypatch.setattr(model, "_client", httpx.Client(transport=transport))
        return made

    return put


def ask(**how):
    return asyncio.run(model.ask_async("reader", "You read.", PARTS, **how))


async def _stream():
    return [words async for words in model.stream("advice", "You advise.", PARTS)]


def stream():
    return asyncio.run(_stream())


def ask_from_a_thread():
    return model.ask("bill", "You read bills.", PARTS)


EVERY_WAY = [ask, stream, ask_from_a_thread]


def test_what_it_says_comes_back(google):
    google(says("hello"))
    assert ask() == "hello" and ask_from_a_thread() == "hello"
    google(written("a ", "b ", "c"))
    assert stream() == ["a ", "b ", "c"]


def test_it_is_told_what_it_needs_and_no_key_stands_in_the_address(google):
    door = google(says("{}"))
    ask(timeout=6, max_tokens=600, talk=[(True, "hi"), (False, "hello")])
    request = door.asked[0]
    body = json.loads(request.content)
    assert "key" not in str(request.url) and request.headers["x-goog-api-key"].startswith("a-key")
    assert body["systemInstruction"]["parts"] == [{"text": "You read."}] and body["generationConfig"]["maxOutputTokens"] == 600
    assert [(c["role"], c["parts"][0]["text"]) for c in body["contents"]] == [("user", "hi"), ("model", "hello"), ("user", "hello")]


@pytest.mark.parametrize("trouble", [httpx.Response(429, text="slow down"), httpx.Response(404, text="no such model"), httpx.Response(500), httpx.Response(503), httpx.ConnectError("no way there")],
                         ids=["busy", "gone", "broken", "overloaded", "unreachable"])
@pytest.mark.parametrize("way", EVERY_WAY)
def test_when_one_model_fails_the_next_is_asked(google, way, trouble):
    door = google(trouble, written("fine") if way is stream else says("fine"))
    assert way() in ("fine", ["fine"])
    assert door.models == [model.QUICK, next(s for s in model.SPARES if s != model.QUICK)]


@pytest.mark.parametrize("way", EVERY_WAY)
def test_nobody_waits_twice(google, way):
    """A slow answer is not followed by a second slow one."""
    door = google(httpx.ReadTimeout("too slow"))
    with pytest.raises(model.ModelError) as trouble:
        way()
    assert trouble.value.code == "timeout" and len(door.asked) == 1


@pytest.mark.parametrize("status, code", [(429, "rate_limited"), (504, "timeout"), (403, "unavailable"), (500, "unavailable")])
def test_what_went_wrong_has_a_name(google, status, code):
    google(httpx.Response(status, text="x" * 5000))
    with pytest.raises(model.ModelError) as trouble:
        ask()
    assert trouble.value.code == code and len(str(trouble.value)) < 300


def test_a_model_google_no_longer_has_is_asked_for_once(google):
    door = google(httpx.Response(404), says("fine"))
    ask(), ask(), ask()
    assert door.models.count(model.QUICK) == 1


@pytest.mark.parametrize("way", EVERY_WAY)
def test_after_three_failures_it_is_left_alone_for_a_while(google, monkeypatch, way):
    door = google(httpx.ConnectError("down"))
    for _ in range(model.GIVE_UP_AFTER):
        with pytest.raises(model.ModelError):
            way()
    asked = len(door.asked)
    assert not model.available() and model.health()["answering"] is False
    with pytest.raises(model.ModelError):
        way()
    assert len(door.asked) == asked, "nobody waits for nothing"
    later = time.monotonic() + model.REST_SECONDS + 1
    monkeypatch.setattr(model.time, "monotonic", lambda: later)
    google(written("back") if way is stream else says("back"))
    assert way() in ("back", ["back"]) and model.health()["answering"] is True


def test_one_good_answer_forgives_the_failures_before(google):
    google(httpx.Response(500), httpx.Response(500), httpx.Response(500), says("fine"), httpx.ReadTimeout("slow"))
    with pytest.raises(model.ModelError):
        ask()
    ask()
    with pytest.raises(model.ModelError):
        ask()
    assert model.available()


@pytest.mark.parametrize("body", [{}, {"candidates": []}, {"candidates": [None]}, {"candidates": [{"finishReason": "SAFETY"}]}, {"candidates": [{"content": {"parts": [{"text": None}]}}]}])
def test_an_empty_answer_is_empty_and_no_crash(google, body):
    google(httpx.Response(200, json=body))
    assert ask() == ""
    with pytest.raises(model.ModelError):
        model.parse(ask())


# Was wrong once. model._finish: reply.json() of a page that is no JSON raises a ValueError past nova.read, and the whole turn falls over
@pytest.mark.parametrize("reply", [httpx.Response(200, text="<html>Sign in to the wifi</html>"), httpx.Response(200, text='{"candidates": [{"cont'), httpx.Response(200, json=[])], ids=["a web page", "cut off", "a list"])
@pytest.mark.parametrize("way", [ask, ask_from_a_thread])
def test_a_garbled_answer_is_trouble_like_any_other(google, way, reply):
    google(reply)
    with pytest.raises(model.ModelError):
        way()


def test_thoughts_are_not_part_of_the_answer(google):
    google(httpx.Response(200, json={"candidates": [{"content": {"parts": [{"text": "let me think", "thought": True}, {"text": "yes"}]}}]}))
    assert ask() == "yes"


def test_a_stream_that_breaks_off_keeps_what_was_said(google):
    google(httpx.Response(200, text=f"data: {json.dumps(says('Order ').json())}\n\ndata: {{broken\n\n"))
    assert stream() == ["Order "]


def test_a_stream_that_breaks_before_the_first_word_goes_to_the_next_model(google):
    door = google(httpx.Response(200, text="data: {broken\n\n"), written("fine"))
    assert stream() == ["fine"] and len(door.asked) == 2


def test_what_it_costs_is_counted_by_what_it_was_for(google):
    before = model.usage.totals()
    google(says("fine", thoughtsTokenCount=3))
    ask(), ask_from_a_thread()
    after = model.usage.totals()
    assert {k: after[k] - before[k] for k in after} == {"calls": 2, "input_tokens": 200, "output_tokens": 20}
    assert {"reader", "bill"} <= set(model.usage.calls)


def test_offline_nothing_is_asked_at_all():
    model.stand_in(None)                         # no key, OFFLINE_MODE=1, and conftest closes the network
    assert not model.available()
    for way in EVERY_WAY:
        with pytest.raises(model.ModelError):
            way()
    model.warm()


@pytest.mark.parametrize("text, found", [('{"a": 1}', {"a": 1}), ('```json\n{"a": 1}\n```', {"a": 1}), ('Sure! {"a": {"b": 2}} Anything else?', {"a": {"b": 2}})])
def test_an_answer_is_found_among_other_words(text, found):
    assert model.parse(text) == found


@pytest.mark.parametrize("text", ["", "no", "{", "[1]", "{a: 1}", '{"a": 1} or {"a": 2}'])
def test_what_is_no_answer_is_trouble(text):
    with pytest.raises(model.ModelError):
        model.parse(text)


# ---------------------------------------------------------------------------
# All the way through
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("reply", [httpx.Response(500), httpx.ReadTimeout("slow"), httpx.Response(200, json={}), says("I'd rather not"), says('{"asks": [{"do": "fly"}]}')],
                         ids=["broken", "slow", "empty", "chatty", "odd"])
def test_a_shopkeeper_gets_an_answer_whatever_google_does(google, grocery, monkeypatch, reply):
    talk = Talk(grocery)
    door = google(reply)
    monkeypatch.setattr(model, "stand_in", lambda _: None)          # Talk would put its own words in
    answer = talk("yaar kuch samajh nahi aa raha dukaan ka")
    assert door.asked and answer["answer"] and answer["executed_actions"] == []
    assert "48" in words_of(talk("maggi kitna hai")) and stock(grocery, "maggi") == 48


def test_a_line_read_by_the_model_is_asked_about_once(google, grocery, monkeypatch):
    door = google(says('{"lang": "hi", "asks": [{"do": "look", "about": "stock", "things": [{"name": "Vim Bar 200g"}]}]}'))
    monkeypatch.setattr(model, "stand_in", lambda _: None)
    reply = Talk(grocery)("bartan wala sabun kitna pada hai")
    assert "40" in words_of(reply) and len(door.asked) == 1 and reply["model_calls"] == 1
    assert "candidates" not in everything(reply)
