---
type: shell
---

- [x] command take a lot of time to return the prompt now (since our new hooks). make them faster
  - Timed each hook: the reload check (`precmd`) takes ~0.5ms and the Herdr label (`preexec`) ~1ms, so neither is
    slow by itself. The cost was the reload: whenever any file of `~/.config/shell` changed (a pull, an autostash, an
    edit, `hto`), every open shell re-sourced all of `base` on its next prompt, ~550ms.
  - `__shell_reload_if_changed` now only sources the changed `functions`/`aliases` files (~4ms), all of `base` only
    when `base` itself changed. Its message also lists every changed file, not only the last one.
