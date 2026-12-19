#!/usr/bin/env bash
# Usage: scripts/make-dmg.sh
# Builds ShibaNotch and packs it into build/ShibaNotch.dmg, to send to people without the repo.
# The app is not notarized, so a downloaded copy needs Open Anyway once (README.md > Install).
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dmg="$root/build/ShibaNotch.dmg"

command -v uv >/dev/null || {
	echo "error: uv is needed to lay out the disk image (brew install uv)" >&2
	exit 1
}

"$root/scripts/bundle-app.sh"

if [[ -e "$dmg" ]]; then
	trash "$dmg"
fi
uvx --from dmgbuild==2.0.0 --with ds-store==1.3.4 --with mac-alias==2.2.4 dmgbuild \
	-s "$root/scripts/dmg-settings.py" -D root="$root" \
	ShibaNotch "$dmg"

mount="$(mktemp -d)"
trap 'hdiutil detach -quiet "$mount" || true; rmdir "$mount"' EXIT
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mount" "$dmg"
# A copy whose signature broke opens as "damaged", with no Open Anyway to click.
codesign --verify --deep --strict "$mount/ShibaNotch.app"

echo "Built $dmg for $(lipo -archs "$mount/ShibaNotch.app/Contents/MacOS/ShibaNotch") Macs"
