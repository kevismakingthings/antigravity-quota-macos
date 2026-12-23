#!/bin/bash
# Builds a menu-bar-only app with just the Command Line Tools (no Xcode, no desktop widget).
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)
app="build/Antigravity Quota.app"
swift build -c release --product AntigravityQuota
swift build -c release --product antigravity-quota-helper
bin=$(swift build -c release --show-bin-path)
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers"
cp "$bin/AntigravityQuota" "$app/Contents/MacOS/"
cp "$bin/antigravity-quota-helper" "$app/Contents/Helpers/"
sed -e 's/$(EXECUTABLE_NAME)/AntigravityQuota/' -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/io.github.kevismakingthings.antigravity-quota/' \
    -e "s/\$(MARKETING_VERSION)/$version/" -e 's/$(CURRENT_PROJECT_VERSION)/1/' -e 's/$(MACOSX_DEPLOYMENT_TARGET)/14.0/' App/Info.plist > "$app/Contents/Info.plist"
codesign --force --sign - "$app/Contents/Helpers/antigravity-quota-helper"
codesign --force --sign - "$app"
echo "Built $app"
