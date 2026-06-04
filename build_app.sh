#!/bin/bash
# Build and package ClipCat as a proper macOS .app bundle
set -e

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$PROJECT_DIR/.build"
APP_NAME="ClipCat"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"

echo "🔧 Building Release..."
swift build -c release

echo "📦 Creating app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

# Copy executable
cp "$BUILD_DIR/release/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

# Copy Info.plist (with hardcoded values for standalone bundle)
cp "$PROJECT_DIR/ClipCat/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

# Compile Asset Catalog with actool (generates Assets.car for app icon)
ASSETS_DIR="$PROJECT_DIR/ClipCat/Assets.xcassets"
if [ -d "$ASSETS_DIR" ]; then
    ACTOOL_OUTPUT=$(mktemp -d)
    echo "🎨 Compiling Asset Catalog..."
    actool \
        --compile "$APP_BUNDLE/Contents/Resources" \
        --platform macosx \
        --minimum-deployment-target 15.0 \
        --target-device mac \
        --app-icon AppIcon \
        --output-partial-info-plist "$ACTOOL_OUTPUT/partial.plist" \
        "$ASSETS_DIR" 2>&1 | tail -1
    rm -rf "$ACTOOL_OUTPUT"
fi

# Create PkgInfo
echo -n "APPL????" > "$APP_BUNDLE/Contents/PkgInfo"

SIZE=$(du -sh "$APP_BUNDLE" | cut -f1)
echo ""
echo "✅ $APP_NAME.app created ($SIZE)"
echo "   Location: $APP_BUNDLE"
echo ""
echo "🚀 Run:  open \"$APP_BUNDLE\""
echo "📌 Tip:  Drag to /Applications for permanent install"
echo ""
echo "⚠️  First run: grant Accessibility permission"
echo "   System Settings → Privacy & Security → Accessibility → + ClipCat"
echo "   (required for global hotkey ⌘⇧V and direct paste)"
