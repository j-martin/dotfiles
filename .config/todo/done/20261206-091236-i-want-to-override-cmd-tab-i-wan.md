---
type: nailgun, hotkeys
synchronous: true
---

I want to override cmd+tab. I want to be able to view all windows for an app (regardless of whether they are hidden) as a stack on top of the normal cmd+tab menu. I want to use up and down to pick the windows. I want a fuzzy search as well as I start typing. cmd[+shift]+tab will behave like the regular one.

## Done

nailgun's `windowSwitcher` (`WindowSwitcherModule`, `WindowSwitcherState` in `NailgunCore/Desktop`) replaces ⌘Tab:

- The app row works like the macOS switcher: ⌘Tab and ⌘⇧Tab, ordered by last activation, with ⌘1… to jump to an app.
- Above or below the selected app, a column lists all of its windows, hidden and minimized ones included. ↑ and ↓ move through them, and each window shows when it was last switched to.
- Typing fuzzy searches app names and window titles, apps matching by name first.
- The selection is focused while picking, without changing the next ⌘Tab's order. Esc goes back.
- Clicking an app or a window goes to it.
- The thumbnails and screenshot were dropped.

Commits: `7d26b4db`, `f65cf5ff`, `85b4b675`, `95c79c05`, `6cace6e4`.
