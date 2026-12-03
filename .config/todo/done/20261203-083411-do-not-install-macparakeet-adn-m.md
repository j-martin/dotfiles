---
type: mise
---

- [x] do not install macparakeet adn meetingbar on my work computer
  - Moved the `macparakeet` and `meetingbar` casks from `bootstrap.toml` to `bootstrap.personal.toml`, so only personal machines install them. `mise bootstrap packages apply` does not uninstall them where they already are.
