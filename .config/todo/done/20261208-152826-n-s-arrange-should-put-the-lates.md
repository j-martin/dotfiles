---
type: nailgun, space/herdr
---

n s arrange Should put the latest space on top. So we want to sort them by activity or last update.

## Done

`space arrange` ends by ordering this machine's Herdr spaces (`space.move`): those of dated spaces first, the latest activity first (`SpaceStatus.lastActivity`: `NOTES.md`, the worktrees and their git `HEAD`/index/log, else its creation, what `stale` uses), then the undated ones (`dotfiles`, `catchall`), then the others (unmanaged) as they are; `--dry-run` tells when it would reorder. `SpaceArrange.order` and `SpaceArrange.moves` are pure and tested.
