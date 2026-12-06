---
type: nailgun, space
---

when creating a space, we should use the PR or Jira ticket title as part of the name of the space

## Done

- Bare tickets (`msc PLT-1234`) already used the Jira title (added the same day, after `20261205-PLT-7794` was made).
- A ticket's URL (`…/browse/PLT-1234`, `?selectedIssue=PLT-1234`) is now taken as its key, so its title is fetched too (`SpaceName.typed`).
- A PR URL without `--review` makes a task space named `<ticket>-<title>` (the ticket of the PR's title, else its branch), else `<repo>-<number>-<title>`, with the PR checked out and in `prs`, or opens the space already holding its ticket (`SpaceReview.createSpace`).
- `space rename [name]` (`msn`, hyper + x Rename the Space…) renames a space's folder, keeping its date: worktrees repaired, Claude sessions re-keyed, terminals labeled and moved, the Herdr space renamed (Herdr keeps its old folder). `space sync` (`msy`, the Sync menu item) offers it for a space named only after its ticket once the title is known; declining asks again at the next sync.
