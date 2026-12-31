#!/bin/bash
# Builds the app for Apple silicon and Intel, signs it for this Mac only (ad hoc) and packs it.
# Result: dist/Palmpost.app, a DMG, a zip and SHA256SUMS. Nothing is installed and nothing is sent.
set -euo pipefail
cd "$(dirname "$0")/.."
NAME=Palmpost
ID=io.github.draarivpatel-ui.palmpost
VERSION=$(cat VERSION)
OUT=dist
APP="$OUT/$NAME.app"

swift build -c release --arch arm64 --arch x86_64 -Xswiftc -DSHIPPING --scratch-path .build/ship
BIN=$(swift build -c release --arch arm64 --arch x86_64 -Xswiftc -DSHIPPING --scratch-path .build/ship --show-bin-path)/$NAME

rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$NAME"
strip -Sx "$APP/Contents/MacOS/$NAME"
cp Sources/PadUI/Resources/PalmpostSign.ttf LICENSE "$APP/Contents/Resources/"
"$BIN" --pictures "$OUT/icon.iconset" --icon
iconutil -c icns "$OUT/icon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
rm -r "$OUT/icon.iconset"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundleExecutable</key><string>$NAME</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict></plist>
P
plutil -lint -s "$APP/Contents/Info.plist"
codesign --force --sign - --options runtime --identifier "$ID" "$APP"
codesign --verify --strict "$APP"

ditto -c -k --keepParent "$APP" "$OUT/$NAME-$VERSION.zip"
STAGE=$(mktemp -d)
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "$NAME" -srcfolder "$STAGE" -format UDZO -ov "$OUT/$NAME-$VERSION.dmg"
rm -r "$STAGE"
(cd "$OUT" && shasum -a 256 "$NAME-$VERSION.dmg" "$NAME-$VERSION.zip" > SHA256SUMS && cat SHA256SUMS)
