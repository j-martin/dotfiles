---
type: shell
---

- [x] hrun, if already in the correct space, do not open a tab in that space prompt to on wehter to reuse this tab/pane or create a new tab.
  - When this terminal is already in the space `hrun` would use, it asks with fzf `This pane` or `A new tab` (esc cancels). `This pane` `cd`s to the folder and runs the command there, aliases included.
