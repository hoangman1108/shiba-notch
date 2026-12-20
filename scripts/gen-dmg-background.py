# /// script
# requires-python = ">=3.13"
# dependencies = ["pillow==13.0.0"]
# ///
"""Draw the DMG window's background to design/dmg/background.png and background@2x.png.

Usage: uv run scripts/gen-dmg-background.py

Finder draws the two icons and their names on top, at the places scripts/dmg-settings.py gives
them. The text uses the system font, so run this on a Mac.
"""

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SPRITES = ROOT / "design" / "sprites"
OUT = ROOT / "design" / "dmg"
FONT = "/System/Library/Fonts/SFNS.ttf"
SIZE = (680, 452)

SKY = "#d9effb"
GRASS = "#8cc152"
ARROW = "#3f6b2a"
INK = "#1c3110"
GROUND_TOP = 316

# x, y, width, height in points.
CLOUDS = [(40, 40, 72, 16), (56, 24, 32, 16), (560, 56, 80, 16), (584, 40, 40, 16)]
# x, top of each 8 pt blade.
BLADES = [
    (16, 300), (24, 308), (48, 308), (88, 300), (96, 292), (104, 308), (264, 308), (272, 300),
    (336, 308), (392, 300), (400, 308), (424, 308), (592, 300), (600, 292), (608, 308),
    (640, 308), (656, 300),
]  # fmt: skip
# The arrow in 8 pt cells from ARROW_ORIGIN.
ARROW_ORIGIN = (272, 128)
ARROW_CELLS = [
    (0, 2, 2, 1), (3, 2, 2, 1), (6, 2, 2, 1), (9, 2, 2, 1), (12, 2, 4, 1), (14, 1, 1, 3),
    (13, 0, 1, 1), (13, 4, 1, 1),
]  # fmt: skip
# Everyone stands on the grass; the runners face right, toward Applications.
# sprite, frame, x, points per pixel, mirrored, empty rows under its feet.
CAST = [
    ("otter-sleep", 0, 28, 4, False, 0),
    ("shiba-horn", 0, 112, 4, False, 1),
    ("rabbit-run", 0, 232, 4, False, 2),
    ("dachshund-run", 1, 318, 4, True, 0),
    ("shiba-run", 0, 420, 4, False, 2),
    ("cat-plead", 0, 506, 4, False, 1),
    ("lily-bloom", 0, 584, 3, False, 0),
]

TITLE = "Drag ShibaNotch to Applications"
HELP = "First open blocked? System Settings › Privacy & Security › Open Anyway"


def font(size, weight):
    face = ImageFont.truetype(FONT, size)
    face.set_variation_by_name(weight)
    return face


def render(scale):
    image = Image.new("RGB", (SIZE[0] * scale, SIZE[1] * scale), SKY)
    draw = ImageDraw.Draw(image)

    def box(x, y, width, height, color):
        draw.rectangle(
            [x * scale, y * scale, (x + width) * scale - 1, (y + height) * scale - 1], fill=color
        )

    for cloud in CLOUDS:
        box(*cloud, "#ffffff")
    for x, top in BLADES:
        box(x, top, 8, GROUND_TOP - top, GRASS)
    box(0, GROUND_TOP, SIZE[0], SIZE[1] - GROUND_TOP, GRASS)
    for x, y, width, height in ARROW_CELLS:
        box(ARROW_ORIGIN[0] + x * 8, ARROW_ORIGIN[1] + y * 8, width * 8, height * 8, ARROW)

    for name, frame, left, size, mirrored, empty_rows in CAST:
        sprite = json.loads((SPRITES / f"{name}.json").read_text())
        top = GROUND_TOP - (sprite["height"] - empty_rows) * size
        for row, cells in enumerate(sprite["frames"][frame]):
            for column, key in enumerate(reversed(cells) if mirrored else cells):
                if color := sprite["palette"][key]:
                    box(left + column * size, top + row * size, size, size, color)

    middle = SIZE[0] * scale / 2
    draw.text((middle, 353 * scale), TITLE, INK, font(24 * scale, "Bold"), anchor="mm")
    draw.text((middle, 383 * scale), HELP, INK, font(13 * scale, "Regular"), anchor="mm")
    return image


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for scale, name in ((1, "background.png"), (2, "background@2x.png")):
        path = OUT / name
        render(scale).save(path, dpi=(72 * scale, 72 * scale), optimize=True)
        print(f"Wrote {path}")


if __name__ == "__main__":
    main()
