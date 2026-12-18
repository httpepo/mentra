#!/bin/zsh
# Renders every island state of a running Debug build into PNGs, for review after each change.
# Usage: Tools/snapshot-all.sh <output-dir>
cd "${0:A:h}/.."
out=${1:?output dir}
mkdir -p "$out"
d=Tools/mentra-debug.sh
$d "collapse"; $d "dismiss"
$d "snapshot $out/0-idle.png"
for kind in volume brightness power airPods focus; do
  $d "post $kind"; sleep 0.3
  $d "snapshot $out/1-overlay-$kind.png"
done
$d "dismiss"
for page in nowPlaying weather agent; do
  $d "expand"; $d "page $page"; sleep 0.3
  $d "snapshot $out/2-expanded-$page.png"
done
$d "post volume"; sleep 0.3
$d "snapshot $out/3-expanded-with-badge.png"
$d "dismiss"; $d "collapse"
sleep 1
ls "$out"/*.png | wc -l | xargs echo "PNGs written:"
