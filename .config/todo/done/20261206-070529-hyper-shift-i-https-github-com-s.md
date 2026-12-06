---
type: nailgun, space
---

hyper+shift+i, https://github.com/smnatale/remark.nvim has the interesting idea to effectively buffer code review to the agent. I would like to have a way to store prompts in a file in the space and then load that into the agent. When entering a prompt I want to be asked if it should be: sent immediately (send key and enter), appended to the "live" prompt line or (this new feature), create a prompts.yaml file in the root of the space.

Once in a prompt group, continue appending the prompts until told to send the prompt to the agent. Allow to add more afterward, but every time only send the unsent ones.

In the hyper+shift+i menu, if there are unsent prompts, show the "submit buffered prompts" as the second option. If selected show the prompt that is about to be sent and highlight the pane/agent that is about to get the prompt. Allow to cancel.

""


Format:

- agentPid: 12345
  sessionName: "failover to use if the PID can't be found or is not an agent"
  prompts:
    - createdAt: "rfc3339 of when the prompt was added here"
      source: { } # metadata from the app that sent the prompt, contains the file, cursor position, etc. if known
      prompt: what was typed
      sentAt: "rfc3339 of when the prompt was sent to the agent, empty until sent"

## Done

- After picking an existing agent in hyper + shift + i, a picker asks how the prompt reaches it: **Paste into the prompt line** (as before), **Send now** (`hc send`, Enter), or **Add to the buffered prompts**. When the agent already has unsent prompts, adding to the buffer is the first, highlighted row, so a group keeps growing with ⏎.
- Buffered prompts go in `prompts.yaml` at the root of the agent's space: its `jm.space` label, else the space whose Herdr space shows it, else the space holding its folder, else `catchall`. Format as asked (`agentPid`, `sessionName`, `prompts` with `createdAt`, `source`, `prompt`, `sentAt` empty until sent). `agentPid` is the terminal's foreground pid (the agent), `sessionName` the terminal's `hc` name, else its address, used when the pid is gone. Writes go through `SpaceLock`, and an unreadable file is never overwritten.
- `prompt` holds the prompt as sent, with its `@file#line` reference or quoted selection; `source` holds the app, file, lines, title and URL when known.
- Each agent with unsent prompts gets a **Submit N buffered prompts to …** row, second in the menu. Picking it focuses the agent's pane in Herdr and shows the message about to be sent; ⏎ sends the unsent prompts as one message (joined by blank lines) and stamps them `sentAt`, escape cancels. Text typed before picking it is added to the buffer first.
- Code: `PromptBuffer` and `HerdrSpaceFinder.agentSpace` in `NailgunCore/Herdr` (tested in `PromptBufferTests`), `HerdrPromptBuffers` and the pickers in the Herdr module. Not tried by hand yet.
