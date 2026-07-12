#!/bin/zsh
# Builds BableApp in release mode and assembles Bable.app in the repo root.
set -euo pipefail

cd "$(dirname "$0")/.."

swift build -c release --product BableApp

APP=Bable.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/BableApp "$APP/Contents/MacOS/Bable"
cp assets/Bable.icns "$APP/Contents/Resources/Bable.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Bable</string>
    <key>CFBundleIdentifier</key>
    <string>org.bable.app</string>
    <key>CFBundleName</key>
    <string>Bable</string>
    <key>CFBundleDisplayName</key>
    <string>Bable</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>Bable</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>GPS data file</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>com.topografix.gpx</string>
                <string>com.google.earth.kml</string>
                <string>com.google.earth.kmz</string>
                <string>public.comma-separated-values-text</string>
            </array>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>gpx</string>
                <string>kml</string>
                <string>kmz</string>
                <string>tcx</string>
                <string>fit</string>
                <string>csv</string>
                <string>nmea</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built $PWD/$APP"
