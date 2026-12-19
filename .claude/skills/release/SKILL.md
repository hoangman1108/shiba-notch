---
name: release
description: Prepare a ShibaNotch release. List what merged since the last one, agree on the version, raise VERSION through a PR, build and check the release files, then hand over the publish command.
disable-model-invocation: true
argument-hint: "[version, such as 0.2.0]"
---

# Release ShibaNotch

Publishing offers the new version to everyone who has ShibaNotch installed, so shiba does that
step. Everything before it is yours.

**Never run `scripts/release.sh --publish`, `gh release create` or `git tag`,** and never answer the
publish prompt for shiba. Never print, read or export the update key. `README.md` ("Release a
version") explains the keys and the certificate.

Run every script outside the sandbox: signing needs the keychain.

## 1. See what is waiting

```bash
git fetch --tags origin master
git status --short
gh release list --limit 3
git show origin/master:VERSION
git log --first-parent --format='%h %s%n    %b' <last tag>..origin/master
```

- Local changes: stop and say which files. Do not stash or drop them.
- No release yet: this is the first one, so there is no last tag; list the latest 20 merges
  instead. Ask whether shiba backed up the update key and the `ShibaNotch Local` certificate, and
  wait for a yes; do not look for the files. Then keep `VERSION` as it is and go to step 3. Copies
  from before the updater need one install by hand, so remind shiba to tell people.
- Nothing merged since the last tag: say so and stop.

## 2. Agree on the version and raise it

Skip this step if `VERSION` on `master` is already above the last release.

Sort the merged PRs into what users will notice and what they will not, then propose a number from
the biggest change:

| Biggest change | Raise |
| --- | --- |
| Fixes only | `0.1.0` to `0.1.1` |
| Something new users can see | `0.1.1` to `0.2.0` |
| First stable version, or a large change | `0.9.0` to `1.0.0` |

If users would notice nothing, recommend waiting. If something merged looks unfinished, name it: a
release takes all of `master`. Show the list and the number, and wait for shiba's answer, unless
shiba gave the version with the command. Either way it must look like `1.2.3`, with no `v`, and be
above the last release; `scripts/release.sh` finds out only when it publishes.

```bash
git switch -c thuhoangle/chore-version-<version> --no-track origin/master
echo <version> > VERSION
```

Settings → What's new lists changes by version, so name the top group of
`Sources/NotchCore/Changelog.swift` in the same PR: `version: nil` becomes `version: "<version>"`.
Leave its lines as they are. If there is no `nil` group, no merged PR announced a change: add a
group for `<version>` at the top with one line that says what got fixed. Do not add a new `nil`
group; the next PR with a visible change does that.

```bash
swift test --filter ChangelogTests
git commit -am "Bump version to <version>"
git push -u origin thuhoangle/chore-version-<version>
gh pr create --base master --title "Bump version to <version>" --body "Prepares the <version> release."
```

The PR changes only `VERSION` and that group, so it needs no review swarm, PR artifact or What's new
line of its own. Ask before merging it, then `gh pr merge <number> --merge`.

## 3. Build and check, without publishing

`master` may be checked out in another worktree, so build from a detached copy of it:

```bash
git fetch origin master
git switch --detach origin/master
git log --first-parent --format='%h %s%n    %b' <last tag>..HEAD
```

Compare that list with step 1. Anything merged since then goes out too: tell shiba, and wait for an
answer if it looks unfinished or changes the version. If `Changelog.swift` has a `nil` group again,
move its lines into the `<version>` group through a PR first; `scripts/release.sh` stops until then.
Then:

```bash
swift test
scripts/release.sh
```

The build takes a few minutes: run it in the background. macOS may ask to let `generate_appcast`
use the key; shiba clicks Allow. The script checks the What's new version, the certificate,
the update signature and the version in the feed, and says what is wrong when one fails. Fix the
cause, never the check.

A test that fails: run the suite again before calling it flaky, and report it either way.

## 4. Hand over

Tell shiba what will go out (the list from step 3) and at which commit, that the build passed, and
give this command with the real path of the checkout you built in:

```bash
cd <checkout> && scripts/release.sh --publish
```

It builds again, then asks shiba to type the version. Anything else publishes nothing. If `master`
moved in the meantime it refuses: go back to step 3.

End the turn there, and leave that checkout alone until shiba says the release is out or called
off: the script builds from its files, so an edit or a branch switch would end up in the app.

## 5. After shiba says it is out

```bash
gh release view v<version> --json tagName,targetCommitish,assets --jq '.tagName,.targetCommitish,(.assets[].name)'
curl -fsSL https://github.com/thuhoangle/shiba-notch/releases/latest/download/appcast.xml
```

Both files are attached, and the feed names the new version with an `edSignature`. Then ask shiba to
open the installed app and click **Check for Updates** in Settings → General. Installed copies
offer the version within about a day.

If the release is broken, do not delete it: copies never go back to a lower version. Fix the
problem and release the next number.
