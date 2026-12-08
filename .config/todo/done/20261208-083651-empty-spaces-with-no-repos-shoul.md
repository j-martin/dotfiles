---
type: nailgun, space/herdr
---

Empty spaces with no repos should immediately qualify to be purged.

## Done

New `SpaceStatus.empty` (mark `empty`): a dated space with no repos, tasks, PRs or contexts in `space.yaml`, no visible entry besides the generated ones (`SpaceSync.reserved`, dot folders like `.idea` ignored) and a blank `NOTES.md`, untouched for an hour (`SpaceStatus.emptyGrace`, so a space being filled or a starting scratch agent is left alone). `SpaceStatus.isClosable` (done or empty) drives `space rm --done` and what `sync --all` prints for the daily suggestion. Undated spaces (`catchall`, `dotfiles`) stay active. A space with notes, a file of its own (e.g. a meeting note in a scratch space) or contexts is not empty.
