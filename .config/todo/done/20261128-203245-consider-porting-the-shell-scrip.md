---
type: nailgun
---

- [x] Consider porting the shell scripts in there to either the shell functions or into nailgun itself.
  - Deleted, unused or replaced: `open-in-iterm` (iTerm support is gone; its IntelliJ tool too), `notify`, `org-capture` (the `emacs.capture` action), `cron-descriptor`, `github-bulk-approve.sh`, `flatten-json` and `unwrap` (the `_unfill` function). Ported to nailgun: `find-secure-input-app`. Moved to shell functions, their old names kept as aliases: `agent-sanitize` (`_agent_sanitize`), `git-enhance-commit-message` (`_agent_enhance_commit_message`, sourced in bash by `git rebase --exec`), `github-events` and `github-issues` (`_github_events_list`, `_github_issues_list`, `ghw` now a loop). Kept: `git-sync` (git runs `git-<name>` executables) and `kctl` (installed with curl).
