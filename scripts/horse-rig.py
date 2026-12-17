#!/usr/bin/env python3
"""Write design/sprites/horse-carousel.json: a dot-art horse galloping round an oval track.

Usage: python3 -I scripts/horse-rig.py, then scripts/gen-sprites.py and render-sprites.py.

The horse is a handful of 3D capsules (round-ended tubes), posed per gallop phase, turned to
face along the track, and projected flat. A capsule projects to a 2D capsule, so each frame is
the union of those shapes, rasterized into the sprite grid. Drawing every view from one model
keeps the side, three-quarter, back and front views consistent as the horse goes round.

Horse space: x forward, y up, z to the horse's left; one unit is about the barrel length.
"""

import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "design" / "sprites" / "horse-carousel.json"
PALETTE_SOURCE = ROOT / "design" / "sprites" / "rabbit-run.json"
INK = "G"

COLS, ROWS = 80, 40
CELL = 1 / 17
TRACK_RX, TRACK_RZ = 1.8, 0.7
TRACK_PITCH = math.radians(24)
# The horse itself is seen nearly at eye level; the full track pitch would stretch a horse
# running away up the screen.
BODY_PITCH = math.radians(8)
FAR_SHRINK = 0.16
GAIT = 8
# Frame 0 is the still frame (Reduce Motion), so it shows the stretched-out stride.
GAIT_SHIFT = 4
LAP = 32
FPS = 12
SUPERSAMPLE = 3
TEXTURE_DROP = 0.10


def chain(start, z, segments):
    """Capsules down a jointed limb; each segment is (length, angle from straight down, r0, r1)."""
    caps, (x, y) = [], start
    for length, angle, r0, r1 in segments:
        nx, ny = x + math.sin(angle) * length, y - math.cos(angle) * length
        caps.append(((x, y, z), (nx, ny, z), r0, r1))
        x, y = nx, ny
    return caps


def leg_cycle(phase, stance=0.42):
    """Swing angle and knee fold for a leg: sweep back on the ground, fold and reach forward."""
    if phase < stance:
        return 0.55 - 1.05 * phase / stance, 0.0
    s = (phase - stance) / (1 - stance)
    return -0.5 + 1.05 * (0.5 - 0.5 * math.cos(math.pi * s)), math.sin(math.pi * s)


def front_leg(attach, z, phase):
    swing, fold = leg_cycle(phase)
    lower = swing - 1.15 * fold
    return chain(attach, z, [
        (0.34, swing, 0.10, 0.06),
        (0.30, lower, 0.05, 0.042),
        (0.10, lower - 0.6 * fold + 0.25, 0.042, 0.05),
    ])


def hind_leg(attach, z, phase):
    swing, fold = leg_cycle(phase)
    return chain(attach, z, [
        (0.30, swing + 0.35 + 0.35 * fold, 0.14, 0.075),
        (0.30, swing - 0.45 - 0.2 * fold, 0.07, 0.048),
        (0.27, swing + 0.05 - 0.7 * fold, 0.046, 0.048),
    ])


def head_and_mane(t, hx, hy):
    caps = [
        ((0.32, 1.10, 0), (hx, hy, 0), 0.15, 0.085),
        ((hx, hy, 0), (hx + 0.27, hy - 0.2, 0), 0.095, 0.058),
    ]
    for side in (0.04, -0.04):
        caps.append(((hx - 0.02, hy + 0.06, side), (hx - 0.06, hy + 0.17, side), 0.03, 0.015))
    for k in range(5):
        u = k / 4
        x, y = 0.30 + u * (hx - 0.36), 1.22 + u * (hy - 1.18)
        wave = 0.04 * math.sin(2 * math.pi * (t + k * 0.21))
        caps.append(((x, y, 0), (x - 0.16, y + 0.04 + wave, 0), 0.04, 0.015))
    return caps


def tail(t):
    sway = 0.07 * math.sin(2 * math.pi * (t + 0.3))
    points = [(-0.50, 1.12), (-0.68, 1.14 + sway * 0.4), (-0.86, 1.06 + sway),
              (-1.0, 0.94 + sway * 1.4)]
    radii = [0.075, 0.065, 0.045, 0.015]
    return [((a[0], a[1], 0), (b[0], b[1], 0), ra, rb)
            for a, b, ra, rb in zip(points, points[1:], radii, radii[1:])]


