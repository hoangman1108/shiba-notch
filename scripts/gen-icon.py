# /// script
# requires-python = ">=3.13"
# dependencies = ["pillow==13.0.0"]
# ///
"""Render the app icon from design/logo/shiba-mark.json to design/logo/AppIcon.icns.

Usage: uv run scripts/gen-icon.py

The mark is a grid of "#" (black) and "." (white) cells, drawn as black dots on a
white squircle on the macOS icon grid (an 824 px shape centred in 1024). Every size is rendered
from the grid at 4x and downsampled, so small sizes stay sharp instead of being shrunk from 1024.
"""

import json
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
MARK = ROOT / "design" / "logo" / "shiba-mark.json"
OUT = ROOT / "design" / "logo" / "AppIcon.icns"
SUPERSAMPLE = 4
SHAPE = 824 / 1024
MARK_HEIGHT = 0.62
# Exponent of the superellipse that stands in for Apple's continuous-corner icon shape.
SQUIRCLE_EXPONENT = 5.0
# Dot diameter as a share of a cell, the same as the dots avatar style in PixelSpriteView.
DOT = 2 / 3


def squircle_mask(side):
    mask = Image.new("L", (side, side), 0)
    pixels = mask.load()
    half = side / 2
    for y in range(side):
        dy = abs((y + 0.5 - half) / half) ** SQUIRCLE_EXPONENT
        if dy >= 1:
            continue
        reach = (1 - dy) ** (1 / SQUIRCLE_EXPONENT) * half
        for x in range(int(half - reach), int(half + reach)):
            pixels[x, y] = 255
    return mask


def render(grid, size):
    canvas = size * SUPERSAMPLE
    shape = round(canvas * SHAPE)
    tile = Image.new("L", (shape, shape), 255)
    draw = ImageDraw.Draw(tile)
    rows, cols = len(grid), len(grid[0])
    pitch = shape * MARK_HEIGHT / rows
    left = (shape - cols * pitch) / 2
    top = (shape - rows * pitch) / 2
    inset = pitch * (1 - DOT) / 2
    for r, line in enumerate(grid):
        for c, cell in enumerate(line):
            if cell == "#":
                x, y = left + c * pitch, top + r * pitch
                draw.ellipse([x + inset, y + inset, x + pitch - inset, y + pitch - inset], fill=0)
    icon = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    offset = (canvas - shape) // 2
    icon.paste(tile.convert("RGBA"), (offset, offset), squircle_mask(shape))
    return icon.resize((size, size), Image.LANCZOS)


def main():
    grid = json.loads(MARK.read_text())
    if any(len(row) != len(grid[0]) or set(row) - {"#", "."} for row in grid):
        sys.exit(f"{MARK}: rows must be equal width and use only '#' and '.'")
    with tempfile.TemporaryDirectory() as scratch:
        iconset = Path(scratch) / "AppIcon.iconset"
        iconset.mkdir()
        for base in (16, 32, 128, 256, 512):
            render(grid, base).save(iconset / f"icon_{base}x{base}.png")
            render(grid, base * 2).save(iconset / f"icon_{base}x{base}@2x.png")
        subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o", str(OUT)], check=True)
    print(f"Wrote {OUT}")


if __name__ == "__main__":
    main()
