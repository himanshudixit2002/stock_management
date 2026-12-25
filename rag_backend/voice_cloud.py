"""Nova's voice, for every page that speaks: one person, and nobody else.

The app used to go over to the phone's own voice whenever this one was late, and shops heard
two or three people in one talk. Now there is no other voice, so this one has to be there in
time and to sound the same whenever it is heard:

* **It goes out while it is made.** Google sends the first sound after 0.15 seconds, however
  long the line is. A whole clip took up to two (measured on 26 December 2026).
* **What is the same for every shop is made once** (``same``). A question of the setup talk is
  kept, and everybody hears that very take from then on. What a shop's own lines sound like is
  kept nowhere.
* **She is one person in both languages.** "Sulafat" has the same pitch in Hindi and in
  English, 227 and 228 Hz. Of the other women with one name for both, some are three half
  tones apart, which is somebody else.

Google gives a million characters of these voices away every month. At
``NOVA_VOICE_MONTHLY_CHARS`` she stops, and the app shows the words without her.

Setting it up (once per project)::

    gcloud services enable texttospeech.googleapis.com
    NOVA_CLOUD_VOICE=Sulafat ./deploy_backend.sh
"""

from __future__ import annotations

import hashlib
import os
import re
import threading
import time
from collections import OrderedDict
from datetime import datetime, timezone
from typing import Any, Dict, Iterator, List, NamedTuple, Optional, Set, Tuple

import db
import practice
import voice_sound
import voice_words

# A little slower than she would by herself: 170 to 190 words a minute, where people follow best.
# At 1.08, as it was, a farmer in a study said of such a voice, "she speaks very fast".
PACE = float(os.environ.get("NOVA_VOICE_PACE", "0.9"))
# Goes up whenever she is to sound different, so that no phone plays a line it kept from before.
TAKE = 1
LANGUAGES = {"hi-IN", "en-IN"}
MAX_TEXT = 900
MONTHLY_CHARS = int(os.environ.get("NOVA_VOICE_MONTHLY_CHARS", "900000"))
# What one person may have made in a day. A whole shop listed by talking needs about 20,000, and
# nobody can use up the month of everybody else.
PERSON_CHARS = int(os.environ.get("NOVA_VOICE_PERSON_CHARS", "30000"))
# How many new lines for every shop one person may have kept in a day. There are about 200 in the app.
PERSON_LINES = 250
TIMEOUT_SECONDS = float(os.environ.get("NOVA_VOICE_TIMEOUT", "10"))
_VOICE_NAME = re.compile(r"^[A-Z][a-z]{2,20}$")
# No line for every shop has a sum or a phone number in it, whatever an app says about it.
_OF_A_SHOP = re.compile(r"₹|\d,\d|\d{5}")


class Quiet(Exception):
    """Why she says nothing: "off", "nothing" to say, "resting" until there is more to give
    away, or "trouble"."""


class Piece(NamedTuple):
    """A part of a line, ready to play."""

    sound: bytes
    ms: int
    ends: List[int]       # when each of its words is over, in milliseconds
    shape: str            # how loud, a digit for every 40 ms


class _Take:
    """One line, also while it is still being made. Whoever wants it gets the pieces as they come."""

    def __init__(self) -> None:
        self.pieces: List[Piece] = []
        self.over = False
        self.why = ""
        self._news = threading.Condition()

    def add(self, piece: Piece) -> None:
        with self._news:
            self.pieces.append(piece)
            self._news.notify_all()

    def close(self, why: str) -> None:
        with self._news:
            self.over, self.why = True, why
            self._news.notify_all()

    def read(self) -> Iterator[Piece]:
        at = 0
        while True:
            with self._news:
                if not self._news.wait_for(lambda: self.over or len(self.pieces) > at, 2 * TIMEOUT_SECONDS):
                    raise Quiet("trouble")
                ready, over = self.pieces[at:], self.over
            yield from ready
            at += len(ready)
            if over:
                if self.why:
                    raise Quiet(self.why)
                return


_lock = threading.Lock()
_takes: "OrderedDict[str, _Take]" = OrderedDict()
_MAX_TAKES = 400
_used: Dict[str, int] = {}                       # by month, as soon as it could be read
_people: Dict[Tuple[str, str], int] = {}         # by day and person
_keeping: Set[threading.Thread] = set()
_client: Any = None


def voice() -> str:
    """The voice's name, or "" while she is turned off."""
    if practice.on():
        return "Practice"                        # hums, and costs nothing
    name = (os.environ.get("NOVA_CLOUD_VOICE") or "").strip()
    return name if _VOICE_NAME.match(name) else ""


def voice_id(name: str) -> str:
    """What a phone keeps a line under. Another voice, or another way of speaking, has another."""
    return f"{name}-{PACE:g}-{TAKE}"


