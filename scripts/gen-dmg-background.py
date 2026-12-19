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
DOG = ROOT / "design" / "sprites" / "dachshund-run.json"
OUT = ROOT / "design" / "dmg"
FONT = "/System/Library/Fonts/SFNS.ttf"
SIZE = (680, 452)

SKY = "#d9effb"
GRASS = "#8cc152"
ARROW = "#3f6b2a"
INK = "#1c3110"
GROUND_TOP = 290

# x, y, width, height in points.
CLOUDS = [(40, 40, 72, 16), (56, 24, 32, 16), (560, 56, 80, 16), (584, 40, 40, 16)]
# x, top of each 8 pt blade.
BLADES = [
    (16, 274), (24, 282), (48, 282), (88, 274), (96, 266), (104, 282), (264, 282), (272, 274),
    (336, 282), (392, 274), (400, 282), (424, 282), (592, 274), (600, 266), (608, 282),
    (640, 282), (656, 274),
]  # fmt: skip
# The arrow in 8 pt cells from ARROW_ORIGIN.
ARROW_ORIGIN = (272, 128)
ARROW_CELLS = [
    (0, 2, 2, 1), (3, 2, 2, 1), (6, 2, 2, 1), (9, 2, 2, 1), (12, 2, 4, 1), (14, 1, 1, 3),
    (13, 0, 1, 1), (13, 4, 1, 1),
]  # fmt: skip
DOG_ORIGIN = (272, 230)
DOG_PIXEL = 6
DOG_FRAME = 1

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

    sprite = json.loads(DOG.read_text())
    for row, cells in enumerate(sprite["frames"][DOG_FRAME]):
        # The sprite faces left; reversed, it runs toward Applications.
        for column, key in enumerate(reversed(cells)):
            if color := sprite["palette"][key]:
                x = DOG_ORIGIN[0] + column * DOG_PIXEL
                box(x, DOG_ORIGIN[1] + row * DOG_PIXEL, DOG_PIXEL, DOG_PIXEL, color)

    middle = SIZE[0] * scale / 2
    draw.text((middle, 327 * scale), TITLE, INK, font(24 * scale, "Bold"), anchor="mm")
    draw.text((middle, 357 * scale), HELP, INK, font(13 * scale, "Regular"), anchor="mm")
    return image


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for scale, name in ((1, "background.png"), (2, "background@2x.png")):
        path = OUT / name
        render(scale).save(path, dpi=(72 * scale, 72 * scale), optimize=True)
        print(f"Wrote {path}")


if __name__ == "__main__":
    main()
