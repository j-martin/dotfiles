---
type: nailgun, clipboard
---

- [x] if a URL or can be expanded to an url (e.g. Jira ticket), cmd+o should open in the default browser
  - In the clipboard picker, ⌘O on a clip with a web page opens it in the default browser: its Jira issue (a bare key like `PLT-123` included), its text when it is only an `http(s)` URL (pull requests, pages), else its commit on GitHub (`ClipboardEntry.webURL`). Images and files still open as before. Such rows show "⌘O opens in the browser".
