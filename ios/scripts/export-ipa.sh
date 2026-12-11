#!/usr/bin/env bash
set -euo pipefail
umask 077
bundle=app.fourcloud.mobile
scratch="$(mktemp -d "$RUNNER_TEMP/fourcloud-signing.XXXXXX")"
keychain="$scratch/build.keychain-db"
profile=""
cleanup() {
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  if [[ -n "$profile" ]]; then rm -f "$profile"; fi
  rm -f "$scratch/cert.p12" "$scratch/profile.mobileprovision" "$scratch/profile.plist" "$scratch/export.plist"
}
trap cleanup EXIT
printf '%s' "$APPLE_CERTIFICATE_BASE64" | base64 -D > "$scratch/cert.p12"
printf '%s' "$APPLE_PROVISIONING_PROFILE_BASE64" | base64 -D > "$scratch/profile.mobileprovision"
security cms -D -i "$scratch/profile.mobileprovision" -o "$scratch/profile.plist"
uuid="$(/usr/libexec/PlistBuddy -c 'Print UUID' "$scratch/profile.plist")"
application="$(/usr/libexec/PlistBuddy -c 'Print Entitlements:application-identifier' "$scratch/profile.plist")"
[[ "$application" == "$APPLE_TEAM_ID.$bundle" && "$uuid" =~ ^[0-9A-Fa-f-]{36}$ ]]
mkdir -p "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
profile="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles/$uuid.mobileprovision"
cp "$scratch/profile.mobileprovision" "$profile"
password="$(openssl rand -hex 32)"
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 900 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$scratch/cert.p12" -k "$keychain" -P "$APPLE_CERTIFICATE_PASSWORD" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain"
cat > "$scratch/export.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>signingStyle</key><string>manual</string>
<key>teamID</key><string>$APPLE_TEAM_ID</string>
<key>provisioningProfiles</key><dict><key>$bundle</key><string>$uuid</string></dict>
</dict></plist>
EOF
entitlements=()
if [[ "${ENABLE_UNIVERSAL_LINKS:-false}" == "true" ]]; then
  entitlements+=(CODE_SIGN_ENTITLEMENTS=Fourcloud.entitlements)
fi
xcodebuild archive -project Fourcloud.xcodeproj -scheme Fourcloud -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$RUNNER_TEMP/Fourcloud.xcarchive" \
  MARKETING_VERSION="$APP_VERSION" CURRENT_PROJECT_VERSION="$GITHUB_RUN_NUMBER" CODE_SIGN_STYLE=Manual \
  DEVELOPMENT_TEAM="$APPLE_TEAM_ID" PROVISIONING_PROFILE_SPECIFIER="$uuid" CODE_SIGN_IDENTITY="Apple Distribution" \
  "${entitlements[@]}"
xcodebuild -exportArchive -archivePath "$RUNNER_TEMP/Fourcloud.xcarchive" \
  -exportPath "$RUNNER_TEMP/export" -exportOptionsPlist "$scratch/export.plist"
