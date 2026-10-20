#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$project_root"

project_file="ios/Runner.xcodeproj/project.pbxproj"
info_plist="ios/Runner/Info.plist"

if [[ ! -f "$project_file" || ! -f "$info_plist" ]]; then
  echo "iOS project files are missing. Run flutter create --platforms=ios first." >&2
  exit 1
fi

# `flutter create` adds its template widget test when this repository has no
# native iOS folder yet. The template expects a `MyApp` class that NEO-QBANK
# intentionally does not use, so remove only that generated placeholder.
template_test="test/widget_test.dart"
if [[ -f "$template_test" ]] && /usr/bin/grep -q 'pumpWidget(const MyApp())' "$template_test"; then
  rm "$template_test"
fi

# Install the native security-scoped folder bridge generated for iPhone.
cp packaging/ios/AppDelegate.swift ios/Runner/AppDelegate.swift

# Keep the personal AltStore build separate from any future commercial app.
/usr/bin/perl -pi -e \
  's/app\.neoqbank\.neoQbank\.RunnerTests/app.neoqbank.private.RunnerTests/g; s/app\.neoqbank\.neoQbank/app.neoqbank.private/g' \
  "$project_file"

# file_picker 12 uses the modern iOS document picker. iOS 14 is the supported floor.
/usr/bin/perl -pi -e \
  's/IPHONEOS_DEPLOYMENT_TARGET = [0-9.]+;/IPHONEOS_DEPLOYMENT_TARGET = 14.0;/g' \
  "$project_file"
/usr/bin/perl -pi -e \
  "s/^# platform :ios, '[0-9.]+'/platform :ios, '14.0'/" \
  ios/Podfile

set_plist_value() {
  local key="$1"
  local type="$2"
  local value="$3"
  /usr/libexec/PlistBuddy -c "Set :${key} ${value}" "$info_plist" 2>/dev/null || \
    /usr/libexec/PlistBuddy -c "Add :${key} ${type} ${value}" "$info_plist"
}

set_plist_value CFBundleDisplayName string NEO-QBANK
set_plist_value LSSupportsOpeningDocumentsInPlace bool true
set_plist_value UIFileSharingEnabled bool true
set_plist_value ITSAppUsesNonExemptEncryption bool false

# flutter_secure_storage uses the iOS Keychain for the encrypted sync key.
cp packaging/ios/Runner.entitlements ios/Runner/Runner.entitlements
for config in ios/Flutter/Debug.xcconfig ios/Flutter/Release.xcconfig; do
  if ! /usr/bin/grep -q '^CODE_SIGN_ENTITLEMENTS=' "$config"; then
    printf '\nCODE_SIGN_ENTITLEMENTS=Runner/Runner.entitlements\n' >> "$config"
  fi
done

# Generate all required native icon sizes from the existing NEO-QBANK artwork.
icon_source="assets/branding/neo_qbank_neon_icon.png"
icon_dir="ios/Runner/Assets.xcassets/AppIcon.appiconset"
while IFS=' ' read -r filename pixels; do
  /usr/bin/sips -s format png -z "$pixels" "$pixels" "$icon_source" \
    --out "$icon_dir/$filename" >/dev/null
done <<'ICONS'
Icon-App-20x20@1x.png 20
Icon-App-20x20@2x.png 40
Icon-App-20x20@3x.png 60
Icon-App-29x29@1x.png 29
Icon-App-29x29@2x.png 58
Icon-App-29x29@3x.png 87
Icon-App-40x40@1x.png 40
Icon-App-40x40@2x.png 80
Icon-App-40x40@3x.png 120
Icon-App-60x60@2x.png 120
Icon-App-60x60@3x.png 180
Icon-App-76x76@1x.png 76
Icon-App-76x76@2x.png 152
Icon-App-83.5x83.5@2x.png 167
Icon-App-1024x1024@1x.png 1024
ICONS

echo "Configured private iOS target app.neoqbank.private."
