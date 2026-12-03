---
type: mise
---

- [x] can mise remove brew or cask pacakges that I remove from the config?
  - Yes: `mise bootstrap packages prune` removes the formulae no config declares (or needs), even ones installed with `brew`. `--manager brew-cask` only removes casks mise installed and can prove unchanged. `state = "absent"` does not remove Homebrew packages.
  - Added `mise run packages:prune` in `~/mise.toml`: dry-runs the formulae and casks first, then runs both prunes, each asking for confirmation.
