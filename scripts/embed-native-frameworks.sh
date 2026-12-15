#!/usr/bin/env bash
# Xcode build phase: embeds llama.framework and whisper.framework into the app for
# physical-device (iphoneos) builds only. The pinned llama.cpp XCFramework ships no
# iOS Simulator slice, so simulator builds compile the inference wrappers as
# "unavailable" stubs (see Kits/*/ *.swift `#if canImport`).
set -euo pipefail
if [ "${PLATFORM_NAME:-}" != "iphoneos" ]; then
  echo "[embed] skipping native inference frameworks for ${PLATFORM_NAME:-unknown}"
  exit 0
fi
DEST="${TARGET_BUILD_DIR}/${FRAMEWORKS_FOLDER_PATH}"
mkdir -p "$DEST"
for fw in llama whisper; do
  SRC="${SRCROOT}/Vendor/${fw}.xcframework/ios-arm64/${fw}.framework"
  if [ ! -d "$SRC" ]; then
    echo "error: ${SRC} missing — run scripts/fetch-vendor.sh" >&2
    exit 1
  fi
  rsync -a --delete "$SRC/" "$DEST/${fw}.framework/"
  if [ "${CODE_SIGNING_ALLOWED:-NO}" = "YES" ] && [ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]; then
    codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY}" --preserve-metadata=identifier,entitlements,flags --timestamp=none "$DEST/${fw}.framework"
  fi
  echo "[embed] embedded ${fw}.framework"
done
