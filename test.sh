#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.0}"
target="$(uname -m)-apple-macosx$MACOSX_DEPLOYMENT_TARGET"
./build.sh --core-only
for test in Bindings WatchProtocol; do
    swiftc -target "$target" -parse-as-library -I .build -L .build -lWatchCore \
        "Tests/$test.swift" -o ".build/${test}Tests"
    ".build/${test}Tests"
done
