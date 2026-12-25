#!/usr/bin/env python3
"""What do people hear when Nova says a line? Chrome's speech recogniser writes it down.

    venv/bin/python tools/hear_voice.py                              # what it would cost
    venv/bin/python tools/hear_voice.py --go                         # the lines below
    venv/bin/python tools/hear_voice.py --go "Sharma owes ₹1,25,000." "कैश ₹120 कम है।"

Reading the code does not tell how a sum sounds. This did: "1,25,000" was heard as
"one, 25,000". Run it after a change to ``voice_words.py``, the voice or its pace, and read
the two lines of each pair. The recogniser makes mistakes of its own: a name it writes
wrong is no fault, a wrong amount is.

It uses Google's voice, not an AI model, inside the million characters that are free every
month. Nothing is asked of Google without ``--go``. Wants Google Chrome, Node, and
``gcloud auth login``.
"""

import json
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

os.environ["OFFLINE_MODE"] = "1"
os.environ.setdefault("NOVA_CLOUD_VOICE", "Sulafat")
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))

import practice  # noqa: E402
import voice_cloud  # noqa: E402
import voice_sound  # noqa: E402
import voice_words  # noqa: E402

LINES = [
    "आज की बिक्री ₹1,25,000 हुई, 23 बिल।", "Sharma जी पर 12,500 रुपये बाकी हैं।", "कुल ₹2,40,50,000।", "दाम ₹45.50 है।", "चावल 2.5 kg बचा है।",
    "चीनी 2.35 kg बची है।", "Maggi Noodles 70g के 14 पैकेट हैं।", "नंबर 98200 12345 है।", "बिल INV-0042 बन गया।", "नमस्ते, मैं Nova हूँ, SmartShelfKart से।", "ओके।",
    "Today you sold ₹1,25,000, in 23 bills.", "Sharma owes ₹12,500.", "In total ₹2,40,50,000.", "The price is ₹45.50.", "Only 2.5 kg of rice is left.",
    "The cash is ₹120 short.", "The number is 98200 12345.", "Bill INV-0042 is ready.", "Hello, I am Nova from SmartShelfKart.", "GST of 12.5% will be added.", "Removed.",
]


def main() -> int:
    given = [text for text in sys.argv[1:] if text != "--go"]
    lines = [(text, "hi-IN" if re.search(r"[\u0900-\u097F]", text) else "en-IN") for text in given or LINES]
    said = [voice_words.joined(voice_words.words(text, lang)) for text, lang in lines]
    # Only this process, and only her voice: nothing here asks a model.
    practice.on = lambda: False
    name = voice_cloud.voice()
    print(f"{len(lines)} lines, {sum(map(len, said))} of the million free characters. Voice {name}, pace {voice_cloud.PACE:g}.\n")
    if "--go" not in sys.argv:
        print("Add --go to ask Google for them.")
        return 0

    from google.cloud import texttospeech
    from google.oauth2.credentials import Credentials

    token = subprocess.run(["gcloud", "auth", "print-access-token"], capture_output=True, text=True, check=True).stdout.strip()
    voice_cloud._client = texttospeech.TextToSpeechClient(credentials=Credentials(token=token, quota_project_id=os.environ.get("GCP_PROJECT", "stockmanagement-27af8")))

    with tempfile.TemporaryDirectory() as folder:
        def record(at: int) -> None:
            cutter, sound = voice_sound.Cutter(), b""
            for part in voice_cloud._ask_google(name, said[at], lines[at][1]):
                sound += b"".join(cut.pcm for cut in cutter.add(part))
            sound += b"".join(cut.pcm for cut in cutter.end())
            with open(os.path.join(folder, f"{at}.wav"), "wb") as out:
                # A moment of silence on both sides, or the recogniser misses the first word.
                out.write(voice_sound.wav(bytes(12_000) + sound + bytes(24_000)))

        with ThreadPoolExecutor(4) as several:
            list(several.map(record, range(len(lines))))
        jobs = [{"file": os.path.join(folder, f"{at}.wav"), "lang": lang} for at, (_, lang) in enumerate(lines)]
        heard = subprocess.run(["node", os.path.join(HERE, "hear_voice.mjs")], input=json.dumps(jobs), capture_output=True, text=True, check=True)
        for (text, _), words in zip(lines, json.loads(heard.stdout), strict=True):
            print(f"written  {text}\nheard    {words or '(nothing)'}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
