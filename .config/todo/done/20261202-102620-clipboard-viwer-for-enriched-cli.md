---
type: nailgun, clipboard
---

- [x] clipboard viwer, for enriched clipboards (e.g. jira url, github), we should always show the raw text in an overlay at the top
  - A clip with metadata (page, pull request, comment, commit or Jira issue) shows its copied text in a `Copied text` overlay above the picker, as wide as it (above the shortcuts when those are moved above). `PickerRequest.header` draws it; both clipboard pickers set it. Not checked on screen.
