---
type: shell
---

- [x] `hto`: alias it to `hot` as well. Allow adding new types (an option at the end), also added to the frontmatter.
  - `hot` is an alias too. The type picker ends with `new type…`, which asks the type and its section header (`# <Type>` prefilled), adds them to the file's `types` frontmatter with `yq`, then adds the task under that header. The prompts share `__home_prompt` (`gum input`, else `read`).
