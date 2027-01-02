#!/bin/zsh
cd "${0:A:h}/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
binary=$(mktemp -t permissions-test) || exit 1
trap 'rm -f "$binary"' EXIT
xcrun swiftc -swift-version 5 -o "$binary" Tools/PermissionsTest/main.swift Mentra/Core/Permissions/Permission.swift || exit 1
"$binary"
