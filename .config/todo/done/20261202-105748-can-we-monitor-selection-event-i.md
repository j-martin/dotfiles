---
type: nailgun, clipboard
---

- [x] can we monitor selection event in all apps to emulate iterm and herder automatic selection to clipboard?
  - Yes, with the hybrid option: `SelectionCopier` listens to the clicks (listen-only tap). After a drag, a double or triple click or a shift click, it reads the selection through Accessibility in the background and copies it.
  - Editable text (text fields, editors, secure fields) is left out, so selecting a word to replace it with ⌘V still pastes the clipboard.
  - Apps in `clipboard.autoCopySelection.copyApps` get ⌘C when Accessibility does not expose their selection; `skipApps` (Herdr, iTerm) and the history's exception apps (password managers) are never copied from.
  - The history flags these clips "selected". Copy Selections in the menu bar menu toggles it until the setting changes; `enabled: true` in `nailgun.yaml`.
