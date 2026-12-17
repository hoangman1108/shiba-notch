# ShibaNotch

A notch app for watching and approving Claude Code sessions. Hook setup lives in
[hooks/README.md](hooks/README.md).

## Install and update

```bash
scripts/install.sh
```

The script builds a release bundle, quits the running ShibaNotch, moves the old
`~/Applications/ShibaNotch.app` to the Trash, copies the new build in with `ditto` and opens it.
It prints the install path and the commit it came from (`-dirty` means uncommitted changes went
in). Run it again from any checkout to update.

`~/Applications` needs no admin password, and Spotlight, Raycast and the Apps view index it.

While ShibaNotch is quitting, hooks get no answer and Claude Code falls back to its own
permission prompts.

To start ShibaNotch at login, open Settings (⌘, from the paw menu) and turn on **Open at login**.
If the status reads "Waiting for approval", click **Open Login Items Settings…** and allow it
there. Turn it on from the installed copy: macOS registers whichever bundle is running.

## One copy at a time

Only one ShibaNotch can own the hook socket. When a copy starts, it asks every other running copy
(installed or a worktree's `build/` bundle) to quit, waits up to 5 s for the socket to free, force
quits a copy that does not answer, then takes over. If something else still holds the socket after
that, it shows an alert and exits.

## Stable code signing

`scripts/bundle-app.sh` signs with a keychain identity named `ShibaNotch Local` (override with
`SIGN_IDENTITY`). Without one it signs ad hoc and prints a warning. An ad hoc signature changes on
every build, so macOS can treat each build as a new app and drop its Automation grants and its
login item.

To create the identity once:

1. Open Keychain Access (`/System/Library/CoreServices/Applications/Keychain Access.app`).
2. Choose **Keychain Access › Certificate Assistant › Create a Certificate…**
3. Name `ShibaNotch Local`, Identity Type **Self-Signed Root**, Certificate Type
   **Code Signing**. Click **Create**, keep the login keychain.
4. Check that it shows up: `security find-identity -p codesigning`
5. Run `scripts/install.sh`. If macOS asks whether `codesign` may use the key, click
   **Allow**. **Always Allow** skips the prompt on later builds, but then any program running as
   you can sign a swapped binary as ShibaNotch and keep its permissions.

The first signed build is a new signer, so grant Automation again when asked. Later builds keep
the grants.

## Uninstall

1. Turn off **Open at login** in Settings, or remove ShibaNotch in System Settings › General ›
   Login Items.
2. Quit ShibaNotch from the paw menu.
3. `trash ~/Applications/ShibaNotch.app`
4. Remove the hook entries from `~/.claude/settings.json`.
5. Optional: `trash ~/.config/shiba-notch "$HOME/Library/Application Support/ShibaNotch"`
