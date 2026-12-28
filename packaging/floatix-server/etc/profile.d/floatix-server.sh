# Floatix Server / Floatix Netinstall - login hint (live ISO and installed system)
if [ -t 1 ]; then
    edition="$(cat /etc/floatix/edition 2>/dev/null || true)"
    if [ -e /run/live ] || grep -q 'boot=live' /proc/cmdline 2>/dev/null; then
        case "$edition" in
            server)
                printf 'Floatix Server live: login floatix / password floatix. Run "sudo floatix-server-install" to install, or "floatix-server --help".\n'
                ;;
            netinstall)
                printf 'Floatix Netinstall live: login floatix / password floatix. Run "sudo floatix-server-install" to open the Calamares installer.\n'
                ;;
        esac
    else
        case "$edition" in
            server)
                printf 'Floatix Server: run "floatix-server --help" (status, service, ssh, firewall, homelab, enterprise).\n'
                ;;
        esac
    fi
fi
