#!/bin/zsh
cd "${0:A:h}/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
binary=$(mktemp -t clipboard-test) || exit 1
trap 'rm -f "$binary"' EXIT
xcrun swiftc -swift-version 5 -o "$binary" Tools/ClipboardTest/main.swift \
  Mentra/Features/Clipboard/{Clip,ClipHistory,ClipPolicy,ClipboardBoard,ClipVault,PasteKey}.swift || exit 1
"$binary"
