---
type: herdr
---

jm-tidy sort by space doesn't seem to be moving a pane that is in the wrong space. When you find one, ask what to do. Either create a new space or move it to the correct space if it already exists.

## Done

- Why panes were not sorted right: `space which` (so `space plan`) took any space symlinking the home folder (the
  scratch space `20261206-scratch-test` links `jm -> ~`) as holding every folder under `~`, so every pane "belonged"
  there. Without `homeRoot`, a symlink to `~` now holds nothing, like a `root: ~`. And a folder of the home folder's
  own repo (e.g. `~/.config`) that no space holds now goes to the `root: ~` space (`dotfiles`), not `catchall`.
  The plan of the live window then gives: `t27n` (`nestoca/applications`, in `dotfiles`) and `t27k` (`pulumi`, in
  PLT-7720) to catchall, the `~/.config` shells of `scratch-test` to `dotfiles`.
- "Sort out spaces" in `jm-tidy` no longer moves everything at once: it goes through the plan one move at a time,
  shows the pane(s) and asks: "Move to <space>" (its space, a Herdr space made when it has none), or, when no space
  holds its folder, "New space <repo>" first (`space create <repo name> --symlink <repo>`, then a Herdr space named
  after it, the terminals labelled with it) and "Move to catchall" second; "Leave it", "Move the rest" (as planned)
  and "Stop" (Esc). Pure parts (`sortAnswers`, `toCatchall`, `newSpaceFolder`) in `move.js` with tests.
