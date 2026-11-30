---
type: shell
---

- [x] hto add a picker at the end to add to the task if it can be done async or synchronously (involving users)
      I added `synchronous: true` in some files already. The AGENTS.md todo section should be updated.
  - `hto` (`_home_todo_add`) now picks, after the task, `async` (an agent can do it alone) or `synchronous` (involves me), the latter writing `synchronous: true` in the frontmatter. The `AGENTS.md` TODO section explains it: synchronous tasks are only done when I am around, skipped in unattended runs.
