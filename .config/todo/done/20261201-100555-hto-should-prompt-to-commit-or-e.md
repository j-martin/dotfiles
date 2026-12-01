---
type: shell
---

- [x] hto should prompt to commit or edit with EDITOR after writting the file (reprompt after EDITOR) and then to run on or not.
  - After writing the task file, `hto` asks Commit / Edit / Cancel: Edit opens it in `$EDITOR`, re-reads the task for
    the commit title and asks again; Cancel deletes the file. After committing (and pushing when it is the only commit
    ahead, now in `__home_todo_push`, which no longer stops `hto` when the fetch fails), it asks Later / Start Claude
    on it now: the latter runs `hrun ~/.config claude "do: ~/<task file>"` in Herdr, else Claude in `~/.config` here.
