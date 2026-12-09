---
type: nailgun, space/herdr
synchronous: true
---

I want a workflow where I can pass a Slack message (or something else) and have Claude create a matching ticket, then create the new space, do the work, and when ready post an update in the thread and assign the PR reviewers to be the people on the thread. The initial agent should run from ~/src/spaces

We want 2 phases.

1. The initial investigation that creates the ticket, then the creation of the actual n space create.
2. At that point, the initial Claude session should write what needs to be done in the new space and exit and switch to the new space that has been created in function of the ticket.

This kind of task will involve updating or changing the agents.md file that we create in the space.

## Done

- Phase 1: `space from <slack url | url | text>` (alias `f`, shell `msf`, Spaces menu Start Work From…; first named `intake`) opens a tab named `from` in the `catchall` Herdr space, in `~/src/spaces`, running Claude (`_agent_run claude`, no picker nor prompt editing) on a brief rendered by `SpaceFromRequest.brief` with the input verbatim: read the input (Slack thread through the Slack MCP, the user's latest message weighing most), propose the repos and wait, draft a PLT ticket after the `jc` skill and wait for OK, `space create <ticket> --repo … --origin <url> --no-show`, write `## Handoff` in the space's `NOTES.md`, then `space handoff <space> --close-caller`. `--dry-run` prints the brief.
- `space handoff [space] [--close-caller] [--dry-run]` (alias `ho`, Spaces menu Hand Off to an Agent) opens a tab in the space's Herdr space running Claude at its root (`__space_agent_start claude here`) on "Read the Handoff in NOTES.md and do the work, following AGENTS.md", focuses it, and with `--close-caller` ends `$HC_TERMINAL_ID` through `HcSocket`. Fails fast outside Herdr.
- Phase 2: `space.yaml` `origin`; `space create --origin <url>` sets it and adds it as a context noted `origin thread`; the generated `AGENTS.md` gets an `## Origin` section: the Handoff is the brief, and once the PR is ready, draft the thread update (bot first line) and request the thread's participants as reviewers (Slack profile email -> name -> GitHub login via the coworker snippets), each only after the user's OK; no ticket comment.
