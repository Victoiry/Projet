#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo 'Usage : package.sh /chemin/MailTrad.app /dossier/de/sortie' >&2
  exit 2
fi
if [[ "$(uname -s)" != Darwin ]]; then
  echo 'La création du DMG nécessite macOS et hdiutil (pas de fichier factice).' >&2
  exit 2
fi
for tool in hdiutil ditto codesign shasum; do
  if ! command -v "$tool" >/dev/null; then
    echo "Outil macOS manquant : $tool" >&2
    exit 2
  fi
done

APP="$1"
OUT="$2"
if [[ "$APP" != /* ]]; then APP="$PWD/$APP"; fi
if [[ "$OUT" != /* ]]; then OUT="$PWD/$OUT"; fi
if [[ ! -x "$APP/Contents/MacOS/MailTrad" || ! -x "$APP/Contents/PlugIns/MailTradExtension.appex/Contents/MacOS/MailTradExtension" || ! -f "$APP/Contents/Resources/mailtrad-core.js" || ! -f "$APP/Contents/PlugIns/MailTradExtension.appex/Contents/Resources/mailtrad-core.js" ]]; then
  echo 'Application incomplète : hôte, extension ou moteur JavaScript manquant.' >&2
  exit 2
fi
mkdir -p "$OUT"
DMG="$OUT/MailTrad-macOS.dmg"
ZIP="$OUT/MailTrad-macOS.zip"
STAGE="$(mktemp -d "$OUT/.mailtrad-stage.XXXXXX")"
MOUNT="$STAGE/mount"
MOUNTED=0
cleanup() {
  if [[ "$MOUNTED" == 1 ]]; then
    hdiutil detach "$MOUNT" >/dev/null 2>&1 || hdiutil detach -force "$MOUNT" >/dev/null 2>&1 || true
  fi
  rm -rf "$STAGE"
}
trap cleanup EXIT

# The volume contains the signed application and an Applications shortcut for drag-and-drop.
mkdir -p "$STAGE/volume" "$MOUNT"
ditto "$APP" "$STAGE/volume/MailTrad.app"
ln -s /Applications "$STAGE/volume/Applications"
rm -f "$DMG" "$DMG.sha256" "$ZIP"
hdiutil create -volname 'MailTrad' -srcfolder "$STAGE/volume" -format UDZO -imagekey zlib-level=9 -ov "$DMG"
hdiutil verify "$DMG"
hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT" "$DMG" >/dev/null
MOUNTED=1
if [[ ! -d "$MOUNT/MailTrad.app" || ! -L "$MOUNT/Applications" || "$(readlink "$MOUNT/Applications")" != /Applications ]]; then
  echo 'Le DMG ne contient pas l’application et le raccourci /Applications attendus.' >&2
  exit 1
fi
codesign --verify --deep --strict "$MOUNT/MailTrad.app"
hdiutil detach "$MOUNT" >/dev/null
MOUNTED=0

# An ad hoc signature is fine for a local build, but a Developer ID DMG should be signed too.
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
if [[ "$SIGN_IDENTITY" != '-' ]]; then
  codesign --force --sign "$SIGN_IDENTITY" --timestamp "$DMG"
  codesign --verify --strict "$DMG"
fi
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  if [[ "$SIGN_IDENTITY" == '-' ]]; then
    echo 'La notarisation nécessite SIGN_IDENTITY (Developer ID), pas une signature ad hoc.' >&2
    exit 2
  fi
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
fi

ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
(cd "$OUT" && shasum -a 256 'MailTrad-macOS.dmg' > 'MailTrad-macOS.dmg.sha256')
printf '\nDMG      : %s\nSHA-256  : %s\nZIP      : %s\n' "$DMG" "$DMG.sha256" "$ZIP"
