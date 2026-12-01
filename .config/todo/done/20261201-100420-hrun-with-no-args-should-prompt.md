---
type: shell
---

- [x] hrun with no args should prompt to pick a repo in ~/src and pick an agent (or zsh)
  - `hrun` without arguments now picks with fzf a repo or worktree under `~/src` (`__herdr_pick_repo`, shown relative
    to `~/src`), then `claude`, `copilot` or `zsh`, and runs it there like `hrun <repo> <agent>`. `hrun .` still opens
    a shell tab on the current folder.
