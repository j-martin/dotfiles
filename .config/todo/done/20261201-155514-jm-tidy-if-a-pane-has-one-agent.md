---
type: herdr
---

- [x] jm-tidy if a pane has one agent and one idle zsh session, leave it alone (do not offer to close it)
  - "Close idle shells" (`idleShells` in `move.js`) leaves out a shell whose tab holds only it and one agent (`program.agent`), e.g. the shell `hrun` splits below an agent. Tested in `move.test.js`.
