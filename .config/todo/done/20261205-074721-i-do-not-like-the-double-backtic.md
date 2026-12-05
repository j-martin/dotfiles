---
type: emacs
---

I do not like the double backtick emacs currently adds. Only add one by default. I might change my mind later on.

## Done

New `Smartparens` section in `~/.spacemacs.d/configuration.org`: the global smartparens "`" pair, and the `gfm-mode` one of `smartparens-markdown`, keep only the `wrap`, `autoskip` and `navigate` actions, so typing "`" inserts one backtick, while a selected region is still wrapped. Checked in a batch Emacs (`a ``` before, `a `` after, in `gfm-mode` and `text-mode`). To go back, delete the section. Takes effect on the next Emacs start (or evaluate the block).
