---
type: shell
---

- [x] the dotfile drift check is perpertually out of date

      > [warn] Dotfiles out of sync: 8 uncommitted (h status)
  - Each shell printed the summary the previous shell's background check had cached, so it lagged one shell behind, e.g. still warning about changes committed since. The local part (behind and ahead of the last fetched upstream, uncommitted changes) is now computed when the shell starts (`_home_sync_summary`, about 20 ms); only the fetch stays in the background, at most hourly, its failure cached for the next shells.
