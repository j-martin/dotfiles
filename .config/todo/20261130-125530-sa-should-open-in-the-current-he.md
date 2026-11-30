---
type: shell
---

- [ ] `sa` should open in the current herdr space
  - Question (agent): `sa` is not in the public dotfiles; it is a private alias (in `~/.private`, which agents may not read or edit) for `cd ~/src/github.com/nestoca/platform-scratchpad/jm && claude`. As written it runs Claude in the current pane, so it should already stay in the current space. What does it do instead: does Herdr (or `jm-tidy`'s "Sort out spaces") move it to the `platform-scratchpad` space, or is your alias now calling `_agent`/`_agent_run`, which opens a new tab in the space of the repo (`__agent_herdr_new_tab`)?
  - Proposal: move `sa` to the public `~/.config/shell/aliases/agents` as a function in `functions/agents` taking the folder from a private variable (e.g. `SCRATCHPAD_DIR` in `~/.private/profile`), that opens Claude in a new tab of the space holding `$HC_TERMINAL_ID` (`herdr-app do tab.new` with that space), falling back to the current pane outside Herdr. Would you like that, or should it keep running in the current pane?
