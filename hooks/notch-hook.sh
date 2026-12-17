#!/usr/bin/env bash
# Usage: notch-hook.sh event|approval   (Claude Code hook JSON on stdin)
set -euo pipefail

socket="$HOME/Library/Application Support/ShibaNotch/notch.sock"

usage() {
  echo "usage: notch-hook.sh event|approval" >&2
  # Not 2: Claude Code treats exit 2 from PreToolUse/PermissionRequest as "block the tool".
  exit 1
}

[[ $# -eq 1 ]] || usage

# Expect: is emptied because curl would otherwise wait for a "100 Continue" on large bodies.
post() {
  curl --silent --unix-socket "$socket" -H 'Content-Type: application/json' -H 'Expect:' \
    --data-binary @- "$@"
}

case "$1" in
event)
  # Status updates are best effort: a missing app must never slow down or fail the session.
  post --max-time 1 --output /dev/null http://localhost/event >/dev/null 2>&1 || true
  ;;
approval)
  # Any failure prints {} so Claude Code falls back to its own terminal prompt.
  response=$(post --max-time 120 --write-out '\n%{http_code}' \
    http://localhost/approval 2>/dev/null) || response=""
  status="${response##*$'\n'}"
  body="${response%$'\n'*}"
  if [[ "$response" == *$'\n'* && "$status" == "200" && -n "$body" ]]; then
    printf '%s\n' "$body"
  else
    printf '{}\n'
  fi
  ;;
*)
  usage
  ;;
esac
exit 0
