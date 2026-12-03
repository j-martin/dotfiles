---
type: nailgun, clipboard
---

- [x] cmd+n should allow to edit the prompt before sending it. Also `atmp` should take a `SCRATCHPAD_DIR` as to where to start. If not set use tmp. The notes.md should therefore be `todo-<date-time>.md`
  - ⌘N runs `atmp --edit "<clip>"`: once the agent is picked, the clip shows in zsh's line editor (`vared`) in the Herdr tab, ⏎ starts the agent with the edited prompt, ctrl+c cancels, an empty prompt fails.
  - `atmp` works in `$SCRATCHPAD_DIR` when set (created if missing), else a new temp folder, and writes its notes to a new `todo-<YYYYmmdd-HHMMSS>.md` there instead of `notes.md`.
