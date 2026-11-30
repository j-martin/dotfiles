---
type: shell
---

- [x] `sshr` should open the session in the background, without a live shell. Check whether the session is already running before connecting, and prompt to restart it if there is one.
  - The tunnel is now a background control master (`ssh -f -N -M`, socket `~/.ssh/sshr-<host>.sock`); a running one is found with `-O check` and kept unless restarting it is confirmed. The way back is tested once through the socket, which also saves the port and user in the host's `~/.cache/sshr-back`, read by `sshr` there to go back.
