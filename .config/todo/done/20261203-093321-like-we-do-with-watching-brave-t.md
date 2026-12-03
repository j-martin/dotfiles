---
type: nailgun, clipboard
---

like we do with watching brave to get PR urls, when on https://groups.google.com/ store the URL as emails: https://groups.google.com/a/<domain>/g/<email-account>

## Done

- Like the GitHub pages visited in Brave, a visited Google Groups page adds the address of its group to the clipboard history, below the latest entry, as an email clip (kept forever): `<group>@<domain>` for `https://groups.google.com/a/<domain>/g/<group>/...`, `<group>@googlegroups.com` for `https://groups.google.com/g/<group>/...` (`GoogleGroups.email(fromURL:)`). Other Groups pages are not recorded. Unit tested, not tried in Brave.
