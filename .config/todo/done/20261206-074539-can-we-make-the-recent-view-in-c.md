---
type: herdr
---

can we make the recent view in cmd+p show the last few lines of outputs on the side of the prompt? I am assuming not.

## Done

It was possible: a mod can run `hc read`. In ⌘P's Recent group (and ⌘E), `jm-goto` now shows the last 30 lines of the selected pane's terminal in a column beside the list, read once per terminal while the picker is open (`tailLines` in `goto.js`, tested). The popup is wider (1120 px) to make room; the other groups are unchanged.
