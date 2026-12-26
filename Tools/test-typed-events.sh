#!/bin/zsh
cd "${0:A:h}/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
binary=$(mktemp -t typed-events) || exit 1
trap 'rm -f "$binary"' EXIT
xcrun swiftc -O -swift-version 5 -o "$binary" Tools/TypedEventsTest/main.swift Mentra/Features/Calendar/TypedEvents/*.swift || exit 1
seq 0 30 | xargs -n 1 -P 4 "$binary"
