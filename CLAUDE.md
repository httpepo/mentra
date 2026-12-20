# Working on Mentra

Rules for coding agents in this repository. Each rule names what enforces it. When a rule that nothing enforces is broken again, replace "Nothing yet" with a check that fails in the same change, such as a git hook or a pull request check.

| Rule | Enforced by |
| --- | --- |
| Name the branch `<type>/<what-it-changes>` before the first push, such as `feat/shelf-airdrop`, with `git branch -m <name>`. The type is `feat`, `fix`, `chore` or `epic`, never the name of an AI such as `claude/`. A Claude Code session starts on a random branch such as `claude/epic-mclaren-070985`, so rename it before a pull request exists. Renaming the head branch of an open pull request on GitHub closes that pull request, and it cannot be reopened. | `Tools/check-branch-name.sh`, which accepts only `main` and `<type>/<lowercase-words-with-hyphens>` and rejects a session's random name. The pre-push hook in `.githooks` runs it before a push leaves the Mac (turn it on once per clone with `git config core.hooksPath .githooks`). The **Branch name** check runs it on every pull request, after `Tools/test-check-branch-name.sh` tests it on the branches of #1, #2 and #3. Added after #1, and the type after #3. |
