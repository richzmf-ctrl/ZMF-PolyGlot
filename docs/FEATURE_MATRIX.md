# Per-language support report — V0.1.0

The app works out each language's capabilities **at runtime** (Profile › Capability report) from the voices, recognisers and models actually on the phone. This table shows what to expect and why. "iOS-dependent" means it depends on the iOS version and on which system voices or languages are installed, so the app checks rather than assumes.

| Language | Course (20 units / 300 words) | Content review | Reference audio | VoiceDNA clone | Speech recognition | AI tutor | Translation |
|---|---|---|---|---|---|---|---|
| Dutch (nl, + Flemish modules) | ✅ | Native review pending | Apple voice (nl-NL / nl-BE) | Experimental | Apple on-device (iOS-dependent) or Whisper | ✅ | Curated + Apple (iOS-dependent) |
| French (fr) | ✅ | Native review pending | Apple voice (fr-FR / fr-CA) | Experimental | Apple / Whisper | ✅ | Curated + Apple |
| German (de) | ✅ | Native review pending | Apple voice | Experimental | Apple / Whisper | ✅ | Curated + Apple |
| Italian (it) | ✅ | Native review pending | Apple voice | Experimental | Apple / Whisper | ✅ | Curated + Apple |
| Danish (da) | ✅ | Native review pending | Apple voice | Experimental | Apple / Whisper | ✅ | Curated; Apple iOS-dependent |
| Irish (ga) | ✅ | **Native review strongly recommended** | None in iOS — text and your recordings only | ❌ not supported by the model | ❌ no on-device recogniser | Experimental, flags uncertainty | Curated; Apple iOS-dependent |
| Welsh (cy) | ✅ | **Strongly recommended** | iOS-dependent (often none) | ❌ | Whisper (cy), weak | Experimental | Curated |
| Scottish Gaelic (gd) | ✅ | **Strongly recommended** | None in iOS | ❌ | ❌ | Experimental | Curated |
| Scots (sco) | ✅ | **Strongly recommended**; spelling not standardised | None in iOS | ❌ | ❌ | Experimental | Curated |
| Romansh (rm, Rumantsch Grischun) | ✅ | **Strongly recommended** | None in iOS | ❌ | ❌ | Experimental | Curated |
| Hungarian (hu) | ✅ | Native review pending | Apple voice | ❌ not supported by the model | Apple / Whisper | ✅ | Curated; Apple iOS-dependent |
| Slovak (sk) | ✅ | Native review pending | Apple voice | ❌ | Apple / Whisper | ✅ | Curated; Apple iOS-dependent |
| English regional accents (en) | ✅ (IPA: SSBE reference) | Pending | Apple voices (en-GB, en-IE…) | Experimental; Apple Personal Voice also works | Apple / Whisper | ✅ | — |

## Not available for any language

- **Sound-by-sound (phoneme) pronunciation scoring.** No on-device phoneme model is reliable enough. The app reports it as "Not measured" and explains why.
- **Word-stress detection.** Shown as not measured.
- **Regional-accent voices** (e.g. West Flemish, Yorkshire). iOS has no such voices. Regional samples are text plus your own recordings, and the app says so.

## What "experimental" means for VoiceDNA

Chatterbox Multilingual was trained on 23 languages, including nl, fr, de, it, da and en. The Core ML port used here has been validated upstream on Russian only. Accent quality of your clone in each language has not been measured, so the app labels every clone clip "experimental" and "AI-generated". A clone reproduces your vocal timbre. It does not give you a native accent, and the app makes no such claim.

## Languages vs dialects vs accents

Varieties are labelled in `Content/core/varieties.json` and in the app:

- **Separate languages:** Walloon, Low German and Scots are taught as languages.
- **Dialects:** Swiss German and Bavarian are treated as dialect groups.
- **Accents:** Yorkshire and the other English regional modules are pronunciation and vocabulary only.
