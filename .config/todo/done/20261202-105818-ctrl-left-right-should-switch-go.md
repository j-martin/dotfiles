---
type: nailgun, clipboard
---

- [x] ctrl+left/right should switch gorups like left/right in the picker
  - ⌃← and ⌃→ switch the picker tabs like ← and →, caught by `PickerPanel.sendEvent` before the field editor, which moves to the line ends on them; the shortcuts overlay lists them. They reach the picker since the Mission Control `Move left/right a space` shortcuts are off.
