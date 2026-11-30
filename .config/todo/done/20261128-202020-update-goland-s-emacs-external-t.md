---
type: nailgun, editors
---

- [x] Update GoLand's Emacs external tool to use `nailgun open --editor emacs`.
  - In GoLand 2026.3's `tools/External Tools.xml`: `~/bin/nailgun open --editor emacs "$FilePath$" $LineNumber$ $ColumnNumber$`; it called the removed `~/.bin/editor`.
