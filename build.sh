#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out=Build
app="$out/AI Command Center.app"
cache="${BURO_MODULE_CACHE:-$out/ModuleCache}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$cache"
swiftc -swift-version 5 -target arm64-apple-macos15.0 -enable-bare-slash-regex -parse-as-library -module-cache-path "$cache" Sources/*.swift -o "$app/Contents/MacOS/Buro"
install -m 755 Resources/ClaudeLogin.command "$app/Contents/Resources/ClaudeLogin.command"
mkdir -p "$app/Contents/Resources/Portraits" "$app/Contents/Resources/Mobile"
cp Resources/Portraits/*.jpg "$app/Contents/Resources/Portraits/"
cp Resources/Mobile/* "$app/Contents/Resources/Mobile/"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppReleases.json "$app/Contents/Resources/AppReleases.json"
swift -module-cache-path "$cache" Resources/Icon.swift "$out/icon.png"
python3 - "$out/icon.png" "$app/Contents/Resources/Buro.icns" <<'PY'
import struct,sys
from pathlib import Path
png=Path(sys.argv[1]).read_bytes()
chunk=b'ic10'+struct.pack('>I',len(png)+8)+png
Path(sys.argv[2]).write_bytes(b'icns'+struct.pack('>I',len(chunk)+8)+chunk)
PY
Resources/sign-local.sh "$app"
