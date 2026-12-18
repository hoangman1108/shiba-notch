"""Synthesize the promo soundtrack and sound effects into public/audio/.

Everything is generated from oscillators and seeded noise, so the audio is ours to use
and rebuilds byte-for-byte. Run: python3 scripts/make_audio.py <duration_seconds> [music_name]
"""

import math
import random
import struct
import sys
import wave
from pathlib import Path

RATE = 44100
BPM = 120
BEAT = 60 / BPM
BAR = BEAT * 4
OUT = Path(__file__).resolve().parent.parent / "public" / "audio"

NOTE = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def hz(name: str) -> float:
    semis = NOTE[name[0]] + (1 if "#" in name else 0)
    octave = int(name[-1])
    return 440.0 * 2 ** ((semis + 12 * (octave + 1) - 69) / 12)


CHORDS = [
    ["F3", "A3", "C4", "E4"],
    ["G3", "B3", "D4", "G4"],
    ["E3", "G3", "B3", "D4"],
    ["A3", "C4", "E4", "A4"],
]
ROOTS = ["F2", "G2", "E2", "A2"]


def buffer(seconds: float) -> list[float]:
    return [0.0] * int(seconds * RATE)


def add(buf: list[float], start: float, samples: list[float], gain: float = 1.0) -> None:
    offset = int(start * RATE)
    for i, s in enumerate(samples):
        j = offset + i
        if 0 <= j < len(buf):
            buf[j] += s * gain


def env(i: int, n: int, attack: float, release: float) -> float:
    a = int(attack * RATE) or 1
    r = int(release * RATE) or 1
    if i < a:
        return i / a
    if i > n - r:
        return max(0.0, (n - i) / r)
    return 1.0


def square(freq: float, seconds: float, duty: float = 0.25, decay: float = 9.0) -> list[float]:
    n = int(seconds * RATE)
    out = []
    lp = 0.0
    for i in range(n):
        phase = (i * freq / RATE) % 1.0
        raw = 1.0 if phase < duty else -1.0
        lp += 0.25 * (raw - lp)
        out.append(lp * math.exp(-decay * i / RATE) * env(i, n, 0.003, 0.02))
    return out


def triangle(freq: float, seconds: float) -> list[float]:
    n = int(seconds * RATE)
    out = []
    for i in range(n):
        phase = (i * freq / RATE) % 1.0
        out.append((4 * abs(phase - 0.5) - 1) * env(i, n, 0.005, 0.05))
    return out


def pad(freqs: list[float], seconds: float) -> list[float]:
    n = int(seconds * RATE)
    out = []
    for i in range(n):
        t = i / RATE
        s = 0.0
        for f in freqs:
            s += math.sin(2 * math.pi * f * t) + 0.5 * math.sin(2 * math.pi * f * 1.004 * t)
        out.append(s / len(freqs) * env(i, n, 0.4, 0.6))
    return out


def noise(seconds: float, seed: int, decay: float, tone: float = 0.0) -> list[float]:
    rng = random.Random(seed)
    n = int(seconds * RATE)
    out = []
    for i in range(n):
        t = i / RATE
        s = rng.uniform(-1, 1) + tone * math.sin(2 * math.pi * 190 * t)
        out.append(s * math.exp(-decay * t))
    return out


def kick(seconds: float = 0.35) -> list[float]:
    n = int(seconds * RATE)
    out = []
    phase = 0.0
    for i in range(n):
        t = i / RATE
        freq = 45 + 110 * math.exp(-28 * t)
        phase += 2 * math.pi * freq / RATE
        out.append(math.sin(phase) * math.exp(-9 * t))
    return out


def music(duration: float) -> list[float]:
    buf = buffer(duration)
    bars = math.ceil(duration / BAR)
    drums_from, snare_from = 2 * BAR, 4 * BAR
    drums_until = duration - 2.6
    rng = random.Random(7)
    for bar in range(bars):
        start = bar * BAR
        chord = CHORDS[bar % 4]
        add(buf, start, pad([hz(n) for n in chord], BAR + 0.5), 0.08)
        for step in range(16):
            t = start + step * BEAT / 4
            note = chord[[0, 1, 2, 3, 2, 1, 3, 2][step % 8]]
            octave_up = hz(note) * 2
            add(buf, t, square(octave_up, 0.16), 0.07 if bar < 2 else 0.09)
        if start < drums_from or start >= drums_until:
            continue
        for eighth in range(8):
            t = start + eighth * BEAT / 2
            add(buf, t, triangle(hz(ROOTS[bar % 4]), BEAT / 2 - 0.02), 0.22)
            if eighth % 2:
                add(buf, t, noise(0.05, rng.randint(0, 1 << 30), 90), 0.06)
        for beat in range(4):
            add(buf, start + beat * BEAT, kick(), 0.5)
            if beat % 2 and start >= snare_from:
                add(buf, start + beat * BEAT, noise(0.2, rng.randint(0, 1 << 30), 22, 0.6), 0.16)
    fade = int(2.6 * RATE)
    for i in range(fade):
        j = len(buf) - fade + i
        buf[j] *= 1 - i / fade
    return buf


