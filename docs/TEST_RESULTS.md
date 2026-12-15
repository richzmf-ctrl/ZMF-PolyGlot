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

_Pending — filled in from real workflow runs below._

## Physical iPhone

Not tested on physical hardware. See [PHYSICAL_DEVICE_CHECKLIST.md](PHYSICAL_DEVICE_CHECKLIST.md).
