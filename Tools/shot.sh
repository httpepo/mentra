#!/bin/zsh
# Captures the notch region of the main display (points, top-left origin) to the given PNG path.
# Usage: Tools/shot.sh out.png [width] [height]
out=${1:?output path}; w=${2:-700}; h=${3:-260}
mid=$(swift -e 'import AppKit; print(Int(NSScreen.screens[0].frame.midX))' 2>/dev/null)
screencapture -x -R$((mid - w / 2)),0,$w,$h "$out" && echo "$out"
