#!/usr/bin/env bash
# Usage: scripts/release.sh             build the signed disk image and its update feed
#        scripts/release.sh --publish   then ask, and publish them as a GitHub Release
# The version comes from the VERSION file. Installed copies offer a release once it is published.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="thuhoangle/shiba-notch"
out="$root/build/release"
identity="${SIGN_IDENTITY:-ShibaNotch Local}"
version="$(<"$root/VERSION")"
tag="v$version"
commit="$(git -C "$root" rev-parse HEAD)"

fail() {
	echo "error: $1" >&2
	exit 1
}

case "${1:-}" in
"") publish=false ;;
--publish) publish=true ;;
*) fail "unknown option $1; use --publish or nothing" ;;
esac

check_publishable() {
	command -v gh >/dev/null || fail "gh is needed to publish (brew install gh)"
	[[ -z "$(git -C "$root" status --porcelain)" ]] || fail "commit or drop local changes first"
	git -C "$root" fetch --quiet --tags origin master
	[[ "$commit" == "$(git -C "$root" rev-parse FETCH_HEAD)" ]] ||
		fail "publish from the latest master, so the release matches what is merged"
	local newest
	newest="$({
		git -C "$root" tag --list 'v[0-9]*'
		echo "$tag"
	} | sort -V | tail -1)"
	[[ -z "$(git -C "$root" tag --list "$tag")" && "$newest" == "$tag" ]] ||
		fail "VERSION is $version, but $newest is already out; raise VERSION first"
}

check_whats_new() {
	local changelog="$root/Sources/NotchCore/Changelog.swift" newest
	newest="$(grep -m1 -F 'Release(version: ' "$changelog" || true)"
	[[ "$newest" == *"Release(version: \"$version\","* ]] ||
		fail "VERSION is $version, but the top release in Changelog.swift is not; raise VERSION and
name that release in one PR"
	! grep -qF 'Release(version: nil' "$changelog" ||
		fail "Changelog.swift has a release without a version below $version"
}

check_whats_new
if $publish; then check_publishable; fi

"$root/scripts/make-dmg.sh"

# Installed copies trust either this certificate or the update key, so an ad hoc build would
# take away the way back from a lost key.
signature="$(codesign -dvv "$root/build/ShibaNotch.app" 2>&1)"
grep -qxF "Authority=$identity" <<<"$signature" ||
	fail "the app is not signed with \"$identity\" (README.md > Stable code signing)"

if [[ -e "$out" ]]; then
	trash "$out"
fi
mkdir -p "$out"
cp "$root/build/ShibaNotch.dmg" "$out/"
"$root/.build/artifacts/sparkle/Sparkle/bin/generate_appcast" \
	--download-url-prefix "https://github.com/$repo/releases/download/$tag/" "$out"
# generate_appcast only warns when the key in the keychain is not the app's, and leaves the
# signature out; every installed copy would then refuse the update.
grep -q 'sparkle:edSignature=' "$out/appcast.xml" ||
	fail "the feed is unsigned: the keychain key does not match update_key in bundle-app.sh"
grep -qF "<sparkle:version>$version</sparkle:version>" "$out/appcast.xml" ||
	fail "the feed does not offer $version"

echo "Prepared $version in $out"
if ! $publish; then
	echo "Nothing is published. To publish it: scripts/release.sh --publish"
	exit 0
fi

# From the terminal, not stdin, so a script or an agent cannot pipe the answer in.
echo "Publishing $tag offers it to everyone who has ShibaNotch installed."
read -r -p "Type $version to publish: " answer </dev/tty
[[ "$answer" == "$version" ]] || fail "not published"
gh release create "$tag" "$out/ShibaNotch.dmg" "$out/appcast.xml" --repo "$repo" \
	--target "$commit" --title "ShibaNotch $version" --generate-notes
