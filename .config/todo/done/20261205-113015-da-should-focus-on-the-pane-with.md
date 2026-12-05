---
type: shell
---

da should focus on the pane with the launched agent

## Done

`__agent_herdr_new_tab` (`.config/shell/functions/agents`, used by `da`/`a`/`sa` in Herdr) reads the `{space, tab, terminal}` reply of `herdr-app do tab.new`/`space.new` and focuses that terminal's pane with `pane.focus` (`__agent_herdr_focus`), the same as `dat` does with a live `todo` agent. Not tried live, to not steal the focus while working: try `da` once.
