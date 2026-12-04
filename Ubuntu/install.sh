#!/bin/bash
# Install only for the current user. Refuse to overwrite an earlier installation.
set -eu
cd "$(dirname "$0")"
umask 077
base="$HOME/.local/opt/acc-ru"
apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
desktop="$apps/app.aicommandcenter.ubuntu.desktop"
test -x build/acc-core
test ! -e "$desktop"
mkdir -p "$apps" "$(dirname "$base")"
mkdir "$base"
mkdir -p "$base/Ubuntu/build" "$base/Resources/Mobile"
cp board.py local.py roles.json "$base/Ubuntu/"
cp build/acc-core "$base/Ubuntu/build/"
cp ../Resources/Mobile/icon-192.png "$base/Resources/Mobile/"
cp ../LICENSE ../README.md "$base/"
cat >"$desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Центр задач ИИ
Comment=Личная доска разработки и редакционных задач
Keywords=Codex;Claude;AI Command Center;Разработка;Редакция;
Exec=/usr/bin/env LANG=ru_RU.UTF-8 LANGUAGE=ru /usr/bin/python3 "$base/Ubuntu/board.py"
Icon=$base/Resources/Mobile/icon-192.png
Terminal=false
Categories=Office;Development;
StartupNotify=true
EOF
desktop-file-validate "$desktop"
