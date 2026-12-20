#!/bin/sh
# Runs Tools/check-branch-name.sh on names it must reject, starting with the head branches of this
# repository's past pull requests, and on names it must accept. The Branch name check on pull requests
# runs it. Usage: Tools/test-check-branch-name.sh
cd "$(dirname "$0")/.." || exit 1
failures=0
expect() {
  if Tools/check-branch-name.sh "$2" 2>/dev/null; then got=accepts; else got=rejects; fi
  [ "$got" = "$1" ] && return
  echo "Tools/check-branch-name.sh $got \"$2\", but it should not." >&2
  failures=$((failures + 1))
}

# Head branches of pull requests #1, #2 and #3.
expect rejects claude/epic-mclaren-070985
expect rejects claude/verify-mentra-skill
expect rejects claude/shelf-airdrop

expect rejects codex/shelf-airdrop
expect rejects shelf-airdrop
expect rejects feature/shelf-airdrop
expect rejects feat/bold-elion-48ced2
expect rejects feat/Shelf_AirDrop
expect rejects feat/

expect accepts main
expect accepts feat/shelf-airdrop
expect accepts fix/drop-zone-exit
expect accepts chore/branch-type-prefix
expect accepts epic/calendar

[ "$failures" -eq 0 ] || exit 1
echo "Tools/check-branch-name.sh rejects and accepts every expected name."
