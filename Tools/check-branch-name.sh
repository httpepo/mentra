#!/bin/sh
# Fails when a branch still has the random name a Claude Code worktree starts with, such as
# claude/epic-mclaren-070985: two lowercase words and six hex digits, at least one of them a digit.
# The pre-push hook in .githooks and the Branch name check on pull requests run it. POSIX sh, so it runs on Linux CI too.
# Usage: Tools/check-branch-name.sh <branch>
branch=${1:?usage: Tools/check-branch-name.sh <branch>}
name=${branch##*/}
suffix=${name##*-}

if printf '%s\n' "$name" | grep -Eq '^[a-z]+-[a-z]+-[0-9a-f]{6}$' && printf '%s\n' "$suffix" | grep -q '[0-9]'; then
  case $branch in
    */*) prefix=${branch%/*}/ ;;
    *) prefix= ;;
  esac
  cat >&2 <<EOF
Branch "$branch" still has the random name of its Claude Code worktree.
Name it after its change, then push again:

  git branch -m $branch ${prefix}<what-it-changes>

If a pull request already uses this branch, don't rename the branch on GitHub: that closes the pull request.
Push the new name instead, and open a new pull request from it.
EOF
  exit 1
fi
