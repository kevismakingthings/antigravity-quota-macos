#!/bin/bash
# Builds the full app (with widget) in Xcode and packages a DMG.
#
#   Scripts/build-dmg.sh                      ad-hoc signed; the widget can't share data (see README)
#   TEAM_ID=... Scripts/build-dmg.sh          signed with your Developer ID
#   TEAM_ID=... NOTARY_PROFILE=... ...        also notarized (profile from `notarytool store-credentials`)
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate
rm -rf build/dmg build/AntigravityQuota.xcarchive
common=(-project AntigravityQuota.xcodeproj -scheme AntigravityQuota -configuration Release -destination 'generic/platform=macOS'
        -archivePath build/AntigravityQuota.xcarchive -derivedDataPath build/DerivedData)
mkdir -p build/dmg
if [[ -n "${TEAM_ID:-}" ]]; then
  xcodebuild "${common[@]}" DEVELOPMENT_TEAM="$TEAM_ID" -allowProvisioningUpdates archive
  cat > build/export.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>method</key><string>developer-id</string><key>teamID</key><string>$TEAM_ID</string></dict></plist>
PLIST
  xcodebuild -exportArchive -archivePath build/AntigravityQuota.xcarchive -exportOptionsPlist build/export.plist -exportPath build/dmg -allowProvisioningUpdates
  find build/dmg -maxdepth 1 -type f -delete
else
  # App Groups need a provisioning profile, so an ad-hoc build must drop that entitlement to launch.
  xcodebuild "${common[@]}" CODE_SIGNING_ALLOWED=NO archive
  cp -R build/AntigravityQuota.xcarchive/Products/Applications/AntigravityQuota.app build/dmg/
  app=build/dmg/AntigravityQuota.app
  cp WidgetExtension/AntigravityQuotaWidget.entitlements build/widget.entitlements
  /usr/libexec/PlistBuddy -c 'Delete :com.apple.security.application-groups' build/widget.entitlements
  codesign --force --sign - "$app/Contents/Helpers/antigravity-quota-helper"
  codesign --force --sign - --entitlements build/widget.entitlements "$app/Contents/PlugIns/AntigravityQuotaWidget.appex"
  codesign --force --sign - "$app"
fi
codesign --verify --deep --strict build/dmg/AntigravityQuota.app
ln -s /Applications build/dmg/Applications
hdiutil create -volname "Antigravity Quota" -srcfolder build/dmg -ov -format UDZO build/AntigravityQuota.dmg
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  xcrun notarytool submit build/AntigravityQuota.dmg --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple build/AntigravityQuota.dmg
fi
echo "Built build/AntigravityQuota.dmg"
