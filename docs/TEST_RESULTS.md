# Test results — V0.1.0

This file records only tests that actually ran. Results for later runs are in each GitHub Actions run (step summary and the `build-reports` artifact with `.xcresult` bundles).

## Local (Linux development container, before CI)

| Check | Result |
|---|---|
| `scripts/validate_content.py` (structure of 13 languages × 300 words, 20 units, 18 varieties, 21 regions, 20 scenarios, models, false friends, minimal pairs) | PASS |
| `scripts/privacy_scan.py` (no secrets, recordings, weights or private heritage data tracked) | PASS |
| FSRS reference vectors produced with py-fsrs 6.3.4 (the Swift port is checked against them in `FSRSTests`) | Vectors generated |

Swift code cannot be compiled in the Linux container. Compilation and the XCTest suites run only on GitHub Actions (macOS).

## GitHub Actions

### Run 49434312067 (commit dc50f2c, 2026-12-15) — **success**

Environment: GitHub-hosted `macos-15` runner, Xcode 26.3, iOS 26.2 simulator, iPhone 16 Pro.

| Step | Result |
|---|---|
| Content validation | PASS |
| Privacy scan | PASS |
| llama.cpp b13269 / whisper.cpp v1.9.0 XCFrameworks (SHA-256 verified) | PASS |
| Unit tests (`ZMFPolyglotTests`) | **34 executed, 0 failures** |
| UI tests (`ZMFPolyglotUITests`: launch + all five tabs; open French unit 1 and start practice) | **2 executed, 0 failures** |
| Archive, Release, `generic/platform=iOS`, arm64 | `** ARCHIVE SUCCEEDED **` |
| Package | `ZMFPolyglot-V0.1.0-Unsigned.ipa` (8.9 MB). Contents check: executable, `Content/`, `llama.framework`, `whisper.framework` present |
| SHA-256 | `c66b57c81c6e6c258e8d77d3429a2412972ba5133e1aa95b33516927f4a0eeae` |

The IPA is **unsigned** (no signing secrets are configured), so it is not directly installable. See [INSTALL.md](INSTALL.md).

Unit-test coverage:
- **Learning:** FSRS (py-fsrs reference vectors, fuzz range, retrievability), lesson builder, answer checker, planner, cognates, streaks.
- **Content and models:** content integrity for all 13 languages, model catalogue pinning, minimal pairs.
- **Personal data:** heritage parser (synthetic fixture only), AES-GCM and SHA-256.
- **Speech and audio:** audio DSP (pitch, segments, pauses, quality, silence, WAV round trip), AccentDNA alignment and no-invented-metrics checks.
- **Storage:** SwiftData persistence across container re-creation.
- **Tutor and translation:** tutor prompt grounding, curated translation, script parsing.

Earlier runs:
- 49430150068 failed: compile error (main-actor default argument), fixed.
- 49431787144 failed: 1 unit test (voice gate ignored clips without pauses), fixed in code.

Not covered by CI, because the simulator has no llama.cpp slice and no model downloads run in CI: actual LLM generation, Whisper transcription, Chatterbox cloning and synthesis, microphone recording, Face ID.

## Physical iPhone

Not tested on physical hardware. See [PHYSICAL_DEVICE_CHECKLIST.md](PHYSICAL_DEVICE_CHECKLIST.md).
