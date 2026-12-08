---
type: herdr
synchronous: true
---

Third attempt to backport my layout changes to the default one. Prompt me individual changes that you have done, whether they should be ported or not. For example, I do not want my expanded mode logic to be ported.

## Done

`jm-main.json` is rebuilt from Herdr's 0.1.21 `main` (`cloned_from` 0.1.21), keeping only the changes picked, one by one:

- Kept: `jm-spaces` for the spaces list; the space-tinted tabs, as `jm-tabs` re-cloned from the 0.1.21 `sheet-tabs`
  (so it gets the hidden-tab counts and their popup) with the tint re-applied; the `jm-pane` header (⌥N pane numbers,
  folder, branch and exit pills, process tree, Recent history); the `jm-tidy` auto-balance float; the `jm-open-file`
  link handler.
- Back to the defaults: sidebar width (268px) and the spaces/agents split, the 32px pane header, the shipped `files`
  and `changes` panels (Files first, `bare`), and no theme pinned in the layout.
- Not ported: the zoom frame of `jm-pane` (the pane frame turned thick and orange while a tab is zoomed). It is gone
  from `jm-pane`, along with the `herdr-layout` git clean filter that hid it from git (`jm-main.clean.jq`,
  `.gitattributes`, `_home_git_filters`). The zoomed pane's header tint and its "zoomed" pill stay.
