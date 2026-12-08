---
type: nailgun, space/herdr
---

When finding a bunch of other repos from a ticket, confirm which repos to check out or create worktrees from instead of copying everything right off the bat.

## Done

The other PRs of a PR's tickets (found when filling a review space, or a work space made from a PR with `space create <pr url>` / `space pr checkout --new`) are no longer all checked out right away: `SpaceReview` asks through `Prompter` with a multi-select picker, "Other PRs of <tickets> to check out", every PR preselected, each listed as `<owner>/<repo>#<number> (<state>) <title>`. Only the picked ones get a worktree and land in `prs`; the others (and all of them when the pick is cancelled) are reported with the `space pr checkout <url>` that checks them out. Filled unattended in the background Herdr terminal (`space review <url> --populate`), nothing is asked or checked out: the PRs are only reported there (`hc read review-<repo>-<number>`). `space create <ticket>` finds no repos from the ticket, so it is unchanged.
