---
type: nailgun, hotkeys
---

- [x] hyper+b clicking location is off and it shows a popup menu. I want it to click on the notificatoin and open it.
  - `notificationCenter.open` and `.close` no longer click at fixed offsets from the screen's corner, which missed or hit the notification's text (whose `AXShowMenu` shows the menu). They find the latest notification in Notification Center's Accessibility tree (subrole `AXNotificationCenterBanner`/`Alert`, else a stack) on a background queue and perform its `AXPress` (open) or `Close`/`Clear All` action, with a "No notification" alert without one. Checked live with `osascript` notifications: open brought Script Editor up, close removed the banner.
