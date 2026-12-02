---
type: shell
---

- [x] hrun pass first arg as fzf filter
  - A single `hrun` argument that is neither a folder nor a command (`command -v`), without `/`, is the query of the repo picker, e.g. `hrun catalog`, replacing the default `$GITHUB_WORK_ORG` filter. The picker takes the repo directly when only one matches (`--select-1`), then asks the agent or zsh. `hrun claude`, `hrun .` and `hrun npm test` are unchanged.
