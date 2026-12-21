#!/bin/bash
# Picks the Xcode for the iOS release workflow and exports DEVELOPER_DIR.
#
# Preference order: /Applications/Xcode-27.2.app, then the newest installed Xcode 27.x
# (any /Applications/Xcode*.app). The chosen Xcode must ship an iOS SDK of at least
# MIN_IOS_SDK (27.1, needed for the iPhone Duo layouts). Fails fast with the list of
# installed Xcodes when nothing qualifies.
set -euo pipefail

MIN_XCODE_MAJOR="${MIN_XCODE_MAJOR:-27}"
MIN_IOS_SDK="${MIN_IOS_SDK:-27.1}"
PREFERRED="${PREFERRED_XCODE:-/Applications/Xcode-27.2.app}"

xcode_version() {
  /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$1/Contents/version.plist" 2>/dev/null || echo "0"
}

# version_lt A B: true when dotted version A sorts strictly before B.
version_lt() {
  [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | head -n1)" = "$1" ]
}

installed=()
for app in /Applications/Xcode*.app; do
  [ -d "$app" ] && installed+=("$app")
done

selected=""
selected_version="0"
if [ -d "$PREFERRED" ]; then
  selected="$PREFERRED"
  selected_version="$(xcode_version "$PREFERRED")"
else
  for app in "${installed[@]+"${installed[@]}"}"; do
    version="$(xcode_version "$app")"
    major="${version%%.*}"
    case "$major" in (*[!0-9]*|'') continue ;; esac
    [ "$major" -ge "$MIN_XCODE_MAJOR" ] || continue
    if version_lt "$selected_version" "$version"; then
      selected="$app"
      selected_version="$version"
    fi
  done
fi

describe_installed() {
  if [ "${#installed[@]}" -eq 0 ]; then
    echo "none"
    return
  fi
  local separator=""
  for app in "${installed[@]}"; do
    printf '%s%s (%s)' "$separator" "$(basename "$app")" "$(xcode_version "$app")"
    separator=", "
  done
}

if [ -z "$selected" ]; then
  echo "::error title=Xcode ${MIN_XCODE_MAJOR}.x not found::This runner has no Xcode ${MIN_XCODE_MAJOR}.x. Installed: $(describe_installed). Set the repository variable IOS_CI_RUNNER to a self-hosted macOS runner label that has Xcode 27.2 installed, or wait for GitHub-hosted images to ship it."
  exit 1
fi

developer_dir="$selected/Contents/Developer"
sdk_version="$(DEVELOPER_DIR="$developer_dir" xcrun --sdk iphoneos --show-sdk-version 2>/dev/null || echo "0")"
if version_lt "$sdk_version" "$MIN_IOS_SDK"; then
  echo "::error title=iOS SDK too old::$(basename "$selected") ($selected_version) ships iOS SDK $sdk_version but the app needs $MIN_IOS_SDK or newer. Installed Xcodes: $(describe_installed)."
  exit 1
fi

echo "Using $(basename "$selected") ($selected_version) with iOS SDK $sdk_version"
if [ -n "${GITHUB_ENV:-}" ]; then
  echo "DEVELOPER_DIR=$developer_dir" >> "$GITHUB_ENV"
fi
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "developer_dir=$developer_dir"
    echo "xcode_version=$selected_version"
    echo "ios_sdk_version=$sdk_version"
  } >> "$GITHUB_OUTPUT"
fi
