---
type: emacs
---

- [x] Add a keybinding and function to close all the file buffers whose file no longer exists, prompting before closing each one.
  - `SPC b K` runs `jm/kill-buffers-of-deleted-files` (`~/.spacemacs.d/configuration.org`): for each buffer of a local file that is gone, it asks `Kill <buffer> (<file> is gone)?`, a modified one also asking Emacs's own confirmation, then reports how many it killed.
