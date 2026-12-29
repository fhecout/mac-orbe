#!/bin/sh
# Criado pelo Mac Orbe. Guarda neste Mac só a porcentagem de uso do plano e o horário de renovação.
# $1: conta. $2: status line que já existia, que continua rodando.
payload=$(cat)
dir=$(dirname "$0")
tmp="$dir/.$1.$$"
trap 'rm -f "$tmp"' EXIT
if printf '%s' "$payload" | /usr/bin/plutil -extract rate_limits json -o "$tmp" - >/dev/null 2>&1; then
  mv -f "$tmp" "$dir/$1.json"
fi
if [ -n "$2" ]; then
  printf '%s' "$payload" | /bin/sh -c "$2"
fi
