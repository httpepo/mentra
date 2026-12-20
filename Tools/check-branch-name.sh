#!/bin/sh
# Fails unless a branch is main or <type>/<what-it-changes>, such as feat/shelf-airdrop. The type is
# feat, fix, chore or epic, never the name of an AI such as claude/. After the type come lowercase words
# joined by hyphens, never the random name a Claude Code session starts with, such as epic-mclaren-070985.
# The pre-push hook in .githooks and the Branch name check on pull requests run it, and
# Tools/test-check-branch-name.sh tests it on past branch names. POSIX sh, so it runs on Linux CI too.
# Usage: Tools/check-branch-name.sh <branch>
branch=${1:?usage: Tools/check-branch-name.sh <branch>}
[ "$branch" = main ] && exit 0
topic=${branch#*/}

reject() {
  cat >&2 <<EOF
Branch "$branch" $1
Rename it, then push again:

  git branch -m $branch $2

Pick the type by the change. feat adds or changes a feature, fix repairs a bug, chore changes tooling,
docs or dependencies, and epic gathers a large piece of work that lands in several pull requests.
If a pull request already uses this branch, don't rename the branch on GitHub, because that closes the
pull request. Push the new name instead, and open a new pull request from it.
EOF
  exit 1
}

if printf '%s\n' "$topic" | grep -Eq '^[a-z]+-[a-z]+-[0-9a-f]{6}$' && printf '%s\n' "${topic##*-}" | grep -q '[0-9]'; then
  reject "still has the random name of its Claude Code session." "<type>/<what-it-changes>"
fi
case $branch in
  feat/* | fix/* | chore/* | epic/*) ;;
  *) reject "must start with feat/, fix/, chore/ or epic/, never with the name of an AI." "<type>/$topic" ;;
esac
printf '%s\n' "$topic" | grep -Eq '^[a-z0-9]+(-[a-z0-9]+)*$' ||
  reject "must name its change after the type in lowercase words joined by hyphens." "${branch%%/*}/<what-it-changes>"
