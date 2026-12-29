#!/bin/sh
# Slover GNU/Linux - calamares-install.sh
# Módulo final do Calamares (shellprocess, roda no sistema live como root):
# instala os pacotes Slover .txz no destino com installpkg, configura o
# Slackware instalado e grava o marcador de sistema instalado.
set -eu

ROOT="${SLOVER_TARGET:-/target}"
MEDIA="${SLOVER_MEDIA:-/run/slover-media}"

log() { printf '[slover-calamares] %s\n' "$*"; }

[ -d "$ROOT" ] || { log "destino $ROOT não encontrado"; exit 0; }
[ -d "$ROOT/etc" ] || { log "rootfs ainda não descompactado em $ROOT"; exit 1; }

# 1. installpkg no destino: pacotes Slover .txz incluídos na ISO (/slover/pkgs)
if [ -d "$MEDIA/slover/pkgs" ] && command -v installpkg >/dev/null 2>&1; then
    count=0
    for pkg in "$MEDIA"/slover/pkgs/*.txz; do
        [ -f "$pkg" ] || continue
        log "installpkg $(basename "$pkg")"
        if ROOT="$ROOT" installpkg -root "$ROOT" -terse "$pkg" >/dev/null 2>&1; then
            count=$((count + 1))
        else
            log "aviso: installpkg falhou para $(basename "$pkg")"
        fi
    done
    log "pacotes Slover instalados no destino via installpkg: $count"
fi

# 2. hostname do Slackware (/etc/Hostname) a partir do escolhido no Calamares
if [ -s "$ROOT/etc/hostname" ]; then
    cp "$ROOT/etc/hostname" "$ROOT/etc/Hostname" 2>/dev/null || true
fi
[ -s "$ROOT/etc/Hostname" ] || printf 'slover\n' > "$ROOT/etc/Hostname"
HOST="$(tr -d '[:space:]' < "$ROOT/etc/Hostname")"
[ -n "$HOST" ] || HOST=slover
printf '127.0.0.1\tlocalhost\n127.0.1.1\t%s\n' "$HOST" > "$ROOT/etc/hosts"

# 3. idioma escolhido no Calamares -> /etc/profile.d/lang.sh + localedef
LOCALE=""
for f in "$ROOT/etc/locale.conf" "$ROOT/etc/default/locale"; do
    if [ -s "$f" ]; then
        LOCALE="$(sed -n 's/^LANG=//p' "$f" | head -1 | tr -d '"'"'"'[:space:]')"
        [ -n "$LOCALE" ] && break
    fi
done
if [ -n "$LOCALE" ]; then
    mkdir -p "$ROOT/etc/profile.d"
    cat > "$ROOT/etc/profile.d/lang.sh" <<EOF
# Slover GNU/Linux - idioma definido no instalador Calamares
export LANG="$LOCALE"
EOF
    chmod 0644 "$ROOT/etc/profile.d/lang.sh"
    base="${LOCALE%%.*}"; codeset="${LOCALE#*.}"
    [ "$codeset" = "$LOCALE" ] && codeset="UTF-8"
    if [ -x "$ROOT/usr/bin/localedef" ] || [ -x "$ROOT/bin/localedef" ]; then
        chroot "$ROOT" localedef -i "$base" -f "$codeset" "$LOCALE" >/dev/null 2>&1 || true
    fi
fi

# 4. teclado (Slackware usa /etc/rc.d/rc.keymap; usa o layout do Calamares)
KEYMAP=""
for f in "$ROOT/etc/default/keyboard" "$ROOT/etc/vconsole.conf"; do
    if [ -s "$f" ]; then
        KEYMAP="$(sed -n 's/^XKBLAYOUT=//p; s/^KEYMAP=//p' "$f" | head -1 | tr -d '"'"'"'[:space:]')"
        [ -n "$KEYMAP" ] && break
    fi
done
case "$KEYMAP" in
    br*) printf '#!/bin/sh\nloadkeys br-abnt2\n' > "$ROOT/etc/rc.d/rc.keymap"; chmod 0755 "$ROOT/etc/rc.d/rc.keymap" ;;
    us*) printf '#!/bin/sh\nloadkeys us\n' > "$ROOT/etc/rc.d/rc.keymap"; chmod 0755 "$ROOT/etc/rc.d/rc.keymap" ;;
esac

# 5. limpeza de vestígios do sistema live
rm -f "$ROOT/.slover-live" "$ROOT/etc/slover/live-session" 2>/dev/null || true
rm -f "$ROOT/etc/sudoers.d/slover-live" 2>/dev/null || true
if [ -f "$ROOT/home/slover/.bash_profile" ]; then
    cp "$ROOT/etc/skel/.bash_profile" "$ROOT/home/slover/.bash_profile" 2>/dev/null || true
fi
if [ -f "$ROOT/etc/inittab" ]; then
    sed -i -E 's|^(c1:12345:respawn:)/sbin/agetty .*tty1.*|\1/sbin/agetty 38400 tty1 linux|' "$ROOT/etc/inittab"
    sed -i -E 's/^id:.*:initdefault:/id:3:initdefault:/' "$ROOT/etc/inittab"
fi

# 6. serviços SysVinit do Slackware (executáveis em /etc/rc.d)
for svc in rc.messagebus rc.dbus rc.elogind rc.networkmanager rc.avahi-daemon rc.bluetooth rc.cups rc.haveged rc.chronyd rc.syslog; do
    [ -f "$ROOT/etc/rc.d/$svc" ] && chmod 0755 "$ROOT/etc/rc.d/$svc"
done

# 7. marcador de sistema instalado (o instalador não roda de novo)
mkdir -p "$ROOT/etc/slover"
date -u '+%Y-%m-%dT%H:%M:%SZ' > "$ROOT/etc/slover/installed"

log "configuração base do Slackware instalado concluída"
exit 0
