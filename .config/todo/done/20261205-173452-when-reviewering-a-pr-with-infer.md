---
type: nailgun, space
---

when reviewing a PR, with the inferred jira ticket, find other related PRs and add them to the space. Still cd into the actual PR to be reviewed. Get the other PRs in the background.

## Done

A review space's fill (in the background `hc` terminal in Herdr, as before) now searches GitHub for the open PRs of the owner's repos mentioning each inferred ticket (`GitHubPullRequests.openPullRequests(mentioning:owner:)`, `search/issues`) and checks each out next to the reviewed one (`<repo>` or `<repo>-pr-<number>`, as `space pr checkout` does, as answered), adding it to `prs`; one failing is reported and skipped. The reviewed PR's worktree stays the first repo, so `msc --review` still goes into it.
