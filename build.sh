#!/bin/bash
set -eu
cd "$(dirname "$0")"
bundle=".build/Desmond’s Cleanup.app"
app="$bundle/Contents"
mkdir -p "$app/MacOS" "$app/Resources" .build/DesmondCleanup.iconset
flags=(-swift-version 5 -target "$(uname -m)-apple-macosx15.0")
swiftc "${flags[@]}" Sources/{Model,Locations,Design,Coverage}.swift Tools/Icon.swift -o .build/Icon
.build/Icon
iconutil -c icns .build/DesmondCleanup.iconset -o "$app/Resources/DesmondCleanup.icns"
cp Resources/Info.plist "$app/"
cp Resources/*.txt "$app/Resources/"
if [[ -f Resources/AppIcon.png ]]; then cp Resources/AppIcon.png "$app/Resources/"; fi
swiftc "${flags[@]}" -O -whole-module-optimization Sources/*.swift -o "$app/MacOS/DesmondCleanup"
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --strict --verbose=1 "$bundle"
echo "Built $PWD/$bundle"
