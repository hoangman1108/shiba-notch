#!/usr/bin/env python3
"""Render pixel sprite JSON files to PNG previews on black, with no third-party packages.

Usage: render-sprites.py design/sprites/*.json

Sprite file format:
    {"name": "rabbit-run", "size": 16, "fps": 8,
     "palette": {".": null, "o": "#3b2a1a", ...},
     "frames": [["................", ... 16 rows], ...]}

Writes design/sprites/preview/<name>.png: every frame side by side at 8x, then the first frame
at 2x (the real 28pt@2x avatar is 56px, so 16px art at about 3.5x), all on pure black.
"""

import json
import struct
import sys
import zlib
from pathlib import Path

BIG = 8
SMALL = 2
GAP = 8
BLACK = (0, 0, 0)


def parse_color(value):
    if value is None:
        return None
    value = value.lstrip("#")
    if len(value) != 6:
        raise ValueError(f"color must be #rrggbb, got #{value}")
    return tuple(int(value[i : i + 2], 16) for i in (0, 2, 4))


def load(path):
    sprite = json.loads(Path(path).read_text())
    size = sprite["size"]
    palette = {key: parse_color(value) for key, value in sprite["palette"].items()}
    for index, frame in enumerate(sprite["frames"]):
        if len(frame) != size:
            raise ValueError(f"{path}: frame {index} has {len(frame)} rows, expected {size}")
        for row_index, row in enumerate(frame):
            if len(row) != size:
                raise ValueError(
                    f"{path}: frame {index} row {row_index} has {len(row)} cols, expected {size}"
                )
            unknown = set(row) - set(palette)
            if unknown:
                raise ValueError(f"{path}: frame {index} row {row_index} unknown keys {unknown}")
    return sprite, palette


def write_png(path, width, height, pixels):
    raw = b"".join(
        b"\x00" + bytes(channel for pixel in pixels[y] for channel in pixel) for y in range(height)
    )

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    Path(path).write_bytes(png)


def render(path, out_dir):
    sprite, palette = load(path)
    size, frames = sprite["size"], sprite["frames"]
    width = GAP + len(frames) * (size * BIG + GAP) + size * SMALL + GAP
    height = GAP * 2 + size * BIG
    canvas = [[BLACK] * width for _ in range(height)]

    def blit(frame, left, top, scale):
        for y, row in enumerate(frame):
            for x, key in enumerate(row):
                color = palette[key]
                if color is None:
                    continue
                for dy in range(scale):
                    for dx in range(scale):
                        canvas[top + y * scale + dy][left + x * scale + dx] = color

    for index, frame in enumerate(frames):
        blit(frame, GAP + index * (size * BIG + GAP), GAP, BIG)
    blit(frames[0], GAP + len(frames) * (size * BIG + GAP), GAP, SMALL)
    out = out_dir / f"{sprite['name']}.png"
    write_png(out, width, height, canvas)
    return out


def main():
    if len(sys.argv) < 2:
        sys.exit("usage: render-sprites.py <sprite.json> [...]")
    for arg in sys.argv[1:]:
        out_dir = Path(arg).parent / "preview"
        out_dir.mkdir(exist_ok=True)
        print(render(arg, out_dir))


if __name__ == "__main__":
    main()
