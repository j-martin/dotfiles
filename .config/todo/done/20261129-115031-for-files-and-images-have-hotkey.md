---
type: nailgun, clipboard
---

- [x] For files and images, have hotkeys to copy the data or the full path of the saved file, and another to open the item in Preview.
  - In the clipboard picker and the snippet picker's clips: ⌘C copies the data as before, ⇧⌘C copies the path (the saved PNG in `~/.local/share/nailgun/clipboard-images`, or the files' paths), ⌘O opens an image in Preview, files with their default app. Text clips are unaffected. Built on a new `PickerKeyAction`, a picker shortcut acting on the highlighted row.
