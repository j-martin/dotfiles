---
type: shell
---

My prompt line where I show the paths becomes extremely long because of the space and the branch in the repo's name and a space name. Suggest shorter paths or how we could truncate it.

## Done

In a space (`~/src/spaces/<date>-<name>/<worktree>`), the prompt shows the space name without its date, cut to 20
characters, `›` and the repo of the worktree (not the worktree folder), and the branch cut to 30 characters, e.g.
`➜ PLT-7741-failed-buil… › actions git:(fix/PLT-7741/failed-builds-in…)`. A subfolder shows as `actions/.github` or
`actions/…/workflows`, the space root as the short space name only. Elsewhere the prompt is unchanged, Herdr's
two-line prompt included (full `%~` folder outside spaces).

- `~/.config/shell/functions/prompt`: `_prompt_setup`, called from `~/.config/shell/base` before `_herdr_prompt`,
  replaces the theme's `%c` with `${__PROMPT_FOLDER:-%c}` and adds a `chpwd` hook that sets `__PROMPT_FOLDER` and
  the theme's git prefix/suffix (`%30>…>` … `%<<` prompt truncation). No subprocess per prompt: the repo name comes
  from `git rev-parse --git-common-dir`, run once per worktree and shell and cached.
- Startup: ~0.1 ms per `cd`, ~10 ms the first time a shell enters a worktree; whole `zsh -i` startup unchanged within
  noise (~160 to 200 ms).
