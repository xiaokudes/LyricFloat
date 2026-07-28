#!/bin/zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/.build/self-tests"
DEFAULT_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk"
COMPATIBLE_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk"

if [[ -d "$COMPATIBLE_SDK" ]]; then
  SDK_PATH="$COMPATIBLE_SDK"
else
  SDK_PATH="$DEFAULT_SDK"
fi

mkdir -p "$BUILD_DIR/ModuleCache"

CLANG_MODULE_CACHE_PATH="$BUILD_DIR/ModuleCache" \
  swiftc \
    -sdk "$SDK_PATH" \
    -target arm64-apple-macosx13.0 \
    -swift-version 5 \
    -parse-as-library \
    "$PROJECT_DIR/Sources/LyricFloat/Core/Models.swift" \
    "$PROJECT_DIR/Sources/LyricFloat/Core/LRCParser.swift" \
    "$PROJECT_DIR/Sources/LyricFloat/Core/LyricLanguageDetector.swift" \
    "$PROJECT_DIR/Sources/LyricFloat/Core/LineDisplayStabilizer.swift" \
    "$PROJECT_DIR/Sources/LyricFloat/Core/PlaybackSynchronizer.swift" \
    "$PROJECT_DIR/Sources/LyricFloat/Core/WindowFrameConstraint.swift" \
    "$PROJECT_DIR/Sources/LyricFloat/Lyrics/LyricsCache.swift" \
    "$PROJECT_DIR/Sources/LyricFloat/Lyrics/LRCLIBClient.swift" \
    "$PROJECT_DIR/Sources/LyricFloat/Lyrics/NeteaseLyricsClient.swift" \
    "$PROJECT_DIR/Tests/SelfTestMain.swift" \
    -o "$BUILD_DIR/LyricFloatSelfTests"

"$BUILD_DIR/LyricFloatSelfTests"
