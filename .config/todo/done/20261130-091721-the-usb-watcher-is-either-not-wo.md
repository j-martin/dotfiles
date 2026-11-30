---
type: nailgun
synchronous: true
---

- [x] the usb watcher is either not working, or the homeassisant trigger is not. the usb watcher doesn't seem to alert on usb devices chagnes.
   - calling `n scene office_call off` or `n scene office_call on` works fine.
   - hyper mode + w doesn't even register
  - The scenes of hotkeys asked Home Assistant for the wrong entity: `ActionArgument` decoded the quoted `"on"`/`"off"` args as YAML 1.1 booleans. It now reads only `true`/`false` as booleans, numbers as numbers, the rest as strings (tested).
  - In the Hyper mode, `w` turns Office call on (was `e`), `⇧W` off.
  - The USB watcher worked; a failure (e.g. offline after wake) was only logged. Scenes now show an alert and log a line on success, retry about 40 seconds on network errors, and alert on failure.
  - Confirmed fixed by the user (USB and keyboard).
