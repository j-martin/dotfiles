---
type: emacs
---

- [x] add a hotkey to delete extra spaces between words. It should be aware of the language (e.g. quotes in go), markdown, etc. and not mess up indents.
  - Added `jm/delete-extra-spaces` in `~/.spacemacs.d/configuration.org` (Editing), bound to `SPC x d s` (next to Spacemacs' `SPC x d w` / `SPC x d SPC`).
  - Collapses runs of spaces/tabs between words to one on the region, or the current line without one.
  - Leaves untouched: indentation, trailing spaces, table lines (`|`), strings and comments (`syntax-ppss` plus string/comment/doc faces, e.g. Go `"..."` and raw strings), Markdown inline code, fenced blocks and tables, Org `src` blocks, code, verbatim and tables.
  - Verified with 15 `emacs --batch` cases (text, Go, Elisp, Markdown, Org), and checked `configuration.org` still tangles and reads.
