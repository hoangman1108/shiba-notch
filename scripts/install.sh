#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bundle_id="dev.shiba.notch"
built="$root/build/ShibaNotch.app"
apps_dir="${INSTALL_DIR:-$HOME/Applications}"
target="$apps_dir/ShibaNotch.app"

is_running() {
	pgrep -x ShibaNotch >/dev/null
}

wait_for_exit() {
	local tries=$1
	while ((tries > 0)); do
		is_running || return 0
		sleep 0.25
		tries=$((tries - 1))
	done
	return 1
}

# Quit lets the app cancel waiting approvals and remove its socket; pkill skips both.
quit_running() {
	is_running || return 0
	echo "Quitting running ShibaNotch (pids: $(pgrep -x ShibaNotch | xargs))"
	# The is-running guard matters: a bare `tell application id` launches the app if it is not open.
	osascript -e "if application id \"$bundle_id\" is running then" \
		-e "tell application id \"$bundle_id\" to quit" -e "end if" >/dev/null 2>&1 || true
	wait_for_exit 40 && return 0
	echo "warning: ShibaNotch did not quit within 10 s; sending SIGTERM" >&2
	pkill -x ShibaNotch || true
	wait_for_exit 20 && return 0
	echo "error: ShibaNotch is still running; quit it from the paw menu and rerun" >&2
	exit 1
}

"$root/scripts/bundle-app.sh"

quit_running

mkdir -p "$apps_dir"
if [[ -e "$target" ]]; then
	trash "$target"
fi
ditto "$built" "$target"

open "$target"

commit="$(git -C "$root" describe --always --dirty)"
branch="$(git -C "$root" rev-parse --abbrev-ref HEAD)"
echo "Installed $target"
echo "From $root at $commit ($branch)"
