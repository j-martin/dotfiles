---
type: nailgun, hotkeys
---

- [x] cmd+click outside of herdr, is messing up other programs. Only do that in herdr
  - The cmd-click tap was already only on while Herdr is frontmost, but a cmd-click on another app's window does not activate it, so Herdr stayed frontmost and the fallback double-clicked and pressed ⌘O in that app. `HerdrClickTap` now only acts when the frontmost window under the click is Herdr's (`HerdrFinder.windowOwner`, from `CGWindowListCopyWindowInfo`).
