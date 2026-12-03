---
type: shell
---

- [x] hrun, if $AGENT is set, do not prompt for agent
  - Without arguments or with a repo query, `hrun` uses `$AGENT` (e.g. `claude`) as the agent after picking the repo, and only asks claude, copilot or zsh when it is not set.
