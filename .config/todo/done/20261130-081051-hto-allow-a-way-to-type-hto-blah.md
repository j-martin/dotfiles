---
type: shell
---

- [x] hto, allow a way to type `hto <blah> <blah>` (all args are words in a sentence) and prompt the section afterward.
  - It already took the words as the task, then asked the file and section, but zsh stopped at a `?` or `*` (`no matches found`): `hto` and `hot` now run with `noglob` in zsh. Quotes and apostrophes still need escaping, e.g. `don\'t`.
