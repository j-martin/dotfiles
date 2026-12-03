---
type: shell
---

- [x] clipboard, look for common stuff like private keys, look for truncated new lines, etc
  - Done in Nailgun's clipboard history (as answered), with the secrets part of `20261203-083141-run-secret-check-if-a-secret-is.md`: instead of redacting, a copied text matching `ClipSecrets` (private keys, AWS, GitHub, Slack, Google, Stripe and LLM API keys, JWTs) is flagged and listed in the new Secrets tab, with an alert.
  - A terminal clip with hard-wrapped lines (`TerminalLog.unwrapped`: lines about as wide as the widest joined to the next, unless empty or a list item) gets a `⌘U pastes with its wrapped lines joined` option.
