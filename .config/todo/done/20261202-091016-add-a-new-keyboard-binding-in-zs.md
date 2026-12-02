---
type: shell
---

- [x] add a new keyboard binding in zsh like ctrl+t to fuzzy match uncommitted or untracked  files in git. Consider override ctrl+g, tell me what it does first
  - alt+g (`__git_uncommitted_files_widget`, `~/.config/shell/functions/git`) picks staged, unstaged and untracked files with fzf (multi-select, diff or content preview) and inserts them, quoted, at the cursor. ctrl+g stays `send-break`; alt+g replaced zsh's default `get-line`.
