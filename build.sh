#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

APP_NAME="ECS DevKit"
APP_DIR="$SCRIPT_DIR/build/${APP_NAME}.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

# 1. Build local-debug-gen from bundled source
echo "Building local-debug-gen..."
(cd "$SCRIPT_DIR/bundled/local-debug-gen" && go build -o "$RESOURCES_DIR/local-debug-gen" .)

# 2. Bundle the env template
cp "$SCRIPT_DIR/bundled/debug.env.template" "$RESOURCES_DIR/debug.env.template"

# 3. Build ECS DevKit Swift binary
echo "Building ECS DevKit..."
swift build -c release 2>&1

# 4. Assemble .app bundle
cp ".build/release/ECSDevKit" "$MACOS_DIR/ECSDevKit"
cp "Info.plist" "$CONTENTS_DIR/Info.plist"

echo ""
echo "✅ Built: $APP_DIR"

# Auto-install to /Applications if already installed there
INSTALLED="/Applications/${APP_NAME}.app"
if [[ -d "$INSTALLED" ]]; then
    echo "Updating $INSTALLED ..."
    rm -rf "$INSTALLED"
    cp -r "$APP_DIR" "$INSTALLED"
    echo "✅ Installed to /Applications/"
else
    echo ""
    echo "Install to /Applications:"
    echo "  cp -r \"$APP_DIR\" /Applications/"
fi

echo ""
echo "Run:"
echo "  open \"$INSTALLED\""
