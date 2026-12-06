---
type: shell
---

hrun, should be updated to be n space based

## Done

- The logic of `hrun` is now `n space run` (`SpaceCLI+Run.swift`, the pure part in `MinigunCore/Herdr/SpaceRun.swift`, tested), so it works the same with `minigun`. Without arguments, or with a query (`hrun catalog`), it picks a space (filtered by the query, taken directly when only one matches), then its root or one of its repos (the one the query matches preselected), then claude, copilot or zsh (`$AGENT` when set). `hrun <folder> [command]` and `hrun <command>` work as before: new tab of the Herdr space of the folder's space, a shell pane below when there is a command, and the "This pane / A new tab" question when this terminal is already in that space.
- `_herdr_run` is now a thin wrapper: it tells nailgun when a single word is a command the shell knows (an alias), and does the `cd` and runs the command when "This pane" is picked, the one thing a child process cannot do.
- `__space_target` and `__space_herdr_open` call the new `n space target` and `n space open`, so `agents` and the other Herdr functions use the same nailgun code; the shell's `__space_for_stray`, `__herdr_pick_repo`, `__herdr_run_is_query`, `__herdr_split_shell_below` and `_herdr_space_has_terminal` are gone.
- Tried: `space target` on a space folder, `space run` on a missing path, and `space open` in a scratch space (opens a tab and labels it `jm.space`). The pickers and the shell pane below were not tried by hand.
