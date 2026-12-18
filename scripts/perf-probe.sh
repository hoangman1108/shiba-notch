#!/usr/bin/env bash
# Usage: scripts/perf-probe.sh [seconds per scene]
# Prints one JSON object with the CPU, instructions, wakeups and memory the open panel, the open
# PRs tab, the collapsed notch and both banners cost. Release-optimized, with the staged DEBUG
# fixtures compiled in.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
seconds="${1:-10}"
build=(swift build -c release -Xswiftc -DDEBUG --disable-sandbox
	--scratch-path "$root/.build-perf" --product ShibaNotch)

cd "$root"
"${build[@]}" >&2
binary="$("${build[@]}" --show-bin-path)/ShibaNotch"

probe() {
	"$binary" --perf-probe "$1" "$seconds" | jq --arg name "$2" 'with_entries(.key = "\($name)_\(.key)")'
}

{
	probe panel-agents agents
	probe panel-prs prs
	probe notch-wings collapsed
	probe banner-approval approval
	probe banner-finished finished
} | jq -s 'add | . + {all_visible: ([to_entries[] | select(.key | endswith("_window_visible")) | .value] | all)}'
