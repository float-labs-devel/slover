#!/bin/sh
# Slover GNU/Linux - calamares-boot.sh
# Módulo do Calamares (shellprocess, roda no live como root):
# gera o initrd com mkinitrd do Slackware (fallback: dracut) e instala o
# GRUB no destino (UEFI ou BIOS), com grub.cfg apontando para o kernel e initrd.
set -eu

ROOT="${SLOVER_TARGET:-/target}"
log() { printf '[slover-calamares] %s\n' "$*"; }

[ -d "$ROOT" ] || { log "destino $ROOT não encontrado"; exit 0; }

KVER="$(ls -1 "$ROOT/lib/modules" 2>/dev/null | sort -V | tail -1 || true)"
[ -n "$KVER" ] || { log "nenhum módulo de kernel em $ROOT/lib/modules"; exit 0; }
log "kernel do destino: $KVER"

# Dispositivo e UUID da raiz montada em /target
ROOTDEV="$(findmnt -n -o SOURCE "$ROOT" 2>/dev/null | head -1 || true)"
if [ -z "$ROOTDEV" ]; then
    ROOTDEV="$(awk -v r="$ROOT" '$2 == r { print $1; exit }' /proc/mounts 2>/dev/null || true)"
fi
ROOTDEV="${ROOTDEV%%\[*}"
ROOTUUID=""
[ -n "$ROOTDEV" ] && ROOTUUID="$(blkid -s UUID -o value "$ROOTDEV" 2>/dev/null || true)"
log "raiz: ${ROOTDEV:-?} uuid=${ROOTUUID:-?}"

# 1. initrd: mkinitrd do Slackware (preferido) com fallback para dracut
INITRD_NAME="initrd-$KVER.img"
if [ -x "$ROOT/usr/share/mkinitrd/mkinitrd_command_generator.sh" ] && [ -n "$ROOTDEV" ]; then
    CMD="$(chroot "$ROOT" /usr/share/mkinitrd/mkinitrd_command_generator.sh \
            -k "$KVER" -r "$ROOTDEV" 2>/dev/null | grep '^mkinitrd ' | head -1 || true)"
    if [ -n "$CMD" ]; then
        log "mkinitrd: $CMD"
        chroot "$ROOT" /bin/sh -c "$CMD" >/dev/null 2>&1 || log "aviso: mkinitrd retornou erro"
    fi
fi
if [ ! -s "$ROOT/boot/$INITRD_NAME" ]; then
    if [ -x "$ROOT/sbin/mkinitrd" ] || [ -x "$ROOT/usr/sbin/mkinitrd" ]; then
        log "mkinitrd direto para $KVER"
        chroot "$ROOT" mkinitrd -c -k "$KVER" -f ext4 -o "/boot/$INITRD_NAME" >/dev/null 2>&1 \
            || log "aviso: mkinitrd direto retornou erro"
    fi
fi
if [ ! -s "$ROOT/boot/$INITRD_NAME" ] && { [ -x "$ROOT/usr/bin/dracut" ] || [ -x "$ROOT/bin/dracut" ]; }; then
    log "dracut para $KVER"
    chroot "$ROOT" dracut --force --kver "$KVER" "/boot/$INITRD_NAME" >/dev/null 2>&1 \
        || log "aviso: dracut retornou erro"
fi
INITRD_NAME="$(cd "$ROOT/boot" 2>/dev/null && ls -1 initrd*.img initrd*.gz 2>/dev/null | sort -V | tail -1 || true)"
[ -n "$INITRD_NAME" ] || INITRD_NAME="initrd-$KVER.img"
log "initrd: /boot/$INITRD_NAME"

KERNEL_NAME="$(cd "$ROOT/boot" 2>/dev/null && ls -1 vmlinuz-generic* vmlinuz* 2>/dev/null | head -1 || true)"
[ -n "$KERNEL_NAME" ] || KERNEL_NAME="vmlinuz-generic-$KVER"

# 2. GRUB: UEFI ou BIOS
if [ -d /sys/firmware/efi ]; then
    log "GRUB UEFI"
    mkdir -p "$ROOT/boot/efi"
    EFI_SRC="$(awk '$2 == "/boot/efi" { print $1; exit }' "$ROOT/etc/fstab" 2>/dev/null || true)"
    if [ -n "$EFI_SRC" ] && ! mountpoint -q "$ROOT/boot/efi" 2>/dev/null; then
        mount "$EFI_SRC" "$ROOT/boot/efi" 2>/dev/null || log "aviso: não montou $EFI_SRC em /target/boot/efi"
    fi
    if [ -x "$ROOT/usr/sbin/grub-install" ] || [ -x "$ROOT/sbin/grub-install" ]; then
        chroot "$ROOT" grub-install --target=x86_64-efi --efi-directory=/boot/efi \
            --bootloader-id=Slover --recheck >/dev/null 2>&1 || log "aviso: grub-install UEFI falhou"
        mkdir -p "$ROOT/boot/efi/EFI/BOOT"
        chroot "$ROOT" grub-install --target=x86_64-efi --efi-directory=/boot/efi \
            --removable --recheck >/dev/null 2>&1 || true
    fi
else
    DISK=""
    if [ -n "$ROOTDEV" ]; then
        PKNAME="$(lsblk -no PKNAME "$ROOTDEV" 2>/dev/null | head -1 || true)"
        [ -n "$PKNAME" ] && DISK="/dev/$PKNAME"
    fi
    [ -n "$DISK" ] || log "aviso: disco da raiz não identificado; grub BIOS não instalado"
    if [ -n "$DISK" ] && { [ -x "$ROOT/usr/sbin/grub-install" ] || [ -x "$ROOT/sbin/grub-install" ]; }; then
        log "GRUB BIOS em $DISK"
        chroot "$ROOT" grub-install --target=i386-pc --recheck "$DISK" >/dev/null 2>&1 \
            || log "aviso: grub-install BIOS falhou"
    fi
fi

# 3. grub.cfg mínimo e funcional (Slackware não usa update-grub por padrão)
mkdir -p "$ROOT/boot/grub"
{
    echo "set default=0"
    echo "set timeout=5"
    echo "insmod part_gpt"
    echo "insmod part_msdos"
    echo "insmod ext2"
    echo "insmod all_video"
    echo
    echo "menuentry \"Slover GNU/Linux (Slackware Current, kernel $KVER)\" {"
    if [ -n "$ROOTUUID" ]; then
        echo "    search --no-floppy --fs-uuid --set=root $ROOTUUID"
        echo "    linux /boot/$KERNEL_NAME root=UUID=$ROOTUUID ro quiet"
    else
        echo "    linux /boot/$KERNEL_NAME root=$ROOTDEV ro quiet"
    fi
    echo "    initrd /boot/$INITRD_NAME"
    echo "}"
} > "$ROOT/boot/grub/grub.cfg"
log "grub.cfg gravado em /boot/grub/grub.cfg"
exit 0
