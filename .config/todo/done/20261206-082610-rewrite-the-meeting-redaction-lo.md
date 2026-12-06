---
type: obsidian
---

rewrite the meeting redaction logic in go or maybe obsidian TypeScript and still allow to call it from the shell. if that is not possible prompt me.

I would also like to be able to trigger the granola sync from the cli. Most likely trigger the sync, and then the redaction afterward.

## Done

- Rewrote the meeting redaction in Go as the `meetings` CLI (`~/.config/meetings`), replacing the bash and Perl of `_meetings_redact` in `~/.config/shell/functions/agents`. Go fit better than Obsidian TypeScript: it is plain file processing plus Ollama HTTP, testable on its own and callable without Obsidian running.
  - Same behavior: same sentence numbering, chunks, prompt, Ollama options, `[REDACTED]` merging, `redacted: <date> <model>` frontmatter mark, `--dry-run`, `--force` and colored diffs. Checked byte for byte against the old Perl on the 42 meeting files with a fixed set of sentences to redact.
  - The model is still the `meetings-redact` task of `~/.config/ollama/models.yaml` (`--model` overrides it).
- `meetings sync` (`meetings-sync`, `_meetings_sync`) triggers the Granola sync from the CLI: it runs the Granola Sync plugin's own `sync()` in the `Work` vault with the Obsidian CLI (`obsidian eval`), waits for it, then redacts the meetings (`--no-redact` only syncs). The plugin keeps the API key. It only shows its errors as Obsidian notices, so a failed sync is reported as 0 synced files.
- `_meetings_redact` and `_meetings_sync` are thin wrappers that rebuild `~/bin/meetings` when its sources changed (`mise run build` in `~/.config/meetings`). `~/mise.toml` runs its `fmt`, `lint` and `test`, and has `meetings:install` for a new machine.
