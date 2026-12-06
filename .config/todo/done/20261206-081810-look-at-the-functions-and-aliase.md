---
type: shell
---

look at the functions and aliases that touch or interact with `n space` I would like to move as much logic in minigun as possible

## Done

The shell helpers around `nailgun space`/`minigun space` that held logic (jq over `space which --json`, `herdr-app ls`
lookups, Herdr select/close, terminal labels) moved into `MinigunCore`, leaving wrappers that only `cd`:

- `space show <space> [folder]` replaces `__space_show_in_herdr`, `__space_name` and `__space_herdr_id` (selects the
  Herdr space, else opens one), printing the folder to `cd` to, a review space's PR worktree by default (`msc`,
  `msm`, `msrestore`, the "Show the space" entry of the worktree checkout prompt).
- `space close <space>` replaces `__space_close_in_herdr` (`msr`).
- `space label [folder]` replaces `__space_label_this_terminal` (`msg` in this pane).
- `space holding [folder]` replaces `__space_holding` (`gw`, the worktree checkout prompt).
- `space ticket [folder]` replaces the jq of `__git_space_ticket_or_assigned` (`gnewic`).
- `space add --folders` prints the folders of the repos added, replacing `gw`'s jq over `space which --json`.
- `__space_target` and `__space_herdr_open` were one-line wrappers: their callers call `space target`/`space open`.
- `SpaceStore.holding` (the one space holding a path) is tested; the `Spaces` section of `~/AGENTS.md` lists the new
  commands.

Left in the shell: `_space`/`_space_available` (picking nailgun or minigun), `__space_follow_rename` and the `cd`s,
`_space_agent`/`__space_agent_start` (they call `_agent_run`, a shell function).
