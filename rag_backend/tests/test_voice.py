"""One voice, for every page of the app: what she is given to say, and how it sounds.

What was wrong when this was written, heard by a speech recogniser: "1,25,000" in Hindi came
out as "one, 25,000", "₹12,500" in English as "12 rupees 500", and the app's own name as
"Himachal SK". Loudness jumped by 10 dB between short lines, and "OK." was silence.
"""

from __future__ import annotations

import array
import base64
import json
import math
import os
import random
import re
import threading
import time

import pytest
from conftest import saved

import spending
import voice_cloud
import voice_sound
import voice_text
import voice_words
from spoken_numbers import in_words, spoken_numbers


def said(text, lang="hi-IN"):
    return voice_words.joined(voice_words.words(text, lang))


# ---------------------------------------------------------------------------
# Numbers
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("number, hindi, english", [
    (0, "शून्य", "zero"),
    (45, "पैंतालीस", "forty-five"),
    (100, "एक सौ", "one hundred"),
    (1000, "एक हज़ार", "one thousand"),
    (18240, "अठारह हज़ार दो सौ चालीस", "eighteen thousand two hundred forty"),
    (125000, "एक लाख पच्चीस हज़ार", "one lakh twenty-five thousand"),
    (24050000, "दो करोड़ चालीस लाख पचास हज़ार", "two crore forty lakh fifty thousand"),
    (1230000000, "एक सौ तेईस करोड़", "one hundred twenty-three crore"),
])
def test_a_number_is_written_out_as_it_is_said_in_india(number, hindi, english):
    assert in_words(number, hindi=True) == hindi
    assert in_words(number, hindi=False) == english


def test_what_she_says_she_also_understands():
    """The part that listens reads back the same number, whichever it is."""
    some = random.Random(7)
    numbers = [*range(1, 100), *(some.randrange(100, 10**k) for k in range(3, 9) for _ in range(60))]
    for number in numbers:
        assert spoken_numbers(in_words(number, hindi=True)) == {float(number)}
    for number in range(1, 100):
        assert spoken_numbers(in_words(number, hindi=False)) == {float(number)}


