#!/bin/bash
# Empacota o aplicativo em um .dmg com o atalho para a pasta Aplicativos.
# Uso: Scripts/dmg.sh ["caminho/Mac Orbe.app"] [saida.dmg]
set -euo pipefail
APP="${1:-build/Release/Mac Orbe.app}"
OUT="${2:-Mac-Orbe.dmg}"
[ -d "$APP" ] || { echo "Não encontrei $APP. Rode Scripts/build.sh antes."; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/conteudo"
ditto "$APP" "$TMP/conteudo/Mac Orbe.app"
ln -s /Applications "$TMP/conteudo/Applications"

hdiutil create -quiet -volname "Mac Orbe" -srcfolder "$TMP/conteudo" -fs HFS+ -format UDZO -ov "$OUT"
hdiutil verify -quiet "$OUT"
echo "Pronto: $OUT"
