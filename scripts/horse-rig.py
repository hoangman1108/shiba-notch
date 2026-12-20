#!/usr/bin/env python3
"""Write design/sprites/{horse,shiba}-carousel.json: dot-matrix animals galloping round an oval.

Usage: python3 -I scripts/horse-rig.py, then scripts/gen-sprites.py and render-sprites.py.

Each animal is a handful of capsules (round-ended tubes) posed per gallop phase. Every frame
turns each one to face along the track, projects it flat (a capsule projects to a 2D capsule)
and fills the union of those shapes, every covered cell one dot. Edge cells that are only partly
covered draw by chance, so the outline breaks up like stippling, and the tail and mane thin out
toward their tips. One model gives every view angle, so the side, back, front and
three-quarter views stay consistent round the ring. The shibas share the horses' track and gait.

Body space: x forward, y up, z to the animal's left; one unit is about the barrel length.
"""

import json
import math
from itertools import pairwise
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SPRITES = ROOT / "design" / "sprites"
PALETTE_SOURCE = SPRITES / "rabbit-run.json"
INK = "G"

COLS, ROWS = 160, 78
CELL = 1 / 20
HORSES = 8
TRACK_RX, TRACK_RZ = 3.55, 2.6
TRACK_PITCH = math.radians(24)
# Each horse is seen nearly at eye level; the full track pitch would stretch a horse running
# away up the screen.
BODY_PITCH = math.radians(8)
FAR_SHRINK = 0.14
GAIT = 8
# Frame 0 is the still frame (Reduce Motion), so it shows the stretched-out stride.
GAIT_SHIFT = 4
# The ring turns one horse's spacing per loop, so the loop joins up seamlessly.
LOOP = 16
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
    lower = swing - 2.0 * fold
    caps = chain((0.26, 0.86), [
        (0.30, swing, 0.085, 0.045),
        (0.29, lower, 0.032, 0.028),
        (0.09, lower - 0.4 * fold + 0.3, 0.028, 0.036),
    ])
    knee = caps[0][1]
    return caps + [(knee, knee, 0.045, 0.045)]


def hind_leg(phase):
    swing, fold = leg_cycle(phase)
    caps = chain((-0.36, 0.98), [
        (0.32, swing + 0.45 + 0.35 * fold, 0.14, 0.065),
        (0.31, swing - 0.55 - 0.25 * fold, 0.056, 0.034),
        (0.26, swing + 0.05 - 0.6 * fold, 0.03, 0.028),
        (0.09, swing + 0.4 - 0.4 * fold, 0.028, 0.036),
    ])
    hock = caps[1][1]
    return caps + [(hock, hock, 0.048, 0.048)]


def body(hx, hy):
    """Deep chest standing proud of the forelegs, tucked belly and a rounded croup."""
    return [
        ((-0.24, 1.06), (0.14, 1.02), 0.22, 0.245),
        ((0.32, 1.00), (0.32, 1.00), 0.19, 0.19),
        ((0.14, 1.20), (0.26, 1.22), 0.10, 0.10),
        ((-0.36, 1.10), (-0.36, 1.10), 0.205, 0.205),
        ((-0.36, 1.04), (-0.27, 0.88), 0.12, 0.08),
        # The neck reaches forward from the withers, deep at its base and fine at the throat.
        ((0.26, 1.12), (0.42, 1.42), 0.17, 0.11),
        ((0.42, 1.42), (hx, hy), 0.11, 0.075),
        # Head: deep jaw behind and below the eye, tapering to a blunt muzzle.
        ((hx + 0.04, hy - 0.10), (hx + 0.04, hy - 0.10), 0.095, 0.095),
        ((hx, hy), (hx + 0.24, hy - 0.30), 0.08, 0.052),
        ((hx - 0.03, hy + 0.05), (hx - 0.07, hy + 0.15), 0.03, 0.01),
    ]


def mane(t, hx, hy):
    caps = []
    for k in range(10):
        u = k / 9
        x, y = 0.22 + u * (hx - 0.24), 1.27 + u * (hy - 1.25)
        wave = 0.04 * math.sin(2 * math.pi * (t + k * 0.13))
        length = 0.12 + 0.06 * math.sin(k * 2.3)
        caps.append(((x, y), (x - length, y + 0.07 + wave), 0.022, 0.012))
    return caps


