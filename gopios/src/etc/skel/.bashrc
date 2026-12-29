#
# ~/.bashrc
#

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

# Load ble.sh early (attached at end of .bashrc) for Fish-style autosuggestions & syntax highlighting
if [[ -f /usr/share/blesh/ble.sh ]]; then
    source -- /usr/share/blesh/ble.sh --attach=none
elif [[ -f "$HOME/.local/share/blesh/ble.sh" ]]; then
    source -- "$HOME/.local/share/blesh/ble.sh" --attach=none
fi

export SHELL=/usr/bin/bash

# Prompt (Starship — Garuda-style colored powerline with full path and cursor on next line)
if command -v starship >/dev/null 2>&1; then
    eval "$(starship init bash)"
else
    PS1='\[\e[1;35m\]\u@\h\[\e[0m\]:\[\e[1;36m\]\w\[\e[0m\]\n\[\e[1;32m\]❯\[\e[0m\] '
fi

# History & shell ergonomics (fish-like feel)
shopt -s histappend checkwinsize cdspell
HISTCONTROL=ignoreboth:erasedups
HISTSIZE=10000
HISTFILESIZE=20000

# Colored man pages via bat
if command -v bat >/dev/null 2>&1; then
    export MANPAGER="sh -c 'col -bx | bat -l man -p'"
    export MANROFFOPT="-c"
fi

# Aliases (matching Fish config perks)
if command -v ugrep >/dev/null 2>&1; then
    alias grep='ugrep --color=auto'
    alias egrep='ugrep -E --color=auto'
    alias fgrep='ugrep -F --color=auto'
else
    alias grep='grep --color=auto'
fi

alias tarnow='tar -acf '
alias untar='tar -zxvf '

if command -v eza >/dev/null 2>&1; then
    alias ls='eza -al --color=always --group-directories-first --icons'
else
    alias ls='ls --color=auto'
fi

alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'

# Interactive startup banner
if command -v fastfetch >/dev/null 2>&1; then
    fastfetch --config puti.jsonc
fi

# Attach ble.sh after prompt, aliases, and startup banner are ready
[[ ! ${BLE_VERSION-} ]] || ble-attach
