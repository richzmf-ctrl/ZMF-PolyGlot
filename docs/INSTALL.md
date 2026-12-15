# Installing ZMF Polyglot

GitHub Actions produces one of two IPA files. Download it from the **Artifacts** section of a successful workflow run.

| File | When | Installable as-is? |
|---|---|---|
| `ZMFPolyglot-V0.1.0.ipa` | Signing secrets are configured | Yes, on devices included in the provisioning profile |
| `ZMFPolyglot-V0.1.0-Unsigned.ipa` | No signing secrets (default) | **No.** iOS refuses unsigned apps. Re-sign it first (see below). |

Check the download against `SHA256SUMS.txt`: `shasum -a 256 ZMFPolyglot-V0.1.0-Unsigned.ipa`.

## Option A: a signing service such as Signulous

1. Sign in to your signing service and register your iPhone's UDID, as the service instructs.
2. Upload `ZMFPolyglot-V0.1.0-Unsigned.ipa` with the service's "upload/sign your own app" feature.
3. Install the re-signed app from the link the service gives you, then trust the profile if iOS asks (Settings › General › VPN & Device Management).

No credentials for any signing service are stored in this repository or in the workflow.

## Option B: AltStore / SideStore

Open the unsigned IPA with AltStore or SideStore on the iPhone. A free Apple ID gives 7-day signing with limited app IDs.

## Option C: Xcode with your own Apple developer account

Generate the project (`xcodegen generate`), set your team under *Signing & Capabilities*, and run on a connected iPhone.

## Option D: signed IPA from CI

Add these repository secrets (Settings › Secrets and variables › Actions). They are read only inside the workflow and never written to the repository:

| Secret | Contents |
|---|---|
| `IOS_CERTIFICATE_P12_BASE64` | Base64 of your Apple Distribution or Development `.p12` |
| `IOS_CERTIFICATE_PASSWORD` | The `.p12` password |
| `IOS_PROVISIONING_PROFILE_BASE64` | Base64 of an ad-hoc or development profile for `com.zmftechnologies.polyglot` |
| `IOS_TEAM_ID` | Your 10-character team ID |

The workflow imports them into a temporary keychain, exports an ad-hoc IPA and deletes the keychain afterwards.

## Entitlements

The app uses no entitlements that need special Apple approval. Personal Voice, Speech, the microphone, Face ID and Photos all use standard usage-description prompts. Some re-signing services strip or alter entitlements. If something fails after re-signing, check the physical-device checklist.

## After installing

1. Open the app and finish onboarding. The course works offline straight away.
2. Optional: in Profile › Model Manager, download the tutor model (≈2.5 GB), a Whisper model (60–190 MB) or the VoiceDNA model (≈1.1 GB). These work offline afterwards.
3. Optional: in Heritage, paste or scan your ancestry breakdown. It is stored encrypted on the iPhone.
