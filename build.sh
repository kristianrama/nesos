#!/usr/bin/env bash
# Compila Nesos e crea build.noindex/Nesos.app.
# La cartella finisce in ".noindex" così Spotlight non la indicizza: in ricerca resta solo la copia in Applicazioni.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Nesos"

# La build va fuori dalla Scrivania: se Scrivania e Documenti sono su iCloud, iCloud riattacca
# attributi ai file mentre li firmiamo e codesign si rifiuta ("detritus not allowed").
OUT="${NESOS_BUILD_DIR:-$HOME/Library/Caches/Nesos/build.noindex}"
APP="$OUT/Nesos.app"
rm -rf "$APP"
mkdir -p "$OUT" && touch "$OUT/.metadata_never_index"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Nesos"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Icona: AppIcon.png (1024 px) -> AppIcon.icns
ICONSET="$OUT/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
for SIZE in 16 32 128 256 512; do
    sips -z $SIZE $SIZE Resources/AppIcon.png --out "$ICONSET/icon_${SIZE}x${SIZE}.png" >/dev/null
    DOUBLE=$((SIZE * 2))
    sips -z $DOUBLE $DOUBLE Resources/AppIcon.png --out "$ICONSET/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
# Toglie gli attributi estesi (quarantena, info del Finder) presi dai file scaricati:
# con questi codesign rifiuta di firmare.
xattr -cr "$APP"

IDENTITY="Nesos Dev"
if security find-identity -p codesigning | grep -q "$IDENTITY"; then
    codesign --force --sign "$IDENTITY" "$APP"
    echo "Firmata con il certificato \"$IDENTITY\": i permessi restano tra una build e l'altra."
else
    codesign --force --sign - "$APP"
    echo "Firma ad-hoc: macOS richiederà i permessi a ogni build (vedi README per il certificato)."
fi

echo "Fatto: $APP"
echo "Installa con:  ./install.sh"
