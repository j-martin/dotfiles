---
type: shell
---

hto, remove the async/sync prompt, instead create a new alias htos for sync tasks.

## Done

`hto` (`_home_todo_add`) no longer asks async or synchronous: its tasks are async. The new `htos` (`_home_todo_add_sync`, `noglob` in zsh like `hto`) adds a `synchronous: true` one. Both share `__home_todo_add`. `.config/AGENTS.md` mentions `htos`. Tested both with a stubbed picker in a temporary home.
