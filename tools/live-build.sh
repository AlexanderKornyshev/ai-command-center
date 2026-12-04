#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p Build/ModuleCache
swiftc -D BURO_TEST -D ACC_LIVE -whole-module-optimization -num-threads 4 -swift-version 5 -target arm64-apple-macos15.0 -enable-bare-slash-regex -parse-as-library -module-cache-path Build/ModuleCache Sources/*.swift Tests/LiveReview.swift -o Build/live
cp Resources/ReviewAgents{,RU}.json Build/
