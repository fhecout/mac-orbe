#!/bin/bash
# Compila o Mac Orbe em Release. Uso: Scripts/build.sh [--install] [--open]
# VERSION=1.2.3 Scripts/build.sh grava essa versão no app (o workflow usa a da tag).
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
BUNDLE_ID="local.felipe.notch"

echo "Compilando Mac Orbe (Release)..."
xcodebuild -project Notch.xcodeproj -target Notch -configuration Release SYMROOT="$ROOT/build" \
  ${VERSION:+MARKETING_VERSION="$VERSION"} build \
  | grep -E "error|warning: unused|BUILD" || true
APP="$ROOT/build/Release/Mac Orbe.app"
[ -d "$APP" ] || { echo "A compilação falhou."; exit 1; }

# O Info.plist gerado pelo Xcode sai sem a chave do ícone, e o app aparecia sem ícone.
/usr/libexec/PlistBuddy -c 'Add :CFBundleIconFile string AppIcon' "$APP/Contents/Info.plist" 2>/dev/null && echo "Ícone registrado no Info.plist." || true

# Registra o endereço macorbe://, usado pelas automações do app Atalhos para trocar o modo do Orbe.
PLIST="$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Delete :CFBundleURLTypes' "$PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c 'Add :CFBundleURLTypes array' -c 'Add :CFBundleURLTypes:0 dict' \
  -c "Add :CFBundleURLTypes:0:CFBundleURLName string $BUNDLE_ID" \
  -c 'Add :CFBundleURLTypes:0:CFBundleURLSchemes array' -c 'Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string macorbe' "$PLIST"

# Assina com um certificado de desenvolvimento, se existir. Assim o macOS lembra as
# permissões (calendário, câmera, automação) entre uma atualização e outra.
# Sem certificado, fica a assinatura local (ad-hoc), que também roda normalmente.
IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | grep "Apple Development" | head -1 | awk '{print $2}' || true)"
if [ -n "$IDENTITY" ] && codesign --force --sign "$IDENTITY" "$APP" 2>/dev/null; then
  echo "Assinado com certificado de desenvolvimento."
else
  codesign --force --sign - "$APP"
  echo "Assinado localmente (ad-hoc)."
fi

if [[ " $* " == *" --install "* ]]; then
  DEST="$HOME/Applications/Mac Orbe.app"
  mkdir -p "$HOME/Applications"
  # Se já existir outro aplicativo com esse nome, ele é preservado.
  if [ -d "$DEST" ]; then
    EXISTING="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$DEST/Contents/Info.plist" 2>/dev/null || echo "")"
    if [ "$EXISTING" != "$BUNDLE_ID" ]; then DEST="$HOME/Applications/Mac Orbe (2).app"; fi
  fi
  pkill -x "Mac Orbe" 2>/dev/null || true
  pkill -x Notch 2>/dev/null || true
  sleep 0.6
  rm -rf "$DEST"
  # Versão anterior, de quando o aplicativo se chamava Notch.
  OLD="$HOME/Applications/Notch.app"
  if [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$OLD/Contents/Info.plist" 2>/dev/null)" = "$BUNDLE_ID" ]; then rm -rf "$OLD"; fi
  cp -R "$APP" "$DEST"
  echo "Instalado em: $DEST"
  if [[ " $* " == *" --open "* ]]; then open "$DEST"; echo "Mac Orbe aberto."; fi
fi
