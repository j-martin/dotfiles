---
type: nailgun, space/herdr
---

Add a new space type as ephemeral. Reviews would be a subtype of ephemeral spaces.

## Done

`space.yaml` `type: ephemeral` with `subtype: review` or `subtype: scratch` (`SpaceType.ephemeral`, `SpaceSubtype`). New review and scratch spaces get it at creation; `space sync` sets it on spaces named `review-…`/`scratch-…` and rewrites the old `type: review` (still read, as `SpaceType.review`), `subtype` inserted after `type` (`SpaceYAML.replace(after:)`). `Space.isEphemeral`: ephemeral spaces are `stale` after `spaces.ephemeralDays` (3, next to `spaces.staleDays`), and a stale ephemeral space is closable: `SpaceStatus.closable` lists done, empty and stale ephemeral spaces, the ephemeral ones first, for `sync --all` (the daily suggestion) and `space rm --done` (its picker now shows the marks). Work spaces unchanged. `spaces.scratchIdleDays`/`prune` left as they are.
