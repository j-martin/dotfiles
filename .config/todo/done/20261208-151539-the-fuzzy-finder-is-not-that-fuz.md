---
type: nailgun, snippets
---

The fuzzy finder is not that fuzzy and cares about case. Can we make sure we use the updated fuzzy finder logic everywhere? Not just in snippets, or clipboard, or space support. Update the AGENTS.md as well.

## Done

Every picker and query filter in `~/.nailgun` already went through the shared fzf matcher (`FuzzyQuery`/`FuzzyMatcher` in `MinigunCore/Matching`), except `space transition`'s filter and the logs window's search: both now use it too. The case problem was fzf's smart case (an uppercase letter made a term case-sensitive, e.g. `Jira` missed `jira-ticket`): `FuzzyQuery` now always ignores case, in its fuzzy, exact, prefix, suffix and typo matching, so every picker (snippets, clipboard, spaces, launcher, window switcher, terminal `Prompter` pickers, Herdr, ...) is case-insensitive. Tests cover uppercase and mixed-case queries for each kind of term, the typo pass, the logs filter and the transition filter. `~/.config/AGENTS.md` (Nailgun) now says all query matching goes through the shared matcher.
