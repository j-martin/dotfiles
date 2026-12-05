---
type: shell
---

create a function to rsync ollama models from another machine to the current one. use the home from the ssh remote user -> ~/.ollama/models/blobs/

## Done

`ollama-rsync <[user@]host>` (`_agent_local_models_rsync`, `.config/shell/functions/agents`) rsyncs `~/.ollama/models/blobs` of the remote user's home (skipping blobs already here, resumable with `--partial`), then the rest of `~/.ollama/models` (the manifests: without them Ollama does not see the blobs), then runs `ollama list`.
