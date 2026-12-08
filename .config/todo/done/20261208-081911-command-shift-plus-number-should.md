---
type: herdr
---

Command Shift plus number should switch to the tabs for the branches in the space view. We would, the one would be the first one for the selected space, and so on. Now we have a tree view, so

## Done

- ⌘⇧1…⌘⇧9 (`keys.json` `cmd-shift-N` → `jm-spaces.N`) go to the Nth repo of the shown space's tree in the sidebar (`jm-spaces`), as a click on it does: its first pane, else a new `repo/branch/#PR` tab in it. Each of the first nine repo rows shows its number after its name, as space rows show their ctrl+N.
- ⌘⇧1…⌘⇧9 were bound to nothing before (neither `keys.json` nor nailgun). macOS keeps ⌘⇧3, ⌘⇧4 and ⌘⇧5 for screenshots, so those three only reach Herdr once turned off (or rebound) in System Settings > Keyboard > Keyboard Shortcuts > Screenshots.
- It needs the sidebar's `jm-spaces` shown (a mod command goes to a shown copy), and works with the sidebar narrowed to its rail too.
