---
type: herdr
---

closing idle shell after N hours doesn't seem to work. They have no age or idling time.

## Done

The idle time came from the times the shell's terminal device was last read (a key) or written (output), and something touches every shell's device every few seconds even untouched (one is the 30 s config-reload `TMOUT` timer at the prompt), so no shell was ever idle for more than about 2 minutes.

Now the shell labels its Herdr terminal `jm.active=<epoch seconds>` when a command starts and ends (`__herdr_label_last_command`, `__herdr_label_exit_code` in `functions/herdr`), and `jm-tidy` counts the idle time from it, else from when the terminal started (`idleSeconds` in `move.js`, tested). Typing without running a command does not count. Not tried through the menu by hand.
