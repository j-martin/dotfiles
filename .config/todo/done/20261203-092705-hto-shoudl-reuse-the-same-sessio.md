---
type: shell
---

hto shoudl reuse the same sessions (for the final prompt) let use a static name for that. should also use that name on the first agent session.

## Done

- `hto`'s "Start the agent on it" (`__home_todo_agent`) sends the task to the live agent of the Herdr tab named `todo` (`__HOME_TODO_AGENT_NAME`) and focuses it; without one, it starts the dotfiles agent in a new tab named `todo` (`__AGENT_TAB_NAME`, read by `__agent_herdr_new_tab`), its Claude session named `todo` too (`claude --name todo`). Tested both paths with `herdr-app`/`hc` stubbed.
