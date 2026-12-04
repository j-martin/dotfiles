---
type: shell
---

create a function that go through ~/Documents/Work/Meetings using LOCAL_MODEL in ollama to remove any personal disclosure in the transcripts and notes. Mark them the section of those files as REDACTED

## Done

`meetings-redact` (`_meetings_redact` in `functions/agents`) sends each `.md` of `~/Documents/Work/Meetings` (or the given files), in about 6000 character chunks cut at blank lines, to Ollama's `$LOCAL_MODEL` (`gemma3:12b` by default), asking for the exact passages disclosing something personal (health, family, finances or compensation, religion, politics, sexuality, immigration, personal contact details, private struggles). It replaces only the passages found word for word and at least 20 characters long with `[REDACTED]`, so the model never rewrites the file, then adds `redacted: <date> <model>` to the frontmatter so the next run skips it (`--force` redoes it). `--dry-run` prints the passages without writing. Tested on a made-up meeting: it redacted the two personal lines and kept the work ones. Not run on the real meetings: it edits them in place.
