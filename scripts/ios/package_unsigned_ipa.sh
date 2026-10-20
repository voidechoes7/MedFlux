#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$project_root"

app_path="build/ios/iphoneos/Runner.app"
output_dir="artifacts/ios"
staging_dir="build/ios/altstore"
full_version="$(awk '/^version:/ {print $2}' pubspec.yaml)"
app_version="${full_version%%+*}"
if [[ -z "$app_version" ]]; then
  echo "Could not read application version from pubspec.yaml." >&2
  exit 1
fi
ipa_path="$output_dir/NEO-QBANK-iOS-${app_version}-AltStore.ipa"

if [[ ! -d "$app_path" ]]; then
  echo "Missing $app_path. Build the release iOS application first." >&2
  exit 1
fi

rm -rf "$staging_dir"
mkdir -p "$staging_dir/Payload" "$output_dir"
/usr/bin/ditto "$app_path" "$staging_dir/Payload/Runner.app"
(
  cd "$staging_dir"
  /usr/bin/zip -qry "$project_root/$ipa_path" Payload
)

/usr/bin/shasum -a 256 "$ipa_path" | /usr/bin/tee "$output_dir/SHA256.txt"
echo "Created unsigned AltStore package: $ipa_path"
