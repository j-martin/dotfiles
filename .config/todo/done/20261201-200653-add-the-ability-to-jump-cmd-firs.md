---
type: nailgun, clipboard
---

- [x] add the ability to jump cmd+<first letter of the group> (e.g. cmd+j for Jira) . That should also work for snippets.
  - In every picker with tabs (clipboard, snippets), ⌃ and a letter jumps to the next tab starting with it, cycling through them on repeat, e.g. ⌃J for Jira, ⌃G through GCP… then GitHub… (`PickerTabs.jump`). ⌃ instead of ⌘, as chosen, since ⌘M/T/L/O/G/C/S already act on the row. ⌃N and ⌃P keep moving between rows; a letter no tab starts with goes to the search field as before (e.g. ⌃A, ⌃E, unless a tab starts with it). Not checked live: screenshots and Accessibility reads of the picker failed from the terminal.
