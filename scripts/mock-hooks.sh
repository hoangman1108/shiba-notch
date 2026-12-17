#!/usr/bin/env bash
# Usage: scripts/mock-hooks.sh single|queue|short|approval|diff|all
# Sends fake hook events to the running ShibaNotch so the "Finished" banner can be checked by eye.
set -euo pipefail

socket="$HOME/Library/Application Support/ShibaNotch/notch.sock"
# The app times turns itself, so mocks must really wait past its 20 s threshold.
turn_seconds=21

usage() {
	echo "usage: scripts/mock-hooks.sh single|queue|short|approval|diff|all" >&2
	exit 1
}

[[ $# -eq 1 ]] || usage
[[ -S "$socket" ]] || {
	echo "error: no socket at $socket; start ShibaNotch first" >&2
	exit 1
}

post() {
	curl --silent --fail --unix-socket "$socket" -H 'Content-Type: application/json' -H 'Expect:' \
		--data-binary "$2" --output /dev/null "http://localhost/$1"
}

event() {
	local name="$1" session="$2" extra="${3:-}"
	local fields="\"hook_event_name\":\"$name\",\"session_id\":\"$session\""
	post event "{$fields,\"cwd\":\"/tmp/$session\"$extra}"
}

prompt() { event UserPromptSubmit "$1" ',"prompt":"mock prompt"'; }
stop() { event Stop "$1" ",\"last_assistant_message\":\"$2\""; }
end() { event SessionEnd "$1"; }

wait_turn() {
	echo "waiting ${1}s for the mock turn to run…"
	sleep "$1"
}

single() {
	prompt mock-single
	wait_turn "$turn_seconds"
	echo "expect: Finished · mock-single, summary 'Fixed the hover race.', ~21s, Open"
	stop mock-single '## **Done**\n\nFixed the hover race. Then I ran all 321 tests.\n- more'
	sleep 8
	end mock-single
}

queue() {
	prompt mock-alpha
	prompt mock-beta
	prompt mock-gamma
	wait_turn "$turn_seconds"
	echo "expect: three finishes one second apart; banner ends on mock-gamma with +2"
	stop mock-alpha 'Alpha finished first.'
	sleep 1
	stop mock-beta 'Beta finished second.'
	sleep 1
	stop mock-gamma "$(printf 'word %.0s' {1..40})"
	echo "hover the banner now: it must stay until the pointer leaves"
	sleep 12
	end mock-alpha
	end mock-beta
	end mock-gamma
}

short() {
	prompt mock-short
	wait_turn 5
	echo "expect: NO banner (turn under 20 s)"
	stop mock-short 'Too quick to alert.'
	sleep 3
	end mock-short
}

approval() {
	prompt mock-done
	wait_turn "$turn_seconds"
	stop mock-done 'This banner should be replaced by an approval.'
	echo "expect: Finished · mock-done, then in 2 s an approval replaces it"
	sleep 2
	echo "answer the approval (Allow or Deny); it does nothing"
	post approval '{"hook_event_name":"PermissionRequest","session_id":"mock-approval",
"cwd":"/tmp/mock-approval","tool_name":"Bash","tool_input":{"command":"echo mock"}}' || true
	echo "expect: after answering, the notch collapses; mock-done does not come back"
	sleep 3
	end mock-done
	end mock-approval
}

# A real git repo in a temp folder: the prompt snapshots it, the "turn" edits three files.
diff() {
	local repo
	repo="$(mktemp -d)/mock-diff"
	mkdir -p "$repo"
	git -C "$repo" init -q -b main
	printf 'one\ntwo\nthree\n' >"$repo/a.txt"
	printf 'old\n' >"$repo/gone.txt"
	git -C "$repo" add -A
	git -C "$repo" -c user.email=mock@notch -c user.name=mock -c commit.gpgsign=false \
		commit -q -m root
	post event "{\"hook_event_name\":\"UserPromptSubmit\",\"session_id\":\"mock-diff\",
\"cwd\":\"$repo\",\"prompt\":\"mock prompt\"}"
	printf 'one\nTWO\nthree\nfour\n' >"$repo/a.txt"
	printf 'let x = 1\nlet y = 2\n' >"$repo/new.swift"
	rm "$repo/gone.txt"
	wait_turn "$turn_seconds"
	echo "expect: Finished · mock-diff with '3 files +4 −2' before the duration"
	post event "{\"hook_event_name\":\"Stop\",\"session_id\":\"mock-diff\",
\"cwd\":\"$repo\",\"last_assistant_message\":\"Edited three files.\"}"
	sleep 8
	end mock-diff
	trash "$(dirname "$repo")" 2>/dev/null || rm -r "$(dirname "$repo")"
}

case "$1" in
single) single ;;
queue) queue ;;
short) short ;;
approval) approval ;;
diff) diff ;;
all)
	single
	queue
	short
	approval
	diff
	;;
*) usage ;;
esac
