#!/usr/bin/env bash
# Slover GNU/Linux - slover-common.sh (shared helpers for bash tools)
SLOVER_LOG_DIR="${SLOVER_LOG_DIR:-/var/log/slover}"

slover_log_dir() {
    mkdir -p "$SLOVER_LOG_DIR" 2>/dev/null || true
}

slover_log() {
    local tool="${1:-slover}"; shift || true
    slover_log_dir
    printf '%s %s\n' "$(date -Is 2>/dev/null || date)" "$*" >>"$SLOVER_LOG_DIR/${tool}.log" 2>/dev/null || true
}

slover_current_init() {
    if [ -r /proc/1/comm ]; then
        tr -d '[:space:]' </proc/1/comm
    else
        echo unknown
    fi
}

slover_is_runit() {
    local comm
    comm="$(slover_current_init)"
    case "$comm" in
        runit|runit-init) return 0 ;;
    esac
    [ -e /run/runit ] && return 0
    return 1
}

slover_active_init() {
    if slover_is_runit; then echo runit; else echo sysvinit; fi
}

slover_is_root() {
    [ "$(id -u)" -eq 0 ]
}

slover_has_flag() {
    local flag="$1"; shift
    for a in "$@"; do
        [ "$a" = "$flag" ] && return 0
    done
    return 1
}