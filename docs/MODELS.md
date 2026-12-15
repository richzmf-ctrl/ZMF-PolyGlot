# On-device models

No model weights are bundled with the app or stored in this repository. Each one downloads only when you tap **Download** in Profile › Model Manager. Single-file models are verified against the SHA-256 pinned in [`Content/core/models.json`](../Content/core/models.json) before use. Downloads resume after interruption. A file can also be imported offline from the Files app (Documents › Import); it is accepted only if its hash matches.

| Model | Purpose | Size | Licence | Commercial use | Source |
|---|---|---|---|---|---|
| Qwen3 4B Instruct 2507 Q4_K_M | Tutor (recommended) | 2.50 GB | Apache-2.0 | Yes | unsloth/Qwen3-4B-Instruct-2507-GGUF |
| Qwen3 1.7B Q8_0 | Tutor (light) | 1.83 GB | Apache-2.0 | Yes | Qwen/Qwen3-1.7B-GGUF |
| Whisper base q5_1 | Speech recognition | 60 MB | MIT | Yes | ggerganov/whisper.cpp |
| Whisper small q5_1 | Speech recognition (better) | 190 MB | MIT | Yes | ggerganov/whisper.cpp |
| Chatterbox Multilingual Core ML | VoiceDNA cloning + TTS | ≈1.07 GB (86 files) | MIT | Yes | iliasaz/chatterbox-multilingual-coreml |
| Perth watermarker Core ML | Watermark for cloned audio | ≈56 MB | MIT | Yes | iliasaz/perth-coreml |

## Runtimes (code)

| Component | Version | Licence | How it is included |
|---|---|---|---|
| llama.cpp XCFramework | b13269 | MIT | Downloaded in CI, SHA-256 pinned in `Vendor/vendor.lock`, device slice only |
| whisper.cpp XCFramework | v1.9.0 | MIT | Same as llama.cpp |
| chatterbox-coreml (Swift package) | commit b8288834 | MIT | Swift Package Manager, pinned revision |

## Licence review

- All listed weights allow commercial use (Apache-2.0 or MIT). The Model Manager shows each licence and flags any non-commercial model in capitals. None is in the catalogue today.
- The Chatterbox multilingual model and Perth come from community Core ML conversions of Resemble AI's MIT-licensed releases. Check the upstream model cards before commercial distribution.
- The Chatterbox and Perth downloads use the Hugging Face Hub client, which manages per-file integrity. Those files are **not** pinned to hashes in this repository; the Model Manager says so.

## Memory and thermal behaviour

- The tutor uses a 4,096-token context on devices with about 8 GB of RAM and 2,048 tokens otherwise.
- On a memory warning, the tutor, Whisper and VoiceDNA models are all released.
- At a *critical* thermal state the tutor refuses to start and says why.
- Lightweight mode never loads the tutor or voice model.