def enabled() -> bool:
    """For apps before 1.0.46, which then ask for the whole clip."""
    return voice() not in ("", "Practice")


# ---------------------------------------------------------------------------
# Saying a line
# ---------------------------------------------------------------------------


def speak(text: str, lang: str, same: bool = False, who: str = "") -> Iterator[Piece]:
    """[text] in her voice, piece by piece. With [same] it is a line every shop hears.
    Raises [Quiet] where she cannot go on."""
    return _take(text, lang, same, who).read()


def ahead(speech: Optional[Dict[str, str]]) -> None:
    """Starts on a line that is about to be asked for. By the time the app has the answer and
    asks, this is a round trip further along."""
    if speech:
        try:
            _take(speech.get("text") or "", speech.get("lang") or "", False, "")
        except Quiet:
            pass


def whole(text: str, lang: str, who: str = "") -> Tuple[Optional[bytes], str]:
    """(mp3, "") or (None, why not), for apps before 1.0.46."""
    if not enabled():
        return None, "off"
    try:
        return b"".join(piece.sound for piece in speak(text, lang, who=who)), ""
    except Quiet as why:
        return None, str(why)


def _take(text: str, lang: str, same: bool, who: str) -> _Take:
    name = voice()
    if not name:
        raise Quiet("off")
    if lang not in LANGUAGES or len(text) > 2 * MAX_TEXT:
        raise Quiet("nothing")                   # before anything is done with it
    line = voice_words.words(text, lang)
    said = voice_words.joined(line)
    if len(said) > MAX_TEXT or not any(word.beats for word in line):
        raise Quiet("nothing")
    same = same and name != "Practice" and not _OF_A_SHOP.search(text)
    key = hashlib.sha256(f"{voice_id(name)}|{lang}|{' '.join(text.split())}".encode("utf-8")).hexdigest()
    with _lock:
        take = _takes.get(key)
        if take is not None:
            _takes.move_to_end(key)
            return take
        take = _takes[key] = _Take()
        while len(_takes) > _MAX_TAKES:
            _takes.popitem(last=False)
    try:
        threading.Thread(target=_make, args=(take, key, name, line, said, lang, same, who), daemon=True).start()
    except RuntimeError as exc:                  # no more threads. The next one who asks is a new try
        print(f"[voice] could not be begun: {exc}")
        _forget(key)
        take.close("trouble")
    return take


def _forget(key: str) -> None:
    with _lock:
        _takes.pop(key, None)


def _make(take: _Take, key: str, name: str, line: List[voice_words.Word], said: str, lang: str, same: bool, who: str) -> None:
    why, keep = "trouble", False
    try:
        if same and (kept := _kept(key)):
            for piece in kept:
                take.add(piece)
            why = ""
            return
        # Now and then there is nothing in what Google sends, or the line to it was cut while nobody spoke.
        for last in (False, True):
            if name != "Practice" and not _may(len(said), who):
                why = "resting"
                return
            try:
                for piece in _pieces(line, lang, practice.hum(line) if name == "Practice" else _ask_google(name, said, lang)):
                    take.add(piece)
            except Exception as exc:
                print(f"[voice] could not be made: {type(exc).__name__}: {str(exc)[:200]}")
                if last or take.pieces:
                    return
            if take.pieces:
                why = ""
                break
        keep = same and not why and _may_keep(who)
    finally:
        if why:
            _forget(key)
        if keep:
            _keeping.add(threading.current_thread())
        take.close(why)
    if keep:                                     # nobody waits for this
        _keep(key, take.pieces, len(said))
        _keeping.discard(threading.current_thread())


def settle(seconds: float = 3) -> None:
    """Waits until new lines are on the shelf. Once an answer is sent, Cloud Run gives a server no
    more time for anything."""
    until = time.monotonic() + seconds
    for thread in list(_keeping):
        thread.join(max(0.0, until - time.monotonic()))


def _pieces(line: List[voice_words.Word], lang: str, sound: Iterator[bytes]) -> Iterator[Piece]:
    cutter, reader = voice_sound.Cutter(), voice_words.Reader(line, lang)

    def ready(cut: voice_sound.Cut, last: bool) -> Piece:
        return Piece(voice_sound.pack(cut.pcm), cut.ms, reader.read(cut.heard, last), cut.shape)

    for part in sound:
        for cut in cutter.add(part):
            yield ready(cut, False)
    for cut in cutter.end():
        yield ready(cut, True)


def _google() -> Any:
    global _client
    if _client is None:
        from google.cloud import texttospeech

        _client = texttospeech.TextToSpeechClient()
    return _client


_NEVER = float("-inf")                            # not 0: that is when a new server starts
_woken = _NEVER


