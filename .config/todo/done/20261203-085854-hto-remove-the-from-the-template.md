---
type: shell
---

- [x] hto, remove the from the template and agents config
  - `hto` writes the task as plain text after the frontmatter, no `- [ ]` (the missing word, as answered). `htls`/`hte` and `hto`'s Edit read it with `__home_todo_task` (the first line after the frontmatter, an older `- [ ] ` prefix dropped). `.config/AGENTS.md`: a task file is the frontmatter then the task; a done one gets a `## Done` summary (older `- [ ]` files are still checked). Feedback on a done task stays a `- [ ]` item.
