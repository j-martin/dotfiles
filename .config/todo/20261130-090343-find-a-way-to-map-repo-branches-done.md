---
type: shell
---

- [x] find a way to map repo + branches to claude sessions
  - Added `ars` (`_agent_claude_resume` in `shell/functions/agents`): an `fzf` picker of the Claude Code sessions of the current git repository, its worktrees (`git worktree list`) and `~/src/worktrees/<repo>-*`, newest first, showing date, branch, directory and title (custom title, else AI title, else first prompt). Picking one runs `claude --resume <id>` in the session's directory. `claude --print` runs are hidden.
  - `_agent_claude_sessions <dirs...>` prints the sessions as TSV, reusable elsewhere (e.g. by Herdr or Nailgun later).
