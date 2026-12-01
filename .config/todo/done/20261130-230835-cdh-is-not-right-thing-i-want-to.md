---
type: shell
---

- [x] 'cdh' is not right thing, I want to start a new tab in the correct space (that works) and then run a command in there (most likely claude)
  - Replaced `cdh` with `hrun [command]` (`_herdr_run` in `shell/functions/herdr`): runs the command, `claude` by default, in a new tab of the Herdr space opened on the current folder or its closest parent (`_herdr_space_containing`), else in a new space. It runs in an interactive zsh, so the `claude` alias and its flags apply, and leaves a shell in the tab once done.
