#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build
# Compile the same portable policy as the Mac app, without AppKit-only extensions.
awk '/^enum (TeamMode|OwnerReplyStyle)[ :]/ {copy=1} copy; /^}/ {copy=0}' ../Sources/Prompts.swift >build/Policy.swift
sed '/^extension Card/,$d' ../Sources/RoundDecision.swift >build/Decision.swift
"${SWIFTC:-swiftc}" -O -static-stdlib -module-cache-path build/cache -o build/acc-core core.swift build/Policy.swift build/Decision.swift ../Sources/NativeReview.swift
