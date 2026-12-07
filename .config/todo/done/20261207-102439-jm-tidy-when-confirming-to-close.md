---
type: herdr
---

jm-tidy When confirming to close a pane, switch to that pane to make it clear which one it is. Still keep the prompt on top.

## Done

- The idle-shell review already showed each shell's space, tab and pane (`showPane`) with the popup kept on top
  (checked: selecting another space keeps the `jm-tidy` popup open), but in a split tab only a thin focus border
  told which pane it was asking about. Now the shell asked about is also zoomed while its question is up
  (`spotlight`), and unzoomed once answered (`unspotlight`), the prompt still on top. "Sort out spaces" does the
  same for a single pane it asks about.
- The hints of the first menu are capped in width, so "Current pane" no longer shrinks to "Cur…" next to a long
  pane title.
