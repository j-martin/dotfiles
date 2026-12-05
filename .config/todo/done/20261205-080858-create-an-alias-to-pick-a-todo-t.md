---
type: shell
---

create an alias to pick a todo task and send that specific file as to the todo prompt

## Done

`datp` (`_home_todo_agent_pick`, `.config/shell/functions/home`) picks open tasks with fzf (tab for several, the arguments being the query) and sends `work on these todo tasks only: <paths>` to the `todo` agent like `dat` (`__home_todo_agent`). The picker is shared with `hte` as `__home_todo_pick`.