# ---------------------------------------------------------------------------
# Money, sizes, codes and names
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("line, hindi, english", [
    # Large sums are written out. Small ones she reads right by herself.
    ("₹1,25,000", "एक लाख पच्चीस हज़ार रुपये", "one lakh twenty-five thousand rupees"),
    ("₹2,40,50,000", "दो करोड़ चालीस लाख पचास हज़ार रुपये", "two crore forty lakh fifty thousand rupees"),
    ("₹24050000", "दो करोड़ चालीस लाख पचास हज़ार रुपये", "two crore forty lakh fifty thousand rupees"),
    ("8901234567890", "8 9 0 1, 2 3 4 5, 6 7 8 9, 0", "8 9 0 1, 2 3 4 5, 6 7 8 9, 0"),
    ("₹12,500.", "बारह हज़ार पांच सौ रुपये.", "twelve thousand five hundred rupees."),
    ("₹999", "999 रुपये", "999 rupees"),
    ("₹1", "1 रुपया", "1 rupee"),
    ("₹45.50", "45 रुपये 50 पैसे", "45 rupees 50 paise"),
    ("₹0.75", "75 पैसे", "75 paise"),
    ("-₹500", "माइनस 500 रुपये", "minus 500 rupees"),
    ("Rs. 2500", "दो हज़ार पांच सौ रुपये", "two thousand five hundred rupees"),
    ("Rs. 12,500/-", "बारह हज़ार पांच सौ रुपये", "twelve thousand five hundred rupees"),
    ("1,250/-", "एक हज़ार दो सौ पचास रुपये", "one thousand two hundred fifty rupees"),
    ("रु.1,25,000", "एक लाख पच्चीस हज़ार रुपये", "one lakh twenty-five thousand rupees"),
    ("₹12,500+", "बारह हज़ार पांच सौ रुपये प्लस", "twelve thousand five hundred rupees plus"),
    ("₹10,000-₹15,000", "दस हज़ार से पंद्रह हज़ार रुपये", "ten thousand to fifteen thousand rupees"),
    ("₹10-15", "10 से 15 रुपये", "10 to 15 rupees"),
    # In lakh and crore already.
    ("₹5 lakh", "5 लाख रुपये", "5 lakh rupees"),
    ("₹1.5 lakh", "डेढ़ लाख रुपये", "1 and a half lakh rupees"),
    ("₹3.5 crore", "साढ़े 3 करोड़ रुपये", "3 and a half crore rupees"),
    ("₹2.35 लाख", "2 पॉइंट 3 5 लाख रुपये", "2 point 3 5 lakh rupees"),
    ("1.5 lakh", "डेढ़ लाख", "1 and a half lakh"),
    ("₹50K", "50 हज़ार रुपये", "50 thousand rupees"),
    ("₹1.5L", "डेढ़ लाख रुपये", "1 and a half lakh rupees"),
    ("₹2Cr", "2 करोड़ रुपये", "2 crore rupees"),
    # For how much of it.
    ("₹40/kg", "40 रुपये किलो", "40 rupees a kilo"),
    ("₹40/Kg", "40 रुपये किलो", "40 rupees a kilo"),
    ("Rs. 40/kg", "40 रुपये किलो", "40 rupees a kilo"),
    ("₹40/piece", "40 रुपये पीस", "40 rupees a piece"),
    ("₹60/dozen", "60 रुपये दर्जन", "60 rupees a dozen"),
    ("₹1,200/month", "एक हज़ार दो सौ रुपये महीना", "one thousand two hundred rupees a month"),
    ("₹25/crate", "25 रुपये प्रति crate", "25 rupees per crate"),
    # Sizes, as shops say them.
    ("70g", "70 ग्राम", "70 grams"),
    ("750ml", "750 एमएल", "750 ml"),
    ("1 L", "1 लीटर", "1 litre"),
    ("2.5 kg", "ढाई किलो", "2 and a half kilos"),
    ("1.50 kg", "डेढ़ किलो", "1 and a half kilos"),
    ("0.5 kg", "आधा किलो", "half a kilo"),
    ("3.5 kg", "साढ़े 3 किलो", "3 and a half kilos"),
    ("1.75 L", "पौने 2 लीटर", "1 and three quarters litres"),
    ("2.35 kg", "2 किलो 350 ग्राम", "2 kilos 350 grams"),
    ("6 pcs", "6 पीस", "6 pieces"),
    ("-5 pcs", "माइनस 5 पीस", "minus 5 pieces"),
    ("-5pcs", "माइनस 5 पीस", "minus 5 pieces"),
    ("2.5 KG", "ढाई किलो", "2 and a half kilos"),
    ("1/2 kg", "आधा किलो", "half a kilo"),
    # "Saadhe teen hazaar" would be 3,500.
    ("3000.5 kg", "तीन हज़ार किलो 500 ग्राम", "three thousand and a half kilos"),
    ("200.5 %", "200 पॉइंट 5 परसेंट", "200 point 5 percent"),
    ("18%", "18 परसेंट", "18 percent"),
    ("-18%", "माइनस 18 परसेंट", "minus 18 percent"),
    ("12.5%", "साढ़े 12 परसेंट", "12 and a half percent"),
    # Codes and numbers that are no amounts.
    ("98200 12345", "9 8 2 0 0, 1 2 3 4 5", "9 8 2 0 0, 1 2 3 4 5"),
    ("9820012345", "9 8 2 0 0, 1 2 3 4 5", "9 8 2 0 0, 1 2 3 4 5"),
    ("INV-0042", "आई एन वी 42", "I N V 42"),
    ("LUX-4", "LUX 4", "LUX 4"),
    ("10-12", "10 से 12", "10 to 12"),
    ("28,30,32", "28, 30, 32", "28, 30, 32"),
    ("25/12/2026", "25 दिसंबर दो हज़ार छब्बीस", "25 December two thousand twenty-six"),
    # Names.
    ("SmartShelfKart", "स्मार्ट शेल्फ़ कार्ट", "Smart Shelf Kart"),
    ("Nova", "नोवा", "Nova"),
])
def test_sums_sizes_and_codes_are_said_as_people_say_them(line, hindi, english):
    assert said(line, "hi-IN") == hindi
    assert said(line, "en-IN") == english


