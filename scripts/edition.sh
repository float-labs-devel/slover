#!/usr/bin/env bash
# Slover GNU/Linux - edition.sh
# Loads config/editions/<edition>.env (desktop, lite, server, netinstall).
# Exports: SLOVER_EDITION, SLOVER_EDITION_NAME, SLOVER_EDITION_KIND,
# SLOVER_ISO_NAME, SLOVER_SERIES, SLOVER_SKIP, SLOVER_EXTRA_PKGS,
# SLOVER_DESKTOP_ENV, SLOVER_DESKTOP, SLOVER_SERVER, SLOVER_MAX_ISO_MB.

slover_load_edition() {
    local root="$1"
    local ed="${SLOVER_EDITION:-desktop}"
    local env_file
    case "$ed" in
        desktop|lite|server|netinstall) ;;
        *) echo "ERRO: edição desconhecida: $ed (use desktop, lite, server ou netinstall)." >&2; return 1 ;;
    esac
    env_file="$root/config/editions/$ed.env"
    if [ ! -f "$env_file" ]; then
        echo "ERRO: arquivo de edição ausente: $env_file" >&2
        return 1
    fi
    # shellcheck disable=SC1090
    set -a
    . "$env_file"
    set +a
    export SLOVER_EDITION SLOVER_EDITION_NAME SLOVER_EDITION_KIND SLOVER_ISO_NAME
    export SLOVER_SERIES SLOVER_SKIP SLOVER_EXTRA_PKGS
    export SLOVER_DESKTOP_ENV SLOVER_DESKTOP SLOVER_SERVER SLOVER_MAX_ISO_MB SLOVER_CALAMARES
    return 0
}
