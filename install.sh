#!/bin/bash
# Builds the Mac app and installs it in /Applications, restarting it if it was running.
cd "$(dirname "$0")"
./build.sh Release | tee /dev/stderr | grep -q "BUILD SUCCEEDED" || exit 1
osascript -e 'tell application id "com.jgoure.tasks" to quit' 2>/dev/null; sleep 1
rm -rf /Applications/Tasks.app
ditto build/Build/Products/Release/Tasks.app /Applications/Tasks.app
open /Applications/Tasks.app
echo "Installed /Applications/Tasks.app"
