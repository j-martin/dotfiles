---
type: herdr
---

jm-tidy close idle shell older than N hours (second picker) 0, fibonacci < 24h

## Done

- "Close idle shells" now first asks how long they must have been idle: any idle shell, or 1, 2, 3, 5, 8, 13 or 21 hours (`IDLE_HOURS`), each with how many shells qualify. The idle time is the one of the shell's terminal device, no key typed nor output (`IDLE_SCRIPT` on its machine with the pid from `hc get`, `parseIdle`, `shellsIdleFor`); a shell whose time cannot be read is only offered for "any". Esc goes back. Unit tested and `herdr-app check` passes; a live shell read 68h idle; not tried in the app UI.