def tail(t):
    """The tail's solid root and the strands that stream out behind it and fray."""
    sway = 0.06 * math.sin(2 * math.pi * (t + 0.3))
    root = [(-0.46, 1.14), (-0.66, 1.22 + sway * 0.3), (-0.82, 1.24 + sway)]
    caps = []
    for k, spread in enumerate((-0.06, 0.0, 0.06)):
        wave = 0.05 * math.sin(2 * math.pi * (t + 0.4 + k * 0.23))
        end = (-1.36 + abs(spread), root[2][1] - 0.04 + spread * 2 + wave + sway * 1.3)
        caps.append((root[2], end, 0.07, 0.075))
    return [(root[0], root[1], 0.08, 0.075), (root[1], root[2], 0.075, 0.07)], caps


def at_depth(caps, z):
    return [((a[0], a[1], z), (b[0], b[1], z), r0, r1) for a, b, r0, r1 in caps]


def lifted(caps, bob):
    return [((a[0], a[1] + bob, a[2]), (b[0], b[1] + bob, b[2]), r0, r1) for a, b, r0, r1 in caps]


def horse(t):
    """(solid, frayed) 3D capsules for gait phase t in [0, 1); frayed parts thin to the tips."""
    nod = 0.06 * math.sin(2 * math.pi * t + 0.8)
    hx, hy = 0.52 + nod * 0.3, 1.66 - nod
    root, strands = tail(t)
    # Chest and croup are as wide as they are deep, so the horse has body seen end-on.
    width = [((0.32, 1.00, 0.08), (0.32, 1.00, -0.08), 0.17, 0.17),
             ((-0.36, 1.10, 0.09), (-0.36, 1.10, -0.09), 0.18, 0.18)]
    # Rotary gallop footfalls: left hind, right hind, right fore, left fore (the lead).
    legs = (at_depth(hind_leg(t % 1), 0.13) + at_depth(hind_leg((t - 0.1) % 1), -0.13)
            + at_depth(front_leg((t - 0.35) % 1), -0.11)
            + at_depth(front_leg((t - 0.45) % 1), 0.11))
    solid = at_depth(body(hx, hy) + root, 0) + width + legs
    frayed = at_depth(mane(t, hx, hy) + strands, 0)
    bob = 0.04 * math.sin(2 * math.pi * t)
    return lifted(solid, bob), lifted(frayed, bob)


def shiba_leg(phase, hip, bend):
    swing, fold = leg_cycle(phase)
    lower = swing - bend - 1.3 * fold
    return chain(hip, [
        (0.27, swing + bend, 0.115, 0.07),
        (0.25, lower, 0.062, 0.05),
        (0.08, lower + 0.9, 0.055, 0.055),
    ])


def shiba(t):
    """As horse(t): a short thick body, pointed ears and a curled tail, with nothing frayed."""
    nod = 0.05 * math.sin(2 * math.pi * t + 0.8)
    hx, hy = 0.50, 1.27 - nod
    curl = [(-0.46, 0.92), (-0.60, 1.12), (-0.54, 1.33), (-0.34, 1.38), (-0.22, 1.24),
            (-0.32, 1.15)]
    middle = [
        ((-0.34, 0.82), (0.20, 0.84), 0.20, 0.23),
        ((0.26, 0.90), (hx - 0.06, hy - 0.06), 0.20, 0.18),
        ((hx + 0.10, hy - 0.08), (hx + 0.25, hy - 0.09), 0.11, 0.085),
    ] + [(a, b, 0.065, 0.065) for a, b in pairwise(curl)]
    # Skull, chest and rump as wide as they are deep, so the dog has body seen end-on.
    width = [((x, y, 0.07), (x, y, -0.07), r, r)
             for x, y, r in ((hx, hy, 0.205), (0.2, 0.84, 0.2), (-0.34, 0.82, 0.18))]
    ears = [((hx - 0.04 + z / 2, hy + 0.14, z), (hx - 0.06 + z / 2, hy + 0.36, z * 1.25),
             0.08, 0.012) for z in (0.14, -0.14)]
    hind, front = (-0.34, 0.74), (0.22, 0.72)
    legs = (at_depth(shiba_leg(t % 1, hind, 0.25), 0.12)
            + at_depth(shiba_leg((t - 0.1) % 1, hind, 0.25), -0.12)
            + at_depth(shiba_leg((t - 0.35) % 1, front, 0), -0.11)
            + at_depth(shiba_leg((t - 0.45) % 1, front, 0), 0.11))
    return lifted(at_depth(middle, 0) + width + ears + legs, 0.05 * math.sin(2 * math.pi * t)), []


