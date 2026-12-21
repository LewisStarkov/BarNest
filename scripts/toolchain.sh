#!/bin/bash
# Sourced by the build and test scripts.
if ! xcrun --sdk macosx --show-sdk-path >/dev/null 2>&1 && [[ -d /Library/Developer/CommandLineTools ]]; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi

BARNEST_SDK=$(xcrun --sdk macosx --show-sdk-path)
BARNEST_SDK_VERSION=$(xcrun --sdk macosx --show-sdk-version)
BARNEST_SWIFTC=$(xcrun --find swiftc)

if (( ${BARNEST_SDK_VERSION%%.*} < 26 )); then
    echo "BarNest requires the macOS 26 SDK or later (found $BARNEST_SDK_VERSION)." >&2
    exit 1
fi
