---
type: shell
---

- [x] git-sync, prompt to run or skip individual llm leak test.
      4 options:
      - $MODEL + $AGENT
      - $AGENT
      - $MODEL
      - Skip

      Also unless I am mistaken the last prompt "Save" makes no sense since the file is already saved.
  - `git sync` still runs gitleaks, then asks with `gum choose` which LLM leak checks to run: `<local model> + <$AGENT (model)>` (the agent only when the local model found nothing, as before), the `$AGENT`, the local model, or Skip.
  - `hto`'s last prompt was indeed misleading, the file being written before it: it now offers Done, Start the agent on it, Edit or Delete.
