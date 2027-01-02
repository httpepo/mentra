#!/bin/zsh
cd "${0:A:h}/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
binary=$(mktemp -t agent-test) || exit 1
trap 'rm -f "$binary"' EXIT
xcrun swiftc -swift-version 5 -o "$binary" Tools/AgentTest/main.swift Mentra/Core/{Prefs,LiveActivity}.swift \
  Mentra/Features/Agent/{AgentInbox,AgentModel,AgentService,ClaudeSettings}.swift || exit 1
"$binary"
