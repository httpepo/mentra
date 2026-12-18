#!/bin/zsh
# Quits any running Mentra, then launches the given build (default: the Debug build from Tools/build.sh).
cd "${0:A:h}/.."
app=${1:-build/DerivedData/Build/Products/Debug/Mentra.app}
pkill -x Mentra 2>/dev/null && sleep 0.5
open "$app" && sleep 1.5 && pgrep -x Mentra >/dev/null && echo "Mentra running (pid $(pgrep -x Mentra))"
