---
type: nailgun, space
---

prompts.yaml we need a mechanism to highlight orphaned prompts (e.g. we have unsent prompts, but there are no more agents running). We should add a `cwd` of the agents. Let's have a structure object in prompts.yaml

agent: {pid, cwd, name (e.g. claude), session}

## Done

- Each group of `prompts.yaml` now records its agent as `agent: {pid, cwd, name, session}`: `name` is its program (`claude-code`), `session` its terminal's `hc` name, else its address. They are refreshed each time a prompt is added. Files with the earlier `agentPid`/`sessionName` keys are still read, and rewritten in the new form.
- Orphaned prompts (unsent, their agent matching no live agent by pid or session) show in hyper + shift + i as `⚠ N orphaned buffered prompts, <name> <session> is gone`, after the Submit rows, with their folder and prompts. Picking one offers to start a new agent (the `herdr.newAgent` one) in that folder, in the buffer's space, with them as its first message (then stamped sent), or to delete them.
- Core: `PromptBuffer.Agent`, `orphans(live:)`, `discardUnsent(group:)`, tested in `PromptBufferTests`. Not tried by hand.
