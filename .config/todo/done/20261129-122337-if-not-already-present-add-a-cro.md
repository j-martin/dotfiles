---
type: nailgun
---

- [x] if not already present add a crontab like system. Some tasks may need to run interactively when I am present. If they were scheduled at 7AM and I unlock my computer at 8AM, it should prompt me to run it. There should also be a confirmation to run any job IF the I am working on something (the computer is not locked).
  - Added a `jobs` setting to `nailgun.yaml` (cron `schedule`, `at`/`days` or `every`; `command`, `interactive` Herdr tab or `action`; `confirm: when-busy|always|never`), `nailgun jobs [run <name>]` and Run Job… in the menu bar. Missed runs are asked about after unlocking.
