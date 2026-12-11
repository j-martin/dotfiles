# TODO/DONE Instructions

`TODO.md`, next to this file, holds the features and tasks I want Claude, Copilot or OpenCode to do, one `- [ ] <task>` item each, sometimes with indented notes.

- If I say `todo`, run `git pull` before.
- Go through all of them.
- If there is a question, answer it, give options, and ask to continue.
- If something is unclear, or you have suggestions, prompt me with your questions.
  - Do not just plow through tasks.
    Ask clarifying questions as needed.
- When a task is done, check it (`- [x]`), add an indented summary of what was done under it, and move it under the `## Done` section at the end of `TODO.md` (created when missing).
  - I may give you feedback on a completed task by adding a `- [ ]` item under it.
    - Do those first (before the open tasks), checking them with a summary like the task itself.
- Create a commit per task.
- Use sub-agents when it makes sense.
- After completing a task, commit, pull, and read for more todos to complete.
- Keep appending your conclusions to `CONCLUSIONS.md`, next to `TODO.md`, never committed (`atodo` adds it to `.git/info/exclude`): per task, a heading with the timestamp and the task, then what was done (with its commits), what I need to test by hand, and what was not done or is left open.
  Never rewrite earlier entries.
