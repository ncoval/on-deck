#!/bin/bash
# Builds "On Deck.app" with only Apple's Command Line Tools (no full Xcode needed).
#   One-time:  xcode-select --install
#   Then:      ./build.sh            -> build/On Deck.app
#              ./build.sh --install  -> also copies it to /Applications and opens it
set -euo pipefail
cd "$(dirname "$0")"

APP="build/On Deck.app"
ARCH="$(uname -m)"
SDK="$(xcrun --show-sdk-path --sdk macosx)"

# First build: create your private Config.swift from the template. It's gitignored.
# The app still builds and runs without a Google client (Test reminder works), but it
# can't read your calendar until you paste one in. See SETUP.md, step 2.
if [ ! -f OnDeck/Config.swift ]; then
  cp templates/Config.example.swift OnDeck/Config.swift
  echo "Created OnDeck/Config.swift from templates/Config.example.swift."
  echo "Paste your Google client ID and secret into it (SETUP.md, step 2), then rebuild."
fi

echo "Building On Deck for ${ARCH}…"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc \
  -O \
  -swift-version 5 \
  -parse-as-library \
  -module-name OnDeck \
  -target "${ARCH}-apple-macos14.0" \
  -sdk "$SDK" \
  OnDeck/*.swift \
  -o "$APP/Contents/MacOS/OnDeck"

# Bundle the alarm tones (OnDeck/Tones/*: the file names are the names in the picker).
if [ -d OnDeck/Tones ]; then
  mkdir -p "$APP/Contents/Resources/Tones"
  cp OnDeck/Tones/* "$APP/Contents/Resources/Tones/"
fi

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>OnDeck</string>
  <key>CFBundleIdentifier</key><string>app.ondeck.mac</string>
  <key>CFBundleName</key><string>On Deck</string>
  <key>CFBundleDisplayName</key><string>On Deck</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.2</string>
  <key>CFBundleVersion</key><string>3</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Ad-hoc signature so macOS will run it locally.
codesign --force --deep --sign - "$APP"
echo "Built: $(pwd)/$APP"

if [ "${1:-}" = "--install" ]; then
  pkill -x OnDeck 2>/dev/null || true
  rm -rf "/Applications/On Deck.app"
  cp -R "$APP" /Applications/
  echo "Installed to /Applications/On Deck.app"
  sleep 1
  open "/Applications/On Deck.app" || { sleep 2; open "/Applications/On Deck.app"; }
fi
