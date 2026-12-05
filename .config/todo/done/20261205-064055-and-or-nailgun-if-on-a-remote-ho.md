---
type: herdr
---

and/or nailgun, if on a remote host and I cmd+click on a what should be a file, use emacs tramp mode (ignore file format -> app mapping) to open the file on the current machine, not the remote. Herdr, should know the SSH config required by Emacs. It is possible I may have to configure ~/.ssh/config

## Done

Herdr's `jm-open-file` mod now handles cmd-clicks on file paths in terminals on other machines (`hc machine`) instead of passing them to Herdr, which has no opener for them (`.config/herdr-app/mods/jm-open-file/link.js`, `paths.js`):

- The machine's ssh target comes from `hc machine ls --json` (`target`: `vps`, `user@host`, `user@host:2222` or a `Host` of `~/.ssh/config`). A machine added with `--via` (a command, not ssh) gets a warning toast: Tramp can't reach it.
- The path is looked up on that machine with the same `resolve` as local clicks, run there through Herdr's `exec({ on: machine })`: against the remote terminal's cwd, its git root, then the remote `$HOME`, with the line/column parsing of `candidates` (`file://host/path` OSC 8 links included).
- It opens in the local Emacs with `nailgun open --editor emacs /ssh:user@host#port:/abs/path [line] [col]`, skipping the file type to app mapping. `nailgun open` already keeps a Tramp path intact and starts Emacs when it isn't running.
- Node tests in `paths.test.js` cover `sshTarget`, `trampPath` (alias, user and port, IPv6) and `openRemote`.

`~/.ssh/config`: nothing is needed for a `user@host[:port]` target. Emacs's Tramp runs the system `ssh`, so a target that is a `Host` alias needs that entry, the same one `hc machine add` used. Tramp already shares connections with its own `ControlMaster`, so adding one is optional. A machine that asks a password asks it in Emacs's minibuffer. Key-based login is smoother.

To try it: `hc machine add <host>`, open a space on it, then cmd-click a path in one of its terminals, e.g. the output of `ls`, `grep -n`, or `git status`.

Not done: cmd-o, and the nailgun fallback for bare filenames (which goes through cmd-o), still resolve paths locally in a remote terminal.
