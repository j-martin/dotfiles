---
type: nailgun, clipboard
synchronous: true
---

- [x] option to start a new scratch agent from the clipboard
  - ⌘N in the clipboard picker (on any text clip) runs `atmp "<clip>"` in a new Herdr space from `~`: it asks Local, Claude or Copilot, makes the temp folder with `notes.md`, and starts the agent with the clip as its prompt.
  - `ScratchAgent.argv` passes the clip as an argument, never parsed as shell; `_agent_run` skips opening another Herdr tab when `__AGENT_RUN_HERE` is set.
  - The shortcuts overlay shows "⌘N starts a scratch agent".