class View:
    """Places one animal on the track: turned along it, shrunk with distance, projected flat."""

    def __init__(self, theta):
        self.tx, self.tz = TRACK_RX * math.cos(theta), TRACK_RZ * math.sin(theta)
        self.yaw = math.atan2(-math.cos(theta), -math.sin(theta))
        self.scale = 1 - FAR_SHRINK * (self.tz + TRACK_RZ) / (2 * TRACK_RZ)

    def project(self, point):
        x, y, z = point
        sx = x * math.cos(self.yaw) + z * math.sin(self.yaw)
        depth = -x * math.sin(self.yaw) + z * math.cos(self.yaw)
        sy = (y + depth * math.sin(BODY_PITCH)) * self.scale + self.tz * math.sin(TRACK_PITCH)
        return sx * self.scale + self.tx, sy

    def flatten(self, caps):
        return [(self.project(a), self.project(b), r0 * self.scale, r1 * self.scale)
                for a, b, r0, r1 in caps]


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
    hits = [reach(caps, x + ox * CELL, y - oy * CELL) for oy in offsets for ox in offsets]
    covered = [h for h in hits if h is not None]
    return len(covered) / SUPERSAMPLE**2, max(covered, default=0.0)


def cell_range(caps, left, top):
    """Grid columns and rows that the capsules can touch."""
    xs = [x + sign * r for (ax, ay), (bx, by), r0, r1 in caps
          for x, r in ((ax, r0), (bx, r1)) for sign in (-1, 1)]
    ys = [y + sign * r for (ax, ay), (bx, by), r0, r1 in caps
          for y, r in ((ay, r0), (by, r1)) for sign in (-1, 1)]
    first_col, last_col = int((min(xs) - left) / CELL), int((max(xs) - left) / CELL)
    first_row, last_row = int((top - max(ys)) / CELL), int((top - min(ys)) / CELL)
    return (range(max(0, first_col - 1), min(COLS, last_col + 2)),
            range(max(0, first_row - 1), min(ROWS, last_row + 2)))


def draw_animal(grid, view, body, index, origin):
    solid, frayed = (view.flatten(caps) for caps in body)
    left, top = origin
    cols, rows = cell_range(solid + frayed, left, top)
    for row in rows:
        for col in cols:
            x, y = left + col * CELL, top - row * CELL
            body_cover = coverage(solid, x, y)[0]
            # Partly covered edge cells draw by chance, so the outline breaks into loose dots.
            if body_cover >= 0.5 or speckle(col, row, 0) < (body_cover - 0.15) / 0.35:
                grid[row][col] = INK
                continue
            amount, tip = coverage(frayed, x, y)
            keep = 1.0 if tip < 0.2 else 1.0 - 0.85 * (tip - 0.2) / 0.8
            if amount >= 0.3 and speckle(col, row, index + 1) < keep:
                grid[row][col] = INK


def frame(animal, index, origin):
    grid = [["."] * COLS for _ in range(ROWS)]
    spacing = 2 * math.pi / HORSES
    body = animal(((index + GAIT_SHIFT) % GAIT) / GAIT)
    for k in range(HORSES):
        theta = -math.pi / 2 + k * spacing + spacing * index / LOOP
        draw_animal(grid, View(theta), body, index, origin)
    return ["".join(row) for row in grid]


def grid_origin(animal):
    """Top-left corner centred on everything the ring ever draws, so no frame clips."""
    lows, highs = [], []
    for k in range(HORSES * 4):
        view = View(2 * math.pi * k / (HORSES * 4))
        for g in range(GAIT):
            for caps in animal(g / GAIT):
                for (_, ay), (_, by), r0, r1 in view.flatten(caps):
                    lows.append(min(ay - r0, by - r1))
                    highs.append(max(ay + r0, by + r1))
    middle = (min(lows) + max(highs)) / 2
    return -COLS * CELL / 2, middle + ROWS * CELL / 2


def main():
    palette = json.loads(PALETTE_SOURCE.read_text())["palette"]
    for animal in (horse, shiba):
        name = f"{animal.__name__}-carousel"
        origin = grid_origin(animal)
        sprite = {
            "name": name,
            "width": COLS,
            "height": ROWS,
            "fps": FPS,
            "palette": palette,
            "frames": [frame(animal, index, origin) for index in range(LOOP)],
        }
        out = SPRITES / f"{name}.json"
        out.write_text(json.dumps(sprite, indent=2) + "\n")
        print(out.relative_to(ROOT))


if __name__ == "__main__":
    main()
