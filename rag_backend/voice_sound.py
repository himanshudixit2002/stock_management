"""Her voice as sound: cut where she takes a breath, always equally loud, small enough to send.

Google sends the voice while it is being made. The first sound is there after 0.15 seconds,
the last word of a long answer after two. So a line goes out in pieces, each ending in one of
her own pauses, where nobody hears the seam, and the first is on its way after about 0.4.

Each clip also came with its own faults, which made one voice sound like several: up to 0.7
seconds of silence before the first word, and 10 dB between a quiet line and a loud one.
"""

from __future__ import annotations

import array
import math
import sys
from operator import mul
from typing import List, NamedTuple

RATE = 24_000
# How loud she is, in decibels under the loudest there is. Loud enough for a small phone in a shop.
LOUDNESS = -17.0
# A digit for her mouth every so often.
SHAPE_MS = 40
# Packing puts about this much silence before each piece, so it is taken out of the pause.
JOIN_MS = 40

_STEP = RATE // 50                               # 20 ms, the smallest thing looked at here
_QUIET = 0.05                                    # of the loudest: 26 dB under it
_BREATH = 6                                      # steps of quiet that are a pause: 120 ms
_FIRST, _LATER = 30, 60                          # steps of speech in a piece: 0.6 s, then 1.2 s
_LONGEST_PAUSE = 23                              # steps: 0.46 s
_BEFORE, _AFTER = 2, 4                           # steps of quiet kept at either end of a line
_JOIN = JOIN_MS // 20
_CEILING = 30_000
_NOTHING = 500.0                                 # Google sends a whisper of noise now and then, and no word


class Cut(NamedTuple):
    """A piece of a line."""

    pcm: bytes
    ms: int
    heard: List[bool]     # for every 20 ms, whether she speaks
    shape: str            # how loud, 0 to 9, for every SHAPE_MS


class Cutter:
    """Takes the sound of one line as it comes, and gives it back in pieces."""

    def __init__(self) -> None:
        self._rest = b""                         # not a whole step yet
        self._steps: List[array.array] = []      # the piece being gathered, and how loud each step is
        self._levels: List[float] = []
        self._speech = 0                         # how many of them are speech
        self._quiet = 0                          # steps since she last spoke
        self._top = 3000.0                       # the loudest so far. What is far below it is quiet
        self._heard: List[float] = []            # all the speech of this line, to know how loud she is
        self._pieces = 0

    def add(self, pcm: bytes) -> List[Cut]:
        """The pieces that are complete now that [pcm] is here, too."""
        data, size = self._rest + pcm, _STEP * 2
        whole = len(data) - len(data) % size
        self._rest = data[whole:]
        out: List[Cut] = []
        for at in range(0, whole, size):
            step = array.array("h", data[at : at + size])
            if sys.byteorder == "big":
                step.byteswap()
            if self._take(step):
                out.append(self._cut())
        return out

    def end(self) -> List[Cut]:
        """The last piece, without the silence behind it."""
        if not self._speech or self._usual() < _NOTHING:
            return []
        return [self._piece(len(self._steps) - max(0, self._quiet - _AFTER))]

    def _usual(self) -> float:
        """How loud she is in this line, as radio stations measure it: what is far below the
        middle, like the end of a word, does not count. Else short words come out louder."""
        middle = sum(self._heard) / len(self._heard)
        counted = [e for e in self._heard if e > middle / 10]
        return math.sqrt(sum(counted) / len(counted))

    def _take(self, step: array.array) -> bool:
        """Adds a step. True when she is taking a breath and there is enough for a piece."""
        level = math.sqrt(sum(map(mul, step, step)) / len(step))
        self._top = max(self._top, level)
        if level > self._top * _QUIET:
            self._quiet = 0
            self._speech += 1
            self._heard.append(level * level)
        else:
            self._quiet += 1
            if self._quiet > _LONGEST_PAUSE:
                return False
        self._steps.append(step)
        self._levels.append(level)
        if not self._heard:
            # Before the first word only the last moment is kept.
            del self._steps[:-_BEFORE], self._levels[:-_BEFORE]
        return self._quiet == _BREATH and self._speech >= (_LATER if self._pieces else _FIRST) and self._usual() >= _NOTHING

    def _cut(self) -> Cut:
        """Half of the breath goes with this piece, and the rest with the next one."""
        piece = self._piece(len(self._steps) - _BREATH // 2)
        del self._steps[:_JOIN], self._levels[:_JOIN]
        return piece

    def _piece(self, size: int) -> Cut:
        steps, levels = self._steps[:size], self._levels[:size]
        del self._steps[:size], self._levels[:size]
        self._speech, self._pieces = 0, self._pieces + 1
        # By all she has said in this line: its own ups and downs stay.
        usual = self._usual()
        gain = min(3.0, max(0.2, 32768 * 10 ** (LOUDNESS / 20) / usual))
        pcm = array.array("h", [_within(x * gain) for step in steps for x in step])
        if sys.byteorder == "big":
            pcm.byteswap()
        per, quiet = SHAPE_MS // 20, self._top * _QUIET
        shape = "".join(str(min(9, round(6 * max(levels[n : n + per]) / usual))) for n in range(0, len(levels) - per + 1, per))
        return Cut(pcm.tobytes(), len(steps) * 20, [level > quiet for level in levels], shape)


def _within(x: float) -> int:
    """Bends what would be too loud back, softly, so that it does not crack."""
    if -24_000 < x < 24_000:
        return int(x)
    over = (abs(x) - 24_000) / 8_000
    bent = 24_000 + (_CEILING - 24_000) * over / (1 + over)
    return int(bent if x > 0 else -bent)


def pack(pcm: bytes) -> bytes:
    """[pcm] as an MP3 of 64 kbit/s, or as it is, in a WAV, where the packer is not installed.

    Google's own MP3 has 32, and nothing above 10 kHz: the breath and the s of a voice are gone.
    """
    try:
        import lameenc
    except ImportError:
        return wav(pcm)
    encoder = lameenc.Encoder()
    encoder.set_channels(1)
    encoder.set_in_sample_rate(RATE)
    encoder.set_out_sample_rate(RATE)
    encoder.set_bit_rate(64)
    encoder.set_quality(5)
    encoder.silence()
    return bytes(encoder.encode(pcm) + encoder.flush())


def wav(pcm: bytes) -> bytes:
    def number(n: int, size: int) -> bytes:
        return n.to_bytes(size, "little")

    return b"".join((
        b"RIFF", number(36 + len(pcm), 4), b"WAVEfmt ", number(16, 4), number(1, 2), number(1, 2),
        number(RATE, 4), number(RATE * 2, 4), number(2, 2), number(16, 2), b"data", number(len(pcm), 4), pcm,
    ))
