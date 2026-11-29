---
# Change types `hto` offers, most common first, and the header of their section here.
types:
  shell: '# Shell'
  herdr: '# Herdr'
  emacs: '# Emacs'
  git: '# Git'
  nailgun: '# Nailgun'
  'nailgun, snippets': '## Snippets'
  'nailgun, clipboard': '## Clipboard'
  'nailgun, launcher': '## Launcher'
  'nailgun, picker': '## Picker'
  'nailgun, herdr': '## Herdr integration'
  'nailgun, editors': '## Editors'
  'nailgun, windows': '## Windows'
  'nailgun, hotkeys': '## Hotkeys'
  'nailgun, menu bar': '## Menu Bar'
---

## Clipboard
- [ ] add a function/command to scan and remove any suspicious things (secrets, etc) in the clipboard history. Prompt to delete individual items, one at a time, if they are less than 48h old. Other can be deleted in bulk.

# Herdr
- [ ] the `da` alias may not open the session on the local machine. Confirm my theory before going too far. DO NOT DO THIS TASK ON ANOTHER MACHINE than jmbp2416

# Nailgun
- [ ] if not already present add a crontab like system. Some tasks may need to run interactively when I am present. If they were scheduled at 7AM and I unlock my computer at 8AM, it should prompt me to run it. There should also be a confirmation to run any job IF the I am working on something (the computer is not locked).
