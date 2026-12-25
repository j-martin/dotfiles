# Path to your oh-my-zsh configuration.
#
[[ $TERM == "dumb" ]] && unsetopt zle && PS1='$ ' && return
ZSH=$HOME/.oh-my-zsh

# Set name of the theme to load.
# Look in ~/.oh-my-zsh/themes/
# Optionally, if you set this to "random", it'll load a random theme each
# time that oh-my-zsh is loaded.
ZSH_THEME="robbyrussell"
ZSH_CUSTOM="$HOME/.config/zsh/oh-my-zsh-custom"
ZSH_DISABLE_COMPFIX=true

# Example aliases
# alias zshconfig="mate ~/.zshrc"
# alias ohmyzsh="mate ~/.oh-my-zsh"

# Set to this to use case-sensitive completion
# CASE_SENSITIVE="true"

# Uncomment this to disable bi-weekly auto-update checks
# DISABLE_AUTO_UPDATE="true"

# Uncomment to change how often before auto-updates occur? (in days)
# export UPDATE_ZSH_DAYS=13

# Uncomment following line if you want to disable colors in ls
# DISABLE_LS_COLORS="true"

# Uncomment following line if you want to disable autosetting terminal title.
# DISABLE_AUTO_TITLE="true"

# Uncomment following line if you want to disable command autocorrection
# DISABLE_CORRECTION="true"

# Uncomment following line if you want red dots to be displayed while waiting for completion
# COMPLETION_WAITING_DOTS="true"

# Uncomment following line if you want to disable marking untracked files under
# VCS as dirty. This makes repository status check for large repositories much,
# much faster.
# DISABLE_UNTRACKED_FILES_DIRTY="true"

# Uncomment following line if you want to  shown in the command execution time stamp
# in the history command output. The optional three formats: "mm/dd/yyyy"|"dd.mm.yyyy"|
# yyyy-mm-dd
# HIST_STAMPS="mm/dd/yyyy"

# Which plugins would you like to load? (plugins can be found in ~/.oh-my-zsh/plugins/*)
# Custom plugins may be added to ~/.oh-my-zsh/custom/plugins/
# Example format: plugins=(rails git textmate ruby lighthouse)

# Select mise config env (conf.d/*.<env>.toml) by machine; must precede activate.
# nailgun caches it from its machineEnv setting; the hostname rule covers a machine without it yet.
if [[ -z $MISE_ENV ]]; then
  if [[ -r ~/.local/share/machine/env ]]; then
    export MISE_ENV="$(<~/.local/share/machine/env)"
  else
    case ${HOST%%.*} in
      nesto*) export MISE_ENV=work ;;
      *) export MISE_ENV=personal ;;
    esac
  fi
fi

if [[ -x /opt/homebrew/bin/brew ]]; then
  export HOMEBREW_PREFIX=/opt/homebrew
  export HOMEBREW_CELLAR=/opt/homebrew/Cellar
  export HOMEBREW_REPOSITORY=/opt/homebrew
  for brew_dir in /opt/homebrew/sbin /opt/homebrew/bin; do
    if [[ ":${PATH}:" != *":${brew_dir}:"* ]]; then
      path=("${brew_dir}" $path)
    fi
  done
  unset brew_dir
  fpath=(/opt/homebrew/share/zsh/site-functions $fpath)
  if [[ -n ${MANPATH-} ]]; then
    export MANPATH=":${MANPATH#:}"
  fi
  export INFOPATH="/opt/homebrew/share/info:${INFOPATH:-}"
fi
source <("$HOME/.local/bin/mise" activate zsh)

plugins=(
  common-aliases
  # dircycle
  # dirhistory
  docker
  # gradle
  git
  # gitfast
  # github
  # kubectl
  # man
  # fd
  # fzf
  # node
  macos
  # terraform
  # vault
  zsh-autosuggestions
  zoxide
)

source "$ZSH/oh-my-zsh.sh"

# Fixes for zsh-autosuggestions slow paste
export ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=5
unset zle_bracketed_paste

setopt EXTENDED_HISTORY
setopt HIST_EXPIRE_DUPS_FIRST
setopt HIST_IGNORE_DUPS
setopt HIST_IGNORE_ALL_DUPS
setopt HIST_IGNORE_SPACE
setopt HIST_FIND_NO_DUPS
setopt HIST_SAVE_NO_DUPS

export HISTFILESIZE=1000000
export HISTSIZE=1000000
export HISTCONTROL=ignoreboth
export HISTIGNORE='ls:bg:fg:history'
export DISABLE_UPDATE_PROMPT=true

# User configuration, the key bindings in ~/.config/shell/keybindings.
source "$HOME/.config/shell/base"
