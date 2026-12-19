#!/usr/bin/env bash
# Usage: scripts/readme-shots.sh
# Renders the README images into docs/images from the real panel views fed made-up acme/*
# sessions (Sources/ShibaNotch/StagedFixtures.swift). Leaves a running ShibaNotch alone.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/docs/images"
work="$(mktemp -d)"
trap 'trash "$work"' EXIT

command -v ffmpeg >/dev/null || {
	echo "error: ffmpeg is needed to build the sprite GIFs (brew install ffmpeg)" >&2
	exit 1
}

cd "$root"
swift build --product ShibaNotch
"$(swift build --show-bin-path)/ShibaNotch" --readme-shots "$work" -AppleLocale en_US

mkdir -p "$out"
cp "$work"/*.png "$out/"

for sprite in "$work"/sprite-frames/*/; do
	name="$(basename "$sprite")"
	count="$(find "$sprite" -name '*.png' | wc -l | tr -d ' ')"
	if [[ "$count" -eq 1 ]]; then
		cp "$sprite/000.png" "$out/sprite-$name.png"
		continue
	fi
	ffmpeg -loglevel error -y -framerate "$(cat "$sprite/fps")" -i "$sprite/%03d.png" \
		-filter_complex "split[a][b];[a]palettegen=reserve_transparent=1[p];[b][p]paletteuse=alpha_threshold=128" \
		-loop 0 "$out/sprite-$name.gif"
done

echo "wrote $(find "$out" -type f | wc -l | tr -d ' ') files to $out"
