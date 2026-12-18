#!/usr/bin/env bash
# Usage: scripts/perf-probe-sim.sh [seconds per scene]
# Prints one JSON object with what the Simulator tab's live mirror costs this process, on the
# booted simulator whose window is on screen: once with the device screen still, once while it
# flips between light and dark every second. Needs a booted simulator with its Simulator
# window visible, and Screen Recording for the app that runs this script.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
seconds="${1:-20}"
build=(swift build -c release -Xswiftc -DDEBUG --disable-sandbox
	--scratch-path "$root/.build-perf" --product ShibaNotch)

cd "$root"
"${build[@]}" >&2
binary="$("${build[@]}" --show-bin-path)/ShibaNotch"

udid="$(xcrun simctl list devices booted -j | jq -r '[.devices[][] | select(.state == "Booted")][0].udid // empty')"
if [[ -z "$udid" ]]; then
	echo "perf-probe-sim: no booted simulator" >&2
	exit 1
fi
appearance="$(xcrun simctl ui "$udid" appearance)"
trap 'xcrun simctl ui "$udid" appearance "$appearance"' EXIT

flip() {
	sleep 4
	local end=$((SECONDS + seconds))
	while ((SECONDS < end)); do
		xcrun simctl ui "$udid" appearance dark
		sleep 1
		xcrun simctl ui "$udid" appearance light
		sleep 1
	done
}

probe() {
	"$binary" --perf-probe panel-simulator-live "$seconds" |
		jq -s --arg name "$1" 'add | with_entries(.key = "\($name)_\(.key)")'
}

{
	probe still
	flip &
	flipper=$!
	trap 'kill "$flipper" 2>/dev/null || true' EXIT
	probe changing
	wait "$flipper"
} | jq -s 'add'
