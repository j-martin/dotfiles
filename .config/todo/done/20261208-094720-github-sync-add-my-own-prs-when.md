---
type: nailgun, reminders
---

GitHub sync, add my own PRs when they've been approved, mark them as merged. If there are reviews and they have not been approved, still mark them as reminders, as stuff to do.

## Done

`nailgun sync github-reviews` now also syncs my own open PRs (`GitHubOwnPullRequests` in `NailgunCore/Sync`, one GraphQL search `is:pr is:open archived:false author:@me`, ignored repos excluded):

- approved (review decision `APPROVED`, or an approval and no changes requested when the branch requires no review), not a draft → `🚀 Merge <repo>#<n>: <title>`
- not approved, with changes requested or comments from someone other than me or a bot → `✏️ Address the review on <repo>#<n>: <title>`
- the note starts with `github-pr-reminders <PR URL> <merge|address>`: one reminder per PR and action, never created twice (completed ones included).
- a reminder is completed once its PR is merged or closed (no longer in the open search), or moves on to the other action (e.g. the "Address" one is completed when the PR gets approved and the "Merge" one created).
- `-skip-own` turns it off.
