---
type: nailgun, hotkeys, reminders
---

allow all kinds of typos for tomorrow when scheduling stuff for tomorrow.

## Done

The reminders' date parser (`NlpDate`, used by hyper reminders) takes "tomorrow" in any case, its shorthands (`tmr`, `tmrw`, `tmw`, `tom`, `tomo`, `2moro`, `2morrow`, …) and its typos: any word of 5 letters or more starting with "t" within 2 edits of it, a swap of two letters counting as one (`tommorow`, `tomorow`, `tomrorow`, `tomorrwo`, …), while `tomatoes`, `tonight`, `tools` keep their meaning.
