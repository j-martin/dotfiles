---
type: nailgun, editors
---

- [x] if emacs is not open when calling ng open start it
  - `nailgun open`: when the editor command fails (e.g. `emacsclient` without a server) and the editor has an `app`,
    the app is launched and the command retried every second, up to 60 seconds, until its server is up.
  - Not tested end to end since Emacs was running: quit Emacs, then `nailgun open <file>` to check it.
