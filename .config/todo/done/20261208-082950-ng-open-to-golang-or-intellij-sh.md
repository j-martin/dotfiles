---
type: nailgun, editors
---

ng open to GoLand or IntelliJ should make sure to first open GoLand or IntelliJ in the correct space before requesting to open the file. Also, it should preserve the symlinks or the paths so we don't end up in the wrong space.

My issue comes when I'm trying to switch from Emacs to IntelliJ or Goland, and I just end up in the wrong space. So make sure that Emacs is using nailgun open.

## Done

- `nailgun open` with a project based editor (the built-in `goland`, and a new built-in `intellij`, both from `EditorCommand.jetBrains`) first runs the editor's new `project` command (`<launcher> <space folder>`), which opens or focuses the IDE window of the space holding the file, then opens the file through the space folder (`<space>/<repo>/x.go` for a file of a symlinked main checkout), so the IDE puts it in that space's window. The space comes from `HerdrSpaceFinder.find` (`SpaceStore.which`, a `root: ~` space not counting): the one shown in Herdr when several hold the file, else the first. A `root:` space (no `.idea`) and a file outside any space open as before (`EditorChoice.project(of:)`).
- Paths keep their symlinks: a relative path is taken from `$PWD` (`Paths.currentDirectory`, when it is the current folder) instead of the resolved current folder; absolute paths were already kept as given.
- Emacs's `jm/open-with-idea` (`SPC o o`, `C-M-H-I`) now runs `nailgun open --editor goland <file> <line> <column>` (`jm/open-with-nailgun`, a pipe process reporting failures in the echo area) instead of the GoLand launcher directly; `jm/open-with-line-column-idea` is gone.
- `nailgun.yaml` documents the `project` key of an editor.
