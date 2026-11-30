---
type: nailgun, clipboard
---

- [x] Add a function or command to scan the clipboard history for suspicious things (secrets…) and remove them: prompt for each item, one at a time, when it is less than 48 hours old; the others can be deleted in bulk.
  - `gitleaks`, now installed by mise (`tools.toml`) and also run by `git sync` on the pushed diff, scans the text clips: the `clipboard.scan` action, `nailgun clipboard scan` and the menu bar's Scan Clipboard for Secrets… Each suspicious clip of the last 48 hours gets a Delete / Keep picker showing the rules it matched and a masked preview; then one picker deletes all the older ones. Today's history (207 text clips) has none.
