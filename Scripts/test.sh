#!/bin/bash
# Roda os testes automatizados. Funciona com o Xcode ou só com as Command Line Tools.
# Uso: Scripts/test.sh [opções do swift test, por exemplo --filter PluginEngineTests]
set -euo pipefail
cd "$(dirname "$0")/.."

FLAGS=()
DEV="$(xcode-select -p)"
# Sem o Xcode, o Swift não encontra sozinho o framework de testes.
if [[ "$DEV" == */CommandLineTools ]]; then
  FRAMEWORKS="$DEV/Library/Developer/Frameworks"
  LIBS="$DEV/Library/Developer/usr/lib"
  FLAGS=(-Xswiftc -F -Xswiftc "$FRAMEWORKS" -Xlinker -F -Xlinker "$FRAMEWORKS"
         -Xlinker -rpath -Xlinker "$FRAMEWORKS" -Xlinker -rpath -Xlinker "$LIBS")
fi
swift test ${FLAGS[@]+"${FLAGS[@]}"} "$@"
