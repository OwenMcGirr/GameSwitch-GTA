#!/bin/zsh
set -eu
cd "${0:A:h}"
bundle=build/GameSwitch.app
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
Android/build.sh
cp build/android/GameSwitchF1.apk "$bundle/Contents/Resources/"
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -O Sources/*.swift -o "$bundle/Contents/MacOS/GameSwitch"
cp Info.plist "$bundle/Contents/"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
