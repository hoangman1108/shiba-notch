#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
app="$root/build/ShibaNotch.app"
scratch="${SCRATCH_PATH:-$root/.build}"

cd "$root"
swift build -c release --scratch-path "$scratch"
bin_dir="$(swift build -c release --scratch-path "$scratch" --show-bin-path)"
binary="$bin_dir/ShibaNotch"
if [[ ! -x "$binary" ]]; then
	echo "error: release binary not found at $binary" >&2
	exit 1
fi

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/ShibaNotch"
# Settings > Agents > Connect points Claude Code's hooks at this copy, so they keep working
# when the repo moves.
install -m 755 "$root/hooks/notch-hook.sh" "$app/Contents/Resources/notch-hook.sh"
# scripts/gen-icon.py renders this from design/logo/shiba-mark.json.
install -m 644 "$root/design/logo/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
# Settings > What's new shows these under its entries (NotchCore/Changelog.swift).
mkdir -p "$app/Contents/Resources/WhatsNew"
install -m 644 "$root"/docs/images/{panel,banner}-*.png "$app/Contents/Resources/WhatsNew/"

cat >"$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key>
	<string>ShibaNotch</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIdentifier</key>
	<string>dev.shiba.notch</string>
	<key>CFBundleName</key>
	<string>ShibaNotch</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>0.1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSMinimumSystemVersion</key>
	<string>26.0</string>
	<key>LSUIElement</key>
	<true/>
</dict>
</plist>
PLIST

plutil -lint "$app/Contents/Info.plist"
# A stable identity keeps the designated requirement fixed across rebuilds, so TCC grants and
# the login item survive. -v is left off: a self-signed cert counts as untrusted but still signs.
identity="${SIGN_IDENTITY:-ShibaNotch Local}"
identities="$(security find-identity -p codesigning 2>/dev/null || true)"
if grep -qF "\"$identity\"" <<<"$identities"; then
	codesign --force --sign "$identity" "$app"
	echo "Signed with \"$identity\""
else
	codesign --force --sign - "$app"
	echo "warning: no \"$identity\" signing identity; signed ad hoc." >&2
	echo "warning: macOS may forget permissions and Open at login after each rebuild." >&2
	echo "warning: README.md > Stable code signing shows how to create one." >&2
fi
codesign --verify --strict "$app"
echo "Built $app"
