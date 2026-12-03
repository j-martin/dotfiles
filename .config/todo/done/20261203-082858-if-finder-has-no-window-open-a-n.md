---
type: nailgun, hotkeys
---

- [x] if finder has no window open a new one
  - An app hotkey (`AppSwitcher`) reopens a running app without windows, like clicking its Dock icon (`NSWorkspace.openApplication` on it), instead of only activating it: the Finder opens a new window. Also when it is already frontmost, where it used to cycle its (missing) windows.
