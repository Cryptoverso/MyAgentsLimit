#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_DIR"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

echo -e "${BLUE}=== MyAgentsLimit — Build ===${NC}"

# 1. Check Xcode
if ! xcode-select -p | grep -q "Xcode.app"; then
    echo -e "${RED}Xcode.app is required. Install it from the Mac App Store.${NC}"
    echo "Then run: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
    exit 1
fi

# 2. Check/install XcodeGen
if ! command -v xcodegen &> /dev/null; then
    echo -e "${BLUE}Installing XcodeGen via Homebrew...${NC}"
    brew install xcodegen
fi

# 3. Generate Xcode project
echo -e "${BLUE}Generating Xcode project...${NC}"
xcodegen generate

# XcodeGen strips the widget's NSExtension key on every generate; without it
# the widget gallery shows nothing.
plutil -insert NSExtension \
    -json '{"NSExtensionPointIdentifier":"com.apple.widgetkit-extension"}' \
    Widget/Info.plist 2>/dev/null || true

# 4. Build
echo -e "${BLUE}Building...${NC}"
xcodebuild \
    -project MyAgentsLimit.xcodeproj \
    -scheme MyAgentsLimitApp \
    -configuration Release \
    -derivedDataPath build \
    build 2>&1 | tail -20

# 5. Find the built app
APP_PATH=$(find build -name "MyAgentsLimit.app" -type d | head -1)

if [ -n "$APP_PATH" ]; then
    echo ""
    echo -e "${GREEN}Build OK!${NC}"
    echo -e "App: ${BLUE}$APP_PATH${NC}"
    echo ""
    echo "To install:"
    echo "  cp -R \"$APP_PATH\" /Applications/"
    echo "  open \"/Applications/MyAgentsLimit.app\""
else
    echo -e "${RED}Build failed. Check the errors above.${NC}"
    exit 1
fi
