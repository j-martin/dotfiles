---
type: shell
---

hto the type prompt should be done after prompting to write task. I want to be able to see the written prompt with the picker.

## Done

`hto` (`__home_todo_add` in `functions/home`) now asks the task first, then picks its type with fzf, the task shown as the header above the types (`--header-first`). A task given as arguments skips the prompt, as before. Also fixed the stale `dat` name in its comment (`hta`).
