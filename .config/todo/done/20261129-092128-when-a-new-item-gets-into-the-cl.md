---
type: nailgun, clipboard
---

- [x] When a new item gets into the clipboard, show an alert with its first line (make it clear if it is multiline).
  - Each new copy shows `Copied: <first line>`, cut at 80 characters, with `(+N more lines)` for a multiline text; images and files show their description, secrets `Copied a secret, not recorded`. nailgun's own copies, e.g. ⌘C in a picker, keep their own alert (`Pasteboard.ownChangeCount`), and transient ones, e.g. the clipboard restored after a snippet, are not recorded so not shown.
