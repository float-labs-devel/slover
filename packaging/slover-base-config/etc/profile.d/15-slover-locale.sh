# Slover GNU/Linux - load the locale chosen by the installer in login shells.
# Installed systems get /etc/default/locale and /etc/locale.conf from localecfg.
if [ -r /etc/default/locale ]; then
    while IFS='=' read -r key value; do
        case "$key" in
            LANG|LANGUAGE|LC_*)
                [ -n "$value" ] && export "$key=$value"
                ;;
        esac
    done < /etc/default/locale
fi
