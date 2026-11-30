---
type: nailgun, clipboard
---

- [x] clipboard, never delete things that looks like email addresses (e.g. google groups)
  - `ClipboardEntry.isEmailAddress`: a text clip made only of email addresses (separated by spaces, commas or semicolons).
  - `ClipboardHistory` keeps them past its `size` (not counted) and `maxAge`, also when reading the saved history.
  - `ClipboardScan.split` leaves them out of the `gitleaks` findings, so the scan never offers to delete them.
