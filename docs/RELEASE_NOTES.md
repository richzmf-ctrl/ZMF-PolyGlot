# Release notes — ZMF Polyglot V0.1.0 "The Language of My Ancestors"

First development release.

## Highlights
- A native SwiftUI app (iOS 18+) with five tabs: Today, Languages, Speak, Heritage and Profile. Midnight-navy, royal-blue and champagne-gold glass design in dark and light mode.
- 13 core languages, each with 20 A0–A1 units, 300 words, grammar notes, examples, practice and completion checks. Plus 18 regional modules, 21 heritage regions, 20 Immersion Worlds, 24 false-friend pairs and 30 minimal pairs.
- ZMF Linguistic Memory: an FSRS-6 scheduler, verified against py-fsrs 6.3.4 reference vectors. Mastery comes from spaced recall, never from finishing a lesson.
- ZMF Polyglot Brain: a multi-language daily planner, cognate and false-friend comparison, and rapid switching drills.
- J.A.R.V.I.S.: an on-device llama.cpp tutor (Qwen3) grounded in the curated course, with role-play, correction and explanation modes. Scripted practice works without a model.
- ZMF VoiceDNA: on-device Chatterbox Multilingual voice cloning (nl, fr, de, it, da, en), with:
  - a consent gate before any cloning;
  - quality checks, silence removal and normalisation of the sample;
  - encrypted storage and delete/regenerate controls;
  - Perth watermarking, with honest labels when it is unavailable.
  
  Apple Personal Voice is also supported for English.
- ZMF AccentDNA: on-device recognition (Apple Speech or whisper.cpp), word alignment, speaking rate, pauses, a pitch-contour comparison and recording quality. Phoneme and stress scores are shown as **not measured**.
- ZMF Babel: curated phrasebook, Apple on-device translation where iOS supports it, and an experimental local-AI tier. Every result is labelled with its source.
- Heritage Atlas: a map, region histories, an encrypted personal profile (paste or screenshot OCR) and a Heritage Passport.
- Secret Speaker (behind Face ID), the Actor's Language Academy, the Story & Music Academy and the Custom Lesson Generator.
- Model Manager: catalogue with licences, resumable downloads, SHA-256 verification, offline import, diagnostics, and memory and thermal handling.
- CI: content validation, privacy scan, unit and UI tests, an arm64 archive, and a signed or clearly labelled unsigned IPA with checksums.

## Not yet included
See [KNOWN_LIMITATIONS.md](KNOWN_LIMITATIONS.md). Notably: A2–C2, native-speaker-reviewed content, phoneme scoring, and verification on physical hardware.
