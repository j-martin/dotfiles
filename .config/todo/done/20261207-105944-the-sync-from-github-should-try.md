---
type: nailgun, reminders
---

The sync from GitHub should try to find comments that have referenced me in the PRs. Those should be actionable and therefore have reminders created.

## Done

`nailgun sync github-reviews` (every 5 minutes) also syncs the comments mentioning me, see `GitHubMentions` in `NailgunCore`:

- One GraphQL query (`is:pr mentions:@me updated:>=<7 days ago>`, minus `githubIgnoredRepositories`) reads up to 30 pull requests with their conversation comments, reviews and review comments, and my login.
- A comment of someone else (bots skipped, e.g. CodeRabbit summaries) with `@login` outside a quoted line gets a reminder: `💬 @author mentioned you on o/r#1: title`, its notes starting with `github-mention-reminders <comment URL>`, then the comment, the pull request URL and `#github`.
- A reminder is created once (never again once completed), and completed once I commented or reviewed on the pull request after the mention, or it was closed or merged.
- `-mention-days N` changes the 7 days window, `0` skips the mentions.
