# TODO

This is a list of feature/task I want claude or copilot to do. Mark them as complete when they are done.

- [x] All hammerspoon config has been ported to Nailgun. It now entirely replaces hammerspoon and all the hammerspoon config has been removed.
- [x] Fully replace ~/.bin/activity-hours/main.go
- [x] Once Hammerspoon is gone, ~/.private/hammerspoon.lua can be deleted.
- [x] All `hs.**` refs in config or swift code are removed or replaced.
- [ ] If copied content is not persisted on disk because it is from 1password (or other), still show it in the list, but as REDACTED.
- [ ] Where possible all jxa, osacript is removed with native macos api calls.
- [ ] Go through all ported code make sure it is as effecient as possible.
  - [ ] The snippet expander logic in particular. Should we use a trie?
- [ ] Add a `nailgun restart` command to restart the daemon
