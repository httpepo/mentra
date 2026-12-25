#!/bin/zsh
# Builds Mentra with Xcode's toolchain and prints only diagnostics and the result.
# Usage: Tools/build.sh [Debug|Release] [derived-data-path]
set -o pipefail
cd "${0:A:h}/.."
config=${1:-Debug}
derived=${2:-build/DerivedData}
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
Tools/check-new-code.py || exit 1
log=$(mktemp -t mentra-build)
if xcodebuild -project Mentra.xcodeproj -scheme Mentra -configuration "$config" \
     -derivedDataPath "$derived" -destination 'platform=macOS' build > "$log" 2>&1; then
  rc=0
else
  rc=1
fi
grep -E '(error|warning):' "$log" | grep -v 'appintentsmetadataprocessor' | sort -u
app="$derived/Build/Products/$config/Mentra.app"
if [[ $rc -eq 0 ]]; then
  echo "BUILD SUCCEEDED: $app"
else
  tail -25 "$log"
  echo "BUILD FAILED (full log: $log)"
fi
exit $rc
