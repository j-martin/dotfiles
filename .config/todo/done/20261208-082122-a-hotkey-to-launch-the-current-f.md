---
type: emacs
---

A hotkey to launch the current file in MDLive.

## Done

`jm/markdown-mdlive` in the `** Markdown` section of `~/.spacemacs.d/configuration.org`, bound to `, c l` (`SPC m c l`) in `markdown-mode` and `gfm-mode` (the markdown layer's `c` command group, where `l` was free; `, l` is its lists group). It saves the buffer and starts `mdlive <file>` detached (`call-process` with destination `0`), like `_agent_scratch`.
