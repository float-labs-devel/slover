# Slover GNU/Linux - doinst.sh (base-config, Slackware pkgtools)
# Executado pelo installpkg/upgradepkg com cwd na raiz do sistema.
if [ -f etc/sudoers.d/slover-live ]; then
    chmod 0440 etc/sudoers.d/slover-live 2>/dev/null || true
fi
if [ ! -s etc/machine-id ] && command -v dbus-uuidgen >/dev/null 2>&1; then
    dbus-uuidgen --ensure=etc/machine-id >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    for t in breeze breeze-dark SloverFluent SloverFluentDark hicolor; do
        [ -d "usr/share/icons/$t" ] && gtk-update-icon-cache -qtf "usr/share/icons/$t" >/dev/null 2>&1 || true
    done
fi
exit 0
