# Floatix GNU/Linux - user bashrc (Floatix Lite friendly defaults)
# Sourced by interactive bash shells. User changes belong in ~/.bash_aliases.

# Do not source twice in one shell.
[ -n "${CLOVER_BASHRC_LOADED:-}" ] && return 0
CLOVER_BASHRC_LOADED=1

# Interactive shell only.
case $- in
    *i*) ;;
    *) return 0 ;;
esac

# History: big, shared between tabs, no duplicates.
HISTCONTROL=ignoreboth:erasedups
HISTSIZE=20000
HISTFILESIZE=40000
shopt -s histappend checkwinsize

# Colored ls and grep when available.
if command -v dircolors >/dev/null 2>&1 && [ -r "$HOME/.dircolors" ]; then
    eval "$(dircolors -b "$HOME/.dircolors")"
elif command -v dircolors >/dev/null 2>&1; then
    eval "$(dircolors -b)"
fi
alias ls='ls --color=auto'
alias ll='ls -alF'
alias la='ls -A'
alias l='ls -CF'
alias grep='grep --color=auto'
alias egrep='egrep --color=auto'
alias fgrep='fgrep --color=auto'
alias df='df -h'
alias free='free -h'
alias ip='ip -color=auto'
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
alias floatix-update='sudo /usr/local/bin/floatix-update'
alias floatix-store='yogurt-gui'
alias floatix-doctor='floatix-doctor'

# Friendly prompt: user@host, current directory and git branch.
__floatix_git_branch() {
    command -v git >/dev/null 2>&1 || return 0
    git symbolic-ref --short HEAD 2>/dev/null \
        || git rev-parse --short HEAD 2>/dev/null
}

if [ -n "${BASH_VERSION:-}" ]; then
    __floatix_prompt() {
        local rc=$?
        local branch
        branch="$(__floatix_git_branch)"
        local cdir='\[\033[1;34m\]'
        local cgit='\[\033[0;36m\]'
        local cok='\[\033[0;32m\]'
        local cerr='\[\033[0;31m\]'
        local reset='\[\033[0m\]'
        PS1='${cok}\u@\h${reset}:${cdir}\w${reset}'
        if [ -n "$branch" ]; then
            PS1="$PS1 ${cgit}($branch)${reset}"
        fi
        if [ "$rc" -ne 0 ]; then
            PS1="$PS1 ${cerr}[$rc]${reset}"
        fi
        PS1="$PS1\\$ "
    }
    PROMPT_COMMAND='__floatix_prompt'
fi

# Small daily helpers.
mkcd() {
    [ -n "$1" ] || { echo "usage: mkcd DIR" >&2; return 2; }
    mkdir -p -- "$1" && cd -- "$1" || return 1
}

extract() {
    [ -f "$1" ] || { echo "extract: file not found: $1" >&2; return 1; }
    case "$1" in
        *.tar.bz2|*.tbz2) tar xjf "$1" ;;
        *.tar.gz|*.tgz) tar xzf "$1" ;;
        *.tar.xz|*.txz) tar xJf "$1" ;;
        *.tar.zst|*.tzst) tar --zstd -xf "$1" ;;
        *.tar) tar xf "$1" ;;
        *.zip) unzip "$1" ;;
        *.7z) 7z x "$1" ;;
        *.rar) unrar x "$1" ;;
        *) echo "extract: unknown archive: $1" >&2; return 1 ;;
    esac
}

# Create parent directories when copying or moving.
cp() { command cp -i "$@"; }
mv() { command mv -i "$@"; }
rm() { command rm -I "$@"; }

# Readable manual pages when available.
export LESS='-R -F -X'
export LESSHISTFILE='-'

# Keep the XDG base directories clean.
export EDITOR="${EDITOR:-mousepad}"
export VISUAL="${VISUAL:-$EDITOR}"
export PAGER="${PAGER:-less}"

# Local user aliases.
if [ -f "$HOME/.bash_aliases" ]; then
    # shellcheck disable=SC1091
    . "$HOME/.bash_aliases"
fi

# Bash completion.
if ! shopt -oq posix; then
    if [ -r /usr/share/bash-completion/bash_completion ]; then
        # shellcheck disable=SC1091
        . /usr/share/bash-completion/bash_completion
    elif [ -r /etc/bash_completion ]; then
        # shellcheck disable=SC1091
        . /etc/bash_completion
    fi
fi
