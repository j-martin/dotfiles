---
type: nailgun, snippets
---

- [x] allow duplicate triggers, if there are show a small picker (menu) next to the active cursor
  - Snippets sharing a trigger or alias are all kept, in any file or directory, no longer replaced by the later one. Typing it with a single match expands as before; with several, `SnippetMenu` shows a native menu at the text cursor (Accessibility caret bounds, read off the main thread, else the mouse) listing them with their group, a text subtitle and `1`–`9` keys; picking one expands it, escape keeps the typed trigger. Not tested live: try it with a duplicated trigger.
