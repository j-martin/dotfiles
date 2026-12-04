---
type: nailgun, hotkeys
---

hypermode+w should show a picker with all the office/home automations. Replact all bindings with that one. Rename the office-automation stuff to home automation.

## Done

- Hyper mode + w (`home.pick`) shows a picker of the Home Assistant scenes, turning on the chosen one. It replaces the coffee, desk, office call and office light bindings (c, d, f, w, shift+w, l, n), now free.
- The scenes are `homeAutomationScenes` in `nailgun.yaml` (reloaded live), defaulting to the same list.
- Renamed the office automation to home automation: `OfficeAutomation` is `HomeAutomation` (`NailgunCore/Home/`), `usb.officeAutomation` is `home.automation`, in a new `HomeAutomationModule` (`Modules/Home/`). `UsbModule` only triggers the webcam's `office_call` scene through it. The scene names themselves (`office_call`, `office_light`) are Home Assistant ids, unchanged.
- Menu bar: `Home Automation…` opens the picker.
