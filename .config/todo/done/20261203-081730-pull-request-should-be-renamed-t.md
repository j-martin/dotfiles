---
type: nailgun, clipboard
---

- [x] Pull request should be renamed to GitHub. In that view group all similar URL for the same PR (e.g. /change), if pressing enter use the latest entry, but add an hotkey to press cmd+enter to show a picker with the entries for that PR. The `URL` view should have no such grouping logic. I think the want the same logic as GitHub for Jira. Add a new group for Confluence (same base as jira. Prompt me for the confluence path prefix e.g. `/confluence`.
  - The `Pull Requests` tab is now `GitHub`. It, `Jira` and the new `Confluence` tab list the copies of the same pull request (any of its pages, e.g. `/changes`, or comments), Jira issue or Confluence page once (`ClipboardEntry.groupKey`, `ClipboardKind.groups`): the row of the latest copy, with `N copies` in its subtext. ⏎ pastes the latest, ⌘⏎ picks among the copies (`pickCopies`), shown in the shortcuts. `URLs` and `All` are not grouped.
  - Confluence: a URL of the Jira site under `confluencePath` (`jiraClipboard` setting, `/wiki` by default, as answered) is a `Confluence Page` clip (`ClipConfluencePage`: space, page ID and title from the URL), previewed and pasted as a Markdown link with ⌘M. Older Confluence clips are recognized when the picker opens.
