#!/usr/bin/env bash
# Slover GNU/Linux - build.sh
# Orquestrador do build da ISO baseada no Slackware Current:
#   01-fetch-slackware.sh  baixa e instala os pacotes .txz do Slackware Current
#   02-slackware-setup.sh  instala pacotes Slover/slapt-get e configura o rootfs
#   03-build-iso.sh        gera squashfs, initrd, GRUB e a ISO híbrida BIOS+UEFI
#
# Uso: sudo ./scripts/build.sh
# Variáveis: SLOVER_EDITION (desktop|lite|server|netinstall),
#   SLOVER_WORK=/tmp/slover-build, SLOVER_DIST=dist,
#   SLOVER_SQUASH_COMP=zstd|xz, SLOVER_ISO_NAME, SLOVER_MAX_ISO_MB.
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=scripts/edition.sh
. "$SCRIPT_DIR/edition.sh"
slover_load_edition "$REPO_ROOT" || exit 1

if [ -z "${SLOVER_WORK:-}" ]; then
    if [ "$SLOVER_EDITION" = "desktop" ]; then
        SLOVER_WORK="/tmp/slover-build"
    else
        SLOVER_WORK="/tmp/slover-build-$SLOVER_EDITION"
    fi
fi
export SLOVER_WORK
export SLOVER_DIST="${SLOVER_DIST:-$REPO_ROOT/dist}"
export SLOVER_MAX_ISO_MB="${SLOVER_MAX_ISO_MB:-3584}"
CHROOT_DIR="$SLOVER_WORK/chroot"
LOG_DIR="$SLOVER_WORK/logs"

log() { printf '\033[1;34m[slover]\033[0m %s\n' "$*"; }

if [ "$(id -u)" -ne 0 ]; then
    echo "ERRO: o build precisa de root (chroot, montagens e dono root)." >&2
    echo "Use: sudo env SLOVER_DIST=$SLOVER_DIST $0" >&2
    exit 1
fi

SAFE_UMOUNT() {
    local d tries
    for d in "$CHROOT_DIR/dev/pts" "$CHROOT_DIR/dev" "$CHROOT_DIR/proc" "$CHROOT_DIR/sys" "$CHROOT_DIR/run"; do
        tries=0
        while mountpoint -q "$d" 2>/dev/null && [ "$tries" -lt 3 ]; do
            umount "$d" 2>/dev/null || umount -l "$d" 2>/dev/null || true
            tries=$((tries + 1))
            sleep 0.3
        done
        if mountpoint -q "$d" 2>/dev/null; then
            printf '\033[1;33m[slover]\033[0m AVISO: não foi possível desmontar %s\n' "$d" >&2
        fi
    done
}

on_error() {
    local code=$?
    printf '\033[1;31m[slover] ERRO na linha %s (código %s). Desmontando...\033[0m\n' "${BASH_LINENO[0]:-?}" "$code" >&2
    SAFE_UMOUNT
    exit "$code"
}

trap SAFE_UMOUNT EXIT
trap SAFE_UMOUNT INT TERM
trap on_error ERR
SAFE_UMOUNT

mkdir -p "$SLOVER_WORK" "$LOG_DIR" "$SLOVER_DIST"

run_step() {
    local script="$1" name
    name="$(basename "$script" .sh)"
    log "=== $name ==="
    bash "$script" 2>&1 | tee "$LOG_DIR/$name.log"
}

log "Edição: $SLOVER_EDITION_NAME ($SLOVER_EDITION_KIND) · ISO: $SLOVER_ISO_NAME · base: Slackware Current"
T0=$(date +%s)
run_step "$SCRIPT_DIR/01-fetch-slackware.sh"
run_step "$SCRIPT_DIR/02-slackware-setup.sh"
SAFE_UMOUNT
run_step "$SCRIPT_DIR/03-build-iso.sh"
SAFE_UMOUNT
T1=$(date +%s)

ISO_FILE="$SLOVER_DIST/$SLOVER_ISO_NAME"
log "Build concluído em $((T1 - T0))s"
if [ -f "$ISO_FILE" ]; then
    log "ISO: $ISO_FILE ($(du -h "$ISO_FILE" | cut -f1))"
    log "Artefatos em $SLOVER_DIST:"
    ls -1 "$SLOVER_DIST" | sed 's/^/  - /'
fi
