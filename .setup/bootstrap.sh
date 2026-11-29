#!/usr/bin/env bash
# Moved to ~/.config/shell/setup/bootstrap: forwards the old curl URL there.
#
#   curl --fail --silent --show-error --location https://raw.githubusercontent.com/j-martin/dotfiles/main/.config/shell/setup/bootstrap | bash

set -o errexit
set -o pipefail

_main() {
  curl --fail --silent --show-error --location \
    'https://raw.githubusercontent.com/j-martin/dotfiles/main/.config/shell/setup/bootstrap' | bash
}

_main "$@"
