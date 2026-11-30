---
type: shell
---

- [x] I want to move `~/.bin` into `~/bin`, but I am not sure where the `~/.bin/nailgun` source code should live. Make suggestions before doing that.
  - Picked `~/.nailgun` (`~/bin/nailgun` is the symlink to the app's binary): the source moved there, and `git-sync`, `kctl` and the `AGENTS.md` symlink to `~/bin`, where `.gitignore` tracks only them among the downloaded binaries. PATH, `mise.toml`, the docs and nailgun's default source path follow; the dead `ep` alias is gone.
