#!/usr/bin/env bash
# Usage: notch-hook.sh event|approval|question [codex]   (hook JSON on stdin)
# Claude Code hooks pass one word; Codex hooks add "codex" so the app marks the session.
set -euo pipefail

socket="$HOME/Library/Application Support/ShibaNotch/notch.sock"

usage() {
  echo "usage: notch-hook.sh event|approval|question [codex]" >&2
  # Not 2: Claude Code treats exit 2 from PreToolUse/PermissionRequest as "block the tool".
  exit 1
}

[[ $# -eq 1 || ($# -eq 2 && "$2" == "codex") ]] || usage
agent="${2:-claude}"
# A Codex started from inside a Claude Code session inherits that session's variables; they
# would point the notch's Open and Reply at the Claude session instead.
if [[ "$agent" == "codex" ]]; then
  unset CLAUDE_CODE_HOST_SESSION_ID CLAUDE_CODE_ENTRYPOINT CLAUDE_CODE_MESSAGING_SOCKET
fi

# Expect: is emptied because curl would otherwise wait for a "100 Continue" on large bodies.
post() {
  curl --silent --unix-socket "$socket" -H 'Content-Type: application/json' -H 'Expect:' \
    -H "X-Shiba-Agent: $agent" --data-binary @- "$@"
}

# Hook stdin only carries the CLI session id; these env vars tell the app where the session runs.
# jq first, python3 second; without either (or on a non-object payload) the raw payload is sent.
add_focus() {
  if command -v jq >/dev/null 2>&1; then
    printf '%s' "$1" | jq -c \
      --arg host_session_id "${CLAUDE_CODE_HOST_SESSION_ID:-}" \
      --arg entrypoint "${CLAUDE_CODE_ENTRYPOINT:-}" \
      --arg term_program "${TERM_PROGRAM:-}" \
      --arg app_bundle_id "${__CFBundleIdentifier:-}" \
      --arg tmux_pane "${TMUX_PANE:-}" \
      --arg messaging_socket "${CLAUDE_CODE_MESSAGING_SOCKET:-}" \
      '. + {focus: ($ARGS.named | with_entries(select(.value != "")))}'
  elif command -v python3 >/dev/null 2>&1; then
    printf '%s' "$1" | python3 -I -c '
import json, os, sys
payload = json.load(sys.stdin)
names = {"host_session_id": "CLAUDE_CODE_HOST_SESSION_ID", "entrypoint": "CLAUDE_CODE_ENTRYPOINT",
         "term_program": "TERM_PROGRAM", "app_bundle_id": "__CFBundleIdentifier",
         "tmux_pane": "TMUX_PANE",
         "messaging_socket": "CLAUDE_CODE_MESSAGING_SOCKET"}
payload["focus"] = {key: os.environ[var] for key, var in names.items() if os.environ.get(var)}
json.dump(payload, sys.stdout, separators=(",", ":"))
'
  else
    return 1
  fi
}

payload=$(cat)
body=$(add_focus "$payload" 2>/dev/null) || body="$payload"

case "$1" in
event)
  # Status updates are best effort: a missing app must never slow down or fail the session.
  printf '%s' "$body" | post --max-time 1 --output /dev/null http://localhost/event \
    >/dev/null 2>&1 || true
  ;;
approval | question)
  # Any failure prints {} so Claude Code falls back to its own prompt.
  response=$(printf '%s' "$body" | post --max-time 120 --write-out '\n%{http_code}' \
    "http://localhost/$1" 2>/dev/null) || response=""
  status="${response##*$'\n'}"
  reply="${response%$'\n'*}"
  if [[ "$response" == *$'\n'* && "$status" == "200" && -n "$reply" ]]; then
    printf '%s\n' "$reply"
  else
    printf '{}\n'
  fi
  ;;
*)
  usage
  ;;
esac
exit 0
