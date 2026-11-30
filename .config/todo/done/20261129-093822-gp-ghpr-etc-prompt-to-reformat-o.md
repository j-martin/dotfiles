---
type: shell
---

- [x] `gp`, `ghpr`, etc.: prompt to reformat or reword the commits before pushing. Allow pushing to master, but prompt for confirmation.
  - `__git_push`, moved to `functions/git` and behind `gp`, `gpp`, `gpfl` and so `ghpr`/`ghbp`, asks `Push to master?` instead of refusing, then, when commits are not on `origin/HEAD`, offers to reword them with `_agent_enhance_commit_messages` (`gcae`) before pushing.
