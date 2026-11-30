---
type: shell
---

- [x] sh, Add an alias to add new tasks to a TODO.md (an fzf picker of the tracked TODO.md files), and commit it. If it is the only commit since `git fetch` of origin, push that commit. If not, show a warning.
  - `htodo [task]` (`_home_todo_add`): asks the task when not given, appends `- [ ] <task>` to the picked file, commits only it as `<folder>, add TODO: <task>`, fetches, then pushes when it is the only commit ahead of the upstream, else warns with the count.
  - `htodo` first picks the change type with fzf, most common first (`herdr`, `shell`, `emacs`, `nailgun, snippets`, `nailgun, clipboard`, then more `nailgun, <subcomponent>` and `git`, `__HOME_TODO_TYPES`), adding the task at the end of its section of its TODO.md, the header created when missing; `other…` picks any TODO.md. Commits read `nailgun, add snippets TODO: ...`.
  - The types now live in the `types` frontmatter of each TODO.md (type: header of its section), read with `yq` by `__home_todo_types`, in file order.
  - `htodo` now picks the TODO.md first, then a type of its frontmatter (files without types get the task at their end), then asks the task; `other…` is gone. Fixed a task lost when its section ended with the empty `- [ ]` placeholder.
