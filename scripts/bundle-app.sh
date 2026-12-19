#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
app="$root/build/ShibaNotch.app"
scratch="${SCRATCH_PATH:-$root/.build}"
# The one place the version is set. Sparkle offers a release only when this number went up.
version="$(<"$root/VERSION")"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
	echo "error: VERSION must hold a number like 1.2.3, not \"$version\"" >&2
	exit 1
fi
# The public half of the key scripts/release.sh signs updates with (README.md > Release).
update_key="xx7aYwKhkcUjJKxETT9vXZquDUizNGZe2dcA9hBagV4="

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
mkdir -p "$app/Contents/Frameworks"
rsync -a --delete "$bin_dir/Sparkle.framework" "$app/Contents/Frameworks/"
# Settings > Agents > Connect points Claude Code's hooks at this copy, so they keep working
# when the repo moves.
install -m 755 "$root/hooks/notch-hook.sh" "$app/Contents/Resources/notch-hook.sh"
# scripts/gen-icon.py renders this from design/logo/shiba-mark.json.
install -m 644 "$root/design/logo/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
# Settings > What's new shows these under its entries (NotchCore/Changelog.swift).
mkdir -p "$app/Contents/Resources/WhatsNew"
install -m 644 "$root"/docs/images/{panel,banner}-*.png "$app/Contents/Resources/WhatsNew/"

cat >"$app/Contents/Info.plist" <<PLIST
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
	<string>$version</string>
	<key>CFBundleVersion</key>
	<string>$version</string>
	<key>LSMinimumSystemVersion</key>
	<string>26.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>SUAllowsAutomaticUpdates</key>
	<false/>
	<key>SUEnableAutomaticChecks</key>
	<true/>
	<key>SUFeedURL</key>
	<string>https://github.com/thuhoangle/shiba-notch/releases/latest/download/appcast.xml</string>
	<key>SUPublicEDKey</key>
	<string>$update_key</string>
</dict>
</plist>
PLIST

plutil -lint "$app/Contents/Info.plist"
# A stable identity keeps the designated requirement fixed across rebuilds, so TCC grants and
# the login item survive. -v is left off: a self-signed cert counts as untrusted but still signs.
sparkle="$app/Contents/Frameworks/Sparkle.framework"
# Inside out: signing a bundle seals the code in it, so whatever it holds has to be signed first.
sign() {
	local code
	for code in "$sparkle/Versions/B/XPCServices/"*.xpc "$sparkle/Versions/B/Autoupdate" \
		"$sparkle/Versions/B/Updater.app" "$sparkle" "$app"; do
		codesign --force --sign "$1" "$code"
	done
}
identity="${SIGN_IDENTITY:-ShibaNotch Local}"
identities="$(security find-identity -p codesigning 2>/dev/null || true)"
if grep -qF "\"$identity\"" <<<"$identities"; then
	sign "$identity"
	echo "Signed with \"$identity\""
else
	sign -
	echo "warning: no \"$identity\" signing identity; signed ad hoc." >&2
	echo "warning: macOS may forget permissions and Open at login after each rebuild." >&2
	echo "warning: README.md > Stable code signing shows how to create one." >&2
fi
codesign --verify --deep --strict "$app"
echo "Built $app"
