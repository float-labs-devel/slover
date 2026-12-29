# Slover Server / Slover Netinstall - login hint (live ISO and installed system)
if [ -t 1 ]; then
    edition="$(cat /etc/slover/edition 2>/dev/null || true)"
    if [ -e /run/live ] || grep -q 'boot=live' /proc/cmdline 2>/dev/null; then
        case "$edition" in
            server)
                printf 'Slover Server live: login slover / password slover. Run "sudo slover-server-install" to install, or "slover-server --help".\n'
                ;;
            netinstall)
                printf 'Slover Netinstall live: login slover / password slover. Run "sudo slover-server-install" to open the Calamares installer.\n'
                ;;
        esac
    else
        case "$edition" in
            server)
                printf 'Slover Server: run "slover-server --help" (status, service, ssh, firewall, homelab, enterprise).\n'
                ;;
        esac
    fi
fi
