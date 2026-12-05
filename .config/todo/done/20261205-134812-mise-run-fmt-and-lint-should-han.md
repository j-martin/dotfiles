---
type: mise
---

mise run fmt and lint should handle herdr config


## Done

- `mise run fmt` / `fmt:check` run prettier 3.10.2 (pinned with `mise x`, so no global tool) at width 120 (`~/.config/herdr-app/.prettierrc.json`) on the tracked mods' `.js`/`.json` and `keys.json`. `layouts/*.json` stay out, since Herdr writes them itself (and `jm-main.json` has a git clean filter).
- `mise run lint` runs `herdr-app check` on every tracked mod, 4 at a time, printing only failures; it is skipped where `herdr-app` is missing (a Linux box).
- `mise run check` also runs the mods' `node --test` suites.
- The mods were reformatted once (39 files) in their own commit; all 17 pass `herdr-app check` and the 89 tests pass.
