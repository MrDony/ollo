#!/bin/bash
#
# Makes the files of a release in dist/, for the version in the VERSION file:
#
#   Ollo-X.Y.Z.dmg          drag-to-Applications download
#   Ollo-X.Y.Z.zip          what scripts/install.sh downloads
#   Ollo-X.Y.Z.zip.sha256   its checksum
#
# Every release must be signed with the same certificate. macOS ties the Screen
# Recording permission to it, so a different one makes every user grant it again.
set -euo pipefail

cd "$(dirname "$0")/.."
VERSION="$(cat VERSION)"
IDENTITY="${OLLO_SIGNING_IDENTITY:-Ollo Local Signing}"

if ! security find-identity -p codesigning | grep -q "\"$IDENTITY\""; then
    echo "error: no \"$IDENTITY\" certificate. Releases are not built ad hoc." >&2
    exit 1
fi
if ! grep -q "^## $VERSION" CHANGELOG.md; then
    echo "error: CHANGELOG.md has no \"## $VERSION\" section." >&2
    exit 1
fi

OLLO_UNIVERSAL=1 scripts/build-app.sh

APP=".build/app/Ollo.app"
rm -rf dist
mkdir -p dist/dmg
ditto -c -k --keepParent "$APP" "dist/Ollo-$VERSION.zip"
(cd dist && shasum -a 256 "Ollo-$VERSION.zip" > "Ollo-$VERSION.zip.sha256")
cp -R "$APP" dist/dmg/
ln -s /Applications dist/dmg/Applications
hdiutil create -quiet -volname "Ollo $VERSION" -srcfolder dist/dmg -format UDZO "dist/Ollo-$VERSION.dmg"
rm -rf dist/dmg

echo
ls -lh dist
echo
echo "To publish: tag v$VERSION, push the tag, and attach these three files to a"
echo "GitHub release with the same name."
