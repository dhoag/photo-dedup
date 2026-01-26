#!/bin/bash
# build-dmg.sh - Build distributable DMG for PhotoDedupApp

set -e

APP_NAME="PhotoDedupApp"
APP_BUNDLE="${APP_NAME}.app"
DMG_NAME="PhotoDedup"
DMG_FILE="${DMG_NAME}.dmg"
STAGING_DIR=".dmg-staging"

# Build the app first
echo "Building app..."
./build-app.sh

# Create staging directory
echo "Creating DMG staging directory..."
rm -rf "$STAGING_DIR"
mkdir -p "$STAGING_DIR"

# Copy app to staging
cp -R "$APP_BUNDLE" "$STAGING_DIR/"

# Create symlink to Applications folder
ln -s /Applications "$STAGING_DIR/Applications"

# Remove old DMG if exists
rm -f "$DMG_FILE"

# Create DMG
echo "Creating DMG..."
hdiutil create -volname "$DMG_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov -format UDZO \
    "$DMG_FILE"

# Cleanup
rm -rf "$STAGING_DIR"

echo ""
echo "Created: $DMG_FILE"
echo "Mount with: open $DMG_FILE"
