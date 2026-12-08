---
type: herdr
---

Increase the scrollback limit so I can scroll further. Is there any way to save the output to disk by default? Like, I do not want to have to use tee constantly.

## Done

- Scrollback: herdr-core keeps it, its `history_mb` setting (undocumented, found in the binary) now `64` in `~/.config/herdr-core/config.toml`: about 40k lines per terminal against about 2.8k by default (measured in a throwaway core session; 256 MB kept about 156k lines). It applies once herdr-core restarts (`hc server restart`, terminals keep running).
- Output saved to disk: Herdr has no logging setting, and wrapping the shell with `script` would put `script` between Herdr and the programs (hiding them from its program/agent detection), so `_herdr_log` (`~/.config/shell/functions/herdr`) starts, once per terminal, a background watch-only `hc attach --observe` piped through a stripper (escape sequences, control characters, the alternate screen of vim/less dropped, progress bars keep their last state) into `~/.local/share/herdr/logs/<space>/<terminal>.log`, labelling the terminal `jm.log` with the file. It attaches again after a core restart while the terminal lives, and deletes logs not written for 14 days. Shell startup unchanged (0.16 s).
- Opening a log: "Open output log" in a terminal's right-click menu (`jm-menu`, in a new tab with `less`), or `herdr-log [terminal]` in a shell.
