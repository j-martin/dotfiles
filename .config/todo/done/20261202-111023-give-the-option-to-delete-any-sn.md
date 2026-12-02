---
type: nailgun, clipboard
---

- [x] give the option to delete ANY snippet. Show a confirmation prompt though (must accepted or cancelled with  keyboard).
  - fn⌫ (at the end of the query, like for clips) on any snippet row of the snippet, combined and clipboard pickers asks `🗑 Delete <snippet>?` in a picker of its own, ⏎ deleting, esc keeping it. `SnippetMover.delete` removes it from its group file, comments kept, or removes the file of a file snippet, refusing when the file changed; the snippets reload. A generated snippet comes back with the next `snippets generate`.
