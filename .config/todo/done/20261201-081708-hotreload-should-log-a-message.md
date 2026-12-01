---
type: shell
---

- [x] hotreload should log a message
  - Besides its `[info] Shell config changed (…), reloading` line, the shell config reload now appends a line to
    `~/Library/Logs/shell/reload.log` per reload: the time, the shell's pid, its Herdr terminal (else its tty) and the
    reloaded files.
