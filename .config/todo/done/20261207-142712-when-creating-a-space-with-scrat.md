---
type: nailgun, space/herdr
---

When creating a space with scratch and notes, make sure to put in the AGENTS.md that the output is the NOTES.md. So as I interact with the agent, it should update the NOTES.md.

## Done

The generated space `AGENTS.md` (`SpaceAgentsFile.notesLines`) tells the agent of a scratch space, or of any space with a `NOTES.md`, that `NOTES.md` is the space's output: read it first (create it when missing), keep it up to date as the user talks with it (asks, findings, decisions, answers, open questions, next steps), edited in place so it stands alone. Other spaces keep the old notes rule. Existing spaces get it on their next sync (`sync --all` every 30 minutes).
