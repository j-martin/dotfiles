---
type: nailgun, hotkeys
---

I use deskpad, a virtual display that I use to share a smaller desktop than my actual screen. Its behavior can be quite jarring.

- If deskpad is behind a window and I click on the app in it, the app in deskpad will not be in focus, deskpad will so keyboard inputs will not be sent to the app. I guess the fix is to send another click when I click on the deskpad to focus the app.
- I want a keybinding, an easy way to bring up deskpad on top (with whichever app in it in focus).
- We'll want to check the display list to know which app to switch to in deskpad
- The keybinding should be hyper+z which should cycle between Google Meet, Deskpad, Zoom, Slack Huddle or MS Teams (if they are open)
- The other confusion is that I can't move my cursor out of the deskpad without moving my cursor on the side of the screen as if it is a real display. Can we monitor the boundary of the deskpad window (when it is in "focus") and teleport my cursor to the screen holding deskpad when the cursor tries to move out of the deskpad window.

## Done

Designed from the live setup: DeskPad (`com.stengo.DeskPad`) shows the screen named `DeskPad Display` (1440×900, left of the built-in screen) in a window at 1:1 under a 28 pt title bar. An app is "in DeskPad" when its window's center is on that display's bounds (`CGWindowListCopyWindowInfo`, no Screen Recording permission needed).

A `DeskPadModule` (`Modules/Meetings`), with its logic in `NailgunCore/Meetings/DeskPad.swift` (tested), set by `deskpad` in `nailgun.yaml`: `enabled: false` turns it all off, and each part has its own switch. It only watches while DeskPad runs. A 1 s timer reads the window list on a background queue; Accessibility and Apple Events calls run off the main thread.

- `focusApp`: when DeskPad comes to the front, nailgun focuses the window of its display under the pointer (or under the click), else the frontmost one there, so the keys go to that app.
- `replayClick`: when a click on the DeskPad window brought it to the front, that click is posted again at the matching point of the display, 0.15 s after the app is focused.
- `confineCursor`: a mouse-move monitor. When the pointer on the DeskPad display crosses to another screen, or pushes against an edge, it is moved just outside the DeskPad window on that side (8 pt away), in line with where it was, and kept on the window's screen.
- hyper + Z is now `meetings.cycle`. It goes through the open ones of `cycle` (Google Meet app window or a Brave tab on a meeting code URL, DeskPad when its window shows, a `Zoom Meeting`/`Zoom Webinar` window, a Slack window titled with "huddle", a Teams meeting or call window), starting after the frontmost one. DeskPad counts as frontmost when the frontmost app's front window is on its display. `deskpad.focus` brings DeskPad up on its own.