@pytest.mark.parametrize("line, hindi", [
    ("Sharma जी पर 12,500 रुपये बाकी हैं।", "Sharma जी पर बारह हज़ार पांच सौ रुपये बाकी हैं।"),
    ("दाम 45.50 रुपये है।", "दाम 45 रुपये 50 पैसे है।"),
    ("Maggi 2-Minute Noodles 70g के 14 पैकेट हैं।", "Maggi 2-Minute Noodles 70 ग्राम के 14 पैकेट हैं।"),
    ("OK.", "ओके."),
    # Names from the shop keep their letters, also where they look like a Hindi word.
    ("Band-Aid लिस्ट में पहले से है।", "Band-Aid लिस्ट में पहले से है।"),
    ("AA Battery.", "AA Battery."),
    ("Main switch.", "Main switch."),
    ("Banana chips.", "Banana chips."),
    ("**Band-Aid** ka daam **₹20** ho gaya.", "Band-Aid का दाम 20 रुपये हो गया."),
    ("Das ka udhaar band kar diya.", "Das का उधार बंद कर दिया."),
    ("Band kar diya.", "बंद कर दिया."),
    ("Main dekh rahi hoon.", "मैं देख रही हूँ."),
    ("Ho gaya.", "हो गया."),
])
def test_the_rest_of_a_line_stays_as_it_is(line, hindi):
    assert said(line) == hindi


def test_hinglish_from_the_app_is_spoken_as_hindi():
    line = "**Sharma Traders** se **₹12,500** mile, likh diya. Abhi ₹300 baaki hain."
    assert said(line) == "Sharma Traders से बारह हज़ार पांच सौ रुपये मिले, लिख दिया. अभी 300 रुपये बाक़ी हैं."
    assert len(voice_words.words(line, "hi-IN")) == len(line.split())


@pytest.mark.parametrize("answer, hindi, aloud", [
    ("Rate **₹14**, lagbhag 8 din chalega.", True, "Rate 14 रुपये, लगभग 8 दिन चलेगा।"),
    ("Kiraya **₹10,000-₹15,000** hai.", True, "किराया दस हज़ार से पंद्रह हज़ार रुपये है।"),
    ("**Das** par **₹12,500** baaki hain.", True, "Das पर बारह हज़ार पांच सौ रुपये बाक़ी हैं।"),
    ("The rent is **₹1.5 lakh** now.", False, "The rent is 1 and a half lakh rupees now."),
    ("It sells for **₹40/kg**, as always.", False, "It sells for 40 rupees a kilo, as always."),
    ("Say yes / haan.", False, "Say yes haan."),
])
def test_an_answer_of_hers_is_said_right(answer, hindi, aloud):
    speech = voice_text.speech(answer, hindi)
    assert said(speech["text"], speech["lang"]) == aloud


def test_every_hindi_word_the_app_says_by_itself_is_known():
    """Else an English word nobody has ever said comes out in the middle of it."""
    app = os.path.join(os.path.dirname(__file__), "..", "..", "lib", "screens", "ai", "actions")
    lines = []
    for name in ("nova_actions.dart", "nova_action_launcher.dart", "nova_settings.dart"):
        with open(os.path.join(app, name), encoding="utf-8") as handle:
            code = handle.read().replace("\\n", " ").replace("'Opened **${screen.label}**.'", "''")
        # From "hinglish:" or "inHinglish:" up to the next thing that is given, only what stands in quotes.
        for part in re.findall(r"inglish:(.*?)(?:\n\s*(?:undo|productIds|\);|\)|\w+:)|$)", code, re.DOTALL):
            lines.append(re.sub(r"\$\{[^{}]*(?:\([^()]*(?:\([^()]*\))*[^()]*\))*[^{}]*\}|\$\w+", " 7 ", " ".join(re.findall(r"'([^']*)'", part))))
    assert len(lines) > 20
    left = {w for line in lines for w in voice_text.unwritten(re.sub(r"[*]", "", line[:1].lower() + line[1:]))}
    assert not left


@pytest.mark.parametrize("name", ["7 Up", "5 Star", "Parle-G", "3M Tape", "5G SIM", "Dettol", "Good Day", "Vim Bar"])
def test_a_name_with_a_number_in_it_is_no_size(name):
    assert said(name, "en-IN") == name


