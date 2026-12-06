---
type: shell
---

bootstrap, switch ssh key generation to ssh-keygen -t ecdsa -b 521

## Done

`bootstrap` now generates the GitHub key with `ssh-keygen -t ecdsa -b 521`, and the `ssh` functions' error hint suggests the same. Existing keys are left as they are.
