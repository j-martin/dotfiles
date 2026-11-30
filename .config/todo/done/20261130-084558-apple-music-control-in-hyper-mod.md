---
type: nailgun, hotkeys
---

- [x] apple music control in hyper mode do not work anymore
  - Question (agent, 2026-11-30): could not reproduce with the daemon built at 13:46. Driving hyper mode with
    synthetic key presses, `j` (next), `k` (previous), `space` (pause, then resume) and `i`/`u` (volume) all
    worked on Music, and Apple Events to Music answer. The code, `hotkeys.yaml` and logs show no error: no
    `Music … failed` warning, no `Could not register` hotkey, and a single daemon was running at 08:45.
  - The two `Paused: music` lines at 08:45:02 and 08:45:13, with no resume between, suggest the second press found
    Music playing again (resumed by something else, e.g. headphones or the Now Playing session) rather than a
    broken hotkey.
  - Which key failed (space play/pause, `j`/`k`, `h`), and what happened: nothing, wrong player, or paused and
    resumed? If it happens again, `ngl` while pressing it would show it.
  - Confirmed working by the user after the hotkey `args` decoding fix (`22c8423d`); no change needed here.
