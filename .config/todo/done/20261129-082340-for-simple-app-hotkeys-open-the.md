---
type: nailgun
---

- [x] For simple app hotkeys (open the app and that's it), the app switcher code should run async (non-blocking). If it is more involved than that (e.g. switch apps and do X), that should be done in the same thread. If the app or task takes more than one second, show an alert (Waiting for XYZ) and remove the alert as soon as the app has been shown.
  - `AppSwitcher` makes its Accessibility, Spotlight and window calls on a background queue, then activates or launches the app and calls back on the main thread, where follow-up work such as Herdr's focus continues. "Waiting for <app>…" shows after a second, until the app is frontmost or the switch fails.
