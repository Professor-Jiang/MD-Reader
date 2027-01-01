#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# The generated offline bundle is committed, so Swift-only builds need no npm install.
if [ -x Editor/node_modules/.bin/esbuild ]; then
  npm --prefix Editor run build
fi
APP="$PWD/dist/MarkNote.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
ARCH="$(uname -m)"
mkdir -p "$PWD/.build/clang-module-cache"
swiftc -module-cache-path "$PWD/.build/clang-module-cache" -O -parse-as-library -module-name MarkNote -sdk "$SDK" -target "$ARCH-apple-macosx13.0" -I Sources/CSQLite Sources/MarkNote/*.swift -o "$APP/Contents/MacOS/MarkNote"
cp Sources/MarkNote/Resources/MarkNote.icns "$APP/Contents/Resources/MarkNote.icns"
cp Sources/MarkNote/Resources/editor.html "$APP/Contents/Resources/editor.html"
cp Sources/MarkNote/Resources/flow-tool.html "$APP/Contents/Resources/flow-tool.html"
cp Sources/MarkNote/Resources/json-tool.html "$APP/Contents/Resources/json-tool.html"
cp Sources/MarkNote/Resources/THIRD_PARTY_NOTICES.txt "$APP/Contents/Resources/THIRD_PARTY_NOTICES.txt"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MarkNote</string>
<key>CFBundleIdentifier</key><string>local.marknote.app</string>
<key>CFBundleIconFile</key><string>MarkNote.icns</string>
<key>CFBundleName</key><string>MarkNote</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.9.5</string>
<key>CFBundleVersion</key><string>46</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>Markdown 文档</string>
<key>CFBundleTypeRole</key><string>Editor</string>
<key>LSHandlerRank</key><string>Alternate</string>
<key>LSItemContentTypes</key><array><string>net.daringfireball.markdown</string></array>
</dict><dict><key>CFBundleTypeName</key><string>JSON 文档</string><key>CFBundleTypeRole</key><string>Editor</string><key>LSHandlerRank</key><string>Alternate</string><key>LSItemContentTypes</key><array><string>public.json</string></array></dict></array>
<key>UTImportedTypeDeclarations</key><array><dict>
<key>UTTypeIdentifier</key><string>net.daringfireball.markdown</string>
<key>UTTypeConformsTo</key><array><string>public.plain-text</string></array>
<key>UTTypeTagSpecification</key><dict>
<key>public.filename-extension</key><array><string>md</string><string>markdown</string></array>
<key>public.mime-type</key><string>text/markdown</string>
</dict></dict></array>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP"
printf 'Built %s\n' "$APP"