def test_a_line_keeps_its_words_so_that_they_can_light_up():
    """One entry for each word as it was written, also where two become one amount."""
    line = "आज की बिक्री 1,25,000 रुपये, 23 बिल।"
    words = voice_words.words(line, "hi-IN")
    assert len(words) == len(line.split())
    assert [w.said for w in words] == ["आज", "की", "बिक्री", "एक लाख पच्चीस हज़ार रुपये", ",", "23", "बिल।"]
    # Said in one breath with the number before it, a long sum takes long.
    assert words[3].beats > 3 * words[0].beats and words[4].beats == 0
    assert [w.rest for w in words] == [False, False, False, False, True, False, True]


def test_a_picture_in_the_line_is_a_word_too():
    """It is one on the screen. Else the words after it light up too early."""
    line = "Done 👍 next one"
    assert said(line, "en-IN") == "Done next one"
    assert [w.said for w in voice_words.words(line, "en-IN")] == ["Done", "", "next", "one"]


def test_a_very_long_line_takes_no_time():
    # Once, a hundred thousand points in one word kept the server busy for half a minute.
    started = time.monotonic()
    for text in ("a" + "." * 100_000 + "a", "₹" + "9" * 100_000, "1," * 50_000, "-" * 100_000):
        with pytest.raises(voice_cloud.Quiet):
            voice_cloud.speak(text, "en-IN")
        voice_words.words(text[:3000], "hi-IN")
    assert time.monotonic() - started < 1


@pytest.mark.parametrize("text", ["", "   ", "।", "…", "👍", "**"])
def test_nothing_to_say_is_nothing(text):
    assert said(text).strip(" .,।…") == ""


# ---------------------------------------------------------------------------
# The sound: cut where she takes a breath, equally loud, no silence before it
# ---------------------------------------------------------------------------


