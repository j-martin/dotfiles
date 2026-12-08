---
type: nailgun, space/herdr
---

We should be inferring the name from the Jira ticket itself. This should be done even after the fact, for example, on the sync or when we ask for a rename.

## Done

`space create <ticket>` already named the space `<ticket>-<title>` from the ticket's title. Now after the fact too: `SpaceRename.inferred(for:)` gives `<ticket>-<title>` for a task space whose ticket's title is known. `space rename` (`msn`) offers it for any such space, even one with another name. `space sync` offers it (as before for a space named only after its ticket) also for a space named after no ticket, e.g. made before `task add` gave it one; a space named after its ticket and more keeps its name, so sync does not nag about a chosen name. `rename --all` follows what sync offers.
