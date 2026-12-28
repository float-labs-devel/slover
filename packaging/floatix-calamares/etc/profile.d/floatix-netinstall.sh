# Floatix Netinstall - login hint (live ISO only)
if [ -t 1 ] && [ -r /etc/floatix/edition ] && [ "$(cat /etc/floatix/edition 2>/dev/null)" = "netinstall" ]; then
    if [ -e /run/live ] || grep -q 'boot=live' /proc/cmdline 2>/dev/null; then
        printf 'Floatix Netinstall live (KDE enxuto): login floatix / password floatix. Run "sudo floatix-netinstall" to open the Calamares installer.\n'
    fi
fi
