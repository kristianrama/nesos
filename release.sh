#!/usr/bin/env bash
# Pubblica una release di Nesos su GitHub (come CleonPDF: la pubblichi tu).
# Prende la versione da Resources/Info.plist, compila, crea Nesos.zip + Nesos.zip.sha256
# e, dopo la tua conferma, crea il tag e la release con gh.
set -euo pipefail
cd "$(dirname "$0")"

VER=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
TAG="v$VER"

if git rev-parse "$TAG" >/dev/null 2>&1; then
    echo "Il tag $TAG esiste già: aggiorna CFBundleShortVersionString in Resources/Info.plist."
    exit 1
fi
if [ -n "$(git status --porcelain)" ]; then
    echo "Ci sono modifiche non committate: fai prima il commit."
    exit 1
fi

./build.sh
OUT="${NESOS_BUILD_DIR:-$HOME/Library/Caches/Nesos/build.noindex}"
rm -f "$OUT"/Nesos.zip "$OUT"/Nesos.zip.sha256
ditto -c -k --keepParent "$OUT"/Nesos.app "$OUT"/Nesos.zip
shasum -a 256 "$OUT"/Nesos.zip | awk '{print $1}' > "$OUT"/Nesos.zip.sha256
echo "Nesos.zip: $(du -h "$OUT"/Nesos.zip | cut -f1), SHA-256 $(cat "$OUT"/Nesos.zip.sha256)"

read -r -p "Pubblico $TAG su GitHub? [s/N] " OK
[ "$OK" = "s" ] || { echo "Annullato."; exit 0; }

git tag "$TAG"
git push origin "$TAG"
gh release create "$TAG" "$OUT"/Nesos.zip "$OUT"/Nesos.zip.sha256 --title "Nesos $VER" --generate-notes
echo "Release $TAG pubblicata."
