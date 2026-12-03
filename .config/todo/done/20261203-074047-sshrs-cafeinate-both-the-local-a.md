---
type: shell
---

- [x] sshrs, cafeinate both the local and remote host
  - `sshr` (`__ssh_reverse_caffeinate`) also runs `caffeinate -i -w "$PPID"` on the host through the tunnel's ssh master, in the background, so the host stays awake until the tunnel closes (its sshd exits with the connection). A host without `caffeinate` (not macOS) gets a warning.
