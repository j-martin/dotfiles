---
type: nailgun, clipboard
synchronous: true
---

- [x] add handling for github pr url and resolve their content using Work seamlessly with `gh`
  - A copied GitHub pull request URL is looked up with the GitHub API and `gh`'s token (`ClipboardEnricher`, `ClipPullRequest`): title, state, author, branches, changes, update date and description, kept on the clip. These clips have their own `Pull Requests` tab, rows showing the title and `owner/repo#42 · @author · State`, a preview of the pull request and its description, and ⌘M pastes `[title (owner/repo#42)](url)`.
  - Looked-up pull requests are cached 5 minutes (`PullRequestCache`); opening the clipboard picker refreshes the stale ones in the background, the 30 latest at most, showing `Refreshing N pull requests from GitHub…` above the rows until the rows are redrawn.