def horse(t):
    """Capsules (a, b, r0, r1) of the horse at gait phase t in [0, 1)."""
    nod = 0.06 * math.sin(2 * math.pi * t + 0.8)
    caps = [
        ((-0.26, 1.00, 0), (0.24, 0.99, 0), 0.20, 0.20),
        ((-0.34, 1.03, 0.07), (-0.34, 1.03, -0.07), 0.19, 0.19),
        ((0.33, 1.02, 0.05), (0.33, 1.02, -0.05), 0.18, 0.18),
        ((0.18, 1.12, 0), (0.30, 1.16, 0), 0.10, 0.10),
    ]
    caps += head_and_mane(t, 0.62 + nod * 0.3, 1.45 - nod)
    caps += tail(t)
    # Rotary gallop footfalls: left hind, right hind, right fore, left fore (the lead).
    caps += hind_leg((-0.36, 0.96), 0.15, t % 1)
    caps += hind_leg((-0.36, 0.96), -0.15, (t - 0.1) % 1)
    caps += front_leg((0.32, 0.92), -0.12, (t - 0.35) % 1)
    caps += front_leg((0.32, 0.92), 0.12, (t - 0.45) % 1)
    bob = 0.04 * math.sin(2 * math.pi * t)
    return [((a[0], a[1] + bob, a[2]), (b[0], b[1] + bob, b[2]), r0, r1)
            for a, b, r0, r1 in caps]


def lap_frame(i):
    """Screen-space capsules (ax, ay, bx, by, r0, r1) for frame i, starting on the near side."""
    theta = -math.pi / 2 + 2 * math.pi * i / LAP
    tx, tz = TRACK_RX * math.cos(theta), TRACK_RZ * math.sin(theta)
    yaw = math.atan2(-math.cos(theta), -math.sin(theta))
    scale = 1 - FAR_SHRINK * (tz + TRACK_RZ) / (2 * TRACK_RZ)

    def project(point):
        x, y, z = point
        sx = x * math.cos(yaw) + z * math.sin(yaw)
        depth = -x * math.sin(yaw) + z * math.cos(yaw)
        sy = (y + depth * math.sin(BODY_PITCH)) * scale + tz * math.sin(TRACK_PITCH)
        return sx * scale + tx, sy

    caps = []
    for a, b, r0, r1 in horse(((i + GAIT_SHIFT) % GAIT) / GAIT):
        (ax, ay), (bx, by) = project(a), project(b)
        caps.append((ax, ay, bx, by, r0 * scale, r1 * scale))
    return caps


def covers(caps, px, py):
    for ax, ay, bx, by, r0, r1 in caps:
        dx, dy = bx - ax, by - ay
        length2 = dx * dx + dy * dy
        h = 0.0 if length2 == 0 else ((px - ax) * dx + (py - ay) * dy) / length2
        h = max(0.0, min(1.0, h))
        if math.hypot(px - ax - dx * h, py - ay - dy * h) <= r0 + (r1 - r0) * h:
            return True
    return False


def raster(caps, middle):
    left, top = -COLS * CELL / 2, ROWS * CELL / 2 + middle
    offsets = [(s + 0.5) / SUPERSAMPLE for s in range(SUPERSAMPLE)]
    grid = []
    for row in range(ROWS):
        line = ""
        for col in range(COLS):
            hits = sum(
                covers(caps, left + (col + ox) * CELL, top - (row + oy) * CELL)
                for oy in offsets
                for ox in offsets
            )
            line += INK if hits / SUPERSAMPLE**2 >= 0.45 else "."
        grid.append(line)
    return grid


def speckle(x, y):
    """A fixed per-cell value in [0, 1): irregular, but the same every frame."""
    h = (x * 374761393 + y * 668265263) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return (h & 0xFFFF) / 0x10000


def textured(grid):
    """Drop a few interior dots, keeping the outline whole, for a halftone feel."""
    out = [list(row) for row in grid]
    for y in range(1, ROWS - 1):
        for x in range(1, COLS - 1):
            ring = [grid[y + dy][x + dx] for dy in (-1, 0, 1) for dx in (-1, 0, 1)]
            if all(key == INK for key in ring) and speckle(x, y) < TEXTURE_DROP:
                out[y][x] = "."
    return ["".join(row) for row in out]


def main():
    laps = [lap_frame(i) for i in range(LAP)]
    ys = [(min(ay, by) - max(r0, r1), max(ay, by) + max(r0, r1))
          for caps in laps for _, ay, _, by, r0, r1 in caps]
    middle = (min(low for low, _ in ys) + max(high for _, high in ys)) / 2
    palette = json.loads(PALETTE_SOURCE.read_text())["palette"]
    sprite = {
        "name": "horse-carousel",
        "width": COLS,
        "height": ROWS,
        "fps": FPS,
        "palette": palette,
        "frames": [textured(raster(caps, middle)) for caps in laps],
    }
    OUT.write_text(json.dumps(sprite, indent=2) + "\n")
    print(OUT.relative_to(ROOT))


if __name__ == "__main__":
    main()
