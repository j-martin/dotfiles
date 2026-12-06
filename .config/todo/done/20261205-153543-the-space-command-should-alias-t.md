---
type: nailgun, space
---

the space command should alias to s

## Done

`s` is an alias of the `space` subcommand in both binaries: `n s list` is `nailgun space list`, `minigun s list` is `minigun space list` (`Sources/Nailgun/main.swift`, `Sources/Minigun/main.swift`). The `nailgun` usage and the `Spaces` section of `~/AGENTS.md` mention it. The shell `s` function (ssh + tmux) is untouched.
