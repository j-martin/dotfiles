---
type: nailgun
---

if not using the computer for 1 min, monitor the agents and show a gigantic alert overlay when an agent is waiting for me

## Done

`HerdrWaitingOverlay` (`.nailgun/Sources/Nailgun/Modules/Herdr/HerdrWaitingOverlay.swift`, started by the `herdrNotifications` module) checks every 5 s: once nothing was typed or clicked for `herdrWaitingAlertSeconds` (`nailgun.yaml`, default 60, 0 turns it off), it reads `hc ls --json` on a background queue and, when a live agent is `blocked` (needs you), shows a red screen-wide overlay over everything ("🤖 An agent needs you", then each agent with its space and tab), which lets clicks through and closes as soon as you type, click or move the mouse. It shows again after another idle minute while an agent still waits. The listing logic is `HerdrWaiting` (NailgunCore), with tests. Built and installed; not seen live yet: leave an agent asking a question and step away for a minute.
