#!/usr/bin/env bash
# Installs a distribution certificate + provisioning profile from GitHub Actions secrets
# into a temporary keychain. Nothing is written to the repository.
set -euo pipefail
mkdir -p build
KEYCHAIN=build.keychain
KC_PASS="$(uuidgen)"
echo "$P12" | base64 --decode > build/cert.p12
echo "$PROFILE" | base64 --decode > build/profile.mobileprovision
security create-keychain -p "$KC_PASS" "$KEYCHAIN"
security set-keychain-settings -lut 21600 "$KEYCHAIN"
security unlock-keychain -p "$KC_PASS" "$KEYCHAIN"
security import build/cert.p12 -P "$P12_PASSWORD" -A -t cert -f pkcs12 -k "$KEYCHAIN"
security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"')
security set-key-partition-list -S apple-tool:,apple: -s -k "$KC_PASS" "$KEYCHAIN" >/dev/null
security cms -D -i build/profile.mobileprovision > build/profile.plist
UUID=$(/usr/libexec/PlistBuddy -c 'Print :UUID' build/profile.plist)
NAME=$(/usr/libexec/PlistBuddy -c 'Print :Name' build/profile.plist)
mkdir -p "$HOME/Library/MobileDevice/Provisioning Profiles"
cp build/profile.mobileprovision "$HOME/Library/MobileDevice/Provisioning Profiles/$UUID.mobileprovision"
echo "$NAME" > build/profile-name.txt
rm -f build/cert.p12
echo "Installed signing identity and profile '$NAME'"
