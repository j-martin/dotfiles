---
type: nailgun, clipboard
---

- [x] group emails addresses together and persist them forever
  - The clipboard picker has an Emails tab (`ClipboardKind.email`, after Pull Requests) for the clips made only of email addresses, which were already kept forever past the size and age limits. Copying an address again now replaces its older entries even when they were copied from another page (`ClipboardEntry.isOlderCopy`), so each is listed once.
