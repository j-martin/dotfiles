---
type: shell
---

alias ga, show fuzzy picker (with files that would appear in git status) if there are no args passed.

## Done

`ga` is now `_git_add` (`.config/shell/functions/git`): with arguments it is `git add`, without it picks the unstaged and untracked files (from the repository root, diff or `bat` preview, multi-select) with fzf, adds them and prints `git status --short`. It overrides oh-my-zsh's `ga`.
