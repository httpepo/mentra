# Working on Mentra

Rules for coding agents in this repository. Each rule names what enforces it. When a rule that nothing enforces is broken again, replace "Nothing yet" with a check that fails in the same change, such as a git hook or a pull request check.

| Rule | Enforced by |
| --- | --- |
| Name the branch after its change before the first push, such as `claude/verify-mentra-skill`: run `git branch -m <name>`. A Claude Code worktree starts on a random branch name like `claude/epic-mclaren-070985`, which says nothing about the work. Rename it before a pull request exists. Renaming the head branch of an open pull request on GitHub closes that pull request, and it cannot be reopened. | Nothing yet. Broken once, on #1. If it happens again, add a pre-push hook and a pull request check that reject names of the form `claude/<word>-<word>-<6 hex digits>`. |
