---
type: shell
---

- [x] sshr, run caffeinate until the tunnel is closed
  - Once the tunnel is open, `sshr` (`_ssh_reverse`) runs `caffeinate -i -w <pid>` in the background on its ssh master's pid (from `ssh -O check`), so the Mac does not idle-sleep until the tunnel closes; it only warns when the pid is not found. Committed with the local `sudo systemsetup -setremotelogin on` line.
