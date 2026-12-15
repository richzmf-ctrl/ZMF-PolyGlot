#!/usr/bin/env bash
# Downloads the pinned llama.cpp and whisper.cpp XCFrameworks and verifies their SHA-256.
# Fails loudly on any mismatch; never falls back to an unverified binary.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VENDOR="$ROOT/Vendor"
cd "$VENDOR"
grep -v '^#' vendor.lock | while IFS='|' read -r name url sha inner; do
  [ -z "$name" ] && continue
  target="$VENDOR/$name.xcframework"
  if [ -d "$target" ] && [ -f "$target/.sha256" ] && [ "$(cat "$target/.sha256")" = "$sha" ]; then
    echo "[vendor] $name already present ($sha)"; continue
  fi
  zip="$VENDOR/$name.zip"
  echo "[vendor] downloading $name from $url"
  curl -fL --retry 4 --retry-delay 5 -o "$zip" "$url"
  actual="$(shasum -a 256 "$zip" 2>/dev/null | awk '{print $1}' || sha256sum "$zip" | awk '{print $1}')"
  if [ "$actual" != "$sha" ]; then
    echo "::error::[vendor] checksum mismatch for $name: expected $sha got $actual" >&2
    exit 1
  fi
  tmp="$(mktemp -d)"
  unzip -q "$zip" -d "$tmp"
  rm -rf "$target"
  mv "$tmp/$inner" "$target"
  echo "$sha" > "$target/.sha256"
  rm -rf "$tmp" "$zip"
  echo "[vendor] $name verified and installed"
done
