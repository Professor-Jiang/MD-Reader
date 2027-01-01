#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh
STAGING="$(mktemp -d /tmp/marknote-dmg.XXXXXX)"
trap 'rm -rf "$STAGING"' EXIT
ditto dist/MarkNote.app "$STAGING/MarkNote.app"
ln -s /Applications "$STAGING/Applications"
ARCH="$(uname -m)"
hdiutil create -volname "MarkNote" -srcfolder "$STAGING" -ov -format UDZO "dist/MarkNote-${ARCH}.dmg"
