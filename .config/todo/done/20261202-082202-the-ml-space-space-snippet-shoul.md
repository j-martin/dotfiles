---
type: nailgun, clipboard/snippet
---

- [x] the ml<space><space> snippet should use the url metadata to populate it (do the same as cmd+m in the picker)
  - `ml␣␣` is now `{clipboard:link}`, a new placeholder: the Markdown link of the clipboard from its history metadata (commit, comment, pull request, Jira issue or page title), the one ⌘M pastes, else `[{cursor}](clipboard)` as before. ⌘M and its option label share it through `ClipMarkdown.link`.
