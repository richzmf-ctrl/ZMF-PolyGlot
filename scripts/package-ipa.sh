#!/usr/bin/env bash
# Packages build/ZMFPolyglot.xcarchive into an IPA and writes SHA-256 checksums.
# Usage: package-ipa.sh <signed:true|false>
set -euo pipefail
SIGNED="${1:-false}"
VERSION="${APP_VERSION:-0.1.0}"
ARCHIVE="build/ZMFPolyglot.xcarchive"
DIST="build/dist"
mkdir -p "$DIST"
APP="$ARCHIVE/Products/Applications/ZMFPolyglot.app"
if [ ! -d "$APP" ]; then
  echo "::error::Archive did not produce $APP — see build/reports/archive.log" >&2
  exit 1
fi
if [ "$SIGNED" = "true" ]; then
  sed "s/__TEAM_ID__/${TEAM_ID}/; s/__PROFILE__/$(cat build/profile-name.txt)/" scripts/ExportOptions.plist.template > build/ExportOptions.plist
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist build/ExportOptions.plist -exportPath build/export
  mv build/export/*.ipa "$DIST/ZMFPolyglot-V${VERSION}.ipa"
else
  STAGE="$(mktemp -d)"
  mkdir -p "$STAGE/Payload"
  cp -R "$APP" "$STAGE/Payload/"
  # Unsigned: strip any stale signatures so a re-signing service starts clean.
  find "$STAGE/Payload" -name "_CodeSignature" -type d -prune -exec rm -rf {} +
  (cd "$STAGE" && zip -qry "ZMFPolyglot.ipa" Payload)
  mv "$STAGE/ZMFPolyglot.ipa" "$DIST/ZMFPolyglot-V${VERSION}-Unsigned.ipa"
  cat > "$DIST/README-UNSIGNED.txt" <<TXT
ZMFPolyglot-V${VERSION}-Unsigned.ipa is NOT directly installable.
iOS only installs apps signed with a certificate it trusts. Sign this IPA first, e.g. with
a signing service such as Signulous (upload the IPA in its dashboard), AltStore/SideStore,
or Xcode with your own Apple Developer account. See docs/INSTALL.md.
TXT
fi
# Sanity-check the IPA structure.
IPA="$(ls "$DIST"/*.ipa)"
unzip -l "$IPA" | grep -q "Payload/ZMFPolyglot.app/ZMFPolyglot" || { echo "::error::IPA missing executable"; exit 1; }
unzip -l "$IPA" | grep -q "Payload/ZMFPolyglot.app/Content/" || { echo "::error::IPA missing Content packs"; exit 1; }
unzip -l "$IPA" | grep -q "Frameworks/llama.framework/llama" || { echo "::error::IPA missing llama.framework"; exit 1; }
unzip -l "$IPA" | grep -q "Frameworks/whisper.framework/whisper" || { echo "::error::IPA missing whisper.framework"; exit 1; }
(cd "$DIST" && shasum -a 256 *.ipa > SHA256SUMS.txt)
cat "$DIST/SHA256SUMS.txt"
ls -la "$DIST"
