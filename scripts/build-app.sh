#!/bin/bash
#
# Builds Ollo.app (with ollo-cli inside it) and signs it.
#
#   scripts/build-app.sh            build to .build/app/Ollo.app
#   scripts/build-app.sh --install  also copy it to ~/Applications/Ollo.app
#
# The version is in the VERSION file. OLLO_UNIVERSAL=1 builds for both Apple silicon
# and Intel (slower; releases use it).
#
# Signing: macOS ties the Screen Recording permission to the app's signature. An
# ad-hoc signature changes on every build, which resets the permission each time.
# This script signs with a certificate named "Ollo Local Signing" so the signature
# stays the same. Create it once with scripts/make-signing-cert.sh. Without it the
# app is still built, but ad-hoc signed.
set -euo pipefail

cd "$(dirname "$0")/.."

IDENTITY="${OLLO_SIGNING_IDENTITY:-Ollo Local Signing}"
APP=".build/app/Ollo.app"
VERSION="$(cat VERSION)"
ARCHS=()
if [ "${OLLO_UNIVERSAL:-}" = "1" ]; then
    ARCHS=(--arch arm64 --arch x86_64)
fi

# (The odd expansion is for macOS's old bash, which trips on an empty array.)
swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --product Ollo
swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --product ollo-cli
BIN="$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN/Ollo" "$APP/Contents/MacOS/Ollo"
cp "$BIN/ollo-cli" "$APP/Contents/MacOS/ollo-cli"
cp -R "$BIN/Ollo_Ollo.bundle" "$APP/Contents/Resources/"
cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Ollo</string>
    <key>CFBundleIdentifier</key><string>dev.ollo.Ollo</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleName</key><string>Ollo</string>
    <key>CFBundleDisplayName</key><string>Ollo</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

if security find-identity -p codesigning | grep -q "\"$IDENTITY\""; then
    SIGN="$IDENTITY"
    echo "Signing with \"$IDENTITY\""
else
    SIGN="-"
    echo "warning: no \"$IDENTITY\" certificate found, signing ad hoc."
    echo "         macOS will ask for Screen Recording permission again after every build."
    echo "         Run scripts/make-signing-cert.sh once to fix that."
fi

# The hardened runtime stops other programs loading their code into these, where it
# would have Ollo's permission to see the screen.
codesign --force --options runtime --sign "$SIGN" --identifier dev.ollo.Ollo.cli "$APP/Contents/MacOS/ollo-cli"
codesign --force --options runtime --sign "$SIGN" --identifier dev.ollo.Ollo "$APP"
codesign --verify --strict "$APP"

echo
codesign -d -r- "$APP" 2>&1 | grep "designated" || true
echo "Built $APP"

if [ "${1:-}" = "--install" ]; then
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/Ollo.app"
    cp -R "$APP" "$HOME/Applications/Ollo.app"
    # Make Finder and System Settings pick up the icon right away.
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
        -f "$HOME/Applications/Ollo.app" >/dev/null 2>&1 || true
    echo "Installed ~/Applications/Ollo.app"
    echo "MCP command path: $HOME/Applications/Ollo.app/Contents/MacOS/ollo-cli"
fi
