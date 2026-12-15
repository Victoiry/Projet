#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ "$(uname -s)" != Darwin ]]; then
  echo 'Ce test d’intégration MailKit nécessite macOS.' >&2
  exit 2
fi
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
APP="$TMP/MailTradIntegration.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/Resources/mailtrad-core.js" "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>MailTradIntegration</string>
  <key>CFBundleIdentifier</key><string>com.victoiry.mailtrad.integration</string>
  <key>CFBundleName</key><string>MailTradIntegration</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
</dict></plist>
PLIST
swiftc \
  -parse-as-library \
  -swift-version 5 \
  -target x86_64-apple-macosx15.0 \
  "$ROOT/Extension/MailTradExtension.swift" \
  "$ROOT/Shared/Bridge.swift" \
  "$ROOT/Shared/Core.swift" \
  "$ROOT/tests/extension_integration.swift" \
  -framework AppKit \
  -framework MailKit \
  -framework JavaScriptCore \
  -framework CryptoKit \
  -o "$APP/Contents/MacOS/MailTradIntegration"
"$APP/Contents/MacOS/MailTradIntegration" "$ROOT/fixtures/demo.eml"