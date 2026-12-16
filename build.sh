#!/usr/bin/env bash
# Compila Nesos e crea build/Nesos.app (firma ad-hoc, solo per uso personale).
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Nesos"

APP="build/Nesos.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Nesos"
cp Resources/Info.plist "$APP/Contents/Info.plist"
IDENTITY="Nesos Dev"
if security find-identity -p codesigning | grep -q "$IDENTITY"; then
    codesign --force --sign "$IDENTITY" "$APP"
    echo "Firmata con il certificato \"$IDENTITY\": i permessi restano tra una build e l'altra."
else
    codesign --force --sign - "$APP"
    echo "Firma ad-hoc: macOS richiederà i permessi a ogni build (vedi README per il certificato)."
fi

echo "Fatto: $APP"
echo "Avvia con:  open \"$APP\"   (oppure copiala in /Applications)"
