#!/bin/sh
# Floatix GNU/Linux - restart helper for the Calamares finished page.
# Detaches the reboot so Calamares can close first, then restarts on SysVinit.
reboot_script='
sleep 1
sync
if command -v reboot >/dev/null 2>&1; then
    reboot -f
elif command -v shutdown >/dev/null 2>&1; then
    shutdown -r now
else
    init 6
fi
'
if command -v setsid >/dev/null 2>&1; then
    setsid sh -c "$reboot_script" </dev/null >/dev/null 2>&1 &
else
    nohup sh -c "$reboot_script" </dev/null >/dev/null 2>&1 &
fi
exit 0
