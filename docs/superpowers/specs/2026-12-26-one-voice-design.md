# One voice

26 December 2026. The owner said: "When we click listen, sometimes it plays one voice,
sometimes another. I want one beautiful voice, the same everywhere, and in step with a
normal person."

## What was wrong

The app had two engines: a natural voice from the server (Google Chirp 3 HD, "Sulafat"),
and the voice of the phone behind it. **For every single line it was decided anew who
speaks.** So one talk had two or three people in it.

| When the phone's voice took over | Found in |
|---|---|
| Always, in Shop Scan and "Close the day" | the code: they were told never to ask the server |
| In the setup talk, until Nova had been opened once | the code: only then did the app know about the voice |
| For long answers | the server's log: a short line took 0.6 s to make, a long one 2.0 s, and the app gave up at 1.8 s |
| For the first question after a quiet hour | the log: one start in ten took 6 to 11 s |
| On another phone or browser | each has other voices, one for Hindi and one for English |

The natural voice itself was not steady either. 47 real lines were measured:

- loudness from -20 to -11 dB, so "Removed." shouted and "ठीक है।" whispered
- 0.02 to 0.76 s of silence before the first word
- "OK." in the Hindi voice was silence
- nothing above 10 kHz (Google's MP3 has 32 kbit/s), so it sounded like a telephone
- 1.08 times its normal speed, about 207 words a minute

And it said sums wrong. A speech recogniser (Chrome's own) wrote down what was heard:

| Written | Heard |
|---|---|
| 1,25,000 रुपये | "one, 25,000" |
| ₹12,500 | "12 rupees 500" |
| 2,40,50,000 | nonsense in both languages |
| SmartShelfKart | "Himachal SK" |

Listening had a fault of its own. The recogniser plugin takes what is left of a pause as
the new pause, so it gets shorter and shorter. **Somebody who spoke steadily was cut off
after twelve words.** Everybody else waited 1.3 s after every "haan".

## What it is now

**There is one speaker in the app** (`lib/services/voice/nova_speaker.dart`). Every page
speaks through it, and nothing else can. The phone's voice is gone, with its package.
Where she cannot be heard nobody is: the words are on the screen, and the page says why.

```
a page ── NovaVoiceService ──┐
a page ── NovaVoiceService ──┼── NovaSpeaker ── VoiceLines ──── /api/voice ── voice_cloud.py
a page ── NovaVoiceService ──┘       │          (memory,          one row        voice_words.py  what is said
                                VoicePlayer      device)          a piece        voice_sound.py  how it sounds
                             (browser, phone)                                    Google
```

- **She begins while the rest is made.** Google sends the first sound after 0.15 s. The
  server cuts the line where she takes a breath, so nobody hears a seam, and sends each
  piece at once.
- **Always equally loud, no silence in front, 64 kbit/s, 0.9 of her speed.**
- **What is the same in every shop is made once** (`same`): the questions of the setup talk
  and of Shop Scan. The server keeps them for everybody, the device keeps them for itself.
  Then it is the same take every time, at once, free, and without internet. What a shop's
  own names and sums sound like is kept nowhere.
- **Sums are written out in words** before Google sees them, in lakh and crore. "2.5 kg" is
  "ढाई किलो", a phone number goes digit by digit. Names keep their letters: "Das ka udhaar"
  is not what ten ("दस") owe.
- **Words light up as they are said.** The server works out which words are in which piece.
  A recogniser heard just those words in 29 of 29 pieces.
- **She stays in the language of the talk**, also when the app itself does the job and
  reports it (`NovaOutcome.hinglish`).
- The server is woken when the app opens, not when the first question is asked.

## Which voice, and why

Two studies were made (sources below). In short:

- **Stay with Chirp 3 HD.** In blind tests in American and British English Gemini 3.8 TTS
  wins about three of four comparisons (nobody has compared the two in Hindi). But one user
  got *another voice in about one of ten requests*, others report the same, and Google was
  still at it on 18 December. That is the very thing the owner complained about. It also has
  no server in Asia and, on Google Cloud, nothing free. Look at it again in 2027.
- **Stay with Sulafat.** Of the fourteen women, she is one of two with the same pitch in
  Hindi and in English (227 and 228 Hz). Callirrhoe, Despina, Laomedeia and Zephyr are about
  three half tones apart, which is somebody else. Google calls her "warm".
- The voice is one word, `NOVA_CLOUD_VOICE`. After changing it, or the pace, put
  `voice_cloud.TAKE` up by one: phones then forget the lines they kept.

## Rules to keep

1. **One voice or none.** Never add a second engine "just in case". It is the fault this
   note is about.
2. **Nobody but `NovaSpeaker` plays a voice.** A new page makes a `NovaVoiceService`, or
   asks `NovaSpeaker.shared`.
3. **`same: true` only for words without a name or a sum of the shop in it.** It is kept
   for everybody. The server also refuses to keep a line with a sum or a phone number.
4. **What is said is worked out on the server** (`voice_words.py`), for all pages alike.
   The app sends the words as they stand on the screen, so that they can light up.
5. **How long to wait is in `turn_end.dart`**, and nowhere else. An Android phone is asked to
   put up with 2.5 s of silence, so that it does not end the question first. Where it does,
   on a word like "aur", listening goes on. The plugin's own clock is switched off.
6. **No "hmm".** After two seconds without an answer she says once "देख रही हूँ" or "Let me
   look". Um and hmm make a helper sound less clever.
7. After a question the mic opens at once. With a card on the screen a yes is heard to the
   end, because it changes something.
8. **She or the screen reader, never both.** Somebody who cannot see has TalkBack or
   VoiceOver. What she says is not announced and not in a live region. Where she cannot
   speak (`NovaVoiceService.quiet`), the screen reader gets the words.
9. **Quiet on a phone nobody looks at.** When it is locked, or another app comes to the
   front, she stops, says nothing new, and the mic does not open (`VoiceFocus.isAway`). On a
   computer she goes on: a window behind another one is still in use.

### How long she waits

| Last words | Wait |
|---|---|
| nothing yet | 5 s |
| a yes to what she asked | 0.35 s |
| a finished sentence ("…bacha hai", "…dikhao", "…add kar do") | 0.6 s |
| "nahi" (often a correction follows) | 0.8 s |
| anything else, also "Sharma ji", "aaj kitna" | 1 s |
| a number, "maggi do", "godown mein", half a sentence ("agar stock kam hai"), a yes to a card | 1.3 s |
| "aur", "lekin", "ka", "and", "of", "mujhe batao" | 2.2 s |

On a phone 0.15 s more, because the words arrive later than in a browser.

Tried on the 636 sentences of the exam: a whole one waits 0.84 s on average. Broken off at
each of 1,702 places in the middle, only 5% get less than a second.

## Measured

In Chrome, the real voice, practice answers from the AI, at the loudspeaker.

| | Before | Now |
|---|---|---|
| First piece of a line ready, on the server | 0.4 to 2.2 s, grows with the line | 0.4 to 0.55 s, any length |
| Last word of the question to her first sound | 2.5 to 5.3 s (added up) | 1.3 to 1.5 s, and about 0.5 more with the real AI |
| A line heard before | the same again | 0.07 s |
| The next question of the setup talk | 0.6 to 2 s | 0.1 s |
| Loudness from page to page | up to 10 dB apart | within 0.5 dB |
| Words a minute | about 207 | 166 English, 187 Hindi |

## What it costs

Nothing, inside the million characters Google gives away every month. The shops used 4,413
in December, and all these tests about 30,000. At 900,000 she stops until the 1st
(`NOVA_VOICE_MONTHLY_CHARS`), and one person can use 30,000 a day, so that nobody uses up
the month of everybody else.

A question of the setup talk costs once for all shops. A whole shop of 200 products listed
by talking needs about 8,000 characters.

## Trying it for nothing

A server run by hand hums instead of speaking (`practice.hum`), one note for each syllable.
Words, turns and pauses can be tried with it. The hum is not her voice, and nobody will
take it for that.

To hear whether a sum is said right, let a machine write it down. It needs under a thousand
of the free characters, and prints what was written beside what was heard:

```
cd rag_backend && venv/bin/python tools/hear_voice.py --go "Sharma owes ₹1,25,000."
```

## Going live

**The server first, then the web app.** The new app asks for `/api/voice`, which an older
server does not have; she would be quiet. Apps from before keep using `/api/speak`, and get
the better sound there, too.

## Not done

- Not tried on a real Android phone: the sound manners there (`VoiceFocus.kt`: music goes
  down while she speaks, silence during a call, a stop when the headphones are pulled out or
  the phone is locked) are only compiled and tested against a pretend phone.
- Not tried in Safari and Firefox.
- Nobody with ears has compared the voices. The numbers say she is steady, not that she is
  beautiful.
- She cannot be interrupted by speaking, only by a tap or a hold: phones hear their own
  loudspeaker.
- "Four hundred thirty-one" in words is heard as two numbers (`spoken_numbers.py` and
  `spoken_value.dart`). Recognisers write digits, so it hardly happens.

## Sources

Turn taking and waiting: [gap of 0.2 s between people](https://pmc.ncbi.nlm.nih.gov/articles/PMC2705608),
[answers after 1.5 s are liked best](https://arxiv.org/abs/2507.22352),
[a fixed silence of 1 s cut off 17% of turns](https://arxiv.org/abs/2501.08946),
[waits set by the last words](https://aclanthology.org/W08-0101),
[Hindi voice agents compared](https://arxiv.org/abs/2609.31967),
["um" makes a helper less likable](https://doi.org/10.1145/3290607.3312913),
[words lit 0.3 s early](https://www.isca-archive.org/slate_2015/gerbier15_slate.pdf).

Voices in India: [1,915 listeners, ten languages](https://arxiv.org/abs/2604.21481),
[a Hindi phone agent at 0.9 speed](https://arxiv.org/abs/2608.06027),
[farmers: "she speaks very fast", and they replay answers 2.2 times](https://mohitjaindr.github.io/pdfs/j2-imwut-2018.pdf),
[155 words a minute understood better than 178](https://doi.org/10.1016/j.csl.2007.03.001),
[Hinglish from a Hindi voice preferred 79 to 17](https://www.isca-archive.org/ssw_2016/sitaram16_ssw.pdf),
[blind Hindi ranking](https://voicearena.com/tts-leaderboard/hindi),
[Gemini's changing voice](https://discuss.ai.google.dev/t/gemini-3-8-tts-voice-consistency-issue/186103).

Google: [Chirp 3 HD](https://docs.cloud.google.com/text-to-speech/docs/chirp3-hd),
[prices](https://cloud.google.com/text-to-speech/pricing),
[where it runs](https://docs.cloud.google.com/text-to-speech/docs/endpoints).
