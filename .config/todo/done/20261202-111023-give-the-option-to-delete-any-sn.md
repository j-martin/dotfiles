---
type: nailgun, clipboard
---

- [x] give the option to delete ANY snippet. Show a confirmation prompt though (must accepted or cancelled with  keyboard).
  - fn⌫ (at the end of the query, like for clips) on any snippet row of the snippet, combined and clipboard pickers asks `🗑 Delete <snippet>?` in a picker of its own, ⏎ deleting, esc keeping it. `SnippetMover.delete` removes it from its group file, comments kept, or removes the file of a file snippet, refusing when the file changed; the snippets reload. A generated snippet comes back with the next `snippets generate`.
- [x] Deleting `base.yaml`'s `Mark this as done` failed with "the snippet has no file".
  - `SnippetMatcher.withSeparators`, which wraps the triggers of every loaded snippet, dropped its `source` and `sourceIndex`, so no snippet knew its file: delete, ⌘P and the `Public`/`Private` labels could not work. It keeps them now.
