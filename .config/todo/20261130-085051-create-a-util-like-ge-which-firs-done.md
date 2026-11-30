---
type: shell
---

- [x] create a util like `ge` which first let you select a file and allow to pick all the similar files in the parent dir (e.g. .gitignore) then launch the editor
  - Added `ges` (`_git_edit_similar_files` in `shell/functions/git`): picks a tracked file like `ge`, then lists every tracked file with the same name under the picked file's directory in a multi-select `fzf` (all preselected, `bat` preview), and opens the kept ones with `nailgun open`. Pick the root `.gitignore` to get every `.gitignore` of the repository.
