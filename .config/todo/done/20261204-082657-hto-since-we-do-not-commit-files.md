---
type: shell
---

hto, since we do not commit files anymore. Do not prompt at the end. As long the file is listed I can edit it. Also add an alias to launch da and tell it to work on todos (with the same session name)

## Done

- `hto` no longer prompts at the end: it prints the task file and its absolute path (to open it from the terminal), the Done/Start/Edit/Delete picker is gone.
- `dat` (`_home_todo_agent`) tells the dotfiles agent `todo`: sent to the live agent of the Herdr tab named `todo`, else started in a new tab of that name with its Claude session named `todo` (`__home_todo_agent`).
- Also fixed `mise run fmt`: `__home_command_exists` read the zsh tables with `${+…}`, which `shfmt` cannot parse; it now tests `${commands[…]-}${functions[…]-}${builtins[…]-}`. Startup unchanged (~175ms).
