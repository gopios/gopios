set fish_greeting
set -x SHELL /usr/bin/fish

set -gx MANPAGER "sh -c 'col -bx | bat -l man -p'"
set -gx MANROFFOPT "-c"
if type -q ugrep
    alias grep 'ugrep --color=auto'
    alias egrep 'ugrep -E --color=auto'
    alias fgrep 'ugrep -F --color=auto'
end
alias tarnow 'tar -acf '
alias untar 'tar -zxvf '
if type -q eza
    alias ls 'eza -al --color=always --group-directories-first --icons'
end
alias .. 'cd ..'
alias ... 'cd ../..'
alias .... 'cd ../../..'

if status --is-interactive && type -q fastfetch
    fastfetch --config puti.jsonc
end
