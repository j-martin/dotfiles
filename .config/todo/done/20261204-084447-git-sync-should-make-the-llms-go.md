---
type: shell
---

git-sync should make the LLMs go through the commits description and code changed and fix typos and grammar errors. Show a diff and ask to commit if there is a change once they have ran.

## Done

`git sync` now proofreads the unpushed commits after the `wip` check, before showing them and the leak checks, with the $AGENT only (claude or copilot, as answered):
- The agent gets each unpushed commit's message and added lines, and answers the fixed messages and lines as JSON. It is told to fix only typos and grammar: never identifiers, paths, backticked text, the `<component>, ` prefix or the trailers.
- The fixed messages are shown as word diffs, and the fixed lines are applied to the work tree and shown as `git diff`. A line is only changed when an unpushed commit added it.
- Once confirmed, the unpushed commits are rewritten (as answered): each fixed file becomes a `--fixup` of the last unpushed commit that changed it, so the rebase cannot conflict. The messages are amended by `exec` lines that `git-sync --typos-todo` adds to the `git rebase --interactive --autosquash` todo. On a failure the rebase is aborted and the fixes are left uncommitted. Declining reverts the fixed files.
- It is skipped when the unpushed commits include a merge, which the rebase would drop.
- Tested in a throwaway repo with a fake agent: the messages were reworded, the line was fixed and the commits were pushed.
