---
type: nailgun
---

- [x] Replace the `Editor` macOS app that was previously created to override the default app for files.
  - Nailgun.app is now the default app for text and extensionless files and opens them with `~/.bin/editor --finder`; `~/.setup/setup.sh` no longer builds `Editor.app`.
