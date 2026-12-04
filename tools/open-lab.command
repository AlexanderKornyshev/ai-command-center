#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
app="${ACC_BUILD_DIR:-Build}/AI Command Center.app"
codesign --verify --strict "$app"
open --env ACC_NATIVE_REVIEW=1 --env "PATH=$PWD/bin:$HOME/.local/bin:$PATH" "$app"
