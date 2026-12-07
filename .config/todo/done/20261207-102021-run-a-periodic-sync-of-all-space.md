---
type: nailgun, space/herdr
---

Run a periodic sync of all spaces. If all the tasks are done and if all the PRs are closed or merged, suggest closing it.

## Done

nailgun already synced every space every 30 minutes (`SpacesModule.upkeep`, `space sync --all`); on top of it:

- Sync stores whether each task is done for its tracker (`done: true` in `space.yaml`, from Jira's status category); a task synced before falls back to a `Done` status.
- `SpaceStatus` (`MinigunCore`): `done` (every task done, every PR merged or closed; a review space only looks at its PRs), `prs-closed` (every PR merged or closed but a task open, marked `PRs closed, ticket open`), `stale` (not done and untouched for `spaces.staleDays`, 14 by default: last change of `NOTES.md`, the worktrees and their git `HEAD`/index, not `space.yaml` which sync rewrites), else active. Undated spaces (`catchall`, `dotfiles`) are never marked.
- The marks show in nailgun's space pickers (Open Space…, the space picked for a command), the terminal pickers (`space run`/`hrun`, the `--space`-less commands), `space list` and `list`/`which --json` (`status`).
- `sync --all` prints the done spaces; nailgun suggests closing them once a day (alert), and the new `space rm --done` (Spaces menu and hyper + x: Remove a Done Space…) picks one to remove.
- Spaces menu: Sync Every Space (`sync --all`).
