---
type: shell
---

From my dotfiles @~/bin/AGENTS.md, where I define how to handle todos.md, create a template that appends that to the @AGENTS.md of the repo or directory wherever I am. Also, if it doesn't exist yet, create the todo.md file. 

## Done

`atodo` (`_agent_todo_init`, `.config/shell/functions/agents`) appends `~/.config/agents/todo-instructions.md` (the `TODO/DONE Instructions` of the dotfiles `AGENTS.md`, adapted to a single `TODO.md` of `- [ ]` items, done ones checked and moved under `## Done`) to the `AGENTS.md` of the repo root (else the current directory), creating it when missing and skipping it when the section is already there, and creates `TODO.md` when missing.
