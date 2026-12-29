#!/bin/sh
# Slover GNU/Linux - calamares-postremove.sh
# Módulo final do Calamares: remove o Calamares e o antigo slover-install do
# sistema instalado e agenda a própria remoção no sistema live.
set -eu

ROOT="${SLOVER_TARGET:-/target}"
log() { printf '[slover-calamares] %s\n' "$*"; }

[ -d "$ROOT" ] || exit 0

# 1. No sistema instalado: remove os pacotes pelo pkgtools do Slackware
if [ -x "$ROOT/sbin/removepkg" ] || [ -x "$ROOT/usr/sbin/removepkg" ]; then
    chroot "$ROOT" removepkg calamares slover-calamares slover-install >/dev/null 2>&1 \
        || log "aviso: removepkg no destino retornou erro (pacotes podem não existir)"
fi
rm -rf "$ROOT/etc/calamares" "$ROOT/usr/share/calamares" "$ROOT/usr/lib/calamares" \
       "$ROOT/usr/lib/calamares/modules" "$ROOT/var/lib/calamares" \
       "$ROOT/usr/local/bin/slover-install" 2>/dev/null || true
rm -f "$ROOT/usr/share/applications/slover-install.desktop" \
      "$ROOT/etc/skel/Desktop/slover-install.desktop" \
      "$ROOT/usr/bin/calamares" 2>/dev/null || true
rm -rf "$ROOT/home/"*/.cache/calamares "$ROOT/root/.cache/calamares" 2>/dev/null || true

# 2. No live: remove depois que o Calamares terminar (não quebra a tela final)
(
    sleep 5
    if command -v removepkg >/dev/null 2>&1; then
        removepkg calamares slover-calamares slover-install >/dev/null 2>&1 || true
    fi
    rm -rf /etc/calamares /usr/share/calamares /usr/lib/calamares /usr/lib/calamares/modules \
           /usr/local/bin/slover-install /usr/share/applications/slover-install.desktop \
           /etc/skel/Desktop/slover-install.desktop /usr/bin/calamares \
           /root/.cache/calamares /home/*/.cache/calamares 2>/dev/null || true
) >/dev/null 2>&1 &

log "Calamares e slover-install removidos do sistema instalado"
exit 0
