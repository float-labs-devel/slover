#!/usr/bin/env bash
# Slover GNU/Linux - 03-build-iso.sh
# Gera a ISO híbrida (BIOS+UEFI) do Slover a partir do chroot Slackware:
#   - rootfs.squashfs (zstd/xz)
#   - initrd com busybox (monta o squashfs com overlay temporário)
#   - GRUB (grub-mkrescue) com volume SLOVER
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=scripts/edition.sh
. "$SCRIPT_DIR/edition.sh"
slover_load_edition "$REPO_ROOT" || exit 1

WORK_DIR="${SLOVER_WORK:-/tmp/slover-build}"
CHROOT_DIR="$WORK_DIR/chroot"
DIST_DIR="${SLOVER_DIST:-$REPO_ROOT/dist}"
ISO_NAME="${SLOVER_ISO_NAME:-slover-amd64.iso}"
ISO_PATH="$DIST_DIR/$ISO_NAME"
MAX_ISO_MB="${SLOVER_MAX_ISO_MB:-3584}"
SQUASH_COMP="${SLOVER_SQUASH_COMP:-zstd}"
ZSTD_LEVEL="${SLOVER_ZSTD_LEVEL:-22}"
# zstd multithread (-T0) + --long: melhor compressão e mais rápido em ISOs grandes.
SQUASH_FLAGS="${SLOVER_SQUASH_FLAGS:--processors ${SLOVER_SQUASH_PROCESSORS:-$(nproc)} -mem-percent 75}"

