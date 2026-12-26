#!/usr/bin/env bash
# Installa (o aggiorna) Nesos in /Applications e la riapre.
set -euo pipefail
cd "$(dirname "$0")"

APP="build.noindex/Nesos.app"
[ -d "$APP" ] || ./build.sh

pkill -x Nesos 2>/dev/null || true
rm -rf /Applications/Nesos.app
cp -R "$APP" /Applications/
open /Applications/Nesos.app
echo "Nesos installata in /Applications."
