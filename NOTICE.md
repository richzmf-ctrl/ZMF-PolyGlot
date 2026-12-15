# Third-party notices

ZMF Polyglot V0.1.0 — © ZMF Technologies.

## Code used by the app

| Component | Licence | Use |
|---|---|---|
| [llama.cpp](https://github.com/ggml-org/llama.cpp) (ggml) | MIT | On-device LLM inference (XCFramework downloaded at build time, not stored in the repo) |
| [whisper.cpp](https://github.com/ggml-org/whisper.cpp) | MIT | On-device speech recognition (XCFramework downloaded at build time) |
| [chatterbox-coreml](https://github.com/iliasaz/chatterbox-coreml) | MIT | Core ML port of Chatterbox TTS and voice cloning (Swift package) |
| swift-transformers (dependency of chatterbox-coreml) | Apache-2.0 | Hugging Face Hub client and tokenizers |

## Model weights (downloaded by the user at runtime, never bundled)

| Weights | Licence |
|---|---|
| Qwen3-4B-Instruct-2507 / Qwen3-1.7B (Alibaba Qwen), GGUF by Unsloth / Qwen | Apache-2.0 |
| OpenAI Whisper base / small (ggml conversion) | MIT |
| Resemble AI Chatterbox Multilingual (Core ML conversion) | MIT |
| Resemble AI Perth watermarker (Core ML conversion) | MIT |

Full licence texts are available at each project's source. The app's About screen lists the same components.

## Content

All course text, stories, scenarios, minimal pairs and region descriptions were written for this project. They contain no copyrighted lyrics or third-party course material.
