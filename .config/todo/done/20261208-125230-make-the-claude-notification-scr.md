---
type: nailgun
synchronous: true
---

Make the Claude notification screen less annoying when I'm actually working or working on the computer.

## Done

The Herdr agent-waiting alert (`HerdrWaitingOverlay`) now picks how to show from the idle time (`HerdrWaiting.display`): while the user typed or moved the mouse in the last `herdrWaitingAlertSeconds` (now 30, was 60), a small red toast in the top right corner, once per waiting agent, not taking the focus nor the clicks, closed by moving the mouse (after a 1 s grace, so a toast shown while the mouse moves is still seen; typing keeps it); once idle that long, the screen-wide overlay as before, now closed instantly by any input through a global event monitor instead of the next 5 s check. Both close once no agent waits anymore.
