---
type: shell
---




- [x] create a function/alias to reset accessibility. Looks at all applications (or maybe existing app with  permissions) and show a fuzzy finder to pick it

example: ! tccutil reset Accessibility com.grammarly.ProjectLlama
  - `axreset [app]` (`_macos_accessibility_reset`, `functions/macos`): without an app, picks one with fzf among the apps of `/Applications`, `~/Applications` and `/System/Applications`; also takes a name (`Nailgun`) or a bundle ID (`com.grammarly.ProjectLlama`). Runs `tccutil reset Accessibility <bundle-id>` then opens the Accessibility settings to grant it again. `axreset --all` resets every app after a confirmation. Tested with `tccutil`/`open` stubbed.
