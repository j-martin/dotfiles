---
type: nailgun, clipboard
---

- [x] have a way to markdown paste terminal log and replace the prompt part with and use triple backtick
  - In the clipboard picker, ⌘M on a text copied from a terminal app (Herdr, Terminal, iTerm2, Ghostty, kitty, WezTerm,
    Alacritty) pastes it in a ```console block (`TerminalLog`): each prompt (robbyrussell's `➜  folder git:(main) ✗ `,
    bash's `user@host:folder$ `, `… ❯ `) becomes `$ `, trailing spaces and the blank or bare prompt lines at its ends are
    dropped, and the fence outgrows the backticks of the text. Its row shows `⌘M pastes as a console block`, and its
    preview the result.
