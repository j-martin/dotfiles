---
type: herdr
---

When we backported my custom layout to the new updated layout, or default layout, a lot of the features were lost. For example, the Option+Number to switch pane, the paths and branch in title bars are not pills that you can click on anymore. Well, here I want the space view to be a tree showing all the repos in that space. It should show if they have panes for that repo, and if not, when I click on it, it should create a new tab in the space and cd in the repo.

## Done

- What the rebase of `jm-main` on the 0.1.20 `main` layout (`558b496a`) lost: the pane header went from `jm-pane` to
  the shipped `sheet-pane`. That took away the ⌥N pane numbers (`alt-N` is bound to `jm-pane.N`, which only a shown
  `jm-pane` header receives), the clickable folder, branch and exit-code pills, the process tree on the program's
  name, the space summary at a space root, the orange header of a shell off its space, the zoom frame, and the focus
  and command history that `jm-goto`'s Recent lists. The header is `jm-pane` again (36px, as before). Its fallback
  "normal" zoom look, and the git clean filter `jm-main.clean.jq`, now use the current pane border (`background`).
- Also lost, not restored: the bottom `workspace-status` row and the `workspace-chrome` brand and footer (the 0.1.20
  layout uses `sheet-side` for them, with no status row). Say if you want the status row back.
- `jm-spaces`: under the shown space, a tree of its repos (from its `space.yaml`, `./repos.js`). Each row shows
  `● N`, the number of the space's panes in that repo (a symlinked repo's target counts, since a terminal reports its
  resolved folder), or `+ tab`. A click focuses the repo's first pane, or opens a new tab of that space in the repo.
  A Herdr space now gets its ticket and repos from the one space holding its folder, not only when its folder is the
  space's root (e.g. `actions` started in its worktree now shows "1 repo").
