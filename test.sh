#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source scripts/toolchain.sh

mkdir -p build
"$BARNEST_SWIFTC" -swift-version 5 -sdk "$BARNEST_SDK" \
    -target "$(uname -m)-apple-macosx26.0" \
    Sources/Visibility.swift Tests/main.swift -o build/visibility-tests
build/visibility-tests
"$BARNEST_SWIFTC" -swift-version 5 -sdk "$BARNEST_SDK" \
    -target "$(uname -m)-apple-macosx26.0" \
    Sources/Release.swift Tests/Updates/main.swift -o build/update-tests
build/update-tests
