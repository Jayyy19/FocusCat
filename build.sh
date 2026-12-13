#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$ROOT_DIR/FocusCat.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" /tmp/swift_cache

cp "$ROOT_DIR/FocusCat/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
rm -rf "$RESOURCES_DIR/Sprites"
cp -R "$ROOT_DIR/FocusCat/Resources/Sprites" "$RESOURCES_DIR/Sprites"

swiftc \
  -O \
  -module-cache-path /tmp/swift_cache \
  -framework AppKit \
  -framework QuartzCore \
  -framework CoreGraphics \
  -o "$MACOS_DIR/FocusCat" \
  "$ROOT_DIR/FocusCat/Sources/SpriteStore.swift" \
  "$ROOT_DIR/FocusCat/Sources/ScreenEnvironment.swift" \
  "$ROOT_DIR/FocusCat/Sources/CatBrain.swift" \
  "$ROOT_DIR/FocusCat/Sources/PetWindow.swift" \
  "$ROOT_DIR/FocusCat/Sources/PetView.swift" \
  "$ROOT_DIR/FocusCat/Sources/AppDelegate.swift" \
  "$ROOT_DIR/FocusCat/Sources/main.swift"

codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true

echo "Built $APP_DIR"
