# SETUP.md — Building MyAgentsLimit from source

Prerequisites: macOS 14+, Xcode 15+, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
```

## 1. Generate the project

```bash
xcodegen generate
# XcodeGen strips the widget's NSExtension key on every generate — put it back:
plutil -insert NSExtension -json '{"NSExtensionPointIdentifier":"com.apple.widgetkit-extension"}' Widget/Info.plist
```

## 2. Build

Unsigned (simplest, works on any Mac):

```bash
xcodebuild -project MyAgentsLimit.xcodeproj -scheme MyAgentsLimitApp \
  -configuration Release -derivedDataPath build \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO \
  build
```

Or just run `./build.sh`, which wraps both steps.

## 3. Install

```bash
cp -R "build/Build/Products/Release/MyAgentsLimit.app" /Applications/
open "/Applications/MyAgentsLimit.app"
```

Unsigned/ad-hoc builds are blocked by Gatekeeper on first launch:
right-click the app → **Open**, or System Settings → Privacy & Security →
**Open Anyway**.

On first launch the onboarding wizard walks you through connecting your
accounts — click **Always Allow** on the Keychain prompt (once per account).
Accounts from Codex (`codex login`) and Kimi (`kimi login`) CLIs are
discovered automatically; extra Claude accounts come from
[clausona](https://github.com/Cryptoverso/clausona) profiles.

To add the desktop widgets: right-click the desktop → **Edit Widgets** →
search **MyAgentsLimit**.

## Run the tests

```bash
xcodebuild -project MyAgentsLimit.xcodeproj -scheme MyAgentsLimitTests \
  -configuration Debug -derivedDataPath build \
  -destination 'platform=macOS' \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO \
  test
```

## Build + Nuke + Install (local Release testing)

macOS caches widget extensions aggressively (binary, timeline, rendering).
After changing widget code, the nuke below is mandatory — without it the old
widget stays in memory.

```bash
# Build
xcodegen generate && \
plutil -insert NSExtension -json '{"NSExtensionPointIdentifier":"com.apple.widgetkit-extension"}' Widget/Info.plist 2>/dev/null; \
xcodebuild -project MyAgentsLimit.xcodeproj -scheme MyAgentsLimitApp -configuration Release -derivedDataPath build CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO build 2>&1 | tail -3 && \

# Nuke: kill processes + widget caches
killall MyAgentsLimit 2>/dev/null; killall NotificationCenter 2>/dev/null; killall chronod 2>/dev/null; \
rm -rf /private/var/folders/d6/*/0/com.apple.chrono 2>/dev/null; \
rm -rf /private/var/folders/d6/*/T/com.apple.chrono 2>/dev/null; \
rm -rf /private/var/folders/d6/*/C/com.apple.chrono 2>/dev/null; \
pluginkit -r -i com.cryptoverso.myagentslimit.widget 2>/dev/null; \

# Install + register + launch
sleep 2 && \
rm -rf "/Applications/MyAgentsLimit.app" && \
cp -R "build/Build/Products/Release/MyAgentsLimit.app" /Applications/ && \
codesign --force --sign - --entitlements Widget/Widget.entitlements "/Applications/MyAgentsLimit.app/Contents/PlugIns/MyAgentsLimitWidgetExtension.appex" && \
codesign --force --sign - --entitlements App/App.entitlements "/Applications/MyAgentsLimit.app" && \
/System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister -f -R "/Applications/MyAgentsLimit.app" && \
sleep 2 && \
open "/Applications/MyAgentsLimit.app"
```

After installing, remove old widgets from the desktop and add fresh ones.

## Clean reset (wipe all app state)

```bash
killall MyAgentsLimit 2>/dev/null
rm -rf ~/Library/Application\ Support/com.myagentslimit.shared
rm -rf ~/Library/Caches/com.cryptoverso.myagentslimit
defaults delete com.cryptoverso.myagentslimit 2>/dev/null
```

Then relaunch — the app starts fresh and replays onboarding.