def whoosh() -> list[float]:
    n = int(0.55 * RATE)
    rng = random.Random(11)
    out, lp = [], 0.0
    for i in range(n):
        p = i / n
        cutoff = 0.02 + 0.35 * math.sin(math.pi * p) ** 2
        lp += cutoff * (rng.uniform(-1, 1) - lp)
        out.append(lp * math.sin(math.pi * p))
    return out


def sweep(f0: float, f1: float, seconds: float, decay: float) -> list[float]:
    n = int(seconds * RATE)
    out, phase = [], 0.0
    for i in range(n):
        t = i / RATE
        phase += 2 * math.pi * (f1 + (f0 - f1) * math.exp(-30 * t)) / RATE
        out.append(math.sin(phase) * math.exp(-decay * t))
    return out


def bell(partials: list[tuple[float, float, float]], seconds: float) -> list[float]:
    n = int(seconds * RATE)
    out = []
    for i in range(n):
        t = i / RATE
        s = sum(a * math.sin(2 * math.pi * f * t) * math.exp(-d * t) for f, a, d in partials)
        out.append(s * env(i, n, 0.002, 0.05))
    return out


def shimmer() -> list[float]:
    buf = buffer(2.4)
    rng = random.Random(3)
    for k in range(46):
        t = 2.0 * (k / 46) ** 0.7
        f = hz(rng.choice(["C6", "E6", "G6", "A6", "C7", "E7"]))
        add(buf, t, bell([(f, 1.0, 14)], 0.3), 0.35)
    return buf


def stab() -> list[float]:
    buf = buffer(3.0)
    add(buf, 0, kick(0.6), 0.9)
    add(buf, 0, pad([hz(n) for n in ["F3", "A3", "C4", "E4", "A4"]], 2.8), 0.5)
    add(buf, 0, bell([(hz("A5"), 0.6, 2.5), (hz("E6"), 0.4, 3.0)], 2.8), 0.5)
    return buf


def sfx() -> dict[str, list[float]]:
    effects = {
        "whoosh": whoosh(),
        "pop": sweep(1100, 320, 0.12, 30),
        "click": noise(0.03, 5, 260, 0.0),
        "drop": [a + b * 0.3 for a, b in zip(sweep(220, 70, 0.3, 14), noise(0.3, 9, 30))],
        "chime": bell([(hz("E6"), 1.0, 5), (hz("B6"), 0.7, 6), (hz("E7"), 0.3, 9)], 1.2),
        "clink": bell([(2093, 1.0, 9), (5274, 0.5, 14), (7040, 0.3, 20)], 0.9),
        "tick": sweep(2600, 1800, 0.05, 70),
        "shimmer": shimmer(),
        "stab": stab(),
    }
    for i, note in enumerate(["C5", "E5", "G5", "C6"]):
        effects[f"blip{i}"] = square(hz(note), 0.14, 0.5, 14)
    return effects


def write(name: str, samples: list[float], level: float) -> None:
    peak = max(1e-9, max(abs(s) for s in samples))
    data = b"".join(
        struct.pack("<h", int(max(-1.0, min(1.0, s / peak * level)) * 32767)) for s in samples
    )
    with wave.open(str(OUT / f"{name}.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data)


def main() -> None:
    if len(sys.argv) not in (2, 3):
        sys.exit("usage: make_audio.py <duration_seconds> [music_name]")
    OUT.mkdir(parents=True, exist_ok=True)
    write(sys.argv[2] if len(sys.argv) == 3 else "music", music(float(sys.argv[1])), 0.8)
    for name, samples in sfx().items():
        write(name, samples, 0.9)
    print(f"wrote audio to {OUT}")


if __name__ == "__main__":
    main()
