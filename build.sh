#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$ROOT_DIR/dist/GemiGravityPet.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"
APP_VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION" 2>/dev/null || echo "1.0")"
[ -z "$APP_VERSION" ] && APP_VERSION="1.0"
COMMIT_SHA="${GEMIGRAVITY_COMMIT:-$(git -C "$ROOT_DIR" rev-parse --short=7 HEAD 2>/dev/null || echo "")}"

rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES"

cat > "$CONTENTS/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>GemiGravityPet</string>
  <key>CFBundleIconFile</key>
  <string>AppIconWhite</string>
  <key>CFBundleIdentifier</key>
  <string>dev.gemigravity.pet</string>
  <key>CFBundleName</key>
  <string>GemiGravity Pet</string>
  <key>CFBundleVersion</key>
  <string>${APP_VERSION}</string>
  <key>CFBundleShortVersionString</key>
  <string>${APP_VERSION}</string>
  <key>GemiGravityCommit</key>
  <string>${COMMIT_SHA}</string>
  <key>GemiGravityRepo</key>
  <string>viniroque3/gemigravity-pet</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSMicrophoneUsageDescription</key>
  <string>GemiGravity Pet uses the microphone to listen to your voice commands.</string>
  <key>NSSpeechRecognitionUsageDescription</key>
  <string>GemiGravity Pet uses macOS speech recognition to transcribe your commands.</string>
</dict>
</plist>
EOF

cp "$ROOT_DIR/web/pet.html" "$RESOURCES/pet.html"
cp "$ROOT_DIR/web/mobile.html" "$RESOURCES/mobile.html"
if [ -f "$ROOT_DIR/assets/AppIconWhite.icns" ]; then
  cp "$ROOT_DIR/assets/AppIconWhite.icns" "$RESOURCES/AppIconWhite.icns"
fi

swiftc -O -swift-version 5 \
  -framework Cocoa \
  -framework Network \
  -framework Speech \
  -framework AVFoundation \
  -framework CoreImage \
  -framework Security \
  -framework ApplicationServices \
  "$ROOT_DIR/Sources/PetCanvasView.swift" \
  "$ROOT_DIR/Sources/PetOverlayUI.swift" \
  "$ROOT_DIR/Sources/main.swift" \
  -o "$MACOS/GemiGravityPet"

chmod +x "$MACOS/GemiGravityPet"
codesign --force --deep --sign - "$APP_DIR" 2>/dev/null || true
echo "Built: $APP_DIR"
