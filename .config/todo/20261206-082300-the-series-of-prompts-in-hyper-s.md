---
type: nailgun, hotkeys
synchronous: true
---

the series of prompts in hyper+shift+i do not make sense. If I typed somethign in the first prompt, it should appear as the default text in the second one. The second prompt should be combined with the thirst one.

## Progress

Committed, to tweak later:

- The first picker picks only, typing filters: agents grouped by space like `tree`, a space row picking its first agent, an agent's buffered prompts nested under it ("Append to its N buffered prompts", then "Submit its N buffered prompts"), orphaned buffers, then "New <agent> agent". Skipped when only "New agent" applies.
- The second picker takes the prompt, prefilled with the `@file#line`, the attachment said above the rows: Send now / Paste / Add to the buffered prompts for an agent (only the last when appending); for a new agent, where it starts: its default place (catchall for a repo in no space), a new space (title asked, prefilled from the prompt), or an existing space (picked; the repo added as a symlink).
