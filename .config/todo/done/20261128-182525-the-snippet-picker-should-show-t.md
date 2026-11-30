---
type: nailgun, snippets
---

- [x] The snippet picker should show the groups on top; the default is `All`. We can switch groups with the left and right arrow keys.
  - `snippets.pick` shows a tab per group above the rows, `All` first; ←/→ switch them, wrapping around, and a click picks one. Any picker can have tabs (`PickerRequest.tabs`).
  - [x] I want a hotkey to fuzzy-find the group once I am in the hyper+5 picker.
    - ⇥ lists the groups, searched like the launcher (`ghc` finds GitHub - Coworkers); ⏎, ⇥ or ⌘1–⌘9 switch to the group, keeping the typed query, and esc goes back. It works in every picker with tabs, e.g. the clipboard's.
