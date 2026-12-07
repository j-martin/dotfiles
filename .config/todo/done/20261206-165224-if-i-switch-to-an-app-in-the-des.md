---
type: nailgun
---

if I switch to an app in the deskpad display, move the deskpad on top of all windows, but keep the focus on the actual app that was in focus in the deskpad display

## Done

An app coming to the front with its window on the DeskPad display raises the DeskPad window above the other windows through Accessibility (`kAXRaiseAction`), which does not activate DeskPad, so the app keeps the focus. On by default, `deskpad.raiseOnAppSwitch` in `nailgun.yaml`. Checked live: GoLand over the DeskPad window, then Emacs (on the display) activated: the DeskPad window came above GoLand, Emacs stayed frontmost.
