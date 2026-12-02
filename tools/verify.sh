#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
cache="${BURO_MODULE_CACHE:-$PWD/Build/ModuleCache}"
mkdir -p Build "$cache"
./build.sh
codesign --verify --strict 'Build/AI Command Center.app'
sources=()
for path in Sources/*.swift; do
    if [[ "$path" != Sources/BuroApp.swift ]]; then sources+=("$PWD/$path"); fi
done
compile() {
    local output=$1
    shift
    swiftc -swift-version 5 -target arm64-apple-macos15.0 -enable-bare-slash-regex -parse-as-library \
        -whole-module-optimization -num-threads 4 -module-cache-path "$cache" "${sources[@]}" "$@" -o "Build/$output"
}
compile smoke "$PWD/Tests/Smoke.swift" "$PWD/Tests/CommandCenter.swift" "$PWD/Tests/Modes.swift"
Build/smoke -appLanguage ru
compile routing "$PWD/Tests/Routing.swift"
Build/routing
compile mobile "$PWD/Tests/Mobile.swift"
Build/mobile -appLanguage ru
compile t-RemoteMobile "$PWD/Tests/RemoteMobileFixture.swift"
npm --prefix Relay ci --no-audit --no-fund --ignore-scripts
npm --prefix Relay test
node --test Tests/remote-mobile.mjs
gradle --offline --no-daemon -p Android assembleRelease
