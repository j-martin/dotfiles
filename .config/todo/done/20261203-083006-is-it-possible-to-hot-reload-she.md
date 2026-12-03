---
type: shell
---

- [x] is it possible to hot reload shells that are not active, in focus (most likely not) or that I have not interacted in the past 30 seconds? The latter option would be my favorite
  - Yes for idle shells (focus is not knowable from the shell): `TMOUT=30` with a `TRAPALRM` runs the `__shell_reload_when_idle` widget, which reloads the changed config and redraws the prompt only when the command line is empty and no key was typed for 30s (`__SHELL_RELOAD_IDLE_SECONDS`, the last keypress being the atime of `$TTY`), as `TMOUT` counts from the prompt, not the last key. Tested in a real zsh through a pty: an idle shell reloads, no reload while typing nor with a half-typed command left idle (it ran intact, reloading at the next prompt), and fzf-tab completion and commands work after an idle reload.
