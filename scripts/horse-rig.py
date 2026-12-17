#!/usr/bin/env python3
"""Write design/sprites/horse-gallop.json: a solid dot-matrix horse galloping in place.

Usage: python3 -I scripts/horse-rig.py, then scripts/gen-sprites.py and render-sprites.py.

The horse is a handful of capsules (round-ended tubes) posed per gallop phase and drawn side-on,
facing left. Each frame is the union of those shapes on the sprite grid, every cell one dot.
The tail and mane thin out toward their tips so they read as loose hair, not solid shapes.

Horse space: x forward, y up; one unit is about the barrel length.
"""

import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "design" / "sprites" / "horse-gallop.json"
PALETTE_SOURCE = ROOT / "design" / "sprites" / "rabbit-run.json"
INK = "G"

COLS, ROWS = 60, 40
CELL = 1 / 22
GAIT = 8
FPS = 12
SUPERSAMPLE = 3


def chain(start, segments):
    """Capsules down a jointed limb; each segment is (length, angle from straight down, r0, r1)."""
    caps, (x, y) = [], start
    for length, angle, r0, r1 in segments:
        nx, ny = x + math.sin(angle) * length, y - math.cos(angle) * length
        caps.append(((x, y), (nx, ny), r0, r1))
        x, y = nx, ny
    return caps


def leg_cycle(phase, stance=0.42):
    """Swing angle and knee fold for a leg: sweep back on the ground, fold and reach forward."""
    if phase < stance:
        return 0.55 - 1.05 * phase / stance, 0.0
    s = (phase - stance) / (1 - stance)
    return -0.5 + 1.05 * (0.5 - 0.5 * math.cos(math.pi * s)), math.sin(math.pi * s)


def front_leg(phase):
    swing, fold = leg_cycle(phase)
    lower = swing - 1.15 * fold
    return chain((0.32, 0.92), [
        (0.34, swing, 0.09, 0.055),
        (0.30, lower, 0.045, 0.036),
        (0.10, lower - 0.6 * fold + 0.25, 0.036, 0.042),
    ])


def hind_leg(phase):
    swing, fold = leg_cycle(phase)
    return chain((-0.36, 0.96), [
        (0.30, swing + 0.35 + 0.35 * fold, 0.13, 0.07),
        (0.30, swing - 0.45 - 0.2 * fold, 0.06, 0.042),
        (0.27, swing + 0.05 - 0.7 * fold, 0.04, 0.042),
    ])


def body(hx, hy):
    return [
        ((-0.26, 1.00), (0.24, 0.99), 0.185, 0.19),
        ((-0.36, 1.03), (-0.36, 1.03), 0.19, 0.19),
        ((0.33, 1.02), (0.33, 1.02), 0.18, 0.18),
        ((0.18, 1.12), (0.30, 1.16), 0.10, 0.10),
        ((0.30, 1.08), (hx, hy), 0.14, 0.07),
        ((hx, hy), (hx + 0.25, hy - 0.2), 0.08, 0.048),
        ((hx - 0.02, hy + 0.06), (hx - 0.05, hy + 0.17), 0.03, 0.015),
    ]


def mane(t, hx, hy):
    caps = []
    for k in range(6):
        u = k / 5
        x, y = 0.26 + u * (hx - 0.30), 1.22 + u * (hy - 1.16)
        wave = 0.05 * math.sin(2 * math.pi * (t + k * 0.19))
        caps.append(((x, y), (x - 0.22, y + 0.12 + wave), 0.05, 0.02))
    return caps


def tail(t):
    """The tail's solid root and the strands that stream out behind it and fray."""
    sway = 0.06 * math.sin(2 * math.pi * (t + 0.3))
    root = [(-0.50, 1.12), (-0.66, 1.22 + sway * 0.3), (-0.82, 1.24 + sway)]
    caps = []
    for k, spread in enumerate((-0.06, 0.0, 0.06)):
        wave = 0.05 * math.sin(2 * math.pi * (t + 0.4 + k * 0.23))
        end = (-1.36 + abs(spread), root[2][1] - 0.04 + spread * 2 + wave + sway * 1.3)
        caps.append((root[2], end, 0.07, 0.075))
    return [(root[0], root[1], 0.08, 0.075), (root[1], root[2], 0.075, 0.07)], caps


def horse(t):
    """(solid, frayed) capsules for gait phase t in [0, 1); frayed parts thin toward the tips."""
    nod = 0.06 * math.sin(2 * math.pi * t + 0.8)
    hx, hy = 0.62 + nod * 0.3, 1.45 - nod
    # Rotary gallop footfalls: left hind, right hind, right fore, left fore (the lead).
    legs = (hind_leg(t % 1) + hind_leg((t - 0.1) % 1)
            + front_leg((t - 0.35) % 1) + front_leg((t - 0.45) % 1))
    bob = 0.04 * math.sin(2 * math.pi * t)

    def lifted(caps):
        return [((a[0], a[1] + bob), (b[0], b[1] + bob), r0, r1) for a, b, r0, r1 in caps]

    root, strands = tail(t)
    return lifted(body(hx, hy) + legs + root), lifted(mane(t, hx, hy) + strands)


def reach(caps, px, py):
    """How far along a covering capsule the point sits (0 at its root, 1 at its tip), or None."""
    for (ax, ay), (bx, by), r0, r1 in caps:
        dx, dy = bx - ax, by - ay
        length2 = dx * dx + dy * dy
        h = 0.0 if length2 == 0 else ((px - ax) * dx + (py - ay) * dy) / length2
        h = max(0.0, min(1.0, h))
        if math.hypot(px - ax - dx * h, py - ay - dy * h) <= r0 + (r1 - r0) * h:
            return h
    return None


def speckle(x, y, salt):
    """A fixed value in [0, 1) per cell and salt: irregular, but the same on every run."""
    h = (x * 374761393 + y * 668265263 + salt * 2246822519) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return (h & 0xFFFF) / 0x10000


def coverage(caps, x, y):
    offsets = [(s + 0.5) / SUPERSAMPLE for s in range(SUPERSAMPLE)]
    hits = [reach(caps, x - ox * CELL, y - oy * CELL) for oy in offsets for ox in offsets]
    covered = [h for h in hits if h is not None]
    return len(covered) / SUPERSAMPLE**2, max(covered, default=0.0)


def frame(index, origin):
    solid, frayed = horse(index / GAIT)
    rows = []
    for row in range(ROWS):
        line = ""
        for col in range(COLS):
            # Columns run toward -x, so the horse faces left.
            x, y = origin[0] - col * CELL, origin[1] - row * CELL
            if coverage(solid, x, y)[0] >= 0.45:
                line += INK
                continue
            amount, tip = coverage(frayed, x, y)
            keep = 1.0 if tip < 0.2 else 1.0 - 0.85 * (tip - 0.2) / 0.8
            line += INK if amount >= 0.3 and speckle(col, row, index) < keep else "."
        rows.append(line)
    return rows


def main():
    # Top-left cell in horse space, placed so the whole gait fits with a margin.
    origin = (1.1, 1.75)
    palette = json.loads(PALETTE_SOURCE.read_text())["palette"]
    sprite = {
        "name": "horse-gallop",
        "width": COLS,
        "height": ROWS,
        "fps": FPS,
        "palette": palette,
        "frames": [frame(index, origin) for index in range(GAIT)],
    }
    OUT.write_text(json.dumps(sprite, indent=2) + "\n")
    print(OUT.relative_to(ROOT))


if __name__ == "__main__":
    main()