def tone(ms, loud=6000, pitch=220):
    """A hum of [ms], as 16-bit sound."""
    return array.array("h", (int(loud * math.sin(2 * math.pi * pitch * n / voice_sound.RATE)) for n in range(voice_sound.RATE * ms // 1000))).tobytes()


def hush(ms):
    return bytes(2 * (voice_sound.RATE * ms // 1000))


def cut(*sound, chunk=2000):
    """What comes out when [sound] comes in bit by bit, as Google sends it."""
    whole, cutter, out = b"".join(sound), voice_sound.Cutter(), []
    for at in range(0, len(whole), chunk):
        out += cutter.add(whole[at : at + chunk])
    return [*out, *cutter.end()]


def loudness(pcm):
    """In decibels under the loudest there is, silence left out."""
    a = array.array("h", pcm)
    steps = [sum(x * x for x in a[n : n + 480]) / 480 for n in range(0, len(a) - 479, 480)]
    middle = sum(steps) / len(steps)
    heard = [e for e in steps if e > middle / 10]
    return 10 * math.log10(sum(heard) / len(heard) / 32768**2)


def test_the_silence_before_the_first_word_is_left_out():
    (piece,) = cut(hush(700), tone(500), hush(400))
    assert 520 <= piece.ms <= 640
    assert loudness(piece.pcm[: 2 * 24 * 100]) > -40, "the first word is there at once"


def test_a_long_line_can_begin_before_it_is_finished():
    sound = hush(200) + tone(900) + hush(300) + tone(1500) + hush(250) + tone(800)
    cutter, first = voice_sound.Cutter(), None
    for at in range(0, len(sound), 2400):
        if found := cutter.add(sound[at : at + 2400]):
            first = (at / 48, found[0])
            break
    assert first is not None and first[0] < 1450, "as soon as the first breath is heard"
    assert 850 <= first[1].ms <= 1000


def test_the_rhythm_of_the_line_stays():
    """What was between two words is still there, only cut in two."""
    pieces = cut(tone(900), hush(300), tone(1500), hush(250), tone(800), hush(500))
    assert len(pieces) == 3
    joins = voice_sound.JOIN_MS * (len(pieces) - 1)          # what packing puts in between, taken out here
    assert abs(sum(p.ms for p in pieces) + joins - (900 + 300 + 1500 + 250 + 800 + 80)) <= 20


def test_a_very_long_pause_becomes_a_normal_one():
    pieces = cut(tone(900), hush(1200), tone(900))
    assert sum(p.ms for p in pieces) < 900 + 900 + 600


def test_a_short_word_is_no_piece_of_its_own():
    assert len(cut(tone(250), hush(200), tone(1200), hush(300))) == 1


@pytest.mark.parametrize("loud", [2500, 6000, 12000, 25000])
def test_every_line_is_equally_loud(loud):
    """"Removed." used to be 10 dB louder than "ठीक है।"."""
    pieces = cut(tone(1000, loud), hush(300), tone(1200, loud))
    for piece in pieces:
        assert abs(loudness(piece.pcm) - voice_sound.LOUDNESS) < 1.5
        assert max(map(abs, array.array("h", piece.pcm))) < 32600


def test_a_loud_word_does_not_make_the_next_ones_quiet():
    first, second = cut(tone(1000, 12000), hush(300), tone(1200, 6000))
    assert loudness(first.pcm) > loudness(second.pcm) + 2, "the ups and downs inside a line are hers"


def test_silence_is_nothing_to_play():
    assert cut(hush(900)) == [] and cut() == []
    assert cut(hush(100), tone(160, 250), hush(300)) == [], "a whisper of noise, instead of OK"


def test_a_faint_noise_is_no_word_even_with_a_pause_after_it():
    """It was played as a piece of its own, and for a line of every shop also kept."""
    noise = tone(800, loud=400)
    assert not cut(noise, hush(300))
    pieces = cut(noise, hush(300), tone(900))
    assert len(pieces) == 1 and any(pieces[0].heard)


def test_a_short_word_is_as_loud_as_a_long_line():
    fading = b"".join(tone(20, int(9000 * 0.7**n)) for n in range(12))          # a word dies away
    (word,), (line,) = cut(tone(120, 9000), fading, hush(200)), cut(tone(3000, 9000), hush(200))
    assert abs(loudness(word.pcm) - loudness(line.pcm)) < 1


def test_the_shape_of_the_sound_moves_her_mouth():
    (piece,) = cut(tone(400), hush(100), tone(400))
    assert len(piece.shape) == piece.ms // voice_sound.SHAPE_MS
    assert piece.shape[2] >= "6" and "0" in piece.shape


def test_packed_it_is_an_mp3_browsers_and_phones_can_play():
    (piece,) = cut(tone(1000))
    packed = voice_sound.pack(piece.pcm)
    assert packed[:2] in (b"\xff\xf3", b"\xff\xfb", b"\xff\xf2")
    assert 7000 < len(packed) < 11000, "64 kbit/s: at 32 the voice sounds like a telephone"


# ---------------------------------------------------------------------------
# Which word she is at
# ---------------------------------------------------------------------------


def hummed(line, beat=180):
    """[line] as hums as long as its words, and when each word really ends."""
    sound, at, ends = b"", 0, []
    for word in line:
        for _ in range(round(word.beats)):
            sound, at = sound + tone(beat - 20) + hush(20), at + beat
        ends.append(at)
        if word.rest:
            sound, at = sound + hush(300), at + 300
    return sound, ends


@pytest.mark.parametrize("text, lang", [
    ("Amul Milk के 6 पीस बचे हैं, थोड़ा कम है। Gupta Dairy से 40 मँगवा लूँ?", "hi-IN"),
    ("आज की बिक्री 1,25,000 रुपये हुई, 23 बिल। Sharma जी पर 2,400 रुपये बाकी हैं।", "hi-IN"),
    ("Today you sold ₹18,240, in 23 bills. The best seller was Maggi Noodles, with 61 packets. The cash is right.", "en-IN"),
    ("Removed.", "en-IN"),
])
@pytest.mark.parametrize("beat", [140, 160, 180])
def test_the_words_light_up_with_her_voice(text, lang, beat):
    line = voice_words.words(text, lang)
    sound, really = hummed(line, beat)
    pieces, reader, told, before = cut(sound), voice_words.Reader(line, lang), [], 0
    for at, piece in enumerate(pieces):
        told += [before + ms for ms in reader.read(piece.heard, last=at == len(pieces) - 1)]
        before += piece.ms + voice_sound.JOIN_MS
    assert len(told) == len(line) == len(text.split()), "every word has its moment"
    assert told == sorted(told)
    assert max(abs(a - b) for a, b in zip(told, really, strict=True)) <= 260


def test_a_piece_ends_with_a_word_that_has_a_breath_after_it():
    line = voice_words.words("First, your shop. This is what customers see on a bill.", "en-IN")
    reader = voice_words.Reader(line, "en-IN")
    # Two words and a bit would fit the time. The sentence ends after three.
    assert len(reader.read([True] * 30, last=False)) == 3
    assert len(reader.read([True] * 100, last=True)) == 8


# ---------------------------------------------------------------------------
# One voice, made once, sent while it is being made
# ---------------------------------------------------------------------------


class Google:
    """Hums what it is asked to say. [between] happens once, after the first part of a line."""

    def __init__(self):
        self.asked, self.between, self.sound = [], None, None

    def __call__(self, name, said, lang):
        self.asked.append((name, said, lang))
        sound = self.sound(said) if self.sound else hummed(voice_words.words(said, lang))[0]
        for at in range(0, len(sound), 9600):
            if at and self.between:
                self.between()
                self.between = None
            yield sound[at : at + 9600]


@pytest.fixture
def google(monkeypatch):
    made = Google()
    monkeypatch.setenv("NOVA_CLOUD_VOICE", "Sulafat")
    monkeypatch.setattr(voice_cloud, "_ask_google", made)
    return made


def heard(text, lang="hi-IN", **how):
    return list(voice_cloud.speak(text, lang, **how))


LONG = "आज की बिक्री 18,240 रुपये हुई, 23 बिल। Sharma जी पर 2,400 रुपये बाकी हैं।"


def test_she_is_quiet_until_somebody_turns_her_on():
    with pytest.raises(voice_cloud.Quiet, match="off"):
        heard("Namaste")


def test_every_line_is_said_by_the_same_person(google):
    heard("नमस्ते")
    heard("Hello there", "en-IN")
    assert {name for name, _, _ in google.asked} == {"Sulafat"}
    assert google.asked[0][2] == "hi-IN" and google.asked[1][2] == "en-IN"


def test_sums_are_written_out_before_google_sees_them(google):
    heard(LONG)
    assert "अठारह हज़ार दो सौ चालीस रुपये" in google.asked[0][1] and "18,240" not in google.asked[0][1]


def test_the_first_piece_does_not_wait_for_the_last(google, monkeypatch):
    go, waited = threading.Event(), []

    def slowly(*_):
        yield tone(900) + hush(300)
        waited.append(go.wait(3))
        yield tone(2500)

    monkeypatch.setattr(voice_cloud, "_ask_google", slowly)
    line = voice_cloud.speak(LONG, "hi-IN")
    assert next(line).ms >= 900 and not waited, "she speaks while Google is still at it"
    go.set()
    assert len(list(line)) == 1 and waited == [True]


def test_a_line_said_before_is_not_paid_for_twice(google, monkeypatch):
    assert heard("नमस्ते") == heard("नमस्ते") and len(google.asked) == 1
    monkeypatch.setattr(voice_cloud, "MONTHLY_CHARS", 10)
    with pytest.raises(voice_cloud.Quiet, match="resting"):
        heard("कुछ और, थोड़ा लंबा")
    assert heard("नमस्ते"), "what is there already can still be heard"


def test_a_line_asked_for_twice_at_once_is_made_once(google):
    go = threading.Event()
    google.sound = lambda _: tone(900) + hush(300) + tone(1500)
    google.between = lambda: go.wait(3)
    voice_cloud.ahead({"text": LONG, "lang": "hi-IN"})
    threading.Timer(0.05, go.set).start()
    assert len(heard(LONG)) == 2 and len(google.asked) == 1


def test_the_line_to_google_is_opened_on_a_server_that_has_just_started(google, monkeypatch):
    """There the clock stands near nothing, which looked as if it had been done a moment ago."""
    asked, clock = [], [3.0]
    monkeypatch.setattr(voice_cloud, "_google", lambda: type("Line", (), {"list_voices": staticmethod(lambda **_: asked.append(1))}))
    monkeypatch.setattr(voice_cloud, "_woken", voice_cloud._NEVER)
    monkeypatch.setattr(voice_cloud.time, "monotonic", lambda: clock[0])
    voice_cloud.wake()
    voice_cloud.wake()
    assert len(asked) == 1
    clock[0] += 300
    voice_cloud.wake()
    assert len(asked) == 2


def test_when_google_fails_she_is_quiet_and_nobody_waits_for_ever(google, monkeypatch):
    def broken(*_):
        raise TimeoutError("slow")
        yield b""

    monkeypatch.setattr(voice_cloud, "_ask_google", broken)
    with pytest.raises(voice_cloud.Quiet, match="trouble"):
        heard("hello there", "en-IN")
    monkeypatch.setattr(voice_cloud, "_ask_google", google)
    assert heard("hello there", "en-IN"), "the next try is a new one"


def test_a_clip_with_nothing_in_it_is_asked_for_again(google):
    """"OK." once came back as 0.2 seconds of silence."""
    silent = iter([hush(300), tone(500)])
    google.sound = lambda _: next(silent)
    assert len(heard("ठीक है।")) == 1 and len(google.asked) == 2


def test_a_line_that_could_not_be_begun_is_begun_again(google, monkeypatch):
    """A server with too many threads. The line stayed as one that is still being made, for ever."""
    def full(self):
        raise RuntimeError("can't start new thread")

    with monkeypatch.context() as crowded:
        crowded.setattr(threading.Thread, "start", full)
        with pytest.raises(voice_cloud.Quiet, match="trouble"):
            heard("Tea is over.", "en-IN")
    assert heard("Tea is over.", "en-IN")


def test_what_every_shop_hears_is_made_once_for_all_of_them(google, cloud):
    first = heard("What is your shop called?", "en-IN", same=True)
    voice_cloud.settle()
    voice_cloud._takes.clear()                                  # another day, another machine
    again = heard("What is your shop called?", "en-IN", same=True)
    assert again == first and len(google.asked) == 1
    voice_cloud.settle()
    kept = [path for path in cloud.docs if path.startswith("voice_lines/")]
    assert len(kept) == 1
    heard("Sharma owes ₹500.", "en-IN")
    voice_cloud.settle()
    assert [path for path in cloud.docs if path.startswith("voice_lines/")] == kept, "a shop's own lines are kept nowhere"


@pytest.mark.parametrize("line", ["Sharma owes ₹500.", "Call 98200 12345.", "The bill is 1,25,000."])
def test_a_sum_or_a_phone_number_is_kept_nowhere_whatever_the_app_says(google, cloud, line):
    assert heard(line, "en-IN", same=True)
    voice_cloud.settle()
    assert not [path for path in cloud.docs if path.startswith("voice_lines/")]


def test_one_person_cannot_fill_the_shelf(google, cloud, monkeypatch):
    monkeypatch.setattr(voice_cloud, "PERSON_LINES", 3)
    for word in ("one", "two", "three", "four", "five"):
        assert heard(f"Shelf {word}.", "en-IN", same=True, who="asha"), "it is said all the same"
    voice_cloud.settle()
    assert len([path for path in cloud.docs if path.startswith("voice_lines/")]) == 3


def test_nobody_waits_for_a_line_to_be_put_on_the_shelf(google, cloud, monkeypatch):
    go = threading.Event()
    monkeypatch.setattr(voice_cloud, "_keep", lambda *_: go.wait(5))
    started = time.monotonic()
    assert heard("What is your shop called?", "en-IN", same=True)
    assert time.monotonic() - started < 1
    go.set()
    voice_cloud.settle()


def test_a_count_that_could_not_be_read_is_read_again(google, cloud, monkeypatch):
    """It began at nothing, and past the free million Google sends a bill."""
    cloud.docs[f"system/nova_voice_{voice_cloud._month()}"] = {"chars": 899_990}
    monkeypatch.setattr(voice_cloud, "_READ_AGAIN", 0)

    def away():
        raise ConnectionError("no database")

    with monkeypatch.context() as cut_off:
        cut_off.setattr(voice_cloud, "_counter", away)
        assert heard("Tea is over today.", "en-IN"), "one line is not worth a silence"
    with pytest.raises(voice_cloud.Quiet, match="resting"):
        heard("Milk is over today.", "en-IN")


def test_one_person_cannot_use_up_the_voice_of_everybody(google, monkeypatch):
    monkeypatch.setattr(voice_cloud, "PERSON_CHARS", 40)
    heard("Tea is over today.", "en-IN", who="asha")
    heard("Milk is over today.", "en-IN", who="asha")
    with pytest.raises(voice_cloud.Quiet, match="resting"):
        heard("Salt is over today.", "en-IN", who="asha")
    assert heard("Salt is over today.", "en-IN", who="ravi")


@pytest.mark.parametrize("text, lang", [("", "hi-IN"), ("...", "hi-IN"), ("Bonjour", "fr-FR"), ("a word " * 400, "en-IN")])
def test_what_cannot_be_said_is_not_sent_to_google(google, text, lang):
    with pytest.raises(voice_cloud.Quiet, match="nothing"):
        heard(text, lang)
    assert not google.asked


# ---------------------------------------------------------------------------
# As a phone gets it
# ---------------------------------------------------------------------------


@pytest.fixture
def shop(api, cloud):
    cloud.open("asha_shop", saved("Tea", 40, 100, 60))
    cloud.member("asha_shop", "asha", role="owner")
    return cloud


def rows(reply):
    return [json.loads(line) for line in reply.text.splitlines()]


def test_the_app_gets_piece_after_piece(api, shop, google):
    reply = api.post("/api/voice", "asha", "asha_shop", lines=[{"text": "Tea is over."}, {"text": LONG, "lang": "hi-IN"}])
    got = rows(reply)
    assert reply.status_code == 200 and got[0] == {"voice": voice_cloud.voice_id("Sulafat")}
    assert [r["line"] for r in got[1:]] == sorted(r["line"] for r in got[1:])
    assert [r["line"] for r in got if r.get("end")] == [0, 1]
    pieces = [r for r in got if "sound" in r and r["line"] == 1]
    assert sum(len(p["ends"]) for p in pieces) == len(LONG.split())
    assert all(base64.b64decode(p["sound"])[:2] in (b"\xff\xf3", b"\xff\xfb", b"\xff\xf2") and p["ms"] > 300 and set(p["shape"]) <= set("0123456789") for p in pieces)


def test_the_app_is_told_why_she_is_quiet(api, shop, google, monkeypatch):
    monkeypatch.setattr(voice_cloud, "MONTHLY_CHARS", 0)
    assert rows(api.post("/api/voice", "asha", "asha_shop", lines=[{"text": "Tea is over."}]))[-1] == {"quiet": "resting"}


@pytest.mark.parametrize("path, says", [
    ("publicConfig/platform", {"features": {"novaVoice": False}}), ("platformConfig/ai", {"on": False}), ("companies/asha_shop", {"plan": {"featureOverrides": {"novaVoice": False}}}),
])
def test_she_can_be_switched_off_and_then_costs_nothing(api, shop, google, path, says):
    """For every shop, with the whole AI, or for this one shop. An app that is there goes by it."""
    shop.docs[path] = {**shop.docs.get(path, {}), **says}
    spending.forget()
    assert rows(api.post("/api/voice", "asha", "asha_shop", lines=[{"text": "Tea is over."}]))[-1] == {"quiet": "off"}
    assert api.post("/api/speak", "asha", "asha_shop", text="Tea is over today.", lang="en-IN").status_code == 204
    api.ask("asha", "asha_shop", "tea kitna hai", spoken=True)
    voice_cloud.settle()
    assert not google.asked


def test_a_name_she_cannot_read_does_not_silence_the_question(api, shop, google):
    # A product written in Gujarati letters. She asks about it all the same.
    lines = [{"text": "પારલે જી."}, {"text": "What is the price?"}]
    got = rows(api.post("/api/voice", "asha", "asha_shop", lines=lines))
    assert [r["line"] for r in got if r.get("end")] == [0, 1]
    assert {r["line"] for r in got if "sound" in r} == {1}
    assert len(google.asked) == 1
    # Only when there is nothing else is it worth a word.
    assert rows(api.post("/api/voice", "asha", "asha_shop", lines=lines[:1]))[-1] == {"quiet": "nothing"}


def test_apps_from_before_have_the_same_limit(api, shop, google, monkeypatch):
    monkeypatch.setattr(voice_cloud, "PERSON_CHARS", 40)
    codes = [api.post("/api/speak", "asha", "asha_shop", text=f"{what} is over today.", lang="en-IN").status_code for what in ("Tea", "Milk", "Salt", "Rice")]
    assert codes == [200, 200, 204, 204]


def test_apps_from_before_still_get_one_clip(api, shop, google):
    reply = api.post("/api/speak", "asha", "asha_shop", text=LONG, lang="hi-IN")
    assert reply.status_code == 200 and reply.headers["content-type"] == "audio/mpeg"
    assert reply.content == b"".join(p.sound for p in heard(LONG)) and len(google.asked) == 1
