---
type: shell
---

- [x] hto, do not commit the task. Do that in git-sync if there are open todos. Just use a generic commit title
  - `hto` only writes the task file (Save/Edit/Cancel), no commit or push; `__home_todo_push` is gone. `.git-sync-autocommit` lists `.config/todo/*.md` and `types.yaml`, and `git sync`'s `_autocommit` now also adds their new files though `~/.gitignore` ignores them, in its generic `sync, auto-commit ...` commit. `AGENTS.md` says a task file may be untracked (`mv` then `add --force`).
