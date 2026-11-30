---
type: git
---

- [x] `h sync`: `jm-main.json` is too noisy. Can we ignore the noisy subset of the file and commit the legit changes? Review its git log to find the noisy parts (jq, difft?); if it is just noise, stash it around the pull and push. Do you have a better idea?
  - Its log showed one kind of noise: jm-pane's zoom look (the pane frame's border and focus at width 2 in an 80 alpha color), saved by `layout.set`, since Herdr keeps look changes out of the file only for shipped layouts. Rather than stashing in `h sync`, a git clean filter (`~/.gitattributes`, `jm-main.clean.jq`) turns that look back into the normal one whenever git reads the file, so zoom toggles vanish from `h status`, the sync warning and `h sync`, and real edits still commit. `setup`'s new `_home_git_filters` defines the filter in `~/.files.git/config`: run `~/.config/shell/setup/setup _home_git_filters` on each machine.
