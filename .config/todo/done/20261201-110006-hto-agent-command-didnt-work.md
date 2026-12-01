---
type: shell
---

- [x] hto agent command didnt work, the agent didn't start. Most likley becuase `da` doesn't take args.
  - `da` defaults to Copilot, which has no positional prompt (it is read as a subcommand), so `da "do: …"` could not start. `_agent_run` now passes a first argument not starting with `-` to Copilot as `--interactive <prompt>`.
  - `hto`'s offer now starts `da` (`_agent_home`) on the task instead of a plain `claude`, so it gets the dotfiles dirs and the chosen agent, in a new Herdr tab when in Herdr. Checked with fake `copilot` and `claude` executables.
