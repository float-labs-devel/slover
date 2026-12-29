# Slover GNU/Linux - doinst.sh (slover-repo)
mkdir -p var/slapt-get/archives 2>/dev/null || true
if [ -x etc/slapt-get/slapt-getrc ]; then
    chmod 0644 etc/slapt-get/slapt-getrc 2>/dev/null || true
fi
exit 0
