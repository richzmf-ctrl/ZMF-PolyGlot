# Known limitations — V0.1.0

## Content

- All course content was drafted by the developer, not native speakers, and awaits native-speaker review. Irish, Welsh, Scottish Gaelic, Scots and Romansh need review most; each language shows its review status in the app.
- Only A0–A1 is released (20 units per language). A2–C2 are planned and marked "not yet released".
- Regional varieties are introduced with descriptions and samples. They are not full courses.
- Czech, Croatian, Slovenian and West Frisian are listed as planned. They have no content yet.

## Speech and voice

- No phoneme-level or stress scoring. AccentDNA reports recognition, rate, pauses and intonation shape only.
- Recogniser confidence is not a pronunciation score. A recogniser may accept a strong accent or reject a correct regional pronunciation.
- Intonation is compared with an Apple synthetic voice, which is only one possible native-like melody.
- VoiceDNA supports nl, fr, de, it, da and en only. Quality per language is unverified. If the Perth watermark model fails to load, clips are generated **without** a watermark, and the app says so on every clip.
- The Chatterbox and Perth model files are fetched with the Hugging Face Hub client rather than pinned hashes.
- Personal Voice is English-only and is controlled by iOS.

## AI tutor

- Small local models make mistakes, especially in low-resource languages. Replies are labelled AI-generated and uncertain words are tagged.
- The llama.cpp XCFramework has no simulator slice, so simulator builds (and the CI simulator tests) run without the LLM and Whisper runtimes. The app then shows those features as unavailable. Device builds include both.
- Tutor speed, memory use and heat on real iPhones have **not been measured** (see the physical-device checklist).

## Translation

- Apple's Translation framework supports a limited set of languages, and the set varies by iOS version. The app asks the system at runtime and reports unsupported pairs.
- Experimental LLM translation can be wrong and is always labelled.

## Privacy and security

- The SwiftData progress database relies on iOS file protection, not app-level encryption. Voice data, the heritage profile and scripts are additionally AES-GCM encrypted.
- On a device with no passcode set, the app lock cannot authenticate and is bypassed.
- Exported JSON is not encrypted once shared.

## Heritage Atlas

- Map tiles come from Apple Maps and need the network unless iOS has cached them. Region pages, the list and the Passport work offline.
- Ancestry percentages are estimates of genetic similarity. The app never treats them as evidence of language use.

## Build and distribution

- The default CI artifact is an **unsigned** IPA. It must be re-signed before it can be installed.
- Re-signing services may change entitlements and bundle identifiers.
