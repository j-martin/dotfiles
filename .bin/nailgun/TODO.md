# TODO

## Instructions

This is a list of features and tasks I want Claude or Copilot to do.

- Mark them as complete when they are done.
- Create a commit per task.
- Spell and grammar check this file.

## Tasks

- [x] All Hammerspoon config has been ported to Nailgun. It now entirely replaces Hammerspoon, and all the Hammerspoon config has been removed.
- [x] Fully replace `~/.bin/activity-hours/main.go`.
- [x] Once Hammerspoon is gone, `~/.private/hammerspoon.lua` can be deleted.
- [x] All `hs.**` references in config or Swift code are removed or replaced.
- [x] If copied content is not persisted on disk because it is from 1Password (or another app), still show it in the list, but as REDACTED.
- [x] Where possible, replace all JXA and `osascript` calls with native macOS API calls.
  - No `osascript` or JXA is left. The in-process Apple Events that remain have no public native API: browser tabs and their JavaScript, the Finder selection and front window, iTerm session variables, Music and Spotify, and sending iMessages.
- [ ] Go through all ported code and make sure it is as efficient as possible.
  - [ ] The snippet expander logic in particular. Should we use a trie?
- [x] Add a `nailgun reload` command which recompiles and restarts the daemon.
