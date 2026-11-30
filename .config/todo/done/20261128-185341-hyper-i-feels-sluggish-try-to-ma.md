---
type: nailgun, herdr
---

- [x] hyper+i feels sluggish. Try to make it faster. Are we doing silly things? Does caching make sense? Can we add an alert message once it is triggered, like `Querying agents…`?
  - Each `herdr-app`/`hc` call takes 5–8 ms, but it ran up to 11 of them one after another, about 75 ms with 7 agents: the layout twice, the status, the sub-agents, then each agent's creation time while Herdr is frontmost. Now the layout, status and sub-agents are read once and in parallel, creation times are cached (they never change), about 20 ms in all. The pane is focused before Herdr is activated, so the old pane no longer flashes first, and "Querying agents…" shows for a second.
