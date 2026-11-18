#!/bin/bash
# Builds the Mac app. Usage: ./build.sh [Debug|Release]
cd "$(dirname "$0")"
xcodebuild -project Tasks.xcodeproj -scheme Tasks -configuration "${1:-Debug}" -destination 'platform=macOS' -derivedDataPath build \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Development" PROVISIONING_PROFILE_SPECIFIER= build 2>&1 \
  | grep -E "error:|error |BUILD (SUCCEEDED|FAILED)" | sort -u | head -60
