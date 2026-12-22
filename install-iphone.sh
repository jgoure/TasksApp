#!/bin/bash
# Builds the iPhone app, installs it on Jerry's iPhone and launches it.
# The phone must be unlocked and either plugged in or on the same Wi-Fi (paired with this Mac).
# Usage: ./install-iphone.sh [Debug|Release]
# The device ID comes from $IPHONE_ID, or else from .iphone-id (git-ignored) next to this script.
# Find it with: xcrun devicectl list devices
cd "$(dirname "$0")"
DEVICE="${IPHONE_ID:-$(cat .iphone-id 2>/dev/null | tr -d '[:space:]')}"
if [ -z "$DEVICE" ]; then
  echo "No iPhone ID. Set IPHONE_ID or put the ID from 'xcrun devicectl list devices' in .iphone-id."
  exit 1
fi
CONFIG="${1:-Release}"

line=$(xcrun devicectl list devices 2>/dev/null | grep "$DEVICE")
if [ -z "$line" ] || echo "$line" | grep -q "unavailable" || ! echo "$line" | grep -qE "available|connected"; then
  echo "iPhone isn't reachable. Unlock it and plug it in or join the same Wi-Fi as this Mac, then retry."
  exit 1
fi

# -allowProvisioningUpdates lets xcodebuild renew the free-team profile (7-day expiry) using the Xcode account.
xcodebuild -project Tasks.xcodeproj -scheme Tasks -configuration "$CONFIG" \
  -destination 'generic/platform=iOS' -derivedDataPath build/iphone -allowProvisioningUpdates build 2>&1 \
  | grep -E "error:|error |BUILD (SUCCEEDED|FAILED)" | sort -u | head -40 | tee /dev/stderr | grep -q "BUILD SUCCEEDED" || exit 1

APP="build/iphone/Build/Products/$CONFIG-iphoneos/Tasks.app"
xcrun devicectl device install app --device "$DEVICE" "$APP" || exit 1
xcrun devicectl device process launch --device "$DEVICE" com.jgoure.tasks >/dev/null 2>&1 \
  && echo "Installed and launched Tasks on the iPhone." \
  || echo "Installed Tasks on the iPhone. (Couldn't launch it, probably because the phone is locked; open it by hand.)"
