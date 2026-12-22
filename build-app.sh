#!/bin/bash
# build-app.sh - Build PhotoDedupApp.app bundle using Swift Package Manager

set -e

APP_NAME="PhotoDedupApp"
BUILD_DIR=".build/release"
APP_BUNDLE="${APP_NAME}.app"

# Build with SPM
echo "Building with Swift Package Manager..."
swift build -c release

# Create .app bundle structure
echo "Creating app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

# Copy executable
cp "$BUILD_DIR/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/"

# Copy icon
if [ -f "AppIcon.icns" ]; then
    cp "AppIcon.icns" "$APP_BUNDLE/Contents/Resources/"
    echo "Icon copied to app bundle"
fi

# Create Info.plist
cat > "$APP_BUNDLE/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>PhotoDedupApp</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.davehoag.photo-dedup.app</string>
    <key>CFBundleName</key>
    <string>Photo Dedup</string>
    <key>CFBundleVersion</key>
    <string>1.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSPhotoLibraryUsageDescription</key>
    <string>Photo Dedup needs access to your Photos library to find and remove duplicate photos.</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

echo "Built: $APP_BUNDLE"
echo "Run with: open $APP_BUNDLE"