log()  { printf '\033[1;34m[slover]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[slover]\033[0m %s\n' "$*"; }
die()  { echo "ERRO: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "execute como root (sudo $0)."
[ -d "$CHROOT_DIR" ] || die "chroot não existe."
for tool in mksquashfs xorriso grub-mkrescue cpio xz tar; do
    command -v "$tool" >/dev/null 2>&1 || die "'$tool' não encontrado no host."
done

mkdir -p "$DIST_DIR" "$WORK_DIR"
ISO_DIR="$WORK_DIR/iso"
rm -rf "$ISO_DIR"
mkdir -p "$ISO_DIR/live" "$ISO_DIR/boot/grub" "$ISO_DIR/slover/pkgs"
# Pacotes Slover .txz na ISO: o instalador Calamares roda installpkg no destino.
if ls "$WORK_DIR"/pkgs/*.txz >/dev/null 2>&1; then
    cp -a "$WORK_DIR"/pkgs/*.txz "$ISO_DIR/slover/pkgs/"
    log "Pacotes Slover incluídos na ISO: $(ls -1 "$ISO_DIR/slover/pkgs" | wc -l)"
fi

# --- 1. Kernel ---
KERNEL_IMG="$(find "$CHROOT_DIR/boot" -maxdepth 1 -type f -name 'vmlinuz-*' | LC_ALL=C sort | tail -1)"
[ -n "$KERNEL_IMG" ] || die "kernel vmlinuz-* não encontrado em $CHROOT_DIR/boot."
KVER="$(basename "$KERNEL_IMG")"; KVER="${KVER#vmlinuz-}"
log "Kernel: $KERNEL_IMG (versão $KVER)"
cp -a "$KERNEL_IMG" "$ISO_DIR/live/vmlinuz"

# --- 2. SquashFS do rootfs ---
log "Gerando rootfs.squashfs (compressão: $SQUASH_COMP)..."
COMP_ARGS=(-comp "$SQUASH_COMP")
if [ "$SQUASH_COMP" = "zstd" ]; then
    COMP_ARGS+=(-Xcompression-level "$ZSTD_LEVEL")
elif [ "$SQUASH_COMP" = "xz" ]; then
    COMP_ARGS+=(-Xbcj x86)
fi
# shellcheck disable=SC2086
mksquashfs "$CHROOT_DIR" "$ISO_DIR/live/rootfs.squashfs" -noappend "${COMP_ARGS[@]}" $SQUASH_FLAGS \
    -e proc sys dev run tmp var/slapt-get var/cache/slapt-get \
    >/dev/null
SQ_SIZE=$(stat -c %s "$ISO_DIR/live/rootfs.squashfs")
log "rootfs.squashfs: $((SQ_SIZE / 1024 / 1024)) MiB"

# --- 3. initrd (busybox + módulos do kernel) ---
log "Gerando initrd.img (busybox + módulos $KVER)..."
INITRD_DIR="$WORK_DIR/initrd"
rm -rf "$INITRD_DIR"
mkdir -p "$INITRD_DIR/bin" "$INITRD_DIR/proc" "$INITRD_DIR/sys" "$INITRD_DIR/dev" \
    "$INITRD_DIR/lib/modules" "$INITRD_DIR/lib64" "$INITRD_DIR/usr/lib" "$INITRD_DIR/usr/lib64"

BUSYBOX=""
for cand in "$CHROOT_DIR/bin/busybox" "$CHROOT_DIR/usr/bin/busybox" "${SLOVER_BUSYBOX:-}" /bin/busybox /usr/bin/busybox; do
    [ -n "$cand" ] && [ -x "$cand" ] && { BUSYBOX="$cand"; break; }
done
[ -n "$BUSYBOX" ] || die "busybox não encontrado (instale busybox-static no host ou defina SLOVER_BUSYBOX)."
cp -a "$BUSYBOX" "$INITRD_DIR/bin/busybox"
chmod 0755 "$INITRD_DIR/bin/busybox"
# Copia bibliotecas do busybox quando ele é dinâmico.
if command -v ldd >/dev/null 2>&1 && ldd "$BUSYBOX" 2>/dev/null | grep -q '=>'; then
    ldd "$BUSYBOX" 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i ~ /^\//) print $i}' | while IFS= read -r lib; do
        [ -f "$lib" ] || continue
        dest="$INITRD_DIR$lib"
        mkdir -p "$(dirname "$dest")"
        cp -aL "$lib" "$dest"
    done
fi
for applet in sh mount umount switch_root modprobe insmod sleep mkdir cp mv cat echo ls blkid; do
    ln -sf busybox "$INITRD_DIR/bin/$applet"
done
mkdir -p "$INITRD_DIR/sbin"
ln -sf ../bin/busybox "$INITRD_DIR/sbin/init" 2>/dev/null || true

if [ -d "$CHROOT_DIR/lib/modules/$KVER" ]; then
    cp -a "$CHROOT_DIR/lib/modules/$KVER" "$INITRD_DIR/lib/modules/"
else
    warn "módulos do kernel não encontrados em $CHROOT_DIR/lib/modules/$KVER."
fi
if command -v depmod >/dev/null 2>&1 && [ -d "$INITRD_DIR/lib/modules/$KVER" ]; then
    depmod -b "$INITRD_DIR" "$KVER" >/dev/null 2>&1 || true
fi

cat > "$INITRD_DIR/init" <<'EOF'
#!/bin/busybox sh
/bin/busybox --install -s /bin 2>/dev/null
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || { mount -t tmpfs tmpfs /dev; mknod /dev/console c 5 1; }
[ -c /dev/console ] || mknod /dev/console c 5 1
mkdir -p /dev/pts /run /tmp /media /ro /overlay /newroot
mount -t devpts devpts /dev/pts 2>/dev/null
for m in loop squashfs overlay iso9660 cdrom sr_mod sd_mod ahci virtio_pci virtio_blk virtio_scsi usb-storage xhci_hcd ehci_pci uhci_hcd ext4 vfat nls_cp437 nls_iso8859-1; do
    modprobe "$m" 2>/dev/null
done
# Espera o dispositivo de mídia aparecer
i=0
while [ "$i" -lt 20 ]; do
    ls /dev/sr0 /dev/sda /dev/vda /dev/nvme0n1 >/dev/null 2>&1 && break
    sleep 0.5
    i=$((i+1))
done
FOUND=0
for dev in /dev/sr0 /dev/sr1 /dev/cdrom /dev/sda /dev/sda1 /dev/sdb /dev/sdb1 /dev/vda /dev/vda1 /dev/nvme0n1 /dev/nvme0n1p1; do
    [ -b "$dev" ] || continue
    for fs in iso9660 vfat ext4; do
        if mount -t "$fs" -o ro "$dev" /media 2>/dev/null; then
            if [ -f /media/live/rootfs.squashfs ]; then FOUND=1; break 2; fi
            umount /media 2>/dev/null
        fi
    done
done
if [ "$FOUND" -ne 1 ]; then
    echo "SLOVER_FAIL: live rootfs not found" > /dev/console
    exec /bin/sh
fi
mount -t squashfs -o loop,ro /media/live/rootfs.squashfs /ro 2>/dev/null || {
    echo "SLOVER_FAIL: cannot mount squashfs" > /dev/console
    exec /bin/sh
}
mount -t tmpfs -o size=50% tmpfs /overlay
mkdir -p /overlay/upper /overlay/work
mount -t overlay overlay -o lowerdir=/ro,upperdir=/overlay/upper,workdir=/overlay/work /newroot 2>/dev/null || {
    echo "SLOVER_FAIL: cannot mount overlay" > /dev/console
    exec /bin/sh
}
mount --move /dev /newroot/dev 2>/dev/null
mount --move /proc /newroot/proc 2>/dev/null
mount --move /sys /newroot/sys 2>/dev/null
mount -t tmpfs tmpfs /newroot/run 2>/dev/null
mkdir -p /newroot/run/slover-media
mount --move /media /newroot/run/slover-media 2>/dev/null || true
exec switch_root /newroot /sbin/init
EOF
chmod 0755 "$INITRD_DIR/init"

( cd "$INITRD_DIR" && find . -print0 | cpio --null -o -H newc 2>/dev/null | xz -9 -T0 --check=crc32 ) > "$ISO_DIR/live/initrd.img"

# --- 4. GRUB (BIOS + UEFI) ---
cat > "$ISO_DIR/boot/grub/grub.cfg" <<EOF
set default=0
set timeout=5
set timeout_style=menu
insmod all_video
insmod gfxterm
terminal_output gfxterm

menuentry "$SLOVER_EDITION_NAME Live" --class slover --class linux {
    linux /live/vmlinuz root=live:CDLABEL=SLOVER rd.live.image boot=live slover.live=1 quiet console=tty0
    initrd /live/initrd.img
}

menuentry "$SLOVER_EDITION_NAME Live - compatibility mode (nomodeset)" --class linux {
    linux /live/vmlinuz root=live:CDLABEL=SLOVER rd.live.image boot=live slover.live=1 nomodeset console=tty0
    initrd /live/initrd.img
}

menuentry "$SLOVER_EDITION_NAME Live - serial console (ttyS0)" --class linux {
    linux /live/vmlinuz root=live:CDLABEL=SLOVER rd.live.image boot=live slover.live=1 console=ttyS0,115200n8
    initrd /live/initrd.img
}

menuentry "Restart" { reboot }
menuentry "Shut down" { halt }
EOF

log "Empacotando ISO híbrida (BIOS+UEFI) com grub-mkrescue..."
rm -f "$ISO_PATH"
SQ_SIZE=$(stat -c %s "$ISO_DIR/live/rootfs.squashfs")
if [ "$SQ_SIZE" -gt 4294967294 ]; then
    warn "rootfs.squashfs tem $((SQ_SIZE / 1024 / 1024)) MiB; o xorriso de 32 bits não aceita arquivo > 4 GiB. Use SLOVER_SQUASH_COMP=xz ou menos pacotes."
fi
grub-mkrescue -o "$ISO_PATH" "$ISO_DIR" \
    -- -volid "SLOVER" -compliance "iso_9660_level=3" >/dev/null

# --- 5. Manifesto, checksums e tamanho ---
{
    echo "# Slover GNU/Linux - manifest do build"
    echo "# Edição: $SLOVER_EDITION_NAME ($SLOVER_EDITION_KIND)"
    echo "# Base: Slackware Current (slackware64-current)"
    echo "# Kernel: $KVER"
    echo "# Data: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo
    echo "## Pacotes Slackware"
    cat "$WORK_DIR/slackware-packages.manifest" 2>/dev/null || true
    echo
    echo "## Pacotes Slover"
    ls -1 "$WORK_DIR/pkgs"/*.txz 2>/dev/null | xargs -r -n1 basename | LC_ALL=C sort
} > "$DIST_DIR/packages.manifest"

log "Gerando SHA256SUMS..."
( cd "$DIST_DIR" && find . -maxdepth 1 -type f \( -name '*.iso' -o -name '*.manifest' \) -printf '%f\n' | LC_ALL=C sort | xargs -r sha256sum > SHA256SUMS )

SIZE_BYTES=$(stat -c %s "$ISO_PATH")
SIZE_HUMAN=$(du -h "$ISO_PATH" | cut -f1)
log "ISO gerada: $ISO_PATH ($SIZE_HUMAN / $SIZE_BYTES bytes)"
MAX_ISO_BYTES=$(( MAX_ISO_MB * 1000000 ))
if [ "$SIZE_BYTES" -gt "$MAX_ISO_BYTES" ]; then
    warn "ATENÇÃO: a ISO passou do limite de ${MAX_ISO_MB} MB ($SIZE_BYTES > $MAX_ISO_BYTES bytes)!"
    exit 2
fi
log "Tamanho dentro do limite (<= ${MAX_ISO_MB} MB). Etapa 03 concluída."
