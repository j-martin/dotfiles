---
type: shell
---

- [x] Move `~/.setup` to `~/.config/shell`, keeping the two entrypoints but referencing shared functions. Reuse existing shared functions or adapt them. The bootstrap and setup should only have high-level logic.
  - The entrypoints are `~/.config/shell/setup/bootstrap` (its pre-checkout steps stay inline, nothing can be sourced yet) and `~/.config/shell/setup/setup`, which only lists the steps and runs one with `setup <function>`. The logic moved by topic: `functions/macos` (settings, apps, default apps), `_herdr_layout` to `functions/herdr`, `_agent_claude_permissions` to `functions/agents`, `jetbrains.sh` to `_jetbrains_link_external_tools` in `functions/jetbrains`, `sync.sh` and the gnupg and VS Code steps to `functions/home`. `sshd_config` is now `~/.config/ssh/sshd_config`. `~/.setup/bootstrap.sh` remains as a stub forwarding the old curl URL; README and AGENTS.md follow.