def wake() -> None:
    """Opens the line to Google before the first word is needed. It stays open for a while."""
    global _woken
    if enabled() and time.monotonic() - _woken > 240:
        _woken = time.monotonic()
        try:
            _google().list_voices(language_code="hi-IN", timeout=5)
        except Exception as exc:
            _woken = _NEVER
            print(f"[voice] could not be woken: {type(exc).__name__}: {str(exc)[:200]}")


def _ask_google(name: str, said: str, lang: str) -> Iterator[bytes]:
    """The sound of [said], as it is being made. Split out so that tests need no network."""
    from google.cloud import texttospeech as google

    how = google.StreamingSynthesizeConfig(
        voice=google.VoiceSelectionParams(language_code=lang, name=f"{lang}-Chirp3-HD-{name}"),
        streaming_audio_config=google.StreamingAudioConfig(audio_encoding=google.AudioEncoding.PCM, sample_rate_hertz=voice_sound.RATE, speaking_rate=PACE),
    )
    asked = (google.StreamingSynthesizeRequest(streaming_config=how), google.StreamingSynthesizeRequest(input=google.StreamingSynthesisInput(text=said)))
    for reply in _google().streaming_synthesize(iter(asked), timeout=TIMEOUT_SECONDS):
        yield reply.audio_content


# ---------------------------------------------------------------------------
# How much of it there is
# ---------------------------------------------------------------------------


def _month() -> str:
    return datetime.now(timezone.utc).strftime("%Y%m")


def _counter() -> Any:
    """This month's count, shared by every instance. None when running offline."""
    here = db.client()
    return None if here is None else here.collection("system").document(f"nova_voice_{_month()}")


_READ_AGAIN = 60                                 # seconds after it could not be read
_read_after = 0.0


def used_this_month() -> int:
    """0 as long as it cannot be read: a silence would be worse. But it is tried again, for past
    the free million Google sends a bill."""
    global _read_after
    month = _month()
    if month not in _used and time.monotonic() >= _read_after:
        try:
            doc = _counter()
            snap = None if doc is None else doc.get(timeout=2)
            count = int((snap.to_dict() or {}).get("chars") or 0) if snap is not None and snap.exists else 0
            with _lock:
                _used.setdefault(month, count)
        except Exception as exc:
            _read_after = time.monotonic() + _READ_AGAIN
            print(f"[voice] could not read this month's use: {exc}")
    return _used.get(month, 0)


def _of(who: str, what: str, more: int, most: int) -> bool:
    """Counts [more] for [who] today, or says no where that would be over [most]."""
    today = datetime.now(timezone.utc).strftime("%Y%m%d")
    with _lock:
        for old in [day for day in _people if day[0] != today]:
            del _people[old]
        mine = (today, f"{who} {what}")
        if _people.get(mine, 0) + more > most:
            return False
        _people[mine] = _people.get(mine, 0) + more
        return True


def _may(chars: int, who: str) -> bool:
    """Whether [chars] more may be made, for all of us and for [who]. Counted at once: Google
    counts what it is asked, not what comes back."""
    if used_this_month() + chars > MONTHLY_CHARS or who and not _of(who, "chars", chars, PERSON_CHARS):
        return False
    with _lock:
        if _month() in _used:
            _used[_month()] += chars
    try:
        threading.Thread(target=_count, args=(chars,), daemon=True).start()
    except RuntimeError:                         # no more threads
        _count(chars)
    return True


def _may_keep(who: str) -> bool:
    return not who or _of(who, "lines", 1, PERSON_LINES)


def _count(chars: int) -> None:
    try:
        from google.cloud import firestore

        if (doc := _counter()) is not None:
            doc.set({"chars": firestore.Increment(chars)}, merge=True)
    except Exception as exc:
        print(f"[voice] could not save this month's use: {exc}")


# ---------------------------------------------------------------------------
# Lines every shop hears
# ---------------------------------------------------------------------------


def _shelf(key: str) -> Any:
    here = db.client()
    return None if here is None else here.collection("voice_lines").document(key[:40])


def _kept(key: str) -> Optional[List[Piece]]:
    try:
        doc = _shelf(key)
        snap = None if doc is None else doc.get(timeout=2)
        return [Piece(p["sound"], p["ms"], p["ends"], p["shape"]) for p in snap.to_dict()["pieces"]] if snap is not None and snap.exists else None
    except Exception as exc:
        print(f"[voice] a kept line could not be read: {type(exc).__name__}")
        return None


def _keep(key: str, pieces: List[Piece], chars: int) -> None:
    try:
        doc = _shelf(key)
        # A document holds a megabyte, which is two minutes of her.
        if doc is not None and sum(len(piece.sound) for piece in pieces) < 900_000:
            doc.set({"pieces": [piece._asdict() for piece in pieces], "chars": chars, "at": datetime.now(timezone.utc)})
    except Exception as exc:
        print(f"[voice] a line could not be kept: {type(exc).__name__}")
