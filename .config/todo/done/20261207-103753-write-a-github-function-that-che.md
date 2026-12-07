---
type: shell
---

Write a GitHub function that checks all open PRs if they all have a specific commit in them or in their tree. If there's no hash or git ref passed, assume that we want it to be in sync with the origin/HEAD.

## Done

`_github_prs_missing_commit [<ref>] [gh pr list flags]` (alias `ghpms`) in `~/.config/shell/functions/github`: fetches `origin`, resolves `<ref>` (`origin/HEAD` by default) and checks every open PR of the current repository with the GitHub compare API. Prints the PRs whose head does not contain it as a JSON array (`url`, `number`, `title`, `author`, `branch`, `behind_by`, `status`), and fails when there is any. Extra flags go to `gh pr list`, e.g. `--author @me`.
