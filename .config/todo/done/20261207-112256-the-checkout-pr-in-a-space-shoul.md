---
type: nailgun, space/herdr
---

The checkout PR in a space should allow to create a new space.

Let's reuse the review space logic, but instead add that as a `type: [review,work]` to the space.yaml.

## Done

- `space.yaml` has a `type`: `work` (the default when missing, written in new spaces) or `review` (written by `space review`). `Space.kind` uses it, so every place that told a review space by its folder name (`start`, `space list`'s Reviews, status, sync's refresh, `SpaceReview.existing`) now follows `type`; a review space named so before `type` is still one, and `space sync` writes `type: review` in it.
- `space pr checkout <url>` (the clipboard picker's ⌘S "Check it out in a space or a new one", and the new Spaces menu Check Out a Pull Request…): outside a space, its picker lists "New space for <org/repo#n>" first; `--new` picks it without asking. It reuses the review-space logic: a `type: work` space named after the PR's ticket and title, the PR checked out, its tickets, links, related PRs, the other PRs of its tickets checked out next to it, and `NOTES.md`. `space create <pr url>` now fills its space the same way.
- The other PRs already in the space are no longer checked out twice when filling it.
