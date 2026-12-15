# Privacy

- **No servers and no accounts.** ZMF Polyglot has no backend. No registration, analytics, advertising SDKs, crash reporters or remote inference.
- **Network use:**
  - model downloads that you start (Hugging Face);
  - Apple's translation language downloads, if you ask for them (handled by iOS);
  - Apple Maps tiles for the Heritage map.
  
  No text, recording or profile is ever sent.
- **Encryption at rest:**
  - The voice profile (cloned conditioning plus the cleaned source sample), heritage profile and actor scripts are AES-GCM encrypted. The 256-bit key is held in the Keychain (`WhenUnlockedThisDeviceOnly`), and the files use iOS *Complete* file protection.
  - The learning database uses *Complete Unless Open* protection.
- **Recordings:** practice recordings are deleted when you leave the practice screen. The VoiceDNA raw recording is deleted after cloning.
- **Voice cloning consent:** a profile can only be created after you confirm the voice is your own, or that the speaker gave explicit permission. Clips are labelled AI-generated and are Perth-watermarked when the watermark model is available.
- **Your controls** (Profile › Privacy & data):
  - export progress (JSON);
  - delete recordings, progress, the heritage profile or the voice profile;
  - reset everything, which also destroys the encryption key;
  - an optional Face ID app lock. Secret Speaker always needs Face ID.
- **Repository hygiene:** CI runs `scripts/privacy_scan.py`, which blocks:
  - signing material and keys;
  - recordings and model weights;
  - non-synthetic heritage profiles;
  - files over 5 MB.
  
  Tests use synthetic fixtures only.
