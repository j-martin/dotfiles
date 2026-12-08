---
type: nailgun, windows
---

Command plus Tab should allow me to click on the program or the app.

## Done

The ⌘Tab overlays take clicks: clicking an app of the row goes to it, and clicking a window of the column goes to that window, as releasing ⌘ on them would (`WindowSwitcherPanel.onClick`, `WindowSwitcherState.selectWindow(at:)`). The overlays no longer ignore the mouse; they still never take the keyboard.
