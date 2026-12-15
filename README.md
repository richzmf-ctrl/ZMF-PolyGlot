# ZMF Polyglot — Heritage Languages V0.1.0

*The Language of My Ancestors.* A native Swift/SwiftUI iPhone app by ZMF Technologies for learning the languages and regional varieties of your family history. Learning, recognition, translation, the tutor and voice cloning all run **on the iPhone**. There is no server, no account, no subscription and no analytics.

| Engine | What it is | Runs on |
|---|---|---|
| J.A.R.V.I.S. Linguistic Intelligence | Local LLM tutor grounded in the curated course | llama.cpp (Metal) + Qwen3 GGUF, optional download |
| ZMF VoiceDNA | Consent-gated voice cloning, encrypted, Perth-watermarked | Chatterbox Multilingual (Core ML), optional download |
| ZMF AccentDNA | Recognition, rate, pauses, melody; unmeasurable metrics shown as unavailable | Apple Speech (on-device) / whisper.cpp |
| ZMF Heritage Atlas | Map, 21 regions, encrypted personal profile, Heritage Passport | MapKit, Vision OCR |
| ZMF Polyglot Brain | Multi-language daily planner, cognates, false friends, switching drills | Swift |
| ZMF Linguistic Memory | FSRS-6 spaced repetition, forgotten-word recovery, reminders | Swift + SwiftData |
| ZMF Babel | Curated phrasebook → Apple on-device translation → experimental local AI | Translation framework |

## What is in V0.1.0

- 13 core languages: Dutch, French, German, Italian, Danish, Irish, Welsh, Scottish Gaelic, Scots, Romansh, Hungarian, Slovak, and English regional accent mastery.
- Each language has 20 A0–A1 units with 300 words, grammar notes, examples, practice and a 10-item completion check. A2–C2 are planned and marked as not released. No lesson is locked.
- 18 regional modules (e.g. Flemish, West Flemish, Walloon, Belgian French, Swiss German, Bavarian, Low German, Québécois, Acadian, Ulster/Connacht Irish, Yorkshire), each labelled as a language, dialect or accent.
- 20 Immersion Worlds, the Secret Speaker phrasebook (behind Face ID), the Actor's Language Academy, the Story & Music Academy (original texts only) and the Custom Lesson Generator.
- See [docs/FEATURE_MATRIX.md](docs/FEATURE_MATRIX.md) for what each language can and cannot do on-device.

## Build

GitHub Actions ([`.github/workflows/build-ios.yml`](.github/workflows/build-ios.yml)) builds on every push:

1. Validates the content and scans for private data.
2. Fetches the pinned, SHA-256-verified llama.cpp and whisper.cpp XCFrameworks.
3. Generates the Xcode project with XcodeGen.
4. Runs unit and UI tests on the iPhone 16 Pro simulator.
5. Archives an arm64 Release build.

The run uploads `ZMFPolyglot-V0.1.0.ipa` if signing secrets are configured. Otherwise it uploads `ZMFPolyglot-V0.1.0-Unsigned.ipa`, which **cannot be installed directly** — see [docs/INSTALL.md](docs/INSTALL.md). Checksums are written to `SHA256SUMS.txt`.

To build locally on a Mac with Xcode 16 or newer:

```sh
brew install xcodegen
scripts/fetch-vendor.sh
xcodegen generate
open ZMFPolyglot.xcodeproj
```

## Documentation

- [Install & signing (Signulous, AltStore, Xcode)](docs/INSTALL.md)
- [On-device models](docs/MODELS.md)
- [Feature matrix per language](docs/FEATURE_MATRIX.md)
- [Known limitations](docs/KNOWN_LIMITATIONS.md)
- [Physical-device checklist](docs/PHYSICAL_DEVICE_CHECKLIST.md)
- [Test results](docs/TEST_RESULTS.md)
- [Release notes](docs/RELEASE_NOTES.md)
- [Privacy](docs/PRIVACY.md)
- [Third-party notices](NOTICE.md)

## Privacy commitments

- Personal data (heritage percentages, voice samples, phrasebooks, scripts) stays on the device and is encrypted. It is never committed to this repository. Tests use synthetic fixtures.
- Voice cloning only works after you confirm the voice is your own or that the speaker gave explicit permission. Every synthetic clip is labelled, and Perth watermarking is applied when its model is available.
- A stock synthetic voice is never presented as your clone.
