---
type: shell
---

claude should not stop when I press escape

## Done

`.claude/keybindings.json` unbinds `escape` from `chat:cancel` in the `Chat` context, so Escape no longer stops Claude; `ctrl+c` (`app:interrupt`) still does. Escape still closes menus, dialogs and autocomplete (other contexts). Applies to new Claude Code sessions.
