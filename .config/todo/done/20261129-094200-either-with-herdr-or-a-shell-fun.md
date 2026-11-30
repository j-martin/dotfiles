---
type: herdr
---

- [x] Either with Herdr or a shell function, allow opening a reverse SSH connection, so I can SSH from A to B, then B can open an SSH shell on A.
  - Herdr has no reverse connection (`hc machine add` only goes A -> B). `sshr <host> [port] [ssh options...]` (`_ssh_reverse`): opens a shell on B with `-R <port>:localhost:22` (2222 by default) and prints the `ssh -p <port> <user>@localhost` to run on B. A needs Remote Login on (it warns when nothing listens on port 22) and B's key in A's `authorized_keys`, or `-A` to forward A's agent.
  - Fixed: B got `connect_to localhost port 22: failed` because Remote Login was off on A; `sshr` now stops and opens the Sharing settings when nothing listens on port 22, and forwards to `127.0.0.1`.
  - Fixed: the password was rejected because Remote Login only allows the `com.apple.access_ssh` group (here `nestoManage`); `sshr` now stops and says so when the user is not in it.
  - Fixed: the key was rejected since A (keys only, `PasswordAuthentication no`) had no `authorized_keys`. `sshr` now adds the host's `~/.ssh/id_*.pub` to A's `authorized_keys` (600, like `ssh-copy-id` from the host), then, before the shell on the host, tests `ssh` back with keys only, unlocking a passphrase from the host's keychain, and prints whether it works.
  - `sshr` without a host, on the host it opened (`SSHR_BACK_PORT`/`SSHR_BACK_USER` exported there), or in any ssh session where port 2222 listens, opens the shell back on the Mac it came from.
