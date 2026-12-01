---
type: shell
---

- [x] git-sync last error message should be very visible
  - `git sync` (`~/bin/git-sync`) now ends a failed run with a thick red `gum style` banner on its reason, so it is the
    last thing on screen below the long diffs: the uncommitted files, the WIP commits, the leak findings (or the
    gitleaks hit), a failed pull or leak check run, else the exit status of the command that failed.
