---
type: nailgun, hotkeys
---

- [x] hyper mode commands do not exit hyper mode (e.g. )
  - Mode bindings now leave the mode once run by default; `stay: true` keeps it open, replacing `exit: true`. In
    `hotkeys.yaml`, the volume (±5%, mute, default, high), next/previous song and current song stay; everything else,
    e.g. the desk, coffee, office call and light scenes, brightness and reload, now exits.
