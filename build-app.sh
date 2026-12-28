#!/bin/sh
# Builds build/Fugma.app, signed with the one key made by release/make-key.sh. Without that key it is signed for this Mac only:
# macOS then sees every build as a new app, and it can't update itself.
set -e
cd "$(dirname "$0")"
KEY="Fugma Self-Signed"; security find-certificate -c "$KEY" >/dev/null 2>&1 || { KEY=-; echo "No signing key found, see release/make-key.sh"; }
swift build -c release -j 3 --product Tern
swift build -c release -j 3 --product tern-mcp
A=build/Fugma.app/Contents; mkdir -p "$A/MacOS" "$A/Resources"
# The icon is drawn in code, and only again when that code changes.
[ "$A/Resources/Tern.icns" -nt assets/icon.swift ] || swift assets/icon.swift "$A/Resources/Tern.icns"
# The typeface of the interface, with its license, and the mark at the top of the bar at the far left.
cp assets/inter/InterVariable.ttf docs/img/face.svg "$A/Resources/"; cp assets/inter/LICENSE.txt "$A/Resources/Inter-LICENSE.txt"
cp .build/release/Tern "$A/MacOS/Tern"; strip -x "$A/MacOS/Tern"
cp .build/release/tern-mcp "$A/MacOS/tern-mcp"; strip -x "$A/MacOS/tern-mcp"; codesign --force -s "$KEY" -i local.tern.mcp "$A/MacOS/tern-mcp"
cat > "$A/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.tern.editor</string><key>CFBundleName</key><string>Fugma</string><key>CFBundleDisplayName</key><string>Fugma</string><key>CFBundleIconFile</key><string>Tern</string><key>CFBundleExecutable</key><string>Tern</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>0.4.1</string><key>LSMinimumSystemVersion</key><string>15.0</string><key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key><array><dict><key>CFBundleTypeName</key><string>Design file</string><key>CFBundleTypeExtensions</key><array><string>fig</string></array><key>CFBundleTypeRole</key><string>Editor</string><key>LSHandlerRank</key><string>Alternate</string></dict><dict><key>CFBundleTypeName</key><string>Sketch file</string><key>CFBundleTypeExtensions</key><array><string>sketch</string></array><key>CFBundleTypeRole</key><string>Viewer</string><key>LSHandlerRank</key><string>Alternate</string></dict><dict><key>CFBundleTypeName</key><string>Picture</string><key>LSItemContentTypes</key><array><string>public.png</string><string>public.jpeg</string></array><key>CFBundleTypeRole</key><string>Viewer</string><key>LSHandlerRank</key><string>None</string></dict></array>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>Link to a layer</string><key>CFBundleURLSchemes</key><array><string>fugma</string></array></dict></array>
</dict></plist>
P
codesign --force -s "$KEY" build/Fugma.app
