#!/bin/bash
set -eu
cd "$(dirname "$0")"

if ! xcode-select -p >/dev/null 2>&1 || ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "Install Xcode Command Line Tools to build the helper." >&2
    exit 1
fi

make -s cli
exec .build/skydive "${1:-setup}" "${@:2}"
