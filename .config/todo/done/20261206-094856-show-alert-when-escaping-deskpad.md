---
type: nailgun
---

show alert when escaping deskpad

## Done

When the pointer leaving the DeskPad display is brought back next to its window, "Left DeskPad" shows for a second on the screen it lands on, not the main screen, which may be the shared DeskPad display. `deskpad.alertOnExit: false` in `nailgun.yaml` turns it off. `Alert.show` takes an optional screen for that.
