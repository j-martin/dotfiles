---
type: herdr
---

- [x] should claude close children agents that are done?
  - Yes: an interactive `claude` never exits once done, so `--rm` never applied and the children stayed open. The Herdr section of `~/AGENTS.md` (also `~/.claude/CLAUDE.md`) now says to close a child (`hc kill` then `hc rm`) once its final report is read, unless it asked a question or the user is talking to it. Closed the four children of the earlier TODO run.
