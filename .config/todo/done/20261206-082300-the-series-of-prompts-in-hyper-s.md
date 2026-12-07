---
type: nailgun, hotkeys
synchronous: true
---

the series of prompts in hyper+shift+i do not make sense. If I typed somethign in the first prompt, it should appear as the default text in the second one. The second prompt should be combined with the thirst one.

## Progress

Committed, to tweak later:

- The first picker picks only, typing filters: agents grouped by space like `tree`, a space row picking its first agent, an agent's buffered prompts nested under it ("Append to its N buffered prompts", then "Submit its N buffered prompts"), orphaned buffers, then "New <agent> agent". Skipped when only "New agent" applies.
- The second picker takes the prompt, prefilled with the `@file#line`, the attachment said above the rows: Send now / Paste / Add to the buffered prompts for an agent (only the last when appending); for a new agent, where it starts: its default place (catchall for a repo in no space), a new space (title asked, prefilled from the prompt), or an existing space (picked; the repo added as a symlink).

Then, still to tweak:

- The first picker lists spaces and agents only, the last one picked and its space first; an agent with buffered prompts shows 📥 and their count. Filtering keeps a match's space above it as context and highlights the match, the tree lines redrawn for the visible rows.
- The buffer moved to the second picker: Append to buffer, Paste buffer, Send buffer (the buffered prompts, then the typed one, as one message), then Paste and Send now. No third picker.
- Both pickers show the prompt to send in an overlay beside them, updated as you type.
- "Herdr: loading the agents…" shows until the first picker does; loading went from ~570 ms to ~12 ms (one `terminal.list` over Herdr core's socket instead of `hc get` per terminal, its own queue, the ⌘C copy waited for 10 ms at a time).

## Done

hyper+Shift+I is two pickers. The first picks the agent: spaces and agents as a tree drawn with lines, the last one picked first, 📥 and a count on an agent holding buffered prompts, filtering keeping a match's space above it. The second takes the prompt, prefilled with the `@file#line`: Append to buffer, Paste buffer, Send buffer, Paste, Send now for an agent; where it starts for a new agent (its default place, a new space or an existing one). Both show the prompt to send beside them. It opens in ~12 ms, with "Herdr: loading the agents…" until then (`3e63e963`, `527f69f6`).
