---
type: shell
---

keep track of models in a config file similar to mise. Could mise do that? If it is not listed, the models should be removed. As of 2026-12-06, I only want glm-ocr:latest and qwen4:latest

## Done

mise cannot do it well: `[bootstrap.packages]` only takes Ollama models through a custom Lua package plugin, and its `prune` never removes packages mise did not install itself, so the models already pulled would never go.

Instead, `~/.config/ollama/models.txt` lists the models (`glm-ocr:latest`, `qwen4:latest`), and `_agent_local_models` (run by setup) pulls the missing ones, then removes the unlisted ones once confirmed (`--yes` skips asking). It warns when `$LOCAL_MODEL`, `$LOCAL_AGENT_MODEL` or `$MEETINGS_REDACT_MODEL` is not listed. `LOCAL_MODEL` and `LOCAL_AGENT_MODEL` (`git sync`, `atmp`, `_meetings_redact`) are now `qwen4:latest`.

Not removed yet: `qwen3-coder:30b` and `gemma3:12b`, run `_agent_local_models` and answer `y`.

## Feedback

- [x] Use a YAML for the default models of tasks instead of env vars.
  `~/.config/ollama/models.yaml` replaces `models.txt`: `models` (kept by `_agent_local_models`) and `tasks` (`leak-check`, `agent`, `meetings-redact`), read with `_agent_model <task>` (`git sync` reads `tasks.leak-check` with `yq`). `LOCAL_MODEL`, `LOCAL_AGENT_MODEL` and `MEETINGS_REDACT_MODEL` are gone.
