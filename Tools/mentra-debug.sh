#!/bin/zsh
# Sends one debug command to a running Debug build of Mentra. See Mentra/App/DebugCommands.swift.
# Usage: Tools/mentra-debug.sh "post volume"   |   Tools/mentra-debug.sh "snapshot /tmp/island.png"
cmd=${1:?command}
swift -e "import Foundation; DistributedNotificationCenter.default().postNotificationName(.init(\"app.mentra.debug\"), object: CommandLine.arguments[1], userInfo: nil, deliverImmediately: true)" "$cmd" 2>/dev/null
