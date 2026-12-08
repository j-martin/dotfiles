---
type: nailgun, space/herdr
---

jm-tidy should look at individual panes to see if they need to be moved to the correct space. It is definitely not doing that right now.

## Done

- Why panes stayed in the wrong space: "Sort out spaces" does look at each terminal (`space plan`), but two rules kept
  some where they were:
  - A terminal once sent to catchall carries `jm.space=…/catchall`, and a label always won, so it stayed in catchall
    for good, even once a space held its folder (`t27k`, in the `infra` repo; `t28t`, in `devtools` after that space
    was made for its twin `t2b1`). A catchall label now only says no space held it: its folder decides again.
  - Every folder under `~` counted as the dotfiles repo (`~/.git` makes `~` a repo), so shells in `~/src/github.com…`
    stayed in `dotfiles`. Only `~` itself and the top-level entries the home repo tracks (`git ls-tree HEAD`: `.config`,
    `bin`, `.nailgun`, ...) go to `dotfiles` now; the rest goes to catchall (`t29v`, `t29x`).
- "New space" in the sort re-plans the rest, so the other panes of that repo planned to catchall go to the new space
  (moves the user skipped stay skipped, `pendingMoves` in `move.js`).
- Live plan before: 2 moves; after: `t29v`, `t29x` → catchall, `t27k` → infra, `t28t`, `t2b8` → devtools.
