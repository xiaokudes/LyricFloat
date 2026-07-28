#!/bin/zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_ROOT="$PROJECT_DIR/.build/packaging"
DIST_DIR="$PROJECT_DIR/dist"
APP_DIR="$DIST_DIR/浮词.app"
CONTENTS_DIR="$APP_DIR/Contents"
DMG_STAGE="$BUILD_ROOT/dmg-root"
DEFAULT_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk"
COMPATIBLE_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk"

if [[ -d "$COMPATIBLE_SDK" ]]; then
  SDK_PATH="$COMPATIBLE_SDK"
else
  SDK_PATH="$DEFAULT_SDK"
fi

if [[ "$DIST_DIR" != "$PROJECT_DIR/dist" || "$BUILD_ROOT" != "$PROJECT_DIR/.build/packaging" ]]; then
  echo "Refusing to clean unexpected paths."
  exit 2
fi

rm -rf "$DIST_DIR" "$BUILD_ROOT"
mkdir -p "$CONTENTS_DIR/MacOS" "$CONTENTS_DIR/Resources" "$DMG_STAGE"
mkdir -p "$PROJECT_DIR/.build/ModuleCache" "$PROJECT_DIR/.build/Cache"

echo "Building LyricFloat for ARM64…"
XDG_CACHE_HOME="$PROJECT_DIR/.build/Cache" \
CLANG_MODULE_CACHE_PATH="$PROJECT_DIR/.build/ModuleCache" \
SDKROOT="$SDK_PATH" \
  swift build \
    --disable-sandbox \
    --sdk "$SDK_PATH" \
    --arch arm64 \
    -c release

BINARY="$PROJECT_DIR/.build/arm64-apple-macosx/release/LyricFloat"
if [[ ! -x "$BINARY" ]]; then
  echo "Release binary was not produced at $BINARY"
  exit 3
fi

ditto "$BINARY" "$CONTENTS_DIR/MacOS/LyricFloat"
ditto "$PROJECT_DIR/Packaging/Info.plist" "$CONTENTS_DIR/Info.plist"

echo "Generating application icon…"
mkdir -p "$BUILD_ROOT/ModuleCache" "$BUILD_ROOT/AppIcon.iconset"
CLANG_MODULE_CACHE_PATH="$BUILD_ROOT/ModuleCache" \
  swiftc \
    -sdk "$SDK_PATH" \
    -target arm64-apple-macosx13.0 \
    "$PROJECT_DIR/Scripts/generate_icon.swift" \
    -o "$BUILD_ROOT/generate_icon"

"$BUILD_ROOT/generate_icon" "$BUILD_ROOT/AppIcon-1024.png"

sips -z 16 16 "$BUILD_ROOT/AppIcon-1024.png" --out "$BUILD_ROOT/AppIcon.iconset/icon_16x16.png" >/dev/null
sips -z 32 32 "$BUILD_ROOT/AppIcon-1024.png" --out "$BUILD_ROOT/AppIcon.iconset/icon_16x16@2x.png" >/dev/null
sips -z 32 32 "$BUILD_ROOT/AppIcon-1024.png" --out "$BUILD_ROOT/AppIcon.iconset/icon_32x32.png" >/dev/null
sips -z 64 64 "$BUILD_ROOT/AppIcon-1024.png" --out "$BUILD_ROOT/AppIcon.iconset/icon_32x32@2x.png" >/dev/null
sips -z 128 128 "$BUILD_ROOT/AppIcon-1024.png" --out "$BUILD_ROOT/AppIcon.iconset/icon_128x128.png" >/dev/null
sips -z 256 256 "$BUILD_ROOT/AppIcon-1024.png" --out "$BUILD_ROOT/AppIcon.iconset/icon_128x128@2x.png" >/dev/null
sips -z 256 256 "$BUILD_ROOT/AppIcon-1024.png" --out "$BUILD_ROOT/AppIcon.iconset/icon_256x256.png" >/dev/null
sips -z 512 512 "$BUILD_ROOT/AppIcon-1024.png" --out "$BUILD_ROOT/AppIcon.iconset/icon_256x256@2x.png" >/dev/null
sips -z 512 512 "$BUILD_ROOT/AppIcon-1024.png" --out "$BUILD_ROOT/AppIcon.iconset/icon_512x512.png" >/dev/null
ditto "$BUILD_ROOT/AppIcon-1024.png" "$BUILD_ROOT/AppIcon.iconset/icon_512x512@2x.png"
if [[ -f "$PROJECT_DIR/Packaging/AppIcon.icns" ]]; then
  # macOS 26.5 iconutil currently rejects even iconsets it just extracted.
  # Keep the verified original icon as the reproducible packaging asset.
  ditto "$PROJECT_DIR/Packaging/AppIcon.icns" "$CONTENTS_DIR/Resources/AppIcon.icns"
else
  xattr -cr "$BUILD_ROOT/AppIcon.iconset"
  iconutil -c icns "$BUILD_ROOT/AppIcon.iconset" -o "$CONTENTS_DIR/Resources/AppIcon.icns"
fi

echo "Signing application…"
codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

echo "Creating DMG…"
ditto "$APP_DIR" "$DMG_STAGE/浮词.app"
ln -s /Applications "$DMG_STAGE/Applications"
ditto "$PROJECT_DIR/Packaging/安装说明.txt" "$DMG_STAGE/安装说明.txt"

hdiutil create \
  -volname "浮词 LyricFloat" \
  -srcfolder "$DMG_STAGE" \
  -ov \
  -format UDZO \
  "$DIST_DIR/LyricFloat.dmg"

echo
echo "Build complete:"
echo "  App: $APP_DIR"
echo "  DMG: $DIST_DIR/LyricFloat.dmg"
lipo -info "$CONTENTS_DIR/MacOS/LyricFloat"
