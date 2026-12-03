---
type: nailgun, clipboard
---

- [x] run secret check if a secret is identified, but in in a new group and add a keybinding to delete everything in that group. Run the check periodically.
  - Clips flagged as possible secrets (`ClipboardEntry.secret`: by `ClipSecrets` when copied, or by `gitleaks`) are their own kind, listed in the new Secrets tab, where ⇧⌘D deletes them all. The `gitleaks` scan runs a minute after the start then every hour on the clips not flagged yet, saying only when it flags some; `nailgun clipboard scan` (and the menu item) runs it now and flags instead of asking about each clip. A first scan flagged 0 of 953 clips.
