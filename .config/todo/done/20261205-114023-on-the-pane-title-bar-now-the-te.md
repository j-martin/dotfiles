---
type: herdr
---

On the pane title bar, now the text of the pills versus the text of the rest of the titles in the pane are not matching in size. Make sure they match in size.

## Done

The `jm-pane` header (`.config/herdr-app/mods/jm-pane/main.js`) uses one `TEXT_SIZE` (14, the title's) for the program, its summary and every pill (folder, branch, uncommitted changes, exit code, machine, zoomed, needs you), which were 10.5 to 12. The pills keep their 18px height. Checked with `herdr-app check` and a window shot.
