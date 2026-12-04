---
type: nailgun, clipboard
---

add create reminder hotkey, prompt for more context. Insert the clipboard value by default and allow me to edit it.

## Done

Improved `reminders.add` (hyper+shift+r) rather than adding a hotkey, as answered:
- Its prompt starts with the selection, else the clipboard, else the window's title, as editable text, the cursor at its end (new `PickerRequest.query`). It used to be a hidden default that ⏎ added unchanged.
- A multi-line clipboard goes in the notes like a selection.
- Then it asks "More context for the notes…" (⏎ skips), put at the top of the notes, before the selection and the window's context. Skipped for the "No note" row.
