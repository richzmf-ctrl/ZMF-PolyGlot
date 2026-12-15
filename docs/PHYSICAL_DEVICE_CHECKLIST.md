# Physical-device verification checklist (iPhone 16 Pro)

None of these items have been verified on real hardware yet. CI runs only on the simulator. Record results in `docs/TEST_RESULTS.md` with the device, iOS version and date.

## Install & launch
- [ ] Re-signed IPA installs (state the service: Signulous / AltStore / Xcode)
- [ ] First launch < 3 s; onboarding completes; app works in Airplane Mode

## Learning
- [ ] Lesson flow: reference → practice → completion check → summary; unit marked passed at ≥ 80%
- [ ] Review: FSRS intervals shown; cards reappear when due; progress persists after force-quit
- [ ] Daily reminder fires at the chosen hour

## Audio & speech
- [ ] Apple voices play for nl, fr, de, it, da, hu, sk, en; Irish/Gaelic/Scots/Romansh show "no voice" (not another language)
- [ ] Recording + on-device recognition works in Airplane Mode (Apple recogniser) for each supported locale
- [ ] Whisper base and small: download, SHA-256 verify, recognise cy/hu/sk offline
- [ ] Pronunciation report: rate, pauses and melody appear; phoneme/stress show "Not measured"

## J.A.R.V.I.S. tutor
- [ ] Qwen3 4B downloads (≈2.5 GB), verifies, survives app backgrounding (pause/resume)
- [ ] Tokens/second (Model Manager › Diagnostics): ______ tok/s
- [ ] Memory: peak ______ GB (Xcode Instruments); no jetsam during a 10-turn chat
- [ ] Thermal: state after 10 minutes of chat: ______
- [ ] Lightweight mode prevents loading

## VoiceDNA
- [ ] Consent gate blocks recording until attested
- [ ] Chatterbox model download (≈1.1 GB) + Perth download
- [ ] Profile created from a 30 s sample; files in Application Support/Private are encrypted (unreadable when copied off)
- [ ] Clone speaks nl/fr/de/it/da/en; time to first audio ______ s
- [ ] Watermark line says "Perth watermark applied" in Airplane Mode after the first load
- [ ] Delete profile removes conds.enc, source.enc and profile.enc

## Heritage
- [ ] Paste and screenshot OCR import parse a real ancestry screenshot; values editable; profile survives restart; delete works
- [ ] Map markers and region pages load offline (map tiles need the network unless cached — note result)

## Privacy
- [ ] Network inspection (e.g. a proxy) shows no traffic except model downloads you started and Apple translation language downloads
- [ ] Face ID gates Secret Speaker and the app lock
- [ ] Reset everything clears data and keys; models remain
