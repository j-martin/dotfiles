---
type: nailgun
---

- [x] Look at my Alfred config and list the features I use that could be implemented in Nailgun. I will most likely not want to implement much of it. I mostly just use it as an app switcher and to do math (calculator) and it copies the results to my clipboard. All the workflows there are not used.
  - Reviewed on 2026-11-28 (`~/Documents/Alfred.alfredpreferences`, this Mac's settings). Worth porting, both on the existing `Picker`:
    - App switcher (Alfred's cmd+space): a picker of the apps in `/Applications`, `/System/Applications` and `~/Applications`, including the browser web apps, ranked by fuzzy match and how often each is picked, Enter launching or focusing it with `AppSwitcher`. Small.
    - Calculator: when the picker's query is arithmetic (`+ - * / % ^`, parentheses, decimals), its first row shows the result and Enter copies it. `NSExpression` evaluates it natively. Small; could live in the app switcher picker like Alfred.
  - Not worth porting: the 5 workflows (Reminders for Alfred 3, Datetime Format Converter, Dash, Convert, 1Password), unused; web and file search; Alfred snippets, already in nailgun except 13 small ones, one being junk text (Nesto: `Support - Closing Ticket`, `Coscreen Meeting`, `pd`, `igdev`; Personal: `addr`; `Jira New Ticket`; `Python Header - uv`; `Craiglist - Tile`; Shell: `Docker Host Container`, `Ubuntu Setup - Network Tools`, `hbash` variants), which can be copied over if still wanted.
  - Differs: Alfred's clipboard history also keeps files and images; nailgun's keeps text only.
