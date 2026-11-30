---
type: nailgun
---

- [x] Where possible, replace all JXA and `osascript` calls with native macOS API calls.
  - No `osascript` or JXA is left. The in-process Apple Events that remain have no public native API: browser tabs and their JavaScript, the Finder selection and front window, Music, and sending iMessages.
