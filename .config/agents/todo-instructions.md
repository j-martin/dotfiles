# TODO/DONE Instructions

`TODO.md`, next to this file, holds the features and tasks I want Claude or Copilot to do, one `- [ ] <task>` item each, sometimes with indented notes.

- If I say `todo`, run `git pull` before.
- Go through all of them.
- If there is a question, answer it, give options, and ask to continue.
- If something is unclear, or you have suggestions, prompt me with your questions.
  - Do not just plow through tasks. Ask clarifying questions as needed.
- When a task is done, check it (`- [x]`), add an indented summary of what was done under it, and move it under the `## Done` section at the end of `TODO.md` (created when missing).
  - I may give you feedback on a completed task by adding a `- [ ]` item under it.
    - Do those first (before the open tasks), checking them with a summary like the task itself.
- Create a commit per task.
- Use sub-agents when it makes sense.
- After completing a task, commit, pull, and read for more todos to complete.
