# Spike: free in-app updates with Sparkle

Date: 2026-12-20. Question: can a ShibaNotch signed only with the self-signed `ShibaNotch Local`
identity (no Apple Developer account, no notarization) update itself with Sparkle, without a
Gatekeeper prompt, and refuse an update somebody tampered with? No app code was written; the
probe was a throwaway app (`dev.shiba.sparkspike`) in the session scratchpad.

## Versions and test setup

- macOS 26.3.1, Swift 6.3.3, Apple silicon. Sparkle 2.11.0 through SwiftPM.
- Build 1 and build 2 of the probe, signed from the inside out with `ShibaNotch Local`, no
  hardened runtime. Each update was a disk image, its feed made by `generate_appcast` and served
  from `localhost`.
- The probe's own `SPUUserDriver` answered Install at every step, so any prompt from macOS would
  have stopped the run.
- The old copy carried `com.apple.quarantine` while it updated, as a downloaded one does.
- Throwaway EdDSA keys in files, trashed afterwards. The login keychain got no Sparkle key.
- Proof levels: 2 = pointed at source, 4 = ran it.

## Results

| Update offered to build 1 | Outcome | Proof |
| --- | --- | --- |
| Signed with the right key | Build 2 installed and relaunched by itself, no quarantine left, signature valid | 4 |
| A valid image with a modified app, swapped in after signing | Refused: EdDSA signature does not match | 4 |
| One byte of the image flipped | Refused, before the signature check (the image no longer opens) | 4 |
| Signed with another key than the app carries | Refused, and `generate_appcast` leaves the signature out with a warning | 4 |
| Another key inside and out, app signed by someone else | Refused: neither signature matches | 4 |
| Another key inside and out, app signed by `ShibaNotch Local` | **Installed** | 4 |
| Copy on a read-only disk image, or translocated | Sparkle refuses to update it (`SPUBasicUpdateDriver.m`) | 2 |

## What this means for the app

- The last row is a way back from a lost EdDSA key: Sparkle takes an update whose code signature
  matches the old app's, so a release with a new key still reaches everyone while the
  `ShibaNotch Local` certificate exists. Losing both means everyone reinstalls by hand.
- That holds only with `SUVerifyUpdateBeforeExtraction` off. With it on, the fallback needs a
  Developer ID team, which this app does not have.
- The disk image is signed, the feed that lists it is not: `SURequireSignedFeed` needs
  `SUVerifyUpdateBeforeExtraction` too. Someone who can replace the files of a GitHub Release could
  show a made-up version or hide a real one, and after a click on Update their image would be
  mounted before its signature is refused. They could not get it installed.
- It also makes the certificate as sensitive as the key: either one can sign an update.
- With `SUEnableAutomaticChecks` in Info.plist, Sparkle never asks for permission to check, and
  the first check runs right after the first launch.
- A refused update can leave its disk image mounted (seen once, after the flipped byte or another refusal).

## Not tested

- A copy really downloaded on a second Mac, and one in `/Applications`.
- An Intel Mac.
