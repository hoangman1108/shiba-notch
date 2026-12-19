#!/usr/bin/env bash
# Usage: scripts/perf-replay-hooks.sh
# Prints one JSON object with the CPU a fixed burst of hook events costs the app and the git
# processes it starts, with the notch closed and with the panel open. Three sessions run four
# turns of 11 tool calls each (the mix of real transcripts of this repo), each in its own clone
# of one fixed commit, with a 5 MB transcript that gets its title after the first turn.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture_commit=2af54ab
sessions=(one two three)
turns=4
tools=11
build=(swift build -c release -Xswiftc -DDEBUG --disable-sandbox
	--scratch-path "$root/.build-perf" --product ShibaNotch)

cd "$root"
"${build[@]}" >&2
# Under another name, since a ShibaNotch launched meanwhile quits older processes of that name.
built="$("${build[@]}" --show-bin-path)/ShibaNotch"
binary="${built}Replay-$$"
cp -f "$built" "$binary"
work="$(mktemp -d "${TMPDIR:-/tmp}/notch-replay.XXXXXX")"
app=""
results=""

cleanup() {
	if [[ -n "$app" ]]; then kill -KILL "$app" 2>/dev/null || true; fi
	find "$work" "$binary" -delete
	if [[ -n "$results" ]]; then find "$results" -delete; fi
}
trap cleanup EXIT

# git hashes files again while they are as new as the index, which a long-lived checkout's
# files are not.
settle_index() {
	(cd "$1" && git ls-files -z | xargs -0 touch -h -t 202601010000)
	git -C "$1" update-index -q --refresh
}

write_transcript() {
	awk 'BEGIN {
		for (i = 0; i < 2400; i++) {
			printf "{\"type\":\"assistant\",\"uuid\":\"%d\",\"message\":{\"content\":\"", i
			for (j = 0; j < 40; j++) printf "some words of a longer answer %04d %02d, also code; ", i, j
			print "\"}}"
		}
	}' >"$1"
}

post() {
	curl --silent --fail --max-time 10 --unix-socket "$work/hook.sock" \
		-H 'Content-Type: application/json' -H 'Expect:' --data-binary @- \
		--output /dev/null --write-out '%{time_total}\n' http://localhost/event ||
		{
			echo "perf-replay-hooks: $1 got no answer (curl exit $?)" >&2
			return 1
		}
}

event() {
	local name="$1" session="$2" extra="$3"
	jq -nc --arg name "$name" --arg session "$session" --arg cwd "$work/$session" \
		--arg transcript "$work/$session.jsonl" --argjson extra "$extra" \
		'{hook_event_name: $name, session_id: $session, cwd: $cwd,
			transcript_path: $transcript} + $extra' | post "$name of $session"
}

turn() {
	local number="$1" session tool
	for session in "${sessions[@]}"; do
		event UserPromptSubmit "$session" '{"prompt":"Fix the hover race"}' >>"$work/prompts"
	done
	for ((tool = 0; tool < tools; tool++)); do
		for session in "${sessions[@]}"; do
			event PreToolUse "$session" "$(jq -nc --arg path "$work/$session/README.md" \
				--arg text "$(printf 'line %.0s' {1..50})" \
				'{tool_name: "Edit", tool_input: {file_path: $path, old_string: $text}}')" \
				>>"$work/tools"
		done
		sleep 0.05
	done
	for session in "${sessions[@]}"; do
		echo "turn $number" >>"$work/$session/README.md"
		event Stop "$session" '{"last_assistant_message":"Fixed the hover race."}' >>"$work/stops"
	done
	sleep 1.5
}

median_ms() { sort -n "$1" | awk '{v[NR] = $1} END {print v[int((NR + 1) / 2)] * 1000}'; }

replay() {
	local mode="$1" session number
	for session in "${sessions[@]}"; do
		git clone --quiet "$root" "$work/$session" 2>/dev/null
		git -C "$work/$session" checkout --quiet -B replay "$fixture_commit"
		settle_index "$work/$session"
		write_transcript "$work/$session.jsonl"
	done
	"$binary" --perf-replay "$mode" "$work/hook.sock" >"$work/out" &
	app=$!
	until grep -q ready "$work/out"; do
		kill -0 "$app" || return 1
		sleep 0.2
	done
	for ((number = 1; number <= turns; number++)); do
		turn "$number"
		if ((number == 1)); then
			for session in "${sessions[@]}"; do
				echo '{"type":"ai-title","aiTitle":"Fix the hover race"}' >>"$work/$session.jsonl"
			done
		fi
	done
	kill -TERM "$app"
	wait "$app"
	app=""
	tail -1 "$work/out" | jq --arg mode "$mode" --argjson prompt "$(median_ms "$work/prompts")" \
		--argjson tool "$(median_ms "$work/tools")" \
		'. + {prompt_hook_ms: $prompt, tool_hook_ms: $tool}
			| with_entries(.key = "\($mode)_\(.key)")'
	find "$work" -mindepth 1 -delete
}

# Not in a pipeline, whose subshell would leave the app running after a failure.
results="$(mktemp "${TMPDIR:-/tmp}/notch-replay-results.XXXXXX")"
replay closed >"$results"
replay open >>"$results"
jq -s 'add' "$results"
