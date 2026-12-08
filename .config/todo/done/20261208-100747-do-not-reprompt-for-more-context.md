---
type: nailgun, reminders
---

Do not reprompt for more context if I already updated the first prompt. Actually remove the second prompt. And go directly to the list picker.

## Done

`reminders.add` no longer opens the "More context for the notes…" prompt: after the reminder prompt it goes straight to the list picker (or creates the reminder when there is a single list). The notes keep the selection and the window context. `ReminderPrompt.notes` lost its `extra` parameter and its test.
