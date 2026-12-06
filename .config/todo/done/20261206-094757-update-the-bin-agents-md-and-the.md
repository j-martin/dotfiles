---
type: system
---

update the ~/bin/AGENTS.md and the alias populating those to say that we want a ~/.config/todo/CONCLUSIONS.md (which we do not want to commit) which adds the conclusions (what was done, what needs to be tested, what was not done, etc.). Keep appending to it. See ~/AGENTS.md conclusion for more context.

## Done

`~/.config/AGENTS.md` (which `~/bin/AGENTS.md` links to) and `~/.config/agents/todo-instructions.md` (what `atodo` appends to a repo's `AGENTS.md`) say to keep appending conclusions to `CONCLUSIONS.md` next to the todos, never committed: per task, what was done, what to test by hand, what was not done. `~/.gitignore` already ignores `~/.config/todo/CONCLUSIONS.md`; `atodo` adds `/CONCLUSIONS.md` to the repo's `.git/info/exclude`.
