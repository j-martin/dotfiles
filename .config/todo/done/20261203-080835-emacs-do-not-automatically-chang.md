---
type: emacs
---

- [x] emacs, do not automatically change mode of files to 755
  - The `shell-scripts` layer made a saved `sh-mode` file with a shebang executable: `~/.spacemacs` now sets `shell-scripts-mark-executable-after-save` to `nil`. The sourced `~/.config/shell/functions` files it had made 755 (`agents`, `base`, `home`, `shell`, `ssh`) are back to 644. Takes effect after `SPC f e R` or a restart.
