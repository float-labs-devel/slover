#!/usr/bin/env bash
# Slover GNU/Linux - 02-slackware-setup.sh
# Monta o chroot Slackware e aplica a configuração Slover:
#   - constrói e instala os pacotes Slover locais (.txz em packaging/)
#   - instala o slapt-get e configura /etc/slapt-get/slapt-getrc
#   - cria o usuário live (slover/slover), autologin no tty1 e sessão gráfica
#   - ativa serviços SysVinit do Slackware (/etc/rc.d)
#   - prepara initrd/live (marcador de boot, rc.local) e limpa caches
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=scripts/edition.sh
. "$SCRIPT_DIR/edition.sh"
slover_load_edition "$REPO_ROOT" || exit 1

WORK_DIR="${SLOVER_WORK:-/tmp/slover-build}"
CHROOT_DIR="$WORK_DIR/chroot"
CACHE_DIR="$WORK_DIR/cache"
PKGTOOLS_DIR="$WORK_DIR/pkgtools"
MIRROR="${SLACKWARE_MIRROR:-$(head -1 "$REPO_ROOT/config/slackware-mirror" | tr -d '[:space:]')}"
MIRROR="${MIRROR%/}"

log()  { printf '\033[1;34m[slover]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[slover]\033[0m %s\n' "$*"; }
die() { echo "ERRO: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "execute como root (sudo $0)."
[ -d "$CHROOT_DIR" ] || die "chroot não existe. Rode 01-fetch-slackware.sh antes."
[ -x "$PKGTOOLS_DIR/sbin/installpkg" ] || die "pkgtools ausente em $PKGTOOLS_DIR."

MOUNTED=()
cleanup() {
    set +e
    local i
    for (( i=${#MOUNTED[@]}-1; i>=0; i-- )); do
        d="${MOUNTED[$i]}"
        if mountpoint -q "$d"; then
            umount "$d" 2>/dev/null || umount -l "$d" 2>/dev/null || true
        fi
    done
}
trap cleanup EXIT

log "Montando sistemas virtuais no chroot..."
mkdir -p "$CHROOT_DIR/proc" "$CHROOT_DIR/sys" "$CHROOT_DIR/dev/pts" "$CHROOT_DIR/run"
mount -t proc proc "$CHROOT_DIR/proc";       MOUNTED+=("$CHROOT_DIR/proc")
mount -t sysfs sys "$CHROOT_DIR/sys";        MOUNTED+=("$CHROOT_DIR/sys")
mount --bind /dev "$CHROOT_DIR/dev";         MOUNTED+=("$CHROOT_DIR/dev")
mount --bind /dev/pts "$CHROOT_DIR/dev/pts"; MOUNTED+=("$CHROOT_DIR/dev/pts")
mount --bind /run "$CHROOT_DIR/run";         MOUNTED+=("$CHROOT_DIR/run")
cp /etc/resolv.conf "$CHROOT_DIR/etc/resolv.conf" 2>/dev/null || true

in_chroot() {
    chroot "$CHROOT_DIR" env HOME=/root LC_ALL=C PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin "$@"
}

install_txz_root() {
    local pkg="$1"
    ROOT="$CHROOT_DIR" "$PKGTOOLS_DIR/sbin/installpkg" -root "$CHROOT_DIR" -terse "$pkg" >/dev/null 2>"$WORK_DIR/installpkg.err" \
        || { echo "ERRO ao instalar $pkg:" >&2; tail -8 "$WORK_DIR/installpkg.err" >&2; exit 1; }
}

# --- ldconfig inicial ---
if [ -x "$CHROOT_DIR/sbin/ldconfig" ]; then
    in_chroot /sbin/ldconfig || true
fi

# --- 1. Pacotes locais Slover (.txz) ---
log "Construindo pacotes locais Slover (packaging/)..."
PKG_OUT="$WORK_DIR/pkgs"
rm -rf "$PKG_OUT"
bash "$SCRIPT_DIR/make-slover-pkgs.sh" "$PKG_OUT"
for pkg in "$PKG_OUT"/*.txz; do
    [ -f "$pkg" ] || continue
    install_txz_root "$pkg"
    log "  + $(basename "$pkg")"
done

# --- 2. slapt-get ---
SLAPT_URL="$(head -1 "$REPO_ROOT/config/slapt-get-url" | tr -d '[:space:]')"
SLAPT_FILE="$(basename "$SLAPT_URL")"
SLAPT_CACHE="$CACHE_DIR/$SLAPT_FILE"
if [ ! -s "$SLAPT_CACHE" ]; then
    log "Baixando slapt-get ($SLAPT_URL)..."
    curl -fsSL --retry 3 --retry-delay 2 --max-time 180 "$SLAPT_URL" -o "$SLAPT_CACHE.part" \
        || die "falha ao baixar slapt-get."
    mv -f "$SLAPT_CACHE.part" "$SLAPT_CACHE"
fi
install_txz_root "$SLAPT_CACHE"
log "  + $SLAPT_FILE (slapt-get)"

# --- 2b. slapt-src e sbopkg (SlackBuilds.org) ---
SLAPT_SRC_URL="$(head -1 "$REPO_ROOT/config/slapt-src-url" | tr -d '[:space:]')"
SLAPT_SRC_FILE="$(basename "$SLAPT_SRC_URL")"
SLAPT_SRC_CACHE="$CACHE_DIR/$SLAPT_SRC_FILE"
if [ ! -s "$SLAPT_SRC_CACHE" ]; then
    log "Baixando slapt-src ($SLAPT_SRC_URL)..."
    curl -fsSL --retry 3 --retry-delay 2 --max-time 180 "$SLAPT_SRC_URL" -o "$SLAPT_SRC_CACHE.part" \
        || die "falha ao baixar slapt-src."
    mv -f "$SLAPT_SRC_CACHE.part" "$SLAPT_SRC_CACHE"
fi
install_txz_root "$SLAPT_SRC_CACHE"
log "  + $SLAPT_SRC_FILE (slapt-src)"

SBOPKG_URL="$(head -1 "$REPO_ROOT/config/sbopkg-url" | tr -d '[:space:]')"
SBOPKG_RAW="$(basename "$SBOPKG_URL")"
SBOPKG_VER="${SBOPKG_RAW#sbopkg-}"; SBOPKG_VER="${SBOPKG_VER%%-*}"
SBOPKG_TXZ="sbopkg-${SBOPKG_VER}-noarch-1.txz"
SBOPKG_CACHE="$CACHE_DIR/$SBOPKG_TXZ"
if [ ! -s "$SBOPKG_CACHE" ]; then
    log "Baixando sbopkg ($SBOPKG_URL)..."
    curl -fsSL --retry 3 --retry-delay 2 --max-time 180 "$SBOPKG_URL" -o "$CACHE_DIR/$SBOPKG_RAW.part" \
        || die "falha ao baixar sbopkg."
    mv -f "$CACHE_DIR/$SBOPKG_RAW.part" "$CACHE_DIR/$SBOPKG_RAW"
    rm -rf "$CACHE_DIR/sbopkg-stage"
    mkdir -p "$CACHE_DIR/sbopkg-stage"
    tar -xzf "$CACHE_DIR/$SBOPKG_RAW" -C "$CACHE_DIR/sbopkg-stage"
    # O .tgz do sbopkg é um pacote Slackware (tgz); reempacota em .txz.
    ( cd "$CACHE_DIR/sbopkg-stage" && find . -mindepth 1 -printf '%P\n' | LC_ALL=C sort \
        | tar --owner=0 --group=0 --numeric-owner --sort=name -cJf "$SBOPKG_CACHE" -T - )
fi
install_txz_root "$SBOPKG_CACHE"
log "  + $SBOPKG_TXZ (sbopkg)"

# --- 2c. Calamares (instalador gráfico adaptado ao Slackware) ---
if [ "${SLOVER_CALAMAIRES:-${SLOVER_CALAMARES:-0}}" = "1" ]; then
    log "Construindo Calamares (Qt6/KF6) no chroot Slackware..."
    if CHROOT_DIR="$CHROOT_DIR" CACHE_DIR="$CACHE_DIR" bash "$SCRIPT_DIR/build-calamares.sh"; then
        for cal_pkg in "$CACHE_DIR"/calamares-*.txz; do
            [ -f "$cal_pkg" ] || continue
            install_txz_root "$cal_pkg"
            log "  + $(basename "$cal_pkg") (Calamares)"
        done
        in_chroot /sbin/ldconfig >/dev/null 2>&1 || true
    else
        warn "Calamares não foi compilado (dependências ausentes); a ISO continua sem o instalador gráfico."
    fi
fi

# --- 3. Configuração do slapt-get e slackpkg ---
mkdir -p "$CHROOT_DIR/etc/slapt-get" "$CHROOT_DIR/var/slapt-get/archives" "$CHROOT_DIR/etc/slackpkg"
cp "$REPO_ROOT/config/slapt-getrc" "$CHROOT_DIR/etc/slapt-get/slapt-getrc"
chmod 0644 "$CHROOT_DIR/etc/slapt-get/slapt-getrc"
printf '%s/\n' "$MIRROR" > "$CHROOT_DIR/etc/slackpkg/mirrors"

# --- 4. Identidade Slover ---
for f in etc/os-release usr/lib/os-release etc/issue etc/issue.net etc/motd etc/lsb-release; do
    if [ -s "$CHROOT_DIR/$f" ]; then :; fi
done
printf 'Slackware 16.0 (Slover GNU/Linux 26.12, base Slackware Current)\n' > "$CHROOT_DIR/etc/slackware-version"
cat > "$CHROOT_DIR/etc/slover-release" <<EOF
SLOVER_EDITION=$SLOVER_EDITION
SLOVER_EDITION_NAME="$SLOVER_EDITION_NAME"
SLOVER_EDITION_KIND="$SLOVER_EDITION_KIND"
SLOVER_DESKTOP_ENV=$SLOVER_DESKTOP_ENV
SLOVER_SERVER=$SLOVER_SERVER
SLOVER_BASE="Slackware Current"
SLOVER_VERSION="26.12.36"
EOF
mkdir -p "$CHROOT_DIR/etc/slover"
if [ -f "$CHROOT_DIR/etc/slover/slover.conf" ]; then
    sed -i -E "s/^SLOVER_EDITION=.*/SLOVER_EDITION=$SLOVER_EDITION/; s/^SLOVER_DESKTOP_ENV=.*/SLOVER_DESKTOP_ENV=$SLOVER_DESKTOP_ENV/" "$CHROOT_DIR/etc/slover/slover.conf"
else
    cp "$REPO_ROOT/packaging/slover-base-config/etc/slover/slover.conf" "$CHROOT_DIR/etc/slover/slover.conf"
    sed -i -E "s/^SLOVER_EDITION=.*/SLOVER_EDITION=$SLOVER_EDITION/; s/^SLOVER_DESKTOP_ENV=.*/SLOVER_DESKTOP_ENV=$SLOVER_DESKTOP_ENV/" "$CHROOT_DIR/etc/slover/slover.conf"
fi
printf 'slover\n' > "$CHROOT_DIR/etc/Hostname"
printf '127.0.0.1\tlocalhost\n127.0.1.1\tslover\n' > "$CHROOT_DIR/etc/hosts"
touch "$CHROOT_DIR/.slover-live"

# --- 5. Usuário live e autologin ---
if ! in_chroot id slover >/dev/null 2>&1; then
    in_chroot /usr/sbin/useradd -m -s /bin/bash \
        -G wheel,audio,cdrom,floppy,input,plugdev,power,scanner,tape,tt,video,users slover \
        >/dev/null 2>&1 || true
fi
echo 'slover:slover' | in_chroot /usr/sbin/chpasswd >/dev/null 2>&1 || true
if [ -d "$CHROOT_DIR/home/slover" ]; then
    cp -a "$CHROOT_DIR/etc/skel/." "$CHROOT_DIR/home/slover/" 2>/dev/null || true
    chown -R 1000:1000 "$CHROOT_DIR/home/slover" 2>/dev/null || true
fi

# Sudoers: libera o usuário live (arquivo 0440).
if [ -f "$CHROOT_DIR/etc/sudoers.d/slover-live" ]; then
    chmod 0440 "$CHROOT_DIR/etc/sudoers.d/slover-live"
else
    mkdir -p "$CHROOT_DIR/etc/sudoers.d"
    printf 'slover ALL=(ALL) ALL\n' > "$CHROOT_DIR/etc/sudoers.d/slover-live"
    chmod 0440 "$CHROOT_DIR/etc/sudoers.d/slover-live"
fi

# Sessão gráfica do live (KDE Plasma, Xfce ou console)
mkdir -p "$CHROOT_DIR/etc/slover"
case "$SLOVER_DESKTOP_ENV" in
    kde)
        cat > "$CHROOT_DIR/etc/slover/live-session" <<'EOF'
#!/bin/sh
if command -v dbus-launch >/dev/null 2>&1; then
    exec dbus-launch --exit-with-session startplasma-x11
fi
exec startplasma-x11
EOF
        ;;
    xfce)
        cat > "$CHROOT_DIR/etc/slover/live-session" <<'EOF'
#!/bin/sh
if command -v dbus-launch >/dev/null 2>&1; then
    exec dbus-launch --exit-with-session startxfce4
fi
exec startxfce4
EOF
        ;;
    *)
        cat > "$CHROOT_DIR/etc/slover/live-session" <<'EOF'
#!/bin/sh
exec /bin/bash -l
EOF
        ;;
esac
chmod 0755 "$CHROOT_DIR/etc/slover/live-session"

cat > "$CHROOT_DIR/etc/skel/.bash_profile" <<'EOF'
# Slover GNU/Linux - perfil padrão (Slackware/SysVinit)
if [ -z "$DISPLAY" ] && [ "$(tty)" = "/dev/tty1" ] && [ -x /etc/slover/live-session ] && [ -f /.slover-live ]; then
    exec startx /etc/slover/live-session -- :0 vt1
fi
if [ -f ~/.bashrc ]; then . ~/.bashrc; fi
EOF
cp "$CHROOT_DIR/etc/skel/.bash_profile" "$CHROOT_DIR/home/slover/.bash_profile" 2>/dev/null || true
chown 1000:1000 "$CHROOT_DIR/home/slover/.bash_profile" 2>/dev/null || true

# Autologin no tty1 (inittab do Slackware/SysVinit)
if [ -f "$CHROOT_DIR/etc/inittab" ]; then
    sed -i -E 's|^(c1:12345:respawn:)/sbin/agetty .*tty1.*|\1/sbin/agetty --autologin slover 38400 tty1 linux|' "$CHROOT_DIR/etc/inittab"
    grep -q '^c1:12345:respawn:/sbin/agetty' "$CHROOT_DIR/etc/inittab" \
        || printf 'c1:12345:respawn:/sbin/agetty --autologin slover 38400 tty1 linux\n' >> "$CHROOT_DIR/etc/inittab"
    sed -i -E 's/^id:.*:initdefault:/id:3:initdefault:/' "$CHROOT_DIR/etc/inittab"
fi

# --- 6. Serviços SysVinit do Slackware (/etc/rc.d) ---
for svc in rc.messagebus rc.dbus rc.elogind rc.networkmanager rc.avahi-daemon rc.bluetooth rc.cups rc.haveged rc.chronyd; do
    [ -f "$CHROOT_DIR/etc/rc.d/$svc" ] && chmod 0755 "$CHROOT_DIR/etc/rc.d/$svc"
done

# zramswap do Slover como serviço Slackware
if [ -f "$CHROOT_DIR/etc/init.d/zramswap" ]; then
    cp "$CHROOT_DIR/etc/init.d/zramswap" "$CHROOT_DIR/etc/rc.d/rc.zramswap"
    chmod 0755 "$CHROOT_DIR/etc/rc.d/rc.zramswap"
fi

# rc.local: inicia zram e grava o marcador de boot do smoke test
cat > "$CHROOT_DIR/etc/rc.d/rc.local" <<'EOF'
#!/bin/sh
# Slover GNU/Linux - rc.local (SysVinit/Slackware)
if [ -x /etc/rc.d/rc.zramswap ]; then
    /etc/rc.d/rc.zramswap start >/dev/null 2>&1 || true
fi
if [ -f /.slover-live ] && [ -c /dev/ttyS0 ]; then
    echo "SLOVER_BOOT_OK init=init" > /dev/ttyS0 2>/dev/null || true
fi
exit 0
EOF
chmod 0755 "$CHROOT_DIR/etc/rc.d/rc.local"

# --- 7. Locale/teclado ---
mkdir -p "$CHROOT_DIR/etc/profile.d"
cat > "$CHROOT_DIR/etc/profile.d/99-slover.sh" <<'EOF'
# Slover GNU/Linux - locale padrão
export LANG="${LANG:-en_US.UTF-8}"
export SLOVER_EDITION="${SLOVER_EDITION:-desktop}"
EOF
if [ -x "$CHROOT_DIR/usr/bin/localedef" ]; then
    in_chroot /usr/bin/localedef -i en_US -f UTF-8 en_US.UTF-8 >/dev/null 2>&1 || true
fi
if [ -f "$CHROOT_DIR/etc/slover/live-session" ] && [ "$SLOVER_DESKTOP" = "1" ]; then :; fi

# --- 8. depmod e limpeza ---
KVER="$(basename "$(find "$CHROOT_DIR/boot" -maxdepth 1 -type f -name 'vmlinuz-*' | LC_ALL=C sort | tail -1)" 2>/dev/null || true)"
KVER="${KVER#vmlinuz-}"
if [ -n "$KVER" ] && [ -x "$CHROOT_DIR/sbin/depmod" ]; then
    in_chroot /sbin/depmod -a "$KVER" >/dev/null 2>&1 || true
fi
rm -rf "$CHROOT_DIR/var/slapt-get/archives/"* "$CHROOT_DIR/var/cache/slapt-get/"* 2>/dev/null || true
rm -rf "$CHROOT_DIR"/tmp/* "$CHROOT_DIR/root/.cache" 2>/dev/null || true
rm -f "$CHROOT_DIR/etc/resolv.conf"
log "Etapa 02 concluída (edição $SLOVER_EDITION_NAME, desktop=$SLOVER_DESKTOP_ENV)."
