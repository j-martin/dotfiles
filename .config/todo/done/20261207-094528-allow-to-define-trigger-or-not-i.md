---
type: nailgun, clipboard
---

allow to define trigger (or not) in quick save

## Done

The quick save (⌘S in the clipboard picker, `snippets.addFromSelection`) asks, after the description, an optional trigger: empty keeps the snippet only in the picker, a trigger with whitespace is refused, and a trigger other snippets already expand from shows a warning naming them (both are then shown in the menu). The check is `SnippetTriggerCheck` in `NailgunCore`, with tests.
