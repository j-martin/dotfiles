---
type: herdr
---

- [x] On this machine the zoom styling works, but not on my other machines.
  - The zoom frame is `jm-pane`'s, which only runs in the `jm-main` layout, and the shown layout is per machine in the untracked `shared.json`. `setup.sh`'s new `_herdr_layout` switches an open Herdr to `jm-main`, or sets it in `shared.json` for its next start: run `~/.setup/setup.sh _herdr_layout` on each machine.
