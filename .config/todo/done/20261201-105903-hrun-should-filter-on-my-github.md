---
type: shell
---

- [x] hrun should filter on my `${GITHUB_WORK_ORG:-}` by default
  - `hrun`'s repo picker (`__herdr_pick_repo`) starts with the fzf query `'$GITHUB_WORK_ORG/ | 'worktrees/ `, keeping the work repos and the worktrees under `~/src/worktrees` (their paths have no org). Clearing the query shows every repo; without `GITHUB_WORK_ORG` the query is empty.
