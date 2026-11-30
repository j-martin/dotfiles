---
type: nailgun
---

- [x] Go through all ported code and make sure it is as efficient as possible.
  - Measured on 2026-11-28 with the real config: idle, the daemon uses 0.4% of one core (0.12 CPU seconds per 30 s) and 76 MB. The timers either poll slowly or only run briefly after a hotkey, e.g. Slack's 50 ms modifier check stops within 3 s.
  - [x] The snippet expander logic in particular. Should we use a trie?
    - No: matching a keystroke against all 1,592 snippets takes about 8 µs in the release build, about 0.01% of a core at typing speed. If the library grows a lot, index the triggers by their last character before reaching for a trie.
