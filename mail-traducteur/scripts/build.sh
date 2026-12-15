#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ "$(uname -s)" != Darwin ]]; then
  echo 'La compilation native et le DMG nécessitent macOS et Xcode 16 ou plus récent.' >&2
  exit 2
fi
if ! command -v xcodebuild >/dev/null; then
  echo 'Xcode est requis (xcode-select --install ne suffit pas pour MailKit/Translation).' >&2
  exit 2
fi
for tool in codesign ditto lipo; do
  if ! command -v "$tool" >/dev/null; then
    echo "Outil macOS manquant : $tool" >&2
    exit 2
  fi
done
XCODE_VERSION="$(xcodebuild -version | awk '/^Xcode / { print $2; exit }')"
if [[ -z "$XCODE_VERSION" ]] || (( ${XCODE_VERSION%%.*} < 16 )); then
  echo "Xcode 16+ requis ; version détectée : ${XCODE_VERSION:-inconnue}" >&2
  exit 2
fi

DERIVED="$ROOT/build/DerivedData"
APP="$ROOT/build/MailTrad.app"
EXTENSION="$APP/Contents/PlugIns/MailTradExtension.appex"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
mkdir -p "$ROOT/build"
xcodebuild -project "$ROOT/MailTrad.xcodeproj" -scheme MailTrad -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$DERIVED" \
  ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO build
rm -rf "$APP"
ditto "$DERIVED/Build/Products/Release/MailTrad.app" "$APP"
if [[ ! -x "$APP/Contents/MacOS/MailTrad" || ! -x "$EXTENSION/Contents/MacOS/MailTradExtension" || ! -f "$APP/Contents/Resources/mailtrad-core.js" || ! -f "$EXTENSION/Contents/Resources/mailtrad-core.js" ]]; then
  echo 'Le build Xcode ne contient pas l’application, l’extension et leurs ressources.' >&2
  exit 1
fi
verify_architectures() {
  local architectures
  architectures="$(lipo -archs "$1")"
  for arch in arm64 x86_64; do
    if [[ " $architectures " != *" $arch "* ]]; then
      echo "Architecture $arch manquante dans $1 : $architectures" >&2
      return 1
    fi
  done
}
verify_architectures "$APP/Contents/MacOS/MailTrad"
verify_architectures "$EXTENSION/Contents/MacOS/MailTradExtension"
SIGN_OPTIONS=(--force --options runtime --sign "$SIGN_IDENTITY")
if [[ "$SIGN_IDENTITY" != '-' ]]; then SIGN_OPTIONS+=(--timestamp); fi
codesign "${SIGN_OPTIONS[@]}" --entitlements "$ROOT/Extension/Extension.entitlements" "$EXTENSION"
codesign "${SIGN_OPTIONS[@]}" --entitlements "$ROOT/Host/Host.entitlements" "$APP"
codesign --verify --strict --verbose=2 "$EXTENSION"
codesign --verify --deep --strict --verbose=2 "$APP"
"$ROOT/scripts/package.sh" "$APP" "$ROOT/build"
printf 'MailTrad.app : %s\n' "$APP"
