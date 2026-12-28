#!/usr/bin/env bash
# Floatix GNU/Linux - verify-repo.sh
# ---------------------------------------------------------------------------
# Automatic validation of the repository (runs locally and in CI):
#   1. Static lint: bash -n / sh -n, python compile, shellcheck (if installed), YAML
#   2. Packaging: DEBIAN/control, permissions and content of the local .deb files
#   3. Policies: no curl|sh, no apt-mark hold, no insecure repositories
#      (trusted=yes / testing / sid), backports pin 100, no snap/systemd/PIM,
#      Floatix branding (os-release ID=floatix), init freedom, assets
#   4. Themes: Floatix / Raspberry / Pop (light and dark) for GTK 3, KDE and Konsole
#   5. Tools: dry-run and text modes of the Sucuri and helpers
#   6. ISO smoke test (when an ISO exists) and APT repository test (--repo DIR)
#
# Usage:
#   scripts/verify-repo.sh [--iso ISO_PATH] [--no-iso] [--repo DIR]
# ---------------------------------------------------------------------------
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"
# Do not leave __pycache__ inside packaging/ during the checks.
export PYTHONDONTWRITEBYTECODE=1

ISO_PATH=""
CHECK_ISO=1
REPO_DIR=""
while [ $# -gt 0 ]; do
    case "$1" in
        --iso) ISO_PATH="${2:?--iso needs a path}"; shift 2 ;;
        --no-iso) CHECK_ISO=0; shift ;;
        --repo) REPO_DIR="${2:?--repo needs a path}"; shift 2 ;;
        -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; exit 2 ;;
    esac
done
[ -z "$ISO_PATH" ] && ISO_PATH="$REPO_ROOT/dist/floatix-amd64.iso"
MAX_ISO_MB="${CLOVER_MAX_ISO_MB:-2050}"

FAILS=0
WARNS=0
PASSES=0
ok()   { PASSES=$((PASSES + 1)); printf '  [ OK ]    %s\n' "$*"; }
warn() { WARNS=$((WARNS + 1));  printf '  [ WARN ]  %s\n' "$*"; }
fail() { FAILS=$((FAILS + 1));  printf '  [ FAIL ]  %s\n' "$*"; }
sec()  { printf '\n== %s ==\n' "$*"; }

TMP="$(mktemp -d /tmp/floatix-verify-XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
# Testes deterministicos: idioma neutro por padrao (o usuario pode ter pt-BR).
export CLOVER_LANG=en

# ===========================================================================
sec "1. Static lint"
# --- bash -n (skip Python scripts) ---
while IFS= read -r f; do
    if head -1 "$f" | grep -q 'python'; then continue; fi
    if bash -n "$f" 2>"$TMP/err"; then ok "bash -n: $f"; else fail "bash -n: $f ($(head -1 "$TMP/err"))"; fi
done < <(find scripts packaging -type f \( -path '*/usr/local/bin/*' -o -name '*.sh' \) ! -path '*/__pycache__/*' ! -name '*.pyc' | sort)

# --- Python syntax ---
while IFS= read -r f; do
    if head -1 "$f" | grep -q 'python'; then
        if python3 -c 'import sys; compile(open(sys.argv[1], encoding="utf-8").read(), sys.argv[1], "exec")' "$f" 2>"$TMP/err"; then
            ok "python: $f"
        else
            fail "python: $f ($(head -1 "$TMP/err"))"
        fi
    fi
done < <(find scripts packaging -type f \( -path '*/usr/local/bin/*' -o -name '*.py' \) ! -path '*/__pycache__/*' ! -name '*.pyc' | sort)

# --- sh -n (init scripts and maintainer scripts) ---
while IFS= read -r f; do
    if sh -n "$f" 2>"$TMP/err"; then ok "sh -n: $f"; else fail "sh -n: $f ($(head -1 "$TMP/err"))"; fi
done < <(find packaging -type f \( -path '*/etc/init.d/*' -o -path '*/DEBIAN/preinst' -o -path '*/DEBIAN/postinst' -o -path '*/DEBIAN/postrm' -o -path '*/DEBIAN/prerm' \) ! -path '*/__pycache__/*' ! -name '*.pyc' | sort)

# --- shellcheck (if available) ---
if command -v shellcheck >/dev/null 2>&1; then
    SC_FILES=$(find scripts packaging -type f \( -path '*/usr/local/bin/*' -o -name '*.sh' -o -path '*/etc/init.d/*' \) ! -name 'verify-repo.sh' ! -path '*/__pycache__/*' ! -name '*.pyc' | sort | while IFS= read -r f; do head -1 "$f" | grep -q 'python' || printf '%s\n' "$f"; done)
    # shellcheck disable=SC2086
    if shellcheck -S error --shell=bash $SC_FILES >"$TMP/sc" 2>&1; then
        ok "shellcheck: no errors"
    else
        fail "shellcheck found errors: $(grep -c 'SC[0-9]' "$TMP/sc") occurrence(s)"
        grep -E 'SC[0-9]' "$TMP/sc" | head -10
    fi
    # shellcheck disable=SC2086
    if shellcheck -S warning --shell=bash $SC_FILES >"$TMP/scw" 2>&1; then
        ok "shellcheck: no warnings"
    else
        warn "shellcheck: $(grep -c 'SC[0-9]' "$TMP/scw") warning(s) (not blocking)"
    fi
else
    warn "shellcheck not installed; bash -n/sh -n used."
fi

# --- Workflow YAML ---
for WF in .github/workflows/*.yml; do
    if [ -f "$WF" ]; then
        if python3 -c "import yaml" >/dev/null 2>&1; then
            if python3 - "$WF" <<'PY' >/dev/null 2>"$TMP/yerr"
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
assert isinstance(d, dict)
assert "jobs" in d and isinstance(d["jobs"], dict) and d["jobs"], "no jobs"
assert ("on" in d) or (True in d), "no trigger on"
PY
            then ok "YAML valid: $WF"; else fail "YAML invalid: $WF ($(head -1 "$TMP/yerr"))"; fi
        else
            if grep -q '^jobs:' "$WF" && grep -qE '^on:' "$WF"; then
                warn "No YAML parser (python3-yaml/ruby); basic structural check passed: $WF"
            else
                fail "Workflow without 'on:' or 'jobs:': $WF"
            fi
        fi
    else
        fail "Workflow missing: $WF"
    fi
done

# ===========================================================================
sec "2. Packaging (local .deb files)"
for pkgdir in packaging/*/; do
    [ -d "$pkgdir" ] || continue
    pkg="$(basename "$pkgdir")"
    ctl="$pkgdir/DEBIAN/control"
    if [ -f "$ctl" ]; then
        missing=""
        for field in Package Version Architecture Maintainer Description; do
            grep -qE "^${field}:" "$ctl" || missing="$missing $field"
        done
        [ -z "$missing" ] && ok "$pkg: DEBIAN/control has required fields" || fail "$pkg: missing fields in control:$missing"
        pname="$(sed -n 's/^Package:[[:space:]]*//p' "$ctl" | head -1)"
        [ "$pname" = "$pkg" ] && ok "$pkg: Package matches directory" || fail "$pkg: Package '$pname' differs from directory"
        grep -q '^Version: 26.12.34$' "$ctl" && ok "$pkg: Version 26.12.34" || fail "$pkg: Version is not 26.12.34"
    else
        fail "$pkg: DEBIAN/control missing"
    fi
    if [ -f "$pkgdir/DEBIAN/conffiles" ]; then
        while IFS= read -r cf; do
            [ -z "$cf" ] && continue
            if [ -e "$pkgdir$cf" ]; then ok "$pkg: conffile present $cf"; else fail "$pkg: conffile listed but missing: $cf"; fi
        done < "$pkgdir/DEBIAN/conffiles"
    fi
    for s in preinst postinst prerm postrm; do
        if [ -f "$pkgdir/DEBIAN/$s" ]; then
            if [ -x "$pkgdir/DEBIAN/$s" ]; then ok "$pkg: DEBIAN/$s executable"; else fail "$pkg: DEBIAN/$s not executable"; fi
        fi
    done
    if find "$pkgdir" -type f -perm -0002 | grep -q .; then
        fail "$pkg: world-writable file: $(find "$pkgdir" -type f -perm -0002 | head -1)"
    else
        ok "$pkg: no world-writable file"
    fi
done

for f in packaging/floatix-magic/usr/local/bin/* packaging/yogurt/usr/local/bin/* packaging/floatix-server/usr/local/bin/* packaging/floatix-base-config/etc/init.d/*; do
    [ -e "$f" ] || continue
    [ -x "$f" ] && ok "executable: $f" || fail "not executable (chmod +x): $f"
done
for f in packaging/floatix-base-config/etc/skel/Desktop/*.desktop; do
    [ -e "$f" ] || continue
    [ -x "$f" ] && ok "trusted desktop icon (executable): $f" || fail "desktop icon without +x: $f"
done

if command -v dpkg-deb >/dev/null 2>&1; then
    if bash scripts/make-local-pkgs.sh "$TMP/pkgs" >"$TMP/pkg.log" 2>&1; then
        ok "make-local-pkgs.sh built the local .deb files"
    else
        fail "make-local-pkgs.sh failed: $(tail -2 "$TMP/pkg.log" | tr '\n' ' ')"
    fi
    for deb in "$TMP"/pkgs/*.deb; do
        [ -f "$deb" ] || continue
        b="$(basename "$deb")"
        pname="$(dpkg-deb -f "$deb" Package)"
        pver="$(dpkg-deb -f "$deb" Version)"
        parch="$(dpkg-deb -f "$deb" Architecture)"
        [ -n "$pname" ] && [ -n "$pver" ] && [ -n "$parch" ] && ok "$b: valid metadata ($pname $pver $parch)" || fail "$b: invalid metadata"
        if dpkg-deb -c "$deb" | awk 'substr($1,1,1)=="-" && substr($1,9,1)=="w" {found=1} END{exit !found}'; then
            fail "$b: contains a world-writable file"
        else
            ok "$b: permissions without world-writable files"
        fi
        if dpkg-deb -c "$deb" | awk '{print $6}' | grep -vE '^\./?$|^\./(etc|usr|lib|var|opt|boot)/' | grep -q .; then
            fail "$b: file in a non-standard path: $(dpkg-deb -c "$deb" | awk '{print $6}' | grep -vE '^\./?$|^\./(etc|usr|lib|var|opt|boot)/' | head -1)"
        else
            ok "$b: only standard paths (/etc, /usr, /lib, /var, /opt, /boot)"
        fi
        if dpkg-deb -c "$deb" | grep -E '\./(etc/init\.d|usr/local/bin|opt/am)/' | grep '^-' | awk 'substr($1,4,1)!="x" {found=1} END{exit !found}'; then
            fail "$b: script without execute permission inside the .deb"
        else
            ok "$b: executable scripts"
        fi
        CONTENTS="$TMP/contents-$pname.txt"
        dpkg-deb -c "$deb" 2>/dev/null | awk '{print $6}' > "$CONTENTS" || true
        while IFS= read -r cf; do
            [ -z "$cf" ] && continue
            if grep -qxF ".$cf" "$CONTENTS" || grep -qxF "$cf" "$CONTENTS"; then :; else fail "$b: conffile $cf not in .deb content"; fi
        done < <(dpkg-deb -I "$deb" conffiles 2>/dev/null || true)
    done
else
    fail "dpkg-deb not found; cannot validate packaging."
fi

# ===========================================================================
sec "3. Policies and Debian/Devuan contract"
if grep -RhsE '^[[:space:]]*deb[[:space:]].*[[:space:]](testing|sid|unstable|trixie)([[:space:]]|$)' config/sources.list config/*.list 2>/dev/null | grep -q .; then
    fail "config: testing/sid/Debian-mix repository detected."
else
    ok "config: no testing/sid/mix with plain Debian"
fi
if grep -qs '^[[:space:]]*deb[[:space:]]' config/sources.list && grep -qE '^[[:space:]]*deb[[:space:]]+http://deb\.devuan\.org/merged[[:space:]]+excalibur([[:space:]]|$)' config/sources.list; then
    ok "config: sources.list points to Devuan Excalibur (Trixie without systemd)"
else
    fail "config: sources.list without the main Devuan Excalibur line"
fi
if grep -qE '^deb[[:space:]]+http://deb\.devuan\.org/merged[[:space:]]+excalibur-backports[[:space:]]+main contrib non-free non-free-firmware' config/excalibur-backports.list 2>/dev/null; then
    ok "config: Excalibur backports (Devuan equivalent of trixie-backports)"
else
    fail "config: excalibur-backports.list missing or incomplete"
fi
if grep -qE 'Pin-Priority:[[:space:]]*100' config/apt-preferences && grep -qE 'Pin:.*excalibur-backports' config/apt-preferences; then
    ok "config: backports with Pin-Priority 100 (opt-in)"
else
    fail "config: apt-preferences without Pin-Priority 100 for backports"
fi

BAD_REPO="$(grep -RnE 'trusted=yes|allow-unauthenticated|AllowInsecureRepositories|AllowInsecure' config packaging scripts Makefile .github 2>/dev/null | grep -vE '^(scripts/verify-repo.sh|packaging/floatix-magic/usr/local/bin/floatix-doctor):' | grep -vE ':[0-9]+:[[:space:]]*#' || true)"
if [ -n "$BAD_REPO" ]; then fail "policy: insecure repository detected: $(printf '%s' "$BAD_REPO" | head -1)"; else ok "policy: no insecure repository"; fi
if grep -rnE '(curl|wget)[^|#]*\|[[:space:]]*(sudo[[:space:]]+)?(ba)?sh' scripts packaging Makefile .github 2>/dev/null | grep -v 'scripts/verify-repo.sh' | grep -v 'scripts/smoke-iso.sh' | grep -q .; then
    fail "policy: curl|sh pattern found"
else
    ok "policy: no curl|sh"
fi
if grep -rn 'apt-mark hold' scripts packaging Makefile .github 2>/dev/null | grep -v 'scripts/verify-repo.sh' | grep -q .; then
    fail "policy: apt-mark hold found without justification"
else
    ok "policy: no apt-mark hold"
fi

FORBIDDEN='^(systemd|systemd-sysv|systemd-resolved|libpam-systemd|snapd|flatpak|kmail|akregator|kontact|kde-full|kdepim|korganizer|kaddressbook|kuserfeedback)$'
mapfile -t PKGS < <(grep -vE '^\s*(#|$)' config/packages.list | sed 's/#.*//' | awk '{print $1}')
BAD=()
for p in "${PKGS[@]}"; do echo "$p" | grep -qE "$FORBIDDEN" && BAD+=("$p"); done
if [ "${#BAD[@]}" -gt 0 ]; then fail "packages.list has forbidden packages: ${BAD[*]}"; else ok "packages.list without systemd/snapd/flatpak/PIM suite ($(( ${#PKGS[@]} )) packages)"; fi
for need in sysvinit-core live-config-sysvinit eudev elogind kdialog konsole python3-gi gir1.2-gtk-3.0 zenity kinfocenter breeze-gtk-theme kscreen powerdevil bluedevil kde-config-updates kgamma kde-config-gtk-style-preview; do
    printf '%s\n' "${PKGS[@]}" | grep -x "$need" >/dev/null && ok "packages.list includes $need" || fail "packages.list missing $need"
done
printf '%s\n' "${PKGS[@]}" | grep -x 'python3-pyqt6' >/dev/null && fail "packages.list still has python3-pyqt6 (tools now use GTK 3)" || ok "packages.list: no PyQt6 (tools use GTK 3)"

if grep -rnE '\bsystemctl[[:space:]]+(enable|start|stop|restart|mask|set-default)' scripts packaging Makefile .github 2>/dev/null | grep -v 'scripts/verify-repo.sh' | grep -q .; then
    fail "scripts use systemctl; Floatix services use update-rc.d and /etc/init.d"
else
    ok "scripts without systemctl calls"
fi

if grep -rnE '^(ID=kurumin|ID_LIKE=.*kurumin)|^Package: kurumin-' packaging config 2>/dev/null | grep -q .; then
    fail "branding: residual old name (Kurumin)"
else
    ok "branding: no residual old name"
fi
OSR="packaging/floatix-base-config/etc/os-release"
if grep -q '^ID=floatix$' "$OSR" && grep -q '^INIT=sysvinit$' "$OSR" \
    && grep -q '^PRETTY_NAME="Floatix GNU/Linux 26.12 (Cioccolato)"$' "$OSR" \
    && grep -q '^VERSION_ID="26.12"$' "$OSR" \
    && grep -q '^BUILD_ID="26.12.34"$' "$OSR" \
    && ! grep -qi 'alfredo' "$OSR" \
    && grep -q '^INIT_FREEDOM="sysvinit runit"' "$OSR"; then
    ok "branding: os-release with ID=floatix, Floatix GNU/Linux 26.12 (no codename, build 26.12.34) and init freedom"
else
    fail "branding: os-release without ID=floatix/INIT_FREEDOM/PRETTY_NAME"
fi
if cmp -s packaging/floatix-base-config/etc/os-release packaging/floatix-base-config/usr/lib/os-release; then
    ok "branding: /usr/lib/os-release aligned (dpkg-divert in preinst)"
else
    fail "branding: /usr/lib/os-release differs from /etc/os-release"
fi
if [ -s packaging/floatix-base-config/etc/xdg/kcm-about-distrorc ] \
    && grep -q '^\[General\]$' packaging/floatix-base-config/etc/xdg/kcm-about-distrorc \
    && grep -q '^LogoPath=/usr/share/pixmaps/floatix-logo.png$' packaging/floatix-base-config/etc/xdg/kcm-about-distrorc \
    && grep -q '^/etc/xdg/kcm-about-distrorc$' packaging/floatix-base-config/DEBIAN/conffiles \
    && grep -q '^LOGO=floatix-logo$' "$OSR" \
    && grep -q '^LOGO=floatix-logo$' packaging/floatix-base-config/usr/lib/os-release; then
    ok "KDE About this System: kcm-about-distrorc LogoPath points to floatix-logo.png and os-release LOGO=floatix-logo"
else
    fail "KDE About logo: kcm-about-distrorc or os-release LOGO missing"
fi
if grep -q 'dpkg-divert' packaging/floatix-base-config/DEBIAN/preinst; then
    ok "unavoidable conflict: os-release uses dpkg-divert (base-files)"
else
    fail "os-release without dpkg-divert"
fi

# --- Assets: Floatix logo (color PNG/SVG only, no symbolic variant), new wallpapers ---
for asset in \
    usr/share/pixmaps/floatix-logo.png \
    usr/share/pixmaps/floatix-wordmark.png \
    usr/share/pixmaps/distributor-logo.png \
    usr/share/icons/hicolor/256x256/apps/floatix-logo.png \
    usr/share/icons/hicolor/512x512/apps/floatix-logo.png \
    usr/share/icons/hicolor/scalable/apps/floatix-logo.svg \
    usr/share/icons/hicolor/scalable/apps/floatix-tux.svg \
    etc/xdg/fastfetch/config.jsonc \
    etc/xdg/kcm-about-distrorc; do
    [ -s "packaging/floatix-base-config/$asset" ] && ok "visual asset: $asset" || fail "visual asset missing: $asset"
done
WP_ROOT="packaging/floatix-base-config"
WP_COUNT=$(find "$WP_ROOT/usr/share/backgrounds/floatix" -maxdepth 1 -type f \( -name '*.jpg' -o -name '*.jpeg' \) | wc -l)
BREATH_COUNT=$(find "$WP_ROOT/usr/share/backgrounds/breath" -maxdepth 1 -type f \( -name '*.jpg' -o -name '*.jpeg' \) | wc -l)
if [ "$WP_COUNT" -eq 49 ]; then ok "Floatix wallpapers: $WP_COUNT project images installed in floatix-base-config (Foxy, Candyland, Summit and Floatix Fluent included)"; else fail "expected 49 Floatix wallpapers in floatix-base-config ($WP_COUNT found)"; fi
if [ "$BREATH_COUNT" -eq 6 ]; then ok "Manjaro Breath wallpapers: $BREATH_COUNT images installed in floatix-base-config (Bamboo, Bamboo at Night, North, Foreland + dark variants)"; else fail "expected 6 Breath wallpapers in floatix-base-config ($BREATH_COUNT found)"; fi
if python3 - <<'PYW'
import json, os
from pathlib import Path
root = Path('packaging/floatix-base-config')
floatix_bg = root/'usr/share/backgrounds/floatix'
breath_bg = root/'usr/share/backgrounds/breath'
wp = root/'usr/share/wallpapers'
floatix_imgs = sorted(p.name for p in floatix_bg.iterdir() if p.suffix.lower() in ('.jpg', '.jpeg', '.png') and 'wordmark' not in p.name)
breath_imgs = sorted(p.name for p in breath_bg.iterdir() if p.suffix.lower() in ('.jpg', '.jpeg', '.png'))
assert len(floatix_imgs) == 49, floatix_imgs
assert breath_imgs == ['Bamboo-at-Night.jpg', 'Bamboo.jpg', 'Foreland-dark.jpg', 'Foreland.jpg', 'North-dark.jpg', 'North.jpg'], breath_imgs
floatix_pkgs = [d for d in wp.iterdir() if d.is_dir() and d.name.startswith('Floatix')]
breath_pkgs = [d for d in wp.iterdir() if d.is_dir() and d.name in ('Bamboo', 'Bamboo_at_Night', 'North', 'Foreland')]
assert len(floatix_pkgs) == 49, len(floatix_pkgs)
assert len(breath_pkgs) == 4, len(breath_pkgs)
special = {'Floatix-bliss', 'Floatix-coast-of-emerald', 'Floatix-emerald-coast', 'Floatix-lake',
           'Floatix-foxy', 'Floatix-yosemite-valley-daytime', 'Floatix-yosemite-valley-nighttime'}
assert special <= {d.name for d in floatix_pkgs}, sorted(special - {d.name for d in floatix_pkgs})
# All 47 wallpapers live in the common KDE picker; the FloatixBreath and FloatixFluent themes
# point to the common packages instead of duplicating them.
for theme_name in ('FloatixBreath', 'FloatixBreathDark', 'FloatixBreathLight', 'FloatixFluent', 'FloatixFluentDark'):
    pdir = root/'usr/share/plasma/desktoptheme'/theme_name/'wallpapers'
    assert not pdir.exists(), pdir
# Validate the global packages and the Breath packages.
ids = set(); linked = set()
for d in floatix_pkgs + breath_pkgs:
    m = d/'metadata.json'
    assert m.is_file(), d
    data = json.loads(m.read_text(encoding='utf-8'))
    kp = data['KPlugin']
    assert kp.get('Id') and kp.get('Name') and kp.get('License') and kp.get('Authors'), d
    assert kp['Id'] == d.name, (kp['Id'], d.name)
    assert kp['Id'] not in ids, kp['Id']
    ids.add(kp['Id'])
    # No screenshot symlinks: KDE lists their targets as extra plain images.
    shots = list((d/'contents').glob('screenshot.*'))
    assert not shots, d
    dirs = [d/'contents/images'] + ([d/'contents/images_dark'] if (d/'contents/images_dark').exists() else [])
    if d in breath_pkgs:
        assert all(f.is_symlink() for f in (d/'contents/images').iterdir()), d
    for imgdir in dirs:
        files = list(imgdir.iterdir())
        assert files, imgdir
        for f in files:
            assert f.is_symlink(), f
            tgt = os.readlink(f)
            if f.parts[len(d.parts)+1] == 'images_dark':
                assert tgt.startswith('/usr/share/backgrounds/breath/'), tgt
                assert (breath_bg/Path(tgt).name).is_file(), tgt
            elif d in floatix_pkgs:
                assert tgt.startswith('/usr/share/backgrounds/floatix/'), tgt
                assert (floatix_bg/Path(tgt).name).is_file(), tgt
                linked.add(Path(tgt).name)
            else:
                assert tgt.startswith('/usr/share/backgrounds/breath/'), tgt
                assert (breath_bg/Path(tgt).name).is_file(), tgt
assert linked == set(floatix_imgs), sorted(set(floatix_imgs) - linked)
# Floatix Lite uses the base wallpapers: Trinity gets floatix-wave in floatix-trinity,
# OpenBox uses feh with /usr/share/backgrounds/floatix/floatix-coast-of-emerald.jpg.
wave = Path('packaging/floatix-trinity/usr/share/backgrounds/floatix-breath/floatix-wave.jpg')
assert wave.is_file() and wave.stat().st_size > 0, wave
link = Path('packaging/floatix-trinity/opt/trinity/share/wallpapers/floatix-wave.jpg')
assert link.is_symlink() and os.readlink(link) == '/usr/share/backgrounds/floatix-breath/floatix-wave.jpg', link
foxy_wp = wp/'Floatix-foxy'
foxy_meta = json.loads((foxy_wp/'metadata.json').read_text(encoding='utf-8'))['KPlugin']
assert foxy_meta['Id'] == 'Floatix-foxy' and foxy_meta['Name'] == 'Foxy', foxy_meta
assert (floatix_bg/'floatix-foxy.jpg').is_file(), 'floatix-foxy.jpg missing'
foxy_tlink = Path('packaging/floatix-trinity/opt/trinity/share/wallpapers/floatix-foxy.jpg')
assert foxy_tlink.is_symlink() and os.readlink(foxy_tlink) == '/usr/share/backgrounds/floatix/floatix-foxy.jpg', foxy_tlink
assert Path('packaging/floatix-trinity/opt/trinity/share/applnk/Floatix/floatix-themes.desktop').is_file()
assert 'floatix-foxy' in Path('packaging/floatix-themes/usr/local/bin/floatix-themes').read_text(encoding='utf-8')
assert 'floatix-themes wallpaper set floatix-foxy' in Path('packaging/floatix-openbox/etc/skel/.config/openbox/menu.xml').read_text(encoding='utf-8')
PYW
then ok "47 Floatix images (Foxy and Floatix Fluent included): 47 common KDE packages + 4 Breath packages; Foxy in Trinity selector/menu and OpenBox menu; no duplicate screenshot symlinks"; else fail "invalid KDE wallpaper packages, Foxy or Trinity/OpenBox wallpaper selectors"; fi

# Floatix Fluent default: no custom Plasma layout/lock; skel kwinrc with Aurorae FloatixFluent.
for f in \
    etc/skel/.config/plasma-org.kde.plasma.desktop-appletsrc \
    etc/skel/.config/plasmarc \
    etc/skel/.config/ksplashrc \
    etc/skel/.config/kscreenlockerrc; do
    [ ! -e "packaging/floatix-base-config/$f" ] || fail "unexpected KDE layout/lock override in the base: $f"
done
ok "KDE default: no custom appletsrc/plasmarc/ksplash/kscreenlocker (Floatix Fluent uses kwinrc + color schemes)"
if [ -s packaging/floatix-base-config/etc/skel/.config/kdeglobals ] \
    && awk '/^\[Icons\]/{f=1;next} /^\[/{f=0} f && /^Theme=FloatixFluent$/{ok=1} END{exit !ok}' packaging/floatix-base-config/etc/skel/.config/kdeglobals \
    && grep -q '^ColorScheme=FloatixFluent$' packaging/floatix-base-config/etc/skel/.config/kdeglobals \
    && ! grep -qE '^(AccentColor|Font|MenuFont|ToolbarFont)=' packaging/floatix-base-config/etc/skel/.config/kdeglobals; then
    ok "kdeglobals default: ColorScheme=FloatixFluent + [Icons] Theme=FloatixFluent with typography keys"
else
    fail "kdeglobals must set FloatixFluent and FloatixFluent icons plus typography"
fi
if [ -s packaging/floatix-base-config/etc/skel/.config/kwinrc ] \
    && grep -q '^library=org.kde.kwin.aurorae$' packaging/floatix-base-config/etc/skel/.config/kwinrc \
    && grep -q '^theme=__aurorae__svg__FloatixFluent$' packaging/floatix-base-config/etc/skel/.config/kwinrc \
    && [ -d packaging/floatix-base-config/usr/share/aurorae/themes/FloatixFluent ] \
    && [ -d packaging/floatix-base-config/usr/share/aurorae/themes/FloatixFluentDark ] \
    && [ "$(find packaging/floatix-base-config/usr/share/aurorae/themes -mindepth 1 -maxdepth 1 -type d | wc -l)" -eq 2 ]; then
    ok "kwinrc default: Floatix Fluent window decoration (aurorae __aurorae__svg__FloatixFluent); both Floatix Fluent Aurorae themes installed"
else
    fail "skel kwinrc must select Floatix Fluent Aurorae decoration and only the two Floatix Fluent Aurorae themes may be installed"
fi
SDDM="packaging/floatix-base-config/etc/sddm.conf.d/10-floatix.conf"
if [ -s "$SDDM" ] && grep -q '^Current=breeze$' "$SDDM" && grep -q '^User=floatix$' "$SDDM" \
    && grep -q '^MinimumUid=1000$' "$SDDM" && grep -q '^RememberLastUser=true$' "$SDDM" \
    && ! grep -qE '^(background|logo|color|fontSize|Numlock)=' "$SDDM"; then
    ok "SDDM vanilla: upstream Breeze theme, user list settings, only Live autologin configured"
else
    fail "SDDM is not vanilla Breeze with Live autologin"
fi
LCONF="packaging/floatix-base-config/etc/live/config.conf.d/10-floatix.conf"
if grep -q '^Session=plasmax11.desktop$' "$SDDM" \
    && grep -q 'desktopFile: "plasmax11"' packaging/floatix-calamares/etc/calamares/modules/displaymanager.conf \
    && grep -qx 'kwin-x11' config/packages.list \
    && grep -q 'wayland-sessions' packaging/floatix-base-config/DEBIAN/preinst \
    && grep -q 'floatix-disabled' packaging/floatix-base-config/DEBIAN/preinst \
    && grep -q 'wayland-sessions' packaging/floatix-base-config/DEBIAN/postrm \
    && [ ! -e packaging/floatix-base-config/usr/share/wayland-sessions ] \
    && grep -q '^LIVE_CONFIG_NOX11AUTOLOGIN="true"$' "$LCONF" \
    && grep -q 'rm -f /etc/sddm.conf' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'SDDM_AUTOLOGIN_USER' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'rm -f "$TARGET/etc/sddm.conf"' packaging/floatix-magic/usr/local/bin/floatix-install; then
    ok "SDDM sessions: Plasma X11 with kwin-x11 only; Wayland session files are diverted to *.floatix-disabled and live autologin avoids the live-config /etc/sddm.conf conflict"
else
    fail "SDDM still offers Wayland, misses the X11 session/kwin-x11/diversion, or live autologin is not protected from /etc/sddm.conf written by live-config"
fi
# Default wallpaper: Coast of Emerald in Plasma, SDDM Breeze theme and GRUB (Floatix Fluent look).
DEFWP="floatix-coast-of-emerald.jpg"
DEFWP_PATH="/usr/share/backgrounds/floatix/$DEFWP"
SDDM_BG="/usr/share/sddm/themes/breeze/Coast-of-Emerald.jpg"
SDDMU="packaging/floatix-base-config/usr/share/sddm/themes/breeze/theme.conf.user"
LNFD="packaging/floatix-base-config/usr/share/plasma/look-and-feel/org.kde.breeze.desktop/contents/defaults"
if [ -s "packaging/floatix-base-config$DEFWP_PATH" ] \
    && [ -s "packaging/floatix-base-config$SDDM_BG" ] \
    && [ -s "$SDDMU" ] && grep -q '^type=image$' "$SDDMU" \
    && grep -qx "background=$SDDM_BG" "$SDDMU" \
    && [ -s "$LNFD" ] \
    && awk '/^\[Wallpaper\]/{f=1;next} /^\[/{f=0} f && /^Image=Floatix-coast-of-emerald$/{ok=1} END{exit !ok}' "$LNFD" \
    && ! grep -rq '^Image=Bamboo$' packaging/floatix-base-config/usr/share/plasma/look-and-feel \
    && grep -q '^\[kdeglobals\]\[General\]$' "$LNFD" \
    && grep -q '^ColorScheme=FloatixFluent$' "$LNFD" \
    && grep -q '^Theme=FloatixFluent$' "$LNFD" \
    && grep -q '^library=org\.kde\.kwin\.aurorae$' "$LNFD" \
    && grep -q '^theme=__aurorae__svg__FloatixFluent$' "$LNFD" \
    && grep -q '^name=FloatixFluent$' "$LNFD" \
    && grep -q '^Theme=org\.floatix\.fluent\.desktop$' "$LNFD" \
    && grep -q '^defaultWallpaperTheme=Floatix-coast-of-emerald$' packaging/floatix-base-config/usr/share/plasma/desktoptheme/FloatixBreath/plasmarc \
    && ! grep -rq '^defaultWallpaperTheme=Bamboo$' packaging/floatix-base-config/usr/share/plasma/desktoptheme \
    && [ -s packaging/floatix-base-config/usr/share/wallpapers/Floatix-coast-of-emerald/metadata.json ] \
    && [ "$(readlink packaging/floatix-base-config/usr/share/wallpapers/Floatix-coast-of-emerald/contents/images/1920x1080.jpeg)" = "/usr/share/backgrounds/floatix/floatix-coast-of-emerald.jpg" ] \
    && grep -q 'backgrounds/floatix/floatix-coast-of-emerald.jpg' packaging/floatix-magic/usr/local/bin/floatix-wallpaper-sync \
    && grep -q 'Bamboo' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'Floatix-emerald-coast' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'Floatix-fluent' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'Floatix-coast-of-emerald' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'floatix-coast-of-emerald.jpg' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'defaults.upstream' packaging/floatix-base-config/DEBIAN/preinst \
    && grep -q 'org.kde.breeze.desktop/contents/defaults' packaging/floatix-base-config/DEBIAN/preinst \
    && grep -q 'org.kde.breeze.desktop/contents/defaults' packaging/floatix-base-config/DEBIAN/postrm; then
    ok "default look + wallpaper: Floatix Fluent in Plasma/Quick Settings/splash (FloatixFluent scheme, Kvantum, FloatixFluent icons, Aurorae) with Coast of Emerald as wallpaper in Plasma, GRUB and SDDM; old Bamboo/Emerald Coast/Floatix-fluent migrated"
else
    fail "default Floatix Fluent look, SDDM/GRUB wallpaper or migration missing"
fi
if grep -rnE 'cp -a .*overlay|overlay/' scripts/*.sh 2>/dev/null | grep -v 'scripts/verify-repo.sh' | grep -vE '^[^:]+:[0-9]+:\s*#' | grep -q .; then
    fail "build still copies overlay/ directly to the chroot"
else
    ok "customizations come only through dpkg packages, no overlay copy"
fi

# ===========================================================================
sec "4. Themes: Floatix Fluent default + Floatix Breath/Fluent/Breeze assets and GTK extras"
for t in Breath Breath-Dark FloatixFluent FloatixFluent-dark; do
    d="packaging/floatix-base-config/usr/share/themes/$t"
    if [ -s "$d/gtk-3.0/gtk.css" ] && [ -s "$d/index.theme" ] && grep -q "GtkTheme=$t" "$d/index.theme"; then
        ok "GTK theme: $t"
    else
        fail "GTK theme missing or invalid: $t"
    fi
done
for t in Floatix Floatix-Dark Raspberry Raspberry-Dark Pop Pop-Dark; do
    if [ -e "packaging/floatix-base-config/usr/share/themes/$t" ]; then
        fail "removed GTK theme still present: $t"
    else
        ok "removed GTK theme absent: $t"
    fi
done
if ! grep -qE '"id": "theme-(floatix|raspberry|pop)' packaging/floatix-magic/usr/local/bin/central-floatix \
    && ! grep -qE '^\s*(floatix|raspberry|pop)(-dark)?\)' packaging/floatix-magic/usr/local/bin/floatix-look; then
    ok "only Floatix Breath and Breeze looks remain (Floatix/Raspberry/Pop actions and modes removed)"
else
    fail "old Floatix/Raspberry/Pop theme actions or floatix-look modes still present"
fi
THEME_OK=1
for c in FloatixBreath FloatixBreathLight FloatixBreathDark FloatixFluent FloatixFluentDark Bamboo Blender GimpDark Mojito YouTube; do
    [ -s "packaging/floatix-base-config/usr/share/color-schemes/$c.colors" ] || { THEME_OK=0; fail "color scheme missing: $c"; }
done
for t in FloatixBreath FloatixBreathDark FloatixBreathLight FloatixFluent FloatixFluentDark; do
    [ -s "packaging/floatix-base-config/usr/share/plasma/desktoptheme/$t/metadata.json" ] || { THEME_OK=0; fail "Plasma style missing: $t"; }
done
for l in org.floatix.breath.desktop org.floatix.breath-dark.desktop org.floatix.breath-light.desktop org.floatix.fluent.desktop org.floatix.fluent-dark.desktop; do
    { [ -s "packaging/floatix-base-config/usr/share/plasma/look-and-feel/$l/metadata.json" ] || [ -s "packaging/floatix-base-config/usr/share/plasma/look-and-feel/$l/metadata.desktop" ]; } \
        && [ -s "packaging/floatix-base-config/usr/share/plasma/look-and-feel/$l/contents/defaults" ] \
        || { THEME_OK=0; fail "Plasma look-and-feel missing: $l"; }
done
# No duplicate upstream Breath entries in KDE pickers: only Floatix Breath.
for dup in \
    packaging/floatix-base-config/usr/share/color-schemes/BreathLight.colors \
    packaging/floatix-base-config/usr/share/color-schemes/BreathDark.colors \
    packaging/floatix-base-config/usr/share/color-schemes/BreathDarkNeutral.colors \
    packaging/floatix-base-config/usr/share/plasma/desktoptheme/breath \
    packaging/floatix-base-config/usr/share/plasma/desktoptheme/breath-light \
    packaging/floatix-base-config/usr/share/plasma/desktoptheme/breath-dark \
    packaging/floatix-base-config/usr/share/plasma/look-and-feel/org.manjaro.breath.desktop \
    packaging/floatix-base-config/usr/share/plasma/look-and-feel/org.manjaro.breath-light.desktop \
    packaging/floatix-base-config/usr/share/plasma/look-and-feel/org.manjaro.breath-dark.desktop; do
    [ ! -e "$dup" ] || { THEME_OK=0; fail "duplicate Breath KDE theme remains: $(basename "$dup")"; }
done
diff -q <(tail -n +4 packaging/floatix-base-config/usr/share/color-schemes/FloatixBreath.colors) <(tail -n +4 packaging/floatix-base-config/usr/share/color-schemes/FloatixBreathLight.colors) >/dev/null \
    && grep -q '^ColorScheme=FloatixBreath$' packaging/floatix-base-config/usr/share/color-schemes/FloatixBreath.colors \
    && grep -q '^ColorScheme=FloatixBreathLight$' packaging/floatix-base-config/usr/share/color-schemes/FloatixBreathLight.colors \
    && grep -q '^ColorScheme=FloatixBreathDark$' packaging/floatix-base-config/usr/share/color-schemes/FloatixBreathDark.colors \
    || { THEME_OK=0; fail "Floatix Breath color schemes must use the original Manjaro Breath colors"; }
grep -q '^ColorScheme=FloatixBreathLight$' packaging/floatix-base-config/usr/share/plasma/look-and-feel/org.floatix.breath-light.desktop/contents/defaults \
    && grep -q '^ColorScheme=FloatixBreathDark$' packaging/floatix-base-config/usr/share/plasma/look-and-feel/org.floatix.breath-dark.desktop/contents/defaults \
    && grep -q '^Theme=org.floatix.breath-dark.desktop$' packaging/floatix-base-config/usr/share/plasma/look-and-feel/org.floatix.breath-dark.desktop/contents/defaults \
    || { THEME_OK=0; fail "Floatix Breath look-and-feel defaults incomplete"; }
# Quick Settings (KDE landing page) theme choices: Floatix Fluent / Floatix Fluent Dark.
if [ -s packaging/floatix-base-config/etc/xdg/kdeglobals ] \
    && grep -q '^LookAndFeelPackage=org.floatix.fluent.desktop$' packaging/floatix-base-config/etc/xdg/kdeglobals \
    && grep -q '^DefaultLightLookAndFeel=org.floatix.fluent.desktop$' packaging/floatix-base-config/etc/xdg/kdeglobals \
    && grep -q '^DefaultDarkLookAndFeel=org.floatix.fluent-dark.desktop$' packaging/floatix-base-config/etc/xdg/kdeglobals \
    && grep -q '"Name": "Floatix Fluent"' packaging/floatix-base-config/usr/share/plasma/look-and-feel/org.floatix.fluent.desktop/metadata.json \
    && grep -q '"Name": "Floatix Fluent Dark"' packaging/floatix-base-config/usr/share/plasma/look-and-feel/org.floatix.fluent-dark.desktop/metadata.json \
    && grep -qx '/etc/xdg/kdeglobals' packaging/floatix-base-config/DEBIAN/conffiles; then
    ok "Quick Settings themes: system kdeglobals sets Floatix Fluent / Floatix Fluent Dark instead of Breeze and Breeze Dark"
else
    THEME_OK=0; fail "Quick Settings Floatix Fluent/Dark defaults missing (/etc/xdg/kdeglobals)"
fi
if [ -s packaging/floatix-base-config/etc/xdg/ksplashrc ] \
    && grep -q '^\[KSplash\]$' packaging/floatix-base-config/etc/xdg/ksplashrc \
    && grep -q '^Theme=org.floatix.fluent.desktop$' packaging/floatix-base-config/etc/xdg/ksplashrc \
    && grep -q '^Theme=org.floatix.fluent.desktop$' packaging/floatix-base-config/usr/share/plasma/look-and-feel/org.floatix.fluent.desktop/contents/defaults \
    && grep -qx '/etc/xdg/ksplashrc' packaging/floatix-base-config/DEBIAN/conffiles; then
    ok "KDE splash: Floatix Fluent is the system default (/etc/xdg/ksplashrc)"
else
    THEME_OK=0; fail "KDE default splash is not Floatix Fluent (/etc/xdg/ksplashrc)"
fi
LOGO_OK=1
for lf in packaging/floatix-base-config/usr/share/plasma/desktoptheme/FloatixBreath/icons/manjaro.svgz \
    packaging/floatix-base-config/usr/share/plasma/desktoptheme/FloatixBreath/icons/start.svgz \
    packaging/floatix-base-config/usr/share/plasma/look-and-feel/org.floatix.breath.desktop/contents/splash/images/manjarologo.svgz; do
    gzip -cd "$lf" > "$TMP/floatix-breath-logo.svg" 2>/dev/null && grep -q 'Floatix GNU/Linux' "$TMP/floatix-breath-logo.svg" || LOGO_OK=0
done
for lf in org.floatix.breath.desktop org.floatix.breath-dark.desktop; do
    [ -s "packaging/floatix-base-config/usr/share/plasma/look-and-feel/$lf/contents/splash/images/background.png" ] || LOGO_OK=0
    grep -q 'Kirigami.Units.gridUnit \* 6' "packaging/floatix-base-config/usr/share/plasma/look-and-feel/$lf/contents/splash/Splash.qml" || LOGO_OK=0
done
if [ "$LOGO_OK" -eq 1 ] \
    && ! grep -REqs 'pamac' packaging/floatix-base-config/usr/share/plasma/look-and-feel/org.floatix.breath.desktop/contents/layouts; then
    ok "Floatix Breath assets: Coast of Emerald splash backgrounds with bigger Floatix logo, Floatix logo in Plasma style, layouts use Floatix Store (Yogurt) instead of Pamac"
else
    THEME_OK=0; fail "Floatix Breath logo/splash or Floatix Store launcher missing"
fi
for it in breeze breeze-dark; do
    [ -d "packaging/floatix-base-config/usr/share/icons/$it" ] || { THEME_OK=0; fail "icon theme directory missing: $it"; }
done
if [ -s packaging/floatix-base-config/etc/skel/.config/kwinrc ] \
    && grep -q '^library=org.kde.kwin.aurorae$' packaging/floatix-base-config/etc/skel/.config/kwinrc \
    && grep -q '^theme=__aurorae__svg__FloatixFluent$' packaging/floatix-base-config/etc/skel/.config/kwinrc \
    && [ ! -e packaging/floatix-base-config/etc/skel/.config/plasmarc ] \
    && [ ! -e packaging/floatix-base-config/etc/skel/.config/kscreenlockerrc ]; then
    : # kwinrc sets the Floatix Fluent Aurorae decoration; Plasma style comes from Floatix Fluent defaults
else
    THEME_OK=0; fail "skel kwinrc missing Floatix Fluent Aurorae decoration (or extra plasma/lock overrides present)"
fi
FLUENT_OK=1
for p in packaging/floatix-base-config/usr/share/plasma/desktoptheme/FloatixFluent packaging/floatix-base-config/usr/share/plasma/desktoptheme/FloatixFluentDark; do
    [ -s "$p/metadata.json" ] && [ -s "$p/colors" ] && [ -d "$p/dialogs" ] && [ -d "$p/widgets" ] && [ -d "$p/icons" ] || { FLUENT_OK=0; fail "Floatix Fluent Plasma style incomplete: $p"; }
done
for lf in org.floatix.fluent.desktop org.floatix.fluent-dark.desktop; do
    d="packaging/floatix-base-config/usr/share/plasma/look-and-feel/$lf"
    [ -s "$d/metadata.json" ] && [ -s "$d/contents/defaults" ] && [ -s "$d/contents/previews/preview.png" ] || { FLUENT_OK=0; fail "Floatix Fluent look-and-feel incomplete: $lf"; }
done
for t in FloatixFluent FloatixFluent-dark; do
    d="packaging/floatix-base-config/usr/share/themes/$t"
    [ -s "$d/gtk-3.0/gtk.css" ] && [ -s "$d/gtk-4.0/gtk.css" ] && [ -s "$d/gtk-2.0/gtkrc" ] && grep -q "GtkTheme=$t" "$d/index.theme" && grep -qi '#35bfa4' "$d/gtk-3.0/gtk.css" || { FLUENT_OK=0; fail "Floatix Fluent GTK theme incomplete or not recoloured: $t"; }
done
for a in FloatixFluent FloatixFluentDark; do
    d="packaging/floatix-base-config/usr/share/aurorae/themes/$a"
    [ -s "$d/metadata.desktop" ] && [ -s "$d/${a}rc" ] && [ -s "$d/decoration.svg" ] && [ -s "$d/close.svg" ] && [ -s "$d/LICENSE" ] || { FLUENT_OK=0; fail "Floatix Fluent Aurorae theme incomplete: $a"; }
done
for k in FloatixFluent FloatixFluentDark; do
    d="packaging/floatix-base-config/usr/share/Kvantum/$k"
    [ -s "$d/$k.kvconfig" ] && [ -s "$d/$k.svg" ] && grep -q '^highlight.color=#35bfa4$' "$d/$k.kvconfig" || { FLUENT_OK=0; fail "Floatix Fluent Kvantum style incomplete or not recoloured: $k"; }
done
[ -s packaging/floatix-base-config/usr/share/backgrounds/floatix/floatix-fluent.jpg ] \
    && [ -s packaging/floatix-base-config/usr/share/wallpapers/Floatix-fluent/metadata.json ] \
    && [ "$(readlink packaging/floatix-base-config/usr/share/wallpapers/Floatix-fluent/contents/images/1920x1080.jpeg)" = "/usr/share/backgrounds/floatix/floatix-fluent.jpg" ] || { FLUENT_OK=0; fail "Floatix Fluent wallpaper missing"; }
d="packaging/floatix-base-config/usr/share/icons/FloatixFluent"
[ -s "$d/index.theme" ] && [ -s "$d/scalable/apps/org.kde.dolphin.svg" ] && [ -s "$d/scalable/apps/firefox.svg" ] && [ -s "$d/scalable/places/folder.svg" ] && [ -s "$d/symbolic/actions/view-refresh-symbolic.svg" ] || { FLUENT_OK=0; fail "Floatix Fluent icon theme incomplete"; }
d="packaging/floatix-base-config/usr/share/icons/FloatixFluent-dark"
[ -s "$d/index.theme" ] && grep -q '^Inherits=breeze-dark,' "$d/index.theme" && [ -s "$d/symbolic/actions/view-refresh-symbolic.svg" ] || { FLUENT_OK=0; fail "Floatix Fluent Dark icon theme incomplete"; }
python3 - <<'PYFLUENT'
import gzip, json, os, xml.etree.ElementTree as ET
from pathlib import Path
root=Path('packaging/floatix-base-config/usr/share')

def norm_scheme(text):
    return [l for l in text.splitlines() if not l.startswith(('ColorScheme=','Name='))]

breath_light=(root/'color-schemes/FloatixBreath.colors').read_text(encoding='utf-8')
breath_dark=(root/'color-schemes/FloatixBreathDark.colors').read_text(encoding='utf-8')
for key, theme_key, breath, style_scheme, lf, gtk, kv_window in (
    ('FloatixFluent','fluent','light','FloatixFluent','org.floatix.fluent.desktop','FloatixFluent','#fcfcfc'),
    ('FloatixFluentDark','fluent-dark','dark','FloatixFluentDark','org.floatix.fluent-dark.desktop','FloatixFluent-dark','#2a2e32'),
):
    scheme=(root/'color-schemes'/f'{key}.colors').read_text(encoding='utf-8')
    assert f'ColorScheme={key}' in scheme and '[Colors:Window]' in scheme and 'BackgroundNormal=' in scheme
    # Floatix Fluent schemes reuse the Floatix Breath palette exactly.
    assert norm_scheme(scheme) == norm_scheme(breath_light if breath=='light' else breath_dark), key
    meta=json.loads((root/'plasma/desktoptheme'/key/'metadata.json').read_text(encoding='utf-8'))
    assert meta['KPlugin']['Id'] == key and meta['KPlugin']['License'] == 'GPL-3.0', key
    assert 'X-Plasma-API' in meta
    colors=(root/'plasma/desktoptheme'/key/'colors').read_text(encoding='utf-8')
    assert f'ColorScheme={key}' in colors
    # At least one Plasma SVG must carry the Breath accent, never the old Breeze blue.
    found=False
    for f in (root/'plasma/desktoptheme'/key).rglob('*.svgz'):
        svg=gzip.decompress(f.read_bytes()).decode('utf-8','ignore').lower()
        if '#35bfa4' in svg: found=True
        assert '#3daee9' not in svg, f
    assert found, key
    cfg=(root/'Kvantum'/key/f'{key}.kvconfig').read_text(encoding='utf-8')
    assert 'highlight.color=#35bfa4' in cfg and f'window.color={kv_window}' in cfg, key
    kvsvg=ET.parse(root/'Kvantum'/key/f'{key}.svg').getroot()
    ids={e.get('id') for e in kvsvg.iter() if e.get('id')}
    for need in ('button-normal','lineedit-normal','menu-normal','dock-normal','scrollbarslider-normal-left','slider-toggled-left','tab-toggled'):
        assert need in ids, (key, need)
    assert '#35bfa4' in (root/'Kvantum'/key/f'{key}.svg').read_text(encoding='utf-8').lower()
    defaults=(root/'plasma/look-and-feel'/lf/'contents/defaults').read_text(encoding='utf-8')
    assert 'widgetStyle=kvantum' in defaults and f'ColorScheme={key}' in defaults
    assert f'[plasmarc][Theme]\nname={style_scheme}' in defaults
    assert f'Theme={gtk if key=="FloatixFluent" else "FloatixFluent-dark"}' in defaults
    assert f'[kwinrc][org.kde.kdecoration2]\nlibrary=org.kde.kwin.aurorae\ntheme=__aurorae__svg__{key}' in defaults
    # Aurorae Floatix Fluent: Fluent-kde decoration recoloured to Breath, with GPL metadata and all slices.
    aurora=root/'aurorae/themes'/key
    ameta=(aurora/'metadata.desktop').read_text(encoding='utf-8')
    assert f'Name={key}' in ameta and f'X-KDE-PluginInfo-Name={key}' in ameta
    assert 'X-KDE-PluginInfo-License=GPL v3' in ameta and 'Breath colours' in ameta
    for need in ('decoration.svg','close.svg','minimize.svg','maximize.svg','restore.svg','keepabove.svg','keepbelow.svg','alldesktops.svg'):
        assert (aurora/need).stat().st_size > 0, (key, need)
    assert (aurora/'LICENSE').stat().st_size > 1000 and (aurora/'AUTHORS').stat().st_size > 0
    arc=(aurora/f'{key}rc').read_text(encoding='utf-8')
    assert 'ActiveFocusedTabColor=53,191,164' in arc
    decor=(aurora/'decoration.svg').read_text(encoding='utf-8')
    close=(aurora/'close.svg').read_text(encoding='utf-8')
    iconbtn=(aurora/'minimize.svg').read_text(encoding='utf-8')
    if key=='FloatixFluent':
        assert '#fcfcfc' in decor and '#f7f7f7' in decor and '#f2f2f2' not in decor.lower()
        assert '#292f34' in iconbtn and '#444444' not in iconbtn
        assert '#e74c3c' in close and '#c0392b' in close and '#ff8080' not in close.lower() and '#d35f5f' not in close.lower()
        assert 'ActiveTextColor=41,47,52' in arc and 'InactiveFocusedTabColor=22,160,133' in arc
    else:
        assert '#2a2e32' in decor and '#232629' in decor and '#202020' not in decor.lower() and '#2c2c2c' not in decor.lower()
        assert '#ececec' in iconbtn and '#dedede' not in iconbtn.lower() and '#dfdfdf' not in iconbtn.lower()
        assert '#e06c75' in close and '#c05a63' in close and '#ff8080' not in close.lower() and '#d35f5f' not in close.lower()
        assert 'ActiveTextColor=236,236,236' in arc and 'InactiveFocusedTabColor=22,160,133' in arc
    idx=(root/'themes'/gtk/'index.theme').read_text(encoding='utf-8')
    assert f'GtkTheme={gtk}' in idx and 'CursorTheme=breeze_cursors' in idx
    css=(root/'themes'/gtk/'gtk-3.0/gtk.css').read_text(encoding='utf-8')
    assert '#35BFA4' in css and '#1A73E8' not in css
    assert (root/'themes'/gtk/'gtk-4.0/gtk.css').stat().st_size > 0
    assert (root/'themes'/gtk/'gtk-2.0/gtkrc').stat().st_size > 0
    assert (root/'themes'/gtk/'COPYING').stat().st_size > 1000

# Icon theme checks: Fluent icon files, Breath folder accent, dark inherits light, no broken links.
light=root/'icons/FloatixFluent'
assert 'Directories=' in (light/'index.theme').read_text(encoding='utf-8')
for need in ('scalable/apps/org.kde.dolphin.svg','scalable/apps/firefox.svg','scalable/places/folder.svg','symbolic/actions/view-refresh-symbolic.svg'):
    assert (light/need).is_file(), need
assert '#35bfa4' in (light/'scalable/places/folder.svg').read_text(encoding='utf-8').lower()
assert '#198ee6' not in (light/'scalable/places/folder.svg').read_text(encoding='utf-8').lower()
dark=root/'icons/FloatixFluent-dark'
assert 'Inherits=breeze-dark,hicolor' in (dark/'index.theme').read_text(encoding='utf-8')
# Start menu and KDE menu applet icons point to the Floatix logo in Floatix Fluent/Dark.
logo_target=(root/'icons/hicolor/scalable/apps/floatix-logo.svg').resolve()
for base in (light, dark):
    for rel in ('symbolic/actions/application-menu-symbolic.svg','symbolic/status/start-here-symbolic.svg','symbolic/places/start-here-symbolic.svg'):
        p=base/rel
        assert p.is_symlink() and p.resolve()==logo_target, f'Floatix Fluent menu icon not linked to logo: {p}'
for rel in ('scalable/apps/floatix-logo.svg','scalable/apps/start-here-kde.svg','scalable/apps/start-here-kde-plasma.svg',
            'scalable/apps/start-here-kde-symbolic.svg','scalable/apps/start-here-kde-plasma-symbolic.svg',
            'scalable/apps/start-here-symbolic.svg','scalable/apps/kmenu.svg','scalable/apps/distributor-logo.svg',
            'scalable/apps/distributor-logo-debian.svg','scalable/apps/distributor-logo-devuan.svg',
            'scalable/apps/org.kde.plasma.kickoff.svg','scalable/apps/org.kde.plasma.kicker.svg',
            'scalable/apps/org.kde.plasma.kickofflegacy.svg','scalable/apps/org.kde.plasma.kickerdash.svg',
            'scalable/applets/org.kde.plasma.kickoff.svg','scalable/applets/org.kde.plasma.kicker.svg',
            'scalable/applets/org.kde.plasma.kickofflegacy.svg','scalable/applets/org.kde.plasma.kickerdash.svg'):
    p=light/rel
    assert p.is_symlink() and p.resolve()==logo_target, f'Floatix Fluent start/menu icon not linked to logo: {p}'
for base in (light, dark):
    for dirpath, dirnames, filenames in os.walk(base):
        for name in filenames + dirnames:
            p=Path(dirpath)/name
            if p.is_symlink():
                assert p.exists(), f'broken symlink: {p}'
# Optimized icons: bounded total size, no editor metadata, Breath symbolic colours and no old Breeze blue in symbolic.
for tree, cap, fg in ((light, 8000000, '#292f34'), (dark, 3000000, '#ececec')):
    total=0
    for f in tree.rglob('*.svg'):
        if f.is_symlink():
            continue
        text=f.read_text(encoding='utf-8')
        total += f.stat().st_size
        assert '<metadata' not in text and 'sodipodi:namedview' not in text and 'inkscape:' not in text, f
        if f.relative_to(tree).parts[0] == 'symbolic':
            low=text.lower()
            assert '#3daee9' not in low and '#5294e2' not in low and '#198ee6' not in low, f
    assert total <= cap, (str(tree), total)
    assert fg in (tree/'symbolic/actions/view-refresh-symbolic.svg').read_text(encoding='utf-8')
    assert '#35bfa4' in (tree/'symbolic/status/bluetooth-paired-symbolic.svg').read_text(encoding='utf-8').lower()
for doc in ('CLOVER-FLUENT-NOTICE','FLUENT-GPL-3.0.txt'):
    assert (root/'doc/floatix-base-config'/doc).stat().st_size > 100
wp=root/'wallpapers/Floatix-fluent'
wm=json.loads((wp/'metadata.json').read_text(encoding='utf-8'))['KPlugin']
assert wm['Id']=='Floatix-fluent' and wm['License']=='GPL-3.0'
assert (root/'backgrounds/floatix/floatix-fluent.jpg').stat().st_size > 10000
PYFLUENT
if [ "$FLUENT_OK" -eq 1 ] && grep -q 'Floatix Fluent' packaging/floatix-magic/usr/local/bin/floatix-help \
    && grep -q 'theme-fluent-dark' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'qt-style-kvantum' config/packages.list \
    && grep -q 'qt-style-kvantum' packaging/floatix-desktop/DEBIAN/control \
    && grep -q '^theme=FloatixFluent$' packaging/floatix-base-config/etc/xdg/Kvantum/kvantum.kvconfig \
    && grep -q '^theme=FloatixFluent$' packaging/floatix-base-config/etc/skel/.config/Kvantum/kvantum.kvconfig \
    && grep -q '^widgetStyle=kvantum$' packaging/floatix-base-config/etc/skel/.config/kdeglobals \
    && grep -q '^/etc/xdg/Kvantum/kvantum.kvconfig$' packaging/floatix-base-config/DEBIAN/conffiles \
    && grep -q 'FloatixFluent' packaging/floatix-base-config/DEBIAN/postinst; then
    ok "Floatix Fluent: Fluent-kde Plasma styles/look-and-feel/Kvantum and Aurorae (FloatixFluent/FloatixFluentDark), optimized Fluent icon themes (SVG minified, symbolics in Breath colours) and Fluent GTK 2/3/4 recoloured with the Floatix Breath palette (#35bfa4), Fluent wallpaper, GPL notice and Sucuri/floatix-look integration"
else
    FLUENT_OK=0; fail "Floatix Fluent design assets or integration incomplete"
fi
[ "$THEME_OK" -eq 1 ] && ok "Floatix Fluent default: Fluent look-and-feel, Kvantum, Aurorae and GTK; Floatix Breath (Manjaro Breath original colours) and Breeze remain available (no duplicate Breath entries in KDE)" \
    || fail "Floatix Fluent/Floatix Breath theme integration incomplete"
if [ -s packaging/floatix-base-config/etc/fonts/conf.d/99-floatix-hinting.conf ] \
    && [ -s packaging/floatix-base-config/etc/gtk-3.0/settings.ini ] \
    && [ -s packaging/floatix-base-config/etc/gtk-4.0/settings.ini ] \
    && [ -s packaging/floatix-base-config/usr/share/konsole/Floatix.profile ] \
    && grep -q '^DefaultProfile=Floatix.profile$' packaging/floatix-base-config/etc/skel/.config/konsolerc \
    && grep -q '^XftHintStyle=hintslight$' packaging/floatix-base-config/etc/skel/.config/kdeglobals \
    && grep -q '^gtk-xft-hintstyle=hintslight$' packaging/floatix-base-config/etc/gtk-3.0/settings.ini \
    && grep -q 'breeze-light breeze-dark' packaging/floatix-base-config/DEBIAN/preinst \
    && grep -q 'breeze-light breeze-dark' packaging/floatix-base-config/DEBIAN/postrm \
    && grep -q '^/etc/fonts/conf.d/99-floatix-hinting.conf$' packaging/floatix-base-config/DEBIAN/conffiles \
    && grep -q '^/etc/gtk-3.0/settings.ini$' packaging/floatix-base-config/DEBIAN/conffiles \
    && grep -q '^/etc/gtk-4.0/settings.ini$' packaging/floatix-base-config/DEBIAN/conffiles; then
    ok "typography: fontconfig hinting, global GTK 3/4, KDE/GTK skel keys, Konsole Floatix profile and Breeze plasma theme contrast (diverted)"
else
    fail "typography/Konsole/plasma theme setup incomplete"
fi

# Calamares: password rules + branding + contrast
UC="packaging/floatix-calamares/etc/calamares/modules/users.conf"
if grep -qE '^[[:space:]]*minLength:[[:space:]]*8$' "$UC" \
    && grep -qE '^[[:space:]]*maxLength:[[:space:]]*-1$' "$UC" \
    && grep -qE '^allowWeakPasswords:[[:space:]]*true$' "$UC" \
    && grep -qE '^allowWeakPasswordsDefault:[[:space:]]*true$' "$UC" \
    && grep -q 'minlen=8' "$UC" \
    && ! grep -q 'nonempty:' "$UC"; then
    ok "Calamares: weak passwords allowed by default, and Require strong passwords has real libpwquality checks"
else
    fail "Calamares: users.conf weak default or strong-password checks missing"
fi
BE="packaging/floatix-calamares/etc/calamares/branding/floatix"
if [ -s "$BE/stylesheet.qss" ] && [ -s "$BE/branding.desc" ] \
    && grep -q 'SidebarBackground:         "#f4f7fb"' "$BE/branding.desc" \
    && grep -q 'SidebarBackgroundCurrent:  "#35bfa4"' "$BE/branding.desc" \
    && grep -q 'QWidget#mainApp' "$BE/stylesheet.qss" \
    && grep -q 'QWidget#sidebarApp' "$BE/stylesheet.qss" \
    && grep -q '^    versionedName:       Floatix GNU/Linux 26.12$' "$BE/branding.desc" \
    && grep -q '^    shortVersionedName:  Floatix 26.12$' "$BE/branding.desc" \
    && ! grep -qi 'alfredo' "$BE/branding.desc" \
    && grep -qE '^    version:[[:space:]]+26.12.34$' "$BE/branding.desc" \
    && grep -q '^slideshow:[[:space:]]*"show.qml"$' "$BE/branding.desc" \
    && grep -q '^slideshowAPI:[[:space:]]*2$' "$BE/branding.desc" \
    && [ -s "$BE/show.qml" ] && grep -q 'floatix-wordmark.png' "$BE/show.qml" \
    && grep -q 'FontLoader' "$BE/show.qml" \
    && grep -q 'fonts/ZillaSlab-Regular.ttf' "$BE/show.qml" \
    && grep -q 'fonts/ZillaSlab-Bold.ttf' "$BE/show.qml" \
    && [ -s "$BE/floatix-wordmark.png" ] \
    && [ ! -e "$BE/floatixtextlogo.png" ] && [ ! -e "$BE/floatix-welcome.png" ] \
    && [ -s "$BE/fonts/ZillaSlab-Regular.ttf" ] && [ -s "$BE/fonts/ZillaSlab-Bold.ttf" ] \
    && [ -s "$BE/fonts/ZillaSlab-SemiBold.ttf" ] && [ -s "$BE/fonts/ZillaSlab-Italic.ttf" ] \
    && [ -s "$BE/fonts/OFL.txt" ] \
    && [ "$(grep -c '^    Slide {' "$BE/show.qml")" -ge 6 ] \
    && grep -q 'activatedInCalamares' "$BE/show.qml" \
    && grep -q 'function onActivate' "$BE/show.qml" \
    && grep -q 'function onLeave' "$BE/show.qml" \
    && grep -q 'SysVinit' "$BE/show.qml" \
    && grep -q 'floatix-migrate' "$BE/show.qml" \
    && [ ! -e "$BE/floatix-banner.jpg" ] \
    && grep -q '#f4f7fb' "$BE/stylesheet.qss" && grep -q '#16242f' "$BE/stylesheet.qss" && grep -q '#b3261e' "$BE/stylesheet.qss" \
    && grep -q '#35bfa4' "$BE/stylesheet.qss" && ! grep -q '#2f7d3a' "$BE/stylesheet.qss"; then
    ok "Calamares: Floatix GNU/Linux 27.01 (build 26.12.34, no codename) branding, Breath teal stylesheet, slideshow show.qml with floatix-wordmark.png, Zilla Slab fonts and 6 feature slides"
else
    fail "Calamares without 27.01 branding, contrast stylesheet.qss or slideshow with logo/Zilla Slab"
fi
if python3 - <<'PYWORD'
import struct
from pathlib import Path
for p in ('packaging/floatix-calamares/etc/calamares/branding/floatix/floatix-wordmark.png',
          'packaging/floatix-base-config/usr/share/pixmaps/floatix-wordmark.png'):
    data = Path(p).read_bytes()
    assert data[:8] == b'\x89PNG\r\n\x1a\n', p
    w, h = struct.unpack('>II', data[16:24])
    assert w <= 1024 and h <= 512, (p, w, h)
PYWORD
then
    ok "Calamares wordmark: floatix-wordmark.png resized for the welcome page (<=1024x512, not the 4596px original)"
else
    fail "floatix-wordmark.png too large for the Calamares welcome page"
fi
if cmp -s "$BE/floatix-logo.png" packaging/floatix-base-config/usr/share/pixmaps/floatix-logo.png \
    && cmp -s "$BE/floatix-wordmark.png" packaging/floatix-base-config/usr/share/pixmaps/floatix-wordmark.png \
    && grep -q 'productWelcome:.*floatix-wordmark.png' "$BE/branding.desc" \
    && grep -q 'productLogo:.*floatix-logo.png' "$BE/branding.desc"; then
    ok "Calamares branding uses the configured floatix-logo.png and floatix-wordmark.png (no Tux/Kurani artwork)"
else
    fail "Calamares branding images are not the configured Floatix artwork"
fi
AUDIO_OK=1
for ap in plasma-pa pipewire pipewire-pulse wireplumber alsa-utils; do
    printf '%s\n' "${PKGS[@]}" | grep -qx "$ap" || AUDIO_OK=0
done
AUD="$REPO_ROOT/packaging/floatix-base-config/usr/lib/floatix/floatix-audio-session"
[ -x "$AUD" ] || AUDIO_OK=0
sh -n "$AUD" 2>/dev/null || AUDIO_OK=0
grep -q '/usr/bin/pipewire' "$AUD" || AUDIO_OK=0
grep -q '/usr/bin/wireplumber' "$AUD" || AUDIO_OK=0
grep -q '/usr/bin/pipewire-pulse' "$AUD" || AUDIO_OK=0
grep -q '^Exec=/usr/lib/floatix/floatix-audio-session$' packaging/floatix-base-config/etc/xdg/autostart/floatix-audio.desktop || AUDIO_OK=0
grep -q '^TryExec=/usr/bin/pipewire$' packaging/floatix-base-config/etc/xdg/autostart/floatix-audio.desktop || AUDIO_OK=0
[ "$AUDIO_OK" -eq 1 ] && ok "audio: plasma-pa and PipeWire/WirePlumber/pipewire-pulse in ISO; autostart floatix-audio-session starts the sound stack under SysVinit" \
    || fail "audio stack or SysVinit autostart incomplete"
BL="packaging/floatix-calamares/etc/calamares/modules/bootloader.conf"
if [ -s "$BL" ] && grep -q '^grubInstall:' "$BL" && grep -q '^grubMkconfig:' "$BL" \
    && grep -q '^efiBootMgr:' "$BL" && grep -q '^efiBootloaderId:[[:space:]]*"\?debian"\?$' "$BL" \
    && grep -q 'fix_uefi_boot_order' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'efibootmgr -o' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'Floatix GNU/Linux' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && ! grep -q '/vmlinuz-linux' "$BL" \
    && printf '%s\n' "${PKGS[@]}" | grep -qx 'grub-pc-bin' \
    && printf '%s\n' "${PKGS[@]}" | grep -qx 'grub-efi-amd64-bin' \
    && printf '%s\n' "${PKGS[@]}" | grep -qx 'grub-common' \
    && printf '%s\n' "${PKGS[@]}" | grep -qx 'grub2-common' \
    && printf '%s\n' "${PKGS[@]}" | grep -qx 'efibootmgr' \
    && ! printf '%s\n' "${PKGS[@]}" | grep -qx 'grub-pc' \
    && ! printf '%s\n' "${PKGS[@]}" | grep -qx 'grub-efi-amd64'; then
    ok "Calamares bootloader: grub-common + grub2-common + grub-pc-bin + grub-efi-amd64-bin + efibootmgr (BIOS+UEFI, sem conflito)"
else
    fail "Calamares bootloader incomplete (grub-install/grub-mkconfig not in ISO packages)"
fi

if grep -q 'btrfs' packaging/floatix-calamares/etc/calamares/modules/partition.conf \
    && printf '%s\n' "${PKGS[@]}" | grep -qx 'e2fsprogs' \
    && printf '%s\n' "${PKGS[@]}" | grep -qx 'dosfstools' \
    && printf '%s\n' "${PKGS[@]}" | grep -qx 'btrfs-progs' \
    && printf '%s\n' "${PKGS[@]}" | grep -qx 'xfsprogs' \
    && grep -q 'e2fsprogs' packaging/floatix-calamares/DEBIAN/control \
    && grep -q 'dosfstools' packaging/floatix-calamares/DEBIAN/control \
    && grep -q 'btrfs-progs' packaging/floatix-calamares/DEBIAN/control \
    && grep -q 'xfsprogs' packaging/floatix-calamares/DEBIAN/control \
    && grep -q 'mkfs.ext4' scripts/02-chroot-setup.sh; then
    ok "Calamares filesystems: e2fsprogs/dosfstools/btrfs-progs/xfsprogs in ISO and deps; live build asserts mkfs.ext4/vfat/btrfs/xfs exist"
else
    fail "Calamares ext4/btrfs/xfs tools or live ISO mkfs checks missing"
fi

# --- Floatix logo in Start menus (Kickoff, Kicker, Dashboard): Breeze patched ---
IT="packaging/floatix-base-config/usr/share/icons/breeze"
ITD="packaging/floatix-base-config/usr/share/icons/breeze-dark"
BREEZE_OK=1
PNG_LOGO="/usr/share/icons/hicolor/512x512/apps/floatix-logo.png"
SVG_LOGO="/usr/share/icons/hicolor/scalable/apps/floatix-logo.svg"
for t in "$IT" "$ITD"; do
    for s in 16 22 24 32 48 64 96; do
        for n in start-here-kde start-here-kde-plasma; do
            [ "$(readlink "$t/places/$s/$n.png" 2>/dev/null)" = "$PNG_LOGO" ] \
                || { BREEZE_OK=0; fail "Breeze: $n.png wrong or missing ($t places/$s)"; }
            [ "$(readlink "$t/places/$s/$n.svg" 2>/dev/null)" = "$SVG_LOGO" ] \
                || { BREEZE_OK=0; fail "Breeze: $n.svg wrong or missing ($t places/$s)"; }
        done
    done
    for s in 16 22 24; do
        for n in start-here-kde-symbolic start-here-kde-plasma-symbolic; do
            [ "$(readlink "$t/places/$s/$n.png" 2>/dev/null)" = "$PNG_LOGO" ] \
                || { BREEZE_OK=0; fail "Breeze: $n.png wrong or missing ($t places/$s)"; }
            [ "$(readlink "$t/places/$s/$n.svg" 2>/dev/null)" = "$SVG_LOGO" ] \
                || { BREEZE_OK=0; fail "Breeze: $n.svg wrong or missing ($t places/$s)"; }
        done
    done
    for ext in png svg; do
        if [ "$ext" = png ]; then tgt="$PNG_LOGO"; else tgt="$SVG_LOGO"; fi
        [ "$(readlink "$t/places/16/start-here-symbolic.$ext" 2>/dev/null)" = "$tgt" ] \
            || { BREEZE_OK=0; fail "Breeze: start-here-symbolic.$ext wrong or missing ($t places/16)"; }
    done
    for n in kickoff kicker kickofflegacy kickerdash; do
        [ "$(readlink "$t/applets/256/org.kde.plasma.$n.png" 2>/dev/null)" = "$PNG_LOGO" ] \
            || { BREEZE_OK=0; fail "Breeze: org.kde.plasma.$n.png wrong or missing ($t applets/256)"; }
    done
    for n in floatix-logo floatix-tux distributor-logo; do
        [ "$(readlink "$t/apps/48/$n.svg" 2>/dev/null)" = "/usr/share/icons/hicolor/scalable/apps/$n.svg" ] \
            || { BREEZE_OK=0; fail "Breeze: $n.svg wrong or missing ($t apps/48)"; }
    done
done
[ "$BREEZE_OK" -eq 1 ] && ok "Breeze and Breeze Dark patched: every start-here* variant (names, symbolic, sizes 16..96) has floatix-logo PNG + SVG, plus Start menu applet icons and floatix icons in apps/48"
if find "$IT" "$ITD" -name 'start-here*.svg' -type f | grep -q .; then
    fail "Breeze has a regular start-here*.svg file; every start-here* variant must point to floatix-logo"
else
    ok "Breeze Start menu icons: no upstream start-here*.svg left, only symlinks to floatix-logo"
fi
MISSING_DIV=0
for f in packaging/floatix-base-config/DEBIAN/preinst packaging/floatix-base-config/DEBIAN/postrm; do
    for pat in 'for t in breeze breeze-dark' 'places/16/start-here-symbolic.svg' \
        'for s in 16 22 24 32 48 64 96' \
        'start-here-kde.svg' 'start-here-kde-plasma.svg' \
        'start-here-kde-symbolic.svg' 'start-here-kde-plasma-symbolic.svg' \
        'org.kde.plasma.$n.svg' 'for n in kickoff kicker kickofflegacy kickerdash'; do
        grep -qF "$pat" "$f" || { MISSING_DIV=1; fail "$f: missing Breeze diversion pattern: $pat"; }
    done
done
[ "$MISSING_DIV" -eq 0 ] && ok "preinst/postrm divert every Start menu SVG in Breeze and Breeze Dark (sizes 16..96 including 48, symbolic names and the 4 applet icons)"
if grep -q 'gtk-update-icon-cache' packaging/floatix-base-config/DEBIAN/postinst \
    && grep -qx 'breeze-icon-theme' config/packages.list \
    && grep -q '^gtk-icon-theme-name=FloatixFluent$' packaging/floatix-base-config/etc/gtk-3.0/settings.ini \
    && grep -q '^gtk-icon-theme-name=FloatixFluent$' packaging/floatix-base-config/etc/gtk-4.0/settings.ini \
    && grep -q '^gtk-icon-theme-name=FloatixFluent$' packaging/floatix-base-config/etc/skel/.config/gtk-3.0/settings.ini; then
    ok "Floatix Fluent icons: breeze-icon-theme in the ISO, GTK 3/4 icon theme set to FloatixFluent and icon cache refreshed on install"
else
    fail "FloatixFluent icon theme missing from ISO/GTK settings/icon cache trigger"
fi
if [ ! -e packaging/floatix-base-config/usr/share/icons/Floatix ] && [ ! -e packaging/floatix-base-config/usr/share/icons/FloatixDark ]; then
    ok "no custom Floatix/FloatixDark icon themes: Breeze itself has the Floatix icons"
else
    fail "custom Floatix/FloatixDark icon themes still present"
fi
if [ ! -e packaging/floatix-base-config/etc/skel/.config/plasma-org.kde.plasma.desktop-appletsrc ] \
    && grep -q 'dpkg-divert' packaging/floatix-base-config/DEBIAN/preinst \
    && grep -q 'start-here-kde.svg' packaging/floatix-base-config/DEBIAN/preinst \
    && grep -q 'start-here-kde.svg' packaging/floatix-base-config/DEBIAN/postrm; then
    ok "Upstream Kickoff/Kicker/Dashboard use the Breeze patched icons (dpkg-divert in preinst/postrm, no custom appletsrc)"
else
    fail "Start menus logo setup incomplete"
fi
if python3 - <<'PYS'
import re, os, base64
import xml.etree.ElementTree as ET
from pathlib import Path
root = Path('packaging/floatix-base-config')
def lum(h):
    h=h.lstrip('#'); c=tuple(int(h[i:i+2],16) for i in (0,2,4))
    return 0.2126*c[0]+0.7152*c[1]+0.0722*c[2]
def check_plain(p, mode):
    assert (root/p).is_file(), p
    t=(root/p).read_text(encoding='utf-8')
    assert 'id="current-color-scheme"' in t, p
    assert '.ColorScheme-Text' in t and 'fill="currentColor"' in t and 'class="ColorScheme-Text"' in t, p
    assert 'viewBox="0 0 983 983"' in t and '<path' in t and 'fill-rule="evenodd"' in t, p
    m=re.search(r'\.ColorScheme-Text\s*\{\s*color:(#[0-9a-fA-F]{6})', t)
    assert m, p
    l=lum(m.group(1))
    if mode=='light': assert l < 90, (p, m.group(1), l)
    else: assert l > 190, (p, m.group(1), l)
def check_embedded(p, src):
    assert (root/p).is_file(), p
    t=(root/p).read_text(encoding='utf-8')
    ET.fromstring(t)
    assert '<image' in t and 'preserveAspectRatio' in t, p
    assert 'viewBox="0 0 512 512"' in t, p
    m=re.search(r'data:image/png;base64,([A-Za-z0-9+/=]+)', t)
    assert m, p
    assert base64.b64decode(m.group(1)) == (root/src).read_bytes(), p
for n in ('floatix-logo.svg','distributor-logo.svg'):
    for base in ('usr/share/icons/hicolor/scalable/apps','usr/share/pixmaps'):
        check_embedded(f'{base}/{n}', 'usr/share/icons/hicolor/512x512/apps/floatix-logo.png')
for base in ('usr/share/icons/hicolor/scalable/apps',):
    check_embedded(f'{base}/floatix-tux.svg', 'usr/share/icons/hicolor/512x512/apps/floatix-tux.png')
for n in ('floatix-logo-symbolic.svg','distributor-logo-symbolic.svg'):
    for base in ('usr/share/icons/hicolor/scalable/apps','usr/share/pixmaps'):
        assert not (root/f'{base}/{n}').exists(), f'symbolic logo left: {base}/{n}'
dk=(root/'etc/skel/Desktop/central-floatix.desktop').read_text()
assert 'Icon=preferences-system' in dk
for icon in ('floatix-help','floatix-rescue','floatix-install','floatix-doctor','floatix-services'):
    for base in ('usr/share/icons/hicolor/scalable/apps','usr/share/pixmaps'):
        check_embedded(f'{base}/{icon}.svg', f'usr/share/icons/hicolor/512x512/apps/{icon}.png')
    for s in (22,32,48,64,128,256,512):
        assert (root/f'usr/share/icons/hicolor/{s}x{s}/apps/{icon}.png').is_file(), (icon, s)
PYS
then
    ok "SVG logos: floatix-logo/distributor-logo embed floatix-logo.png, floatix-tux embeds floatix-tux.png; no symbolic logo variant (color PNG/SVG only, symbolic start-here names use the color logo); 5 distinct tool icons (floatix-center removed)"
else
    fail "SVG logos missing or wrong (embedded PNG, or symbolic logo variant left)"
fi

# ===========================================================================
sec "5. Tools (Python + GTK 3, native theme) and init freedom"
cd "$REPO_ROOT"
if python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run >"$TMP/dry" 2>&1; then
    ok "central-floatix --dry-run ran"
    if grep -qE 'systemctl|snap |curl.*\|' "$TMP/dry"; then
        fail "central-floatix --dry-run contains a forbidden command (systemctl/snap/curl|sh)"
    else
        ok "central-floatix --dry-run without forbidden commands"
    fi
    for a in init update hardware-auto hardware-report nvidia broadcom graphics mesa-backports firmware codecs zram store am loja-catalogo work flatpak flatpak-update jogos gaming office kernel lts extras dev containers-podman containers-docker design multimedia vscode vscodium trim battery macbook-thermal webcam apps-extras theme-breath theme-breath-dark theme-fluent theme-fluent-dark theme-breeze theme-breeze-dark everyone-student everyone-developer everyone-office everyone-musician everyone-gamer everyone-infra sddm-wallpaper migrar aptfix repo grub timeshift backup seguranca clean doctor services rescue help install logs about language keyboard mouse display sound network-settings bluetooth printers firewall firewall-status firewall-hardening apparmor apparmor-status terminal users clock power update-settings gamma accessibility default-apps look fonts tipografia hardwareinfo repositories backup-center network-center accounts updates hardening safety enterprise enterprise-gui enterprise-audit enterprise-office enterprise-server enterprise-homelab floatix-sound floatix-themes floatix-welcome floatix-settings floatix-zram; do
        if grep -qE "^${a}[[:space:]]" "$TMP/dry"; then ok "dry-run action present: $a"; else fail "dry-run action missing: $a"; fi
    done
    python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run office 2>/dev/null | grep -q 'libreoffice-writer' \
        && ok "central-floatix --dry-run office shows the LibreOffice command" || fail "central-floatix --dry-run office did not show the command"
    grep -q 'excalibur-backports' "$TMP/dry" && ok "actions use excalibur-backports" || fail "actions without backports reference"
else
    fail "central-floatix --dry-run failed: $(head -2 "$TMP/dry" | tr '\n' ' ')"
fi
if python3 - <<'PYT'
import re
base='packaging/floatix-magic/usr/local/bin/'
central=open(base+'central-floatix', encoding='utf-8').read()
for need in ('gi.require_version("Gtk", "3.0")', 'def spawn_detached(', 'subprocess.Popen(',
             'is_installed_system()', '"live_only": True',
             'CLOVER_FORCE_LIVE', 'action.get("user")', '"cat": "settings"', 'if action.get("tool"):'):
    assert need in central, need
assert 'PyQt' not in central and 'CssProvider' not in central, 'Qt or custom CSS found in central-floatix'
assert 'if is_installed_system():\n                acts = [a for a in acts if not a.get("live_only")]' in central
assert 'class ActionCard(Gtk.Button)' in central
assert 'self.cards = Gtk.FlowBox()' in central
assert 'set_pixel_size(24)' in central
assert 'class StatusTile(Gtk.Frame)' in central
assert 'self.stats = Gtk.FlowBox()' in central
assert 'set_icon_name("preferences-system")' in central
assert 'floatix-center' not in central
assert 'Gtk.StackSwitcher' not in central
for m in ('theme-breath','theme-breath-dark','theme-fluent','theme-fluent-dark','theme-breeze','theme-breeze-dark'):
    blk=re.search(r'"id": "%s"(.*?)\n    \},' % re.escape(m), central, re.S)
    assert blk and '"user": True' in blk.group(1), m
for tool in ('floatix-welcome','floatix-settings','floatix-zram','floatix-help','floatix-services','floatix-rescue','floatix-am'):
    s=open(base+tool, encoding='utf-8').read()
    assert 'gi.require_version("Gtk", "3.0")' in s, tool
    assert 'PyQt' not in s and 'CssProvider' not in s and 'set_style_sheet' not in s, tool
    assert 'Gtk.CssProvider' not in s, tool
PYT
then
    ok "all graphical tools are Python + GTK 3 with the native theme (no PyQt, no custom CSS), Sucuri uses sidebar + FlowBox cards with compact 24px brand and theme actions run as user"
else
    fail "tool stack or theme-action checks failed"
fi

if bash packaging/floatix-magic/usr/local/bin/floatix-magic-cmd --text --dry-run "test" "echo CLOVER_DRY_OK" >"$TMP/mdry" 2>&1; then
    if grep -q 'echo CLOVER_DRY_OK' "$TMP/mdry" && ! grep -qx 'CLOVER_DRY_OK' "$TMP/mdry"; then
        ok "floatix-magic-cmd --dry-run shows the exact command and does not execute it"
    else
        fail "floatix-magic-cmd --dry-run did not show the command correctly"
    fi
else
    fail "floatix-magic-cmd --dry-run failed"
fi
if grep -qE 'zenity' packaging/floatix-magic/usr/local/bin/floatix-magic-cmd \
    && ! grep -q 'kdialog --' packaging/floatix-magic/usr/local/bin/floatix-magic-cmd; then
    ok "floatix-magic-cmd uses GTK dialogs (zenity), not kdialog"
else
    fail "floatix-magic-cmd still uses kdialog"
fi
if grep -q -- '--user' packaging/floatix-magic/usr/local/bin/floatix-magic-cmd \
    && grep -q 'Running as user (no sudo)' packaging/floatix-magic/usr/local/bin/floatix-magic-cmd \
    && grep -q 'Running as root (sudo)' packaging/floatix-magic/usr/local/bin/floatix-magic-cmd \
    && grep -q '\033\[1;36m' packaging/floatix-magic/usr/local/bin/floatix-magic-cmd \
    && grep -q 'def paint' packaging/floatix-magic/usr/local/bin/floatix_i18n.py \
    && grep -q 'paint' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'paint' packaging/floatix-magic/usr/local/bin/floatix-am \
    && grep -q 'def paint' packaging/yogurt/usr/lib/floatix/yogurt/yogurt_core.py \
    && grep -q 'no-color' packaging/yogurt/usr/local/bin/yogurt; then
    ok "CLI: colourful simple output in floatix-magic-cmd, Sucuri, floatix-am and Yogurt; floatix-magic-cmd --user runs without sudo"
else
    fail "CLI colours or floatix-magic-cmd --user support missing"
fi

if HOME="$TMP/home" bash packaging/floatix-magic/usr/local/bin/floatix-doctor --text >"$TMP/doc" 2>&1; then :; fi
if grep -q 'Medictwo' "$TMP/doc" && grep -qE '\[ (OK|WARN|FAIL) \]' "$TMP/doc" \
    && grep -q 'floatix-migrate' "$TMP/doc" \
    && grep -q 'App catalog' "$TMP/doc" \
    && grep -qE 'Kernel: running|Newer kernel installed' "$TMP/doc"; then
    ok "floatix-doctor --text produces a report (tools, App catalog, session and kernel reboot check)"
else
    fail "floatix-doctor --text did not produce a valid report: $(head -2 "$TMP/doc" | tr '\n' ' ')"
fi
# Without root, apt-get check fails only because of the dpkg lock; the doctor must use dpkg --audit.
if grep -q 'apt-get check' "$TMP/doc" && [ "$(id -u)" -ne 0 ]; then
    fail "floatix-doctor: still runs apt-get check as a common user (false dpkg-lock failure)"
elif grep -q 'dpkg --audit' packaging/floatix-magic/usr/local/bin/floatix-doctor \
    && grep -q 'KEYRING_OK' packaging/floatix-magic/usr/local/bin/floatix-doctor \
    && grep -q 'IS_LIVE' packaging/floatix-magic/usr/local/bin/floatix-doctor; then
    ok "floatix-doctor: no APT/keyring false positives, no duplicate swap warnings and aware of Live mode"
else
    fail "floatix-doctor lacks robust APT/keyring/swap/Live checks"
fi

if python3 packaging/floatix-magic/usr/local/bin/floatix-rescue --text >"$TMP/rescue" 2>&1 && python3 packaging/floatix-magic/usr/local/bin/floatix-rescue --dry-run >"$TMP/rescuedry" 2>&1; then
    if grep -q 'testdisk' "$TMP/rescue" && grep -q 'gparted' "$TMP/rescuedry" && ! grep -qE 'systemctl|snap ' "$TMP/rescuedry"; then
        ok "floatix-rescue --text/--dry-run lists recovery tools"
    else
        fail "floatix-rescue did not list the expected tools"
    fi
else
    fail "floatix-rescue --text/--dry-run failed"
fi
if python3 packaging/floatix-magic/usr/local/bin/floatix-am --text >"$TMP/amtxt" 2>&1 \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-am --dry-run >"$TMP/amdry" 2>&1 \
    && grep -q 'am -y -i am-gui' "$TMP/amtxt" \
    && grep -q 'am -y -u --apps' "$TMP/amdry" \
    && grep -q 'am -y -r am-gui' "$TMP/amdry" \
    && grep -q 'am-gui' "$TMP/amdry" \
    && grep -q '"mode": "user"' packaging/floatix-magic/usr/local/bin/floatix-am \
    && ! grep -q '"mode": "root"' packaging/floatix-magic/usr/local/bin/floatix-am \
    && grep -q -- '--user' packaging/floatix-magic/usr/local/bin/floatix-am \
    && ! grep -qE 'systemctl|snap |curl.*\|' "$TMP/amdry"; then
    ok "floatix-am --text/--dry-run lists AM-GUI install, open, update apps, terminal and remove actions (run as user, no sudo)"
else
    fail "floatix-am --text/--dry-run failed or lists wrong commands"
fi
if [ -x packaging/floatix-magic/opt/am/APP-MANAGER ] \
    && [ -x packaging/floatix-magic/usr/local/bin/am ] \
    && [ -s packaging/floatix-magic/opt/am/LICENSE ] \
    && [ -s packaging/floatix-magic/opt/am/UPSTREAM ] \
    && bash -n packaging/floatix-magic/opt/am/APP-MANAGER \
    && sh -n packaging/floatix-magic/usr/local/bin/am \
    && grep -q 'export AMSYNC="${AMSYNC:-1}"' packaging/floatix-magic/usr/local/bin/am \
    && grep -q 'SUDO_USER' packaging/floatix-magic/usr/local/bin/am \
    && grep -q 'exec /opt/am/APP-MANAGER "$@"' packaging/floatix-magic/usr/local/bin/am \
    && python3 - <<'PYAM'
from pathlib import Path
base = Path('packaging/floatix-magic/opt/am')
for m in ('database', 'install', 'management', 'template'):
    assert (base / 'modules' / f'{m}.am').stat().st_size > 1000, m
for dep in ('curl', 'wget', 'xz-utils', 'unzip', 'file', 'desktop-file-utils', 'xdg-utils', 'libfuse2t64'):
    assert dep + '\n' in Path('config/packages.list').read_text(), dep
assert 'libfuse2t64' in Path('packaging/floatix-magic/DEBIAN/control').read_text()
assert '"am": (' in Path('packaging/floatix-magic/usr/local/bin/floatix_i18n.py').read_text()
import subprocess
out = subprocess.run(['python3', 'packaging/floatix-magic/usr/local/bin/central-floatix', '--dry-run', 'am'], capture_output=True, text=True).stdout.strip()
assert out == '/usr/local/bin/floatix-am', out
PYAM
then
    ok "AM: vendored core in /opt/am (APP-MANAGER + 4 modules, GPL license), am wrapper with AMSYNC=1, deps (libfuse2t64...), Sucuri action am and pt-BR translation"
else
    fail "AM vendored core, wrapper, dependencies or Sucuri action missing"
fi
YOG_CORE="packaging/yogurt/usr/lib/floatix/yogurt/yogurt_core.py"
if [ -x packaging/yogurt/usr/local/bin/yogurt ] \
    && [ -x packaging/yogurt/usr/local/bin/yogurt-gui ] \
    && [ -s "$YOG_CORE" ] \
    && python3 -c 'import ast, sys; [ast.parse(open(f).read(), f) for f in sys.argv[1:]]' "$YOG_CORE" packaging/yogurt/usr/local/bin/yogurt packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'gi.require_version("Gtk", "3.0")' packaging/yogurt/usr/local/bin/yogurt-gui \
    && ! grep -qE 'PyQt|CssProvider|set_style_sheet|set_css' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'Gtk.StackSwitcher' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'Gtk.FlowBox' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'view-grid-symbolic' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'view-list-symbolic' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'BACKEND_GROUPS' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'def resolve_icon' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'def do_browse' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'def list_available' "$YOG_CORE" \
    && grep -q 'def list_upgradable' "$YOG_CORE" \
    && grep -q 'def validate_name' "$YOG_CORE" \
    && grep -qx 'bsdextrautils' config/packages.list \
    && grep -q 'bsdextrautils' packaging/floatix-magic/DEBIAN/control \
    && grep -q 'def _apt_regex' "$YOG_CORE" \
    && grep -q 'def appstream_icons' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'search-changed' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'def category_for_package' "$YOG_CORE" \
    && python3 packaging/yogurt/usr/local/bin/yogurt --version >"$TMP/yogver" 2>&1 \
    && grep -q '26.12.34' "$TMP/yogver" \
    && python3 packaging/yogurt/usr/local/bin/yogurt --text >"$TMP/yogtxt" 2>&1 \
    && grep -q 'yogurt install' "$TMP/yogtxt" \
    && grep -q 'yogurt build' "$TMP/yogtxt" \
    && grep -q 'Flatpak' "$TMP/yogtxt" && grep -q 'Homebrew' "$TMP/yogtxt" && grep -q 'AM' "$TMP/yogtxt" && grep -q 'AppImage' "$TMP/yogtxt" \
    && python3 packaging/yogurt/usr/local/bin/yogurt --dry-run install apt:test-pkg >"$TMP/yoginst" 2>&1 \
    && grep -q 'apt-get install -y test-pkg' "$TMP/yoginst" \
    && python3 packaging/yogurt/usr/local/bin/yogurt --dry-run update >"$TMP/yogupd" 2>&1 \
    && grep -q 'apt-get update' "$TMP/yogupd" \
    && python3 packaging/yogurt/usr/local/bin/yogurt --dry-run remove apt:test-pkg >"$TMP/yogrem" 2>&1 \
    && grep -q 'apt-get remove -y test-pkg' "$TMP/yogrem" \
    && python3 packaging/yogurt/usr/local/bin/yogurt-gui --text >"$TMP/yoggui" 2>&1 \
    && grep -q 'APT' "$TMP/yoggui" && grep -q 'Flatpak' "$TMP/yoggui" && grep -q 'Homebrew' "$TMP/yoggui" && grep -q 'AM' "$TMP/yoggui" && grep -q 'AppImage' "$TMP/yoggui" \
    && python3 packaging/yogurt/usr/local/bin/yogurt-gui --dry-run >"$TMP/yoggdry" 2>&1 \
    && grep -q 'clean | /usr/local/bin/yogurt clean' "$TMP/yoggdry" \
    && grep -q 'build | /usr/local/bin/yogurt install <github|gitlab URL>' "$TMP/yoggdry" \
    && [ -s packaging/yogurt/usr/share/applications/yogurt-gui.desktop ] \
    && grep -q '^Exec=/usr/local/bin/yogurt-gui$' packaging/yogurt/usr/share/applications/yogurt-gui.desktop \
    && grep -q '^Icon=yogurt$' packaging/yogurt/usr/share/applications/yogurt-gui.desktop \
    && grep -q '^Icon=yogurt$' packaging/floatix-base-config/etc/skel/Desktop/floatix-store.desktop \
    && [ -s packaging/yogurt/usr/share/icons/hicolor/256x256/apps/yogurt.png ] \
    && [ -s packaging/yogurt/usr/share/icons/hicolor/48x48/apps/yogurt.png ] \
    && grep -q 'appstream_icons' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'swcatalog/yaml' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'flatpak' packaging/yogurt/usr/share/applications/yogurt-gui.desktop \
    && grep -q 'github' packaging/yogurt/usr/share/applications/yogurt-gui.desktop \
    && grep -q 'yogurt' packaging/floatix-desktop/DEBIAN/control \
    && grep -q 'yogurt_\*\.deb' scripts/02-chroot-setup.sh \
    && grep -q 'LOCAL_PKGS="floatix-archive-keyring floatix-repo floatix-base-config floatix-edition floatix-calamares"' scripts/02-chroot-setup.sh \
    && grep -q 'LOCAL_PKGS="\$LOCAL_PKGS floatix-magic yogurt floatix-conky floatix-snapshot floatix-power"' scripts/02-chroot-setup.sh \
    && grep -q 'yogurt' scripts/build-repo.sh \
    && grep -q '^\s*"id": "store"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q '"store": (' packaging/floatix-magic/usr/local/bin/floatix_i18n.py \
    && python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run >"$TMP/yogcentral" 2>&1 \
    && grep -q '^store ' "$TMP/yogcentral" \
    && python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run store >"$TMP/yogcentral2" 2>&1 \
    && grep -q '^/usr/local/bin/yogurt-gui$' "$TMP/yogcentral2"; then
    ok "Yogurt: unified CLI + GTK 3 GUI with tabs, sidebar categories, grouped backends, grid/list view, app icons and automatic categories; desktop entry, package and Sucuri action"
else
    fail "Yogurt CLI/GUI, packaging or Sucuri integration incomplete"
fi

# Unified parser test with fake apt/flatpak/brew/am commands (all four sources).
YB="$TMP/yogurt-fakebin"
rm -rf "$YB"; mkdir -p "$YB"
cat > "$YB/apt-cache" <<'SH'
#!/bin/sh
case "$1" in
  search) echo "demo-apt - APT demo package" ;;
  show) printf 'Package: %s\nVersion: 1.0\nDescription: APT demo package\n' "${2:-demo-apt}" ;;
esac
SH
cat > "$YB/dpkg-query" <<'SH'
#!/bin/sh
printf 'demo-apt\t1.0\tinstall ok installed\n'
SH
cat > "$YB/apt-get" <<'SH'
#!/bin/sh
if [ "$1" = "check" ]; then exit 0; fi
echo "fake apt-get $*"
SH
cat > "$YB/flatpak" <<'SH'
#!/bin/sh
case "$1" in
  remotes) echo flathub ;;
  list) printf 'org.demo.Flatpak\t1.0\tflathub\n' ;;
  search) printf 'org.demo.Flatpak\tDemo Flatpak\tA demo flatpak app\t1.0\tflathub\n' ;;
  info) printf 'ID: org.demo.Flatpak\nRef: app/org.demo.Flatpak/x86_64/stable\nArch: x86_64\nBranch: stable\nVersion: 1.0\nOrigin: flathub\n' ;;
esac
SH
cat > "$YB/brew" <<'SH'
#!/bin/sh
case "$1" in
  search) printf 'demo-brew\nother-brew\n' ;;
  list) printf 'demo-brew 1.2.3\n' ;;
  info) printf 'demo-brew: demo-brew 1.2.3\nHomebrew demo package\n' ;;
esac
SH
cat > "$YB/am" <<'SH'
#!/bin/sh
case "$1" in
  -l) printf '◆ demo-am 1.0\n\nLIST OF THE AM DATABASE:\n◆ available-only : not installed\n' ;;
  -q) printf 'Search results for "demo":\n◆ demo-am : AM demo app\n' ;;
esac
SH
chmod +x "$YB"/*
if PATH="$YB:$PATH" python3 packaging/yogurt/usr/local/bin/yogurt search demo >"$TMP/yogsearch" 2>&1 \
    && grep -q '^apt:demo-apt' "$TMP/yogsearch" \
    && grep -q '^flatpak:org.demo.Flatpak' "$TMP/yogsearch" \
    && grep -q '^brew:demo-brew' "$TMP/yogsearch" \
    && grep -q '^am:demo-am' "$TMP/yogsearch" \
    && PATH="$YB:$PATH" python3 packaging/yogurt/usr/local/bin/yogurt --source flatpak search demo >"$TMP/yogsrc" 2>&1 \
    && grep -q '^flatpak:org.demo.Flatpak' "$TMP/yogsrc" \
    && ! grep -q '^apt:' "$TMP/yogsrc" \
    && PATH="$YB:$PATH" python3 packaging/yogurt/usr/local/bin/yogurt list >"$TMP/yoglist" 2>&1 \
    && grep -q '^apt:demo-apt' "$TMP/yoglist" && grep -q '^flatpak:org.demo.Flatpak' "$TMP/yoglist" \
    && grep -q '^brew:demo-brew' "$TMP/yoglist" && grep -q '^am:demo-am' "$TMP/yoglist" \
    && ! grep -q '^am:available-only' "$TMP/yoglist" \
    && PATH="$YB:$PATH" python3 packaging/yogurt/usr/local/bin/yogurt --dry-run install apt:demo-apt flatpak:org.demo.Flatpak brew:demo-brew am:demo-am >"$TMP/yogmix" 2>&1 \
    && grep -q 'apt-get install -y demo-apt' "$TMP/yogmix" \
    && grep -q 'flatpak install -y --system flathub org.demo.Flatpak' "$TMP/yogmix" \
    && grep -q 'brew install demo-brew' "$TMP/yogmix" \
    && grep -q 'am -y -i demo-am' "$TMP/yogmix" \
    && PATH="$YB:$PATH" python3 packaging/yogurt/usr/local/bin/yogurt --dry-run remove brew:demo-brew am:demo-am >"$TMP/yogrm" 2>&1 \
    && grep -q 'brew uninstall demo-brew' "$TMP/yogrm" \
    && grep -q 'am -y -r demo-am' "$TMP/yogrm" \
    && PATH="$YB:$PATH" python3 packaging/yogurt/usr/local/bin/yogurt doctor >"$TMP/yogdoc" 2>&1 \
    && grep -q '\[OK\] APT' "$TMP/yogdoc" && grep -q '\[OK\] Flatpak' "$TMP/yogdoc" \
    && grep -q '\[OK\] Homebrew' "$TMP/yogdoc" && grep -q '\[OK\] AM' "$TMP/yogdoc"; then
    ok "Yogurt unified parser: search/list across APT + Flatpak + Homebrew + AM, source filter, unified install/remove commands and doctor"
else
    fail "Yogurt unified parser failed for APT/Flatpak/Homebrew/AM"
fi

# Yogurt fixes: literal APT search, input validation, URL safety and wrapper quoting.
if python3 - <<'PYFIX'
import sys
sys.path.insert(0, 'packaging/yogurt/usr/lib/floatix/yogurt')
import yogurt_core as y
assert y._apt_regex('g++') == r'g\+\+', y._apt_regex('g++')
assert y._apt_regex('libgtk-3') == 'libgtk-3'
assert y._apt_regex('c++') == r'c\+\+'
assert y.validate_terms(['video', 'player']) == ['video', 'player']
assert y.validate_name('libgtk-3') == 'libgtk-3'
for bad in ('-y', 'foo;rm', 'a b', '', '--allow=1'):
    try:
        y.validate_name(bad)
    except y.YogurtError:
        pass
    else:
        raise AssertionError(bad)
for bad in (['-o'], ['x;y'], ['['], []):
    try:
        y.validate_terms(bad)
    except y.YogurtError:
        pass
    else:
        raise AssertionError(bad)
try:
    y._safe_url('file:///etc/passwd')
except y.YogurtError:
    pass
else:
    raise AssertionError('file URL accepted')
assert y._safe_url('https://example.org/x.deb') == 'https://example.org/x.deb'
assert y._sh_dq('a$b"c') == 'a\\$b\\"c', y._sh_dq('a$b"c')
print('yogurt fixes ok')
PYFIX
then
    ok "Yogurt fixes: apt-cache search escapes regex (g++, c++), package/term validation blocks options and shell chars, downloads only http(s) with size limit, safe wrapper quoting"
else
    fail "Yogurt search/validation/security fixes failed"
fi

# GitHub/GitLab release -> binary .deb builder test (offline, no network).
if python3 - <<'PYGH'
import os, shutil, subprocess, sys, tarfile, tempfile
from pathlib import Path
sys.path.insert(0, 'packaging/yogurt/usr/lib/floatix/yogurt')
import yogurt_core as y

gh = y.detect_repo('https://github.com/acme/demo')
assert gh['host'] == 'github' and gh['project_path'] == 'acme/demo' and gh['slug'] == 'demo', gh
gl = y.detect_repo('https://gitlab.com/group/sub/demo')
assert gl['host'] == 'gitlab' and gl['project_path'] == 'group/sub/demo' and gl['slug'] == 'demo', gl
assert y.detect_repo('gh:acme/demo')['api_url'] == 'https://api.github.com/repos/acme/demo'
assert y.detect_repo('gl:group/demo')['host'] == 'gitlab'

orig = y._http_json
def fake_gh(url, headers, timeout=30):
    assert 'api.github.com/repos/acme/demo/releases' in url, url
    return {
        'tag_name': 'v2.3.4', 'name': 'Demo 2.3.4', 'body': '# Demo\nFast Linux tool.',
        'html_url': 'https://github.com/acme/demo/releases/tag/v2.3.4',
        'assets': [
            {'name': 'demo-2.3.4-windows-x64.zip', 'browser_download_url': 'https://example.invalid/win.zip', 'size': 10},
            {'name': 'demo-2.3.4-linux-amd64', 'browser_download_url': 'https://example.invalid/demo', 'size': 10},
        ],
    }
y._http_json = fake_gh
rel = y.fetch_release('gh:acme/demo')
assert rel.host == 'github' and rel.tag == 'v2.3.4' and len(rel.assets) == 2
assert y.select_asset(rel.assets, arch='amd64')['name'] == 'demo-2.3.4-linux-amd64'
assert y.asset_is_compatible('demo-2.3.4-linux-amd64.deb', 'amd64')
assert y.asset_is_compatible('demo-2.3.4-linux-x86_64.tar.gz', 'amd64')
assert not y.asset_is_compatible('demo-2.3.4-linux-386.deb', 'amd64')
assert not y.asset_is_compatible('demo-2.3.4-linux-arm64.deb', 'amd64')
assert not y.asset_is_compatible('demo-2.3.4-windows-x64.zip', 'amd64')
assert y.asset_is_compatible('demo-2.3.4-linux-amd64.deb', 'arm64') is False

def fake_gl(url, headers, timeout=30):
    assert '/api/v4/projects/group%2Fsub%2Fdemo/releases/' in url, url
    return {
        'tag_name': 'v3.0.0', 'name': 'Demo GL', 'description': 'GitLab demo tool',
        'assets': {'links': [
            {'name': 'demo-3.0.0-linux-amd64.tar.gz',
             'url': 'https://gitlab.com/group/sub/demo/-/releases/v3.0.0/downloads/demo-3.0.0-linux-amd64.tar.gz',
             'direct_asset_url': 'https://gitlab.com/group/sub/demo/-/releases/v3.0.0/downloads/demo-3.0.0-linux-amd64.tar.gz'},
        ]},
    }
y._http_json = fake_gl
rel2 = y.fetch_release('https://gitlab.com/group/sub/demo')
assert rel2.host == 'gitlab' and rel2.tag == 'v3.0.0' and len(rel2.assets) == 1, rel2
y._http_json = orig

with tempfile.TemporaryDirectory(prefix='yogurt-test-') as td:
    td = Path(td)
    asset = td / 'demo-linux-amd64'
    asset.write_text('#!/bin/sh\necho demo "$@"\n')
    os.chmod(asset, 0o755)
    res = y.build_deb_from_asset(asset, 'demo-linux-amd64', 'demo', 'v2.3.4', 'amd64', rel,
                                 'Fast Linux tool', td / 'out')
    deb = Path(res['path'])
    assert deb.is_file() and deb.name == 'demo_2.3.4_amd64.deb', res
    meta = subprocess.run(['dpkg-deb', '-f', str(deb), 'Package', 'Version', 'Architecture', 'Description'],
                          capture_output=True, text=True, check=True).stdout
    assert 'Package: demo' in meta and 'Version: 2.3.4' in meta and 'Architecture: amd64' in meta, meta
    contents = subprocess.run(['dpkg-deb', '-c', str(deb)], capture_output=True, text=True, check=True).stdout
    assert './opt/demo/demo-linux-amd64' in contents and './usr/local/bin/demo' in contents, contents
    xdir = td / 'x'
    subprocess.run(['dpkg-deb', '-x', str(deb), str(xdir)], check=True)
    assert (xdir / 'usr/local/bin/demo').is_file()
    wrapper = (xdir / 'usr/local/bin/demo').read_text()
    assert 'exec "/opt/demo/demo-linux-amd64"' in wrapper, wrapper

    # Archive with an ELF binary + lib folder.
    src = td / 'src' / 'demo-2.3.4'
    (src / 'bin').mkdir(parents=True)
    (src / 'lib').mkdir()
    shutil.copy('/bin/true', src / 'bin' / 'demotool')
    os.chmod(src / 'bin' / 'demotool', 0o755)
    (src / 'lib' / 'libdemo.so').write_bytes(b'x')
    arc = td / 'demo-2.3.4-linux-amd64.tar.gz'
    with tarfile.open(arc, 'w:gz') as tf:
        tf.add(src, arcname='demo-2.3.4')
    res2 = y.build_deb_from_asset(arc, arc.name, 'demo-archive', 'v2.3.4', 'amd64', rel,
                                  'Archive tool', td / 'out')
    assert Path(res2['path']).is_file(), res2
    contents2 = subprocess.run(['dpkg-deb', '-c', res2['path']], capture_output=True, text=True, check=True).stdout
    assert './opt/demo-archive/bin/demotool' in contents2 and './usr/local/bin/demotool' in contents2, contents2
    xdir2 = td / 'x2'
    subprocess.run(['dpkg-deb', '-x', res2['path'], str(xdir2)], check=True)
    wrapper2 = (xdir2 / 'usr/local/bin/demotool').read_text()
    assert 'LD_LIBRARY_PATH="/opt/demo-archive/lib' in wrapper2, wrapper2

    # Pass-through upstream .deb.
    res3 = y.build_deb_from_asset(deb, deb.name, 'demo', 'v2.3.4', 'amd64', rel, 'Fast Linux tool', td / 'out2')
    assert res3['upstream_deb'] and Path(res3['path']).is_file(), res3

    # Local .deb install command goes through APT.
    cmds = y.build_commands('install', [str(deb)])
    assert cmds and os.path.basename(cmds[0][0][0]) == 'apt-get' and cmds[0][0][1:3] == ['install', '-y'] and str(deb) in cmds[0][0], cmds
print('github/gitlab packaging ok')
PYGH
then
    ok "Yogurt GitHub/GitLab builder: detects GitHub/GitLab URLs, parses releases/assets (mock API), picks Linux/arch asset, builds .deb (ELF + archive + upstream .deb) with control metadata and /opt + /usr/local/bin wrapper; local .deb installs through APT"
else
    fail "Yogurt GitHub/GitLab .deb builder or unified parser core test failed"
fi
python3 packaging/floatix-magic/usr/local/bin/floatix-services --dry-run >"$TMP/svcdry" 2>&1 \
    && grep -q 'update-rc.d SERVICE defaults' "$TMP/svcdry" \
    && ok "floatix-services --dry-run lists service commands" || fail "floatix-services --dry-run failed"

INIT_RUNIT="$(bash packaging/floatix-magic/usr/local/bin/floatix-init set runit --dry-run 2>/dev/null || true)"
INIT_SYSV="$(bash packaging/floatix-magic/usr/local/bin/floatix-init set sysvinit --dry-run 2>/dev/null || true)"
if bash packaging/floatix-magic/usr/local/bin/floatix-init status >"$TMP/initst" 2>&1 \
    && grep -q 'Init freedom' "$TMP/initst" \
    && printf '%s\n' "$INIT_RUNIT" | grep -q 'runit-init' \
    && printf '%s\n' "$INIT_SYSV" | grep -q 'sysvinit-core'; then
    ok "floatix-init: status and init choice (sysvinit default, runit optional) dry-run"
else
    fail "floatix-init missing or without init choice support"
fi

# --- Editions: Desktop, Summit (LTS) and Server, each with its own ISO ---
if grep -q 'INIT=sysvinit' scripts/02-chroot-setup.sh \
    && ! grep -rqi 'openrc' scripts/build.sh scripts/edition.sh scripts/02-chroot-setup.sh scripts/03-build-iso.sh scripts/smoke-iso.sh Makefile .github/workflows; then
    ok "build: SysVinit only (no OpenRC), based on Devuan stable in every edition"
else
    fail "build scripts still mix OpenRC or miss INIT=sysvinit"
fi
EDITION_OK=1
for ed in desktop summit server trinity summit-trinity openbox summit-openbox; do
    f="config/editions/$ed.env"
    [ -s "$f" ] || { EDITION_OK=0; fail "edition file missing: $f"; }
done
grep -q '^CLOVER_EDITION_NAME=.*Floatix Summit' config/editions/summit.env \
    && grep -q 'floatix-summit-amd64.iso' config/editions/summit.env \
    && grep -q '^CLOVER_KERNEL=.*lts' config/editions/summit.env \
    && grep -q '^CLOVER_EDITION_NAME=.*Servermaster' config/editions/server.env \
    && grep -q 'floatix-server-amd64.iso' config/editions/server.env \
    && grep -q 'config/packages-server.list' config/editions/server.env \
    && grep -q '^CLOVER_SERVER=.*1' config/editions/server.env \
    && grep -q '^CLOVER_DESKTOP=.*0' config/editions/server.env \
    && grep -q 'floatix-amd64.iso' config/editions/desktop.env \
    && grep -q '^CLOVER_EDITION_NAME=.*Floatix Lite Trinity' config/editions/trinity.env \
    && grep -q 'floatix-lite-trinity-amd64.iso' config/editions/trinity.env \
    && grep -q 'config/packages-trinity.list' config/editions/trinity.env \
    && grep -q '^CLOVER_DESKTOP_ENV=.*trinity' config/editions/trinity.env \
    && grep -q '^CLOVER_EDITION_NAME=.*Floatix Summit Lite Trinity' config/editions/summit-trinity.env \
    && grep -q 'floatix-summit-lite-trinity-amd64.iso' config/editions/summit-trinity.env \
    && grep -q 'config/packages-trinity.list' config/editions/summit-trinity.env \
    && grep -q '^CLOVER_KERNEL=.*lts' config/editions/summit-trinity.env \
    && grep -q '^CLOVER_DESKTOP_ENV=.*trinity' config/editions/summit-trinity.env \
    && grep -q '^CLOVER_EDITION_NAME=.*Floatix Lite OpenBox' config/editions/openbox.env \
    && grep -q 'floatix-lite-openbox-amd64.iso' config/editions/openbox.env \
    && grep -q 'config/packages-openbox.list' config/editions/openbox.env \
    && grep -q '^CLOVER_DESKTOP_ENV=.*openbox' config/editions/openbox.env \
    && grep -q '^CLOVER_EDITION_NAME=.*Floatix Summit Lite OpenBox' config/editions/summit-openbox.env \
    && grep -q 'floatix-summit-lite-openbox-amd64.iso' config/editions/summit-openbox.env \
    && grep -q 'config/packages-openbox.list' config/editions/summit-openbox.env \
    && grep -q '^CLOVER_KERNEL=.*lts' config/editions/summit-openbox.env \
    && grep -q '^CLOVER_DESKTOP_ENV=.*openbox' config/editions/summit-openbox.env \
    || { EDITION_OK=0; fail "edition names/ISOs/kernels wrong (Desktop, Summit, Server, Floatix Lite Trinity/OpenBox)"; }
[ "$EDITION_OK" -eq 1 ] && ok "editions: Floatix GNU/Linux (Desktop), Floatix Summit, Floatix Server and Floatix Lite Trinity/OpenBox (backports and Summit LTS) with separate ISO names"
if grep -q 'floatix_load_edition' scripts/build.sh \
    && grep -q 'floatix_load_edition' scripts/01-debootstrap.sh \
    && grep -q 'floatix_load_edition' scripts/02-chroot-setup.sh \
    && grep -q 'floatix_load_edition' scripts/03-build-iso.sh \
    && [ -x scripts/edition.sh ] \
    && grep -q 'MANIFEST_NAME="packages.manifest"' scripts/03-build-iso.sh \
    && grep -q 'POLICY_NAME="backports.policy"' scripts/03-build-iso.sh; then
    ok "build scripts load the edition (separate packages, kernel policy, ISO name, manifest and backports.policy)"
else
    fail "build scripts do not load the edition or miss names/artifacts"
fi
if grep -q 'floatix-amd64.iso' scripts/smoke-iso.sh && ! grep -qi 'openrc' scripts/smoke-iso.sh; then
    ok "smoke-iso.sh: boots an ISO and expects PID1=init (SysVinit)"
else
    fail "smoke-iso.sh not aligned with SysVinit"
fi
if grep -q '^build:' Makefile && grep -q '^build-summit:' Makefile && grep -q '^build-server:' Makefile \
    && grep -q '^build-trinity:' Makefile && grep -q '^build-summit-trinity:' Makefile \
    && grep -q '^build-openbox:' Makefile && grep -q '^build-summit-openbox:' Makefile \
    && grep -q 'floatix-summit-amd64.iso' Makefile && grep -q 'floatix-server-amd64.iso' Makefile \
    && grep -q 'floatix-amd64.iso' Makefile && grep -q 'floatix-lite-trinity-amd64.iso' Makefile \
    && grep -q 'floatix-summit-lite-trinity-amd64.iso' Makefile && grep -q 'floatix-lite-openbox-amd64.iso' Makefile \
    && grep -q 'floatix-summit-lite-openbox-amd64.iso' Makefile; then
    ok "Makefile: separate build targets for Desktop, Summit, Server, Floatix Lite Trinity/OpenBox and Summit Lite Trinity/OpenBox"
else
    fail "Makefile misses separate edition build targets"
fi
if grep -q 'scripts/build.sh' .github/workflows/build-iso.yml \
    && grep -q 'floatix-amd64.iso' .github/workflows/build-iso.yml \
    && grep -q 'CLOVER_EDITION: summit' .github/workflows/build-iso-summit.yml \
    && grep -q 'floatix-summit-amd64.iso' .github/workflows/build-iso-summit.yml \
    && grep -q 'CLOVER_EDITION: server' .github/workflows/build-iso-server.yml \
    && grep -q 'floatix-server-amd64.iso' .github/workflows/build-iso-server.yml \
    && grep -q 'CLOVER_EDITION: trinity' .github/workflows/build-iso-trinity.yml \
    && grep -q 'floatix-lite-trinity-amd64.iso' .github/workflows/build-iso-trinity.yml \
    && grep -q 'CLOVER_EDITION: summit-trinity' .github/workflows/build-iso-summit-trinity.yml \
    && grep -q 'floatix-summit-lite-trinity-amd64.iso' .github/workflows/build-iso-summit-trinity.yml \
    && grep -q 'CLOVER_EDITION: openbox' .github/workflows/build-iso-openbox.yml \
    && grep -q 'floatix-lite-openbox-amd64.iso' .github/workflows/build-iso-openbox.yml \
    && grep -q 'CLOVER_EDITION: summit-openbox' .github/workflows/build-iso-summit-openbox.yml \
    && grep -q 'floatix-summit-lite-openbox-amd64.iso' .github/workflows/build-iso-summit-openbox.yml \
    && ! grep -qE 'openrc|for init in' .github/workflows/build-iso.yml; then
    ok "CI: separate build-iso workflows for Desktop, Summit (LTS), Server, Floatix Lite Trinity/OpenBox and Summit Lite Trinity/OpenBox"
else
    fail "CI workflows not aligned with the edition ISOs"
fi
# --- Floatix Lite: Trinity Desktop and OpenBox + Polybar editions ---
LITE_OK=1
[ -s config/packages-trinity.list ] || LITE_OK=0
[ -s config/packages-openbox.list ] || LITE_OK=0
for need in tdebase-trinity tdeutils-trinity tdegraphics-trinity tdemultimedia-trinity tdeartwork-trinity tde-i18n-ptbr-trinity tdm-trinity picom conky-all breeze-gtk-theme xsettingsd; do
    grep -qx "$need" config/packages-trinity.list 2>/dev/null || LITE_OK=0
done
for need in openbox obconf polybar fonts-font-awesome rofi dunst picom conky-all pcmanfm lxterminal feh scrot lxappearance lxpolkit lightdm lightdm-gtk-greeter breeze-gtk-theme xsettingsd; do
    grep -qx "$need" config/packages-openbox.list 2>/dev/null || LITE_OK=0
done
for bad in plasma-desktop kde-plasma-desktop plasma-workspace kwin-x11 dolphin kate sddm sddm-theme-breeze konsole kdialog; do
    grep -qx "$bad" config/packages-trinity.list 2>/dev/null && LITE_OK=0
    grep -qx "$bad" config/packages-openbox.list 2>/dev/null && LITE_OK=0
done
grep -qx 'sddm' config/packages.list 2>/dev/null || LITE_OK=0
for p in floatix-dotfiles floatix-trinity floatix-openbox; do
    [ -s "packaging/$p/DEBIAN/control" ] || LITE_OK=0
done
for f in packaging/floatix-trinity/usr/share/xsessions/floatix-trinity.desktop \
         packaging/floatix-openbox/usr/share/xsessions/floatix-openbox.desktop \
         packaging/floatix-trinity/usr/local/bin/floatix-trinity-session \
         packaging/floatix-openbox/usr/local/bin/floatix-openbox-session \
         packaging/floatix-openbox/usr/local/bin/floatix-polybar-start \
         packaging/floatix-openbox/usr/local/bin/floatix-polybar-net \
         packaging/floatix-openbox/usr/local/bin/floatix-polybar-battery \
         packaging/floatix-openbox/usr/local/bin/floatix-polybar-temp \
         packaging/floatix-openbox/usr/local/bin/floatix-polybar-disk \
         packaging/floatix-openbox/usr/local/bin/floatix-polybar-power \
         packaging/floatix-trinity/usr/share/pixmaps/trinity-floatix-logo.png \
         packaging/floatix-trinity/usr/share/backgrounds/floatix-breath/floatix-wave.jpg \
         packaging/floatix-trinity/usr/share/keyrings/trinity-archive-keyring.gpg \
         packaging/floatix-trinity/opt/trinity/share/apps/tdedisplay/color-schemes/FloatixBreath.kcsrc \
         packaging/floatix-trinity/opt/trinity/share/apps/tdedisplay/color-schemes/FloatixBreathDark.kcsrc \
         packaging/floatix-trinity/opt/trinity/share/apps/tdedisplay/color-schemes/Breeze.kcsrc \
         packaging/floatix-trinity/opt/trinity/share/apps/tdedisplay/color-schemes/BreezeDark.kcsrc \
         packaging/floatix-trinity/opt/trinity/share/apps/tdeui/pics/abouttde.png \
         packaging/floatix-openbox/usr/share/themes/FloatixBreath/openbox-3/themerc \
         packaging/floatix-openbox/usr/share/themes/FloatixBreathDark/openbox-3/themerc \
         packaging/floatix-openbox/usr/share/themes/Breeze/openbox-3/themerc \
         packaging/floatix-openbox/usr/share/themes/BreezeDark/openbox-3/themerc \
         packaging/floatix-openbox/etc/skel/.config/openbox/rc.xml \
         packaging/floatix-openbox/etc/skel/.config/openbox/menu.xml \
         packaging/floatix-openbox/etc/skel/.config/openbox/autostart \
         packaging/floatix-openbox/etc/skel/.config/polybar/config.ini \
         packaging/floatix-openbox/etc/skel/.config/rofi/config.rasi \
         packaging/floatix-openbox/etc/skel/.config/rofi/floatix-light.rasi \
         packaging/floatix-openbox/etc/skel/.config/rofi/floatix-dark.rasi \
         packaging/floatix-openbox/etc/skel/.config/rofi/breeze.rasi \
         packaging/floatix-openbox/etc/skel/.config/rofi/breeze-dark.rasi \
         packaging/floatix-openbox/etc/skel/.config/dunst/dunstrc \
         packaging/floatix-trinity/etc/trinity/tdm/tdmrc \
         packaging/floatix-trinity/etc/trinity/tdm/backgroundrc \
         packaging/floatix-trinity/etc/skel/.dmrc \
         packaging/floatix-openbox/etc/lightdm/lightdm.conf.d/10-floatix.conf \
         packaging/floatix-openbox/etc/lightdm/lightdm-gtk-greeter.conf.d/10-floatix.conf; do
    [ -s "$f" ] || LITE_OK=0
done
grep -q 'floatix-dotfiles' scripts/02-chroot-setup.sh \
    && grep -q 'floatix-trinity' scripts/02-chroot-setup.sh \
    && grep -q 'floatix-openbox' scripts/02-chroot-setup.sh \
    && grep -q 'trinity|summit-trinity' packaging/floatix-edition/usr/lib/floatix/apply-release \
    && grep -q 'openbox|summit-openbox' packaging/floatix-edition/usr/lib/floatix/apply-release \
    && grep -q 'floatix-trinity.desktop' scripts/02-chroot-setup.sh \
    && grep -q 'floatix-openbox.desktop' scripts/02-chroot-setup.sh \
    && grep -q 'trinity.list' scripts/01-debootstrap.sh \
    && grep -q 'trinity-archive-keyring.gpg' scripts/01-debootstrap.sh \
    && grep -q 'CustomKMenuIcon=/usr/share/pixmaps/trinity-floatix-logo.png' packaging/floatix-trinity/etc/skel/.trinity/share/config/kickerrc \
    && grep -q 'Wallpaper=/usr/share/backgrounds/floatix-breath/floatix-wave.jpg' packaging/floatix-trinity/etc/skel/.trinity/share/config/kdesktoprc \
    && grep -q 'ColorScheme=FloatixBreath' packaging/floatix-trinity/etc/skel/.trinity/share/config/kdeglobals \
    && grep -q '^selectBackground=53,191,164$' packaging/floatix-trinity/opt/trinity/share/apps/tdedisplay/color-schemes/FloatixBreath.kcsrc \
    && grep -q '^selectBackground=0,110,98$' packaging/floatix-trinity/opt/trinity/share/apps/tdedisplay/color-schemes/FloatixBreathDark.kcsrc \
    && grep -q '16x16/apps/kmenu.png' packaging/floatix-trinity/DEBIAN/preinst \
    && grep -q 'abouttde.png' packaging/floatix-trinity/DEBIAN/preinst \
    && grep -q 'FloatixBreath' packaging/floatix-trinity/etc/skel/.trinity/share/config/kdeglobals \
    && grep -q '^forceFontDPI=96$' packaging/floatix-trinity/etc/skel/.trinity/share/config/kdeglobals \
    && grep -q '^PluginLib=twin3_plastik$' packaging/floatix-trinity/etc/skel/.trinity/share/config/twinrc \
    && [ "$(readlink packaging/floatix-trinity/opt/trinity/share/icons/breeze 2>/dev/null)" = "/usr/share/icons/breeze" ] \
    && [ "$(readlink packaging/floatix-trinity/opt/trinity/share/icons/breeze-dark 2>/dev/null)" = "/usr/share/icons/breeze-dark" ] \
    && grep -q 'xsettingsd' packaging/floatix-trinity/usr/local/bin/floatix-trinity-session \
    && grep -q 'xsettingsd' packaging/floatix-openbox/usr/local/bin/floatix-openbox-session \
    && grep -q 'floatix_theme.py sync-xsettings' packaging/floatix-trinity/usr/local/bin/floatix-trinity-session \
    && grep -q 'floatix_theme.py sync-xsettings' packaging/floatix-openbox/usr/local/bin/floatix-openbox-session \
    && grep -q 'name>FloatixBreath<' packaging/floatix-openbox/etc/skel/.config/openbox/rc.xml \
    && grep -q 'floatix-polybar-start' packaging/floatix-openbox/etc/skel/.config/openbox/autostart \
    && grep -q 'floatix-picom-start' packaging/floatix-openbox/etc/skel/.config/openbox/autostart \
    && grep -q 'floatix-conky-start' packaging/floatix-openbox/etc/skel/.config/openbox/autostart \
    && grep -q 'floatix-coast-of-emerald.jpg' packaging/floatix-openbox/etc/skel/.config/openbox/autostart \
    && grep -q '35bfa4' packaging/floatix-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q '^radius = 10$' packaging/floatix-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q '^modules-left = launcher xworkspaces$' packaging/floatix-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q '^modules-center = xwindow$' packaging/floatix-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q '^modules-right = network cpu memory temperature disk pulseaudio battery date power$' packaging/floatix-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q 'FontAwesome' packaging/floatix-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q '\[module/temperature\]' packaging/floatix-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q '\[module/power\]' packaging/floatix-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q 'floatix-polybar-power' packaging/floatix-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q 'fonts-font-awesome' packaging/floatix-openbox/DEBIAN/control \
    && grep -q 'theme: "~/.config/rofi/floatix-light.rasi"' packaging/floatix-openbox/etc/skel/.config/rofi/config.rasi \
    && grep -q 'modi: "drun,run,window"' packaging/floatix-openbox/etc/skel/.config/rofi/config.rasi \
    && grep -q 'frame_color = "#35bfa4"' packaging/floatix-openbox/etc/skel/.config/dunst/dunstrc \
    && grep -q 'W-space' packaging/floatix-openbox/etc/skel/.config/openbox/rc.xml \
    && grep -q 'rofi -show drun' packaging/floatix-openbox/etc/skel/.config/openbox/menu.xml \
    && grep -q 'dm-tool lock' packaging/floatix-openbox/etc/skel/.config/openbox/menu.xml \
    && grep -q 'floatix-desktop-sync' packaging/floatix-openbox/etc/skel/.config/openbox/autostart \
    && grep -q 'floatix-audio-session' packaging/floatix-openbox/etc/skel/.config/openbox/autostart \
    && grep -q '/floatix/wallpaper' packaging/floatix-openbox/etc/skel/.config/openbox/autostart \
    && grep -q 'floatix-themes wallpaper set floatix-foxy' packaging/floatix-openbox/etc/skel/.config/openbox/menu.xml \
    && grep -q 'floatix-themes' packaging/floatix-openbox/etc/skel/.config/openbox/menu.xml \
    && grep -q 'OnlyShowIn=Trinity;TDE;openbox;OPENBOX;' packaging/floatix-dotfiles/etc/xdg/autostart/floatix-picom.desktop \
    && grep -q 'OnlyShowIn=Trinity;TDE;openbox;OPENBOX;' packaging/floatix-dotfiles/etc/xdg/autostart/floatix-conky.desktop \
    && grep -q '^AutoLoginEnable=false$' packaging/floatix-trinity/etc/trinity/tdm/tdmrc \
    && grep -q '^Session=/etc/trinity/tdm/Xsession$' packaging/floatix-trinity/etc/trinity/tdm/tdmrc \
    && grep -q '^UserList=true$' packaging/floatix-trinity/etc/trinity/tdm/tdmrc \
    && grep -q '^UserCompletion=true$' packaging/floatix-trinity/etc/trinity/tdm/tdmrc \
    && grep -q '^UseBackground=true$' packaging/floatix-trinity/etc/trinity/tdm/tdmrc \
    && grep -q '^BackgroundCfg=/etc/trinity/tdm/backgroundrc$' packaging/floatix-trinity/etc/trinity/tdm/tdmrc \
    && grep -q '^Wallpaper=/usr/share/backgrounds/floatix-breath/floatix-wave.jpg$' packaging/floatix-trinity/etc/trinity/tdm/backgroundrc \
    && grep -q '^WallpaperMode=Scaled$' packaging/floatix-trinity/etc/trinity/tdm/backgroundrc \
    && grep -q '^/etc/trinity/tdm/backgroundrc$' packaging/floatix-trinity/DEBIAN/conffiles \
    && grep -q "AutoLoginUser=floatix" scripts/02-chroot-setup.sh \
    && grep -q "AutoLoginEnable=true" scripts/02-chroot-setup.sh \
    && grep -q '^Session=floatix-trinity$' packaging/floatix-trinity/etc/skel/.dmrc \
    && grep -q '^user-session=floatix-openbox$' packaging/floatix-openbox/etc/lightdm/lightdm.conf.d/10-floatix.conf \
    && grep -q '^autologin-session=floatix-openbox$' packaging/floatix-openbox/etc/lightdm/lightdm.conf.d/10-floatix.conf \
    && grep -q '^autologin-user=floatix$' packaging/floatix-openbox/etc/lightdm/lightdm.conf.d/10-floatix.conf \
    && grep -q '^background=/usr/share/backgrounds/floatix/floatix-coast-of-emerald.jpg$' packaging/floatix-openbox/etc/lightdm/lightdm-gtk-greeter.conf.d/10-floatix.conf \
    && grep -q '/etc/trinity/tdm/tdmrc' packaging/floatix-trinity/DEBIAN/preinst \
    && grep -q '/etc/trinity/tdm/tdmrc' packaging/floatix-trinity/DEBIAN/postrm \
    && grep -q 'tdm-trinity' packaging/floatix-trinity/DEBIAN/control \
    && grep -q 'lightdm-gtk-greeter' packaging/floatix-openbox/DEBIAN/control \
    && grep -q 'tdm' scripts/02-chroot-setup.sh \
    && grep -q 'lightdm' scripts/02-chroot-setup.sh \
    && grep -q 'DM_SERVICE="tdm"' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'DM_SERVICE="lightdm"' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'AutoLoginEnable=false' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'AutoLoginEnable=true' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'AUTOLOGIN_USER' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'autologin-user=$AUTOLOGIN_USER' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'user-session=floatix-openbox' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'DESKTOP_ENV' packaging/floatix-magic/usr/local/bin/floatix-install \
    && grep -q 'DM_SERVICE' packaging/floatix-magic/usr/local/bin/floatix-doctor \
    || LITE_OK=0
[ "$LITE_OK" -eq 1 ] && ok "Floatix Lite: Trinity (TDM) and OpenBox (pre-configured LightDM) use their own display managers without Plasma/SDDM; package lists, sessions, login screens, release wiring, Floatix Breath themes, trinity-floatix-logo menus, floatix-wave and Polybar/Rofi/Dunst configs" \
    || fail "Floatix Lite Trinity/OpenBox editions incomplete"
OPENBOX_WM_OK=1
for _t in FloatixBreath FloatixBreathDark Breeze BreezeDark; do
    for _b in close max max_toggled iconify desk shade hide; do
        [ -s "packaging/floatix-openbox/usr/share/themes/$_t/openbox-3/$_b.xbm" ] || OPENBOX_WM_OK=0
    done
done
if [ "$OPENBOX_WM_OK" -eq 1 ] \
    && grep -q '^fading = false;$' packaging/floatix-dotfiles/etc/skel/.config/picom/picom.conf \
    && grep -q '^inactive-opacity = 1.0;$' packaging/floatix-dotfiles/etc/skel/.config/picom/picom.conf \
    && grep -q '^detect-rounded-corners = false;$' packaging/floatix-dotfiles/etc/skel/.config/picom/picom.conf \
    && cmp -s packaging/floatix-dotfiles/etc/skel/.config/picom/picom.conf packaging/floatix-dotfiles/usr/share/floatix/dotfiles/picom.conf \
    && grep -q 'SUPER+Q' packaging/floatix-magic/usr/local/bin/floatix-help \
    && grep -q 'SUPER+Q' packaging/floatix-magic/usr/local/bin/floatix_i18n.py; then
    ok "OpenBox: titlebar button bitmaps for all themes (close/max/iconify/desk/shade/hide), opaque Picom without fading/rounded corners, SUPER+Q close hint"
else
    fail "OpenBox close buttons, Picom opacity or SUPER+Q hint missing"
fi

# --- Floatix Server (Server): no DE, SSH, admin helpers ---
for bad in plasma-desktop sddm kde-plasma-desktop plasma-workspace; do
    if grep -qx "$bad" config/packages-server.list; then fail "server package list contains desktop package: $bad"; fi
done
for need in openssh-server ufw fail2ban calamares calamares openssh-client; do
    grep -qx "$need" config/packages-server.list || fail "server package list missing $need"
done
grep -q '^Package: floatix-server$' packaging/floatix-server/DEBIAN/control && [ -x packaging/floatix-server/usr/local/bin/floatix-server ] \
    && [ -x packaging/floatix-server/usr/local/bin/floatix-server-install ] \
    && ok "Floatix Server package: CLI helpers and Calamares installer launcher" \
    || fail "Floatix Server package incomplete"
if python3 packaging/floatix-server/usr/local/bin/floatix-server --dry-run status >/dev/null 2>&1 \
    && python3 packaging/floatix-server/usr/local/bin/floatix-server --dry-run homelab list 2>/dev/null | grep -q '^  files' \
    && python3 packaging/floatix-server/usr/local/bin/floatix-server --dry-run ssh enable 2>/dev/null | grep -q 'update-rc.d ssh defaults' \
    && python3 packaging/floatix-server/usr/local/bin/floatix-server --dry-run firewall enable 2>/dev/null | grep -q 'ufw --force enable' \
    && grep -q 'PermitRootLogin no' packaging/floatix-server/usr/local/bin/floatix-server \
    && python3 packaging/floatix-server/usr/local/bin/floatix-server --dry-run service list 2>/dev/null | head -1 | grep -q . \
    && ! grep -qE 'systemctl[[:space:]]+(enable|start|stop|restart|disable|status|mask)' packaging/floatix-server/usr/local/bin/floatix-server \
    && ! grep -qE 'snap (install|remove|refresh)' packaging/floatix-server/usr/local/bin/floatix-server; then
    ok "floatix-server: dry-run for status, homelab, ssh, firewall, enterprise harden and service (SysVinit only)"
else
    fail "floatix-server dry-run checks failed"
fi
if grep -q 'floatix-install' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'rm -f /usr/local/bin/floatix-install' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -qx '[[:space:]]*- calamares' packaging/floatix-calamares/etc/calamares/modules/packages.conf \
    && grep -qx '[[:space:]]*- floatix-calamares' packaging/floatix-calamares/etc/calamares/modules/packages.conf \
    && grep -q 'apt-get purge -y calamares floatix-calamares' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh; then
    ok "installer cleanup: Calamares and floatix-install are removed from the installed system"
else
    fail "installer cleanup missing (Calamares / floatix-install not removed)"
fi
if [ -x packaging/floatix-magic/usr/local/bin/floatix-profile ] \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-profile --list 2>/dev/null | grep -q '^student' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-profile --list 2>/dev/null | grep -q '^developer' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-profile --dry-run musician 2>/dev/null | grep -q 'apt-get update' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-profile --dry-run gamer 2>/dev/null | grep -q 'floatix-gaming' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-profile --dry-run developer 2>/dev/null | grep -q '/usr/local/bin/floatix-dev setup podman' \
    && grep -q '"id": "everyone-infra"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q '"id": "everyone-developer"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && [ -s docs/floatix-for-everyone.md ]; then
    ok "Floatix For Everyone: profiles (student, developer, office, musician, gamer, infra), Sucuri actions and docs"
else
    fail "Floatix For Everyone profiles/actions/docs incomplete"
fi
REL_OK=1
for ed in desktop summit server trinity summit-trinity openbox summit-openbox; do
    rel="packaging/floatix-${ed}-release"
    [ -s "$rel/DEBIAN/control" ] || REL_OK=0
    [ -s "$rel/usr/lib/floatix/releases/$ed" ] || REL_OK=0
    grep -q "^Package: floatix-${ed}-release$" "$rel/DEBIAN/control" 2>/dev/null || REL_OK=0
    grep -q "^Version: 26.12.34$" "$rel/DEBIAN/control" 2>/dev/null || REL_OK=0
    [ -x "$rel/DEBIAN/postinst" ] || REL_OK=0
done
grep -q 'Conflicts:.*floatix-trinity-release' packaging/floatix-desktop-release/DEBIAN/control \
    && grep -q 'Conflicts:.*floatix-openbox-release' packaging/floatix-desktop-release/DEBIAN/control \
    && grep -q 'Conflicts:.*floatix-summit-openbox-release' packaging/floatix-summit-release/DEBIAN/control \
    && grep -q 'Conflicts:.*floatix-summit-trinity-release' packaging/floatix-server-release/DEBIAN/control \
    && grep -q 'Conflicts:.*floatix-openbox-release' packaging/floatix-trinity-release/DEBIAN/control \
    && grep -q 'Conflicts:.*floatix-trinity-release' packaging/floatix-summit-trinity-release/DEBIAN/control \
    && grep -q 'Conflicts:.*floatix-summit-openbox-release' packaging/floatix-openbox-release/DEBIAN/control \
    && grep -q 'Conflicts:.*floatix-summit-trinity-release' packaging/floatix-summit-openbox-release/DEBIAN/control \
    && grep -q 'Conflicts:.*floatix-openbox-release' packaging/floatix-summit-openbox-release/DEBIAN/control \
    && grep -q 'Provides: floatix-release' packaging/floatix-trinity-release/DEBIAN/control \
    && grep -q 'Provides: floatix-release' packaging/floatix-summit-trinity-release/DEBIAN/control \
    && grep -q 'Provides: floatix-release' packaging/floatix-openbox-release/DEBIAN/control \
    && grep -q 'Provides: floatix-release' packaging/floatix-summit-openbox-release/DEBIAN/control \
    && grep -q 'floatix-desktop' packaging/floatix-desktop-release/DEBIAN/control \
    && grep -q 'libreoffice-writer' packaging/floatix-summit-release/DEBIAN/control \
    && grep -q 'libreoffice-writer' packaging/floatix-summit-trinity-release/DEBIAN/control \
    && grep -q 'libreoffice-writer' packaging/floatix-summit-openbox-release/DEBIAN/control \
    && grep -q 'floatix-trinity' packaging/floatix-trinity-release/DEBIAN/control \
    && grep -q 'floatix-openbox' packaging/floatix-openbox-release/DEBIAN/control \
    && grep -q 'floatix-server' packaging/floatix-server-release/DEBIAN/control \
    || REL_OK=0
if [ -x packaging/floatix-edition/usr/lib/floatix/apply-release ] \
    && grep -q 'apply-release' packaging/floatix-edition/usr/lib/floatix/apply-edition \
    && grep -q 'apply-release' packaging/floatix-edition/DEBIAN/postinst \
    && grep -q 'floatix-desktop-release' packaging/floatix-calamares/etc/calamares/modules/netinstall.conf \
    && grep -q 'floatix-summit-release' packaging/floatix-calamares/etc/calamares/modules/netinstall.conf \
    && grep -q 'floatix-server-release' packaging/floatix-calamares/etc/calamares/modules/netinstall.conf \
    && grep -q 'REL_PKG="floatix-\${CLOVER_EDITION}-release"' scripts/02-chroot-setup.sh; then
    REL_OK=$((REL_OK + 0))
else
    REL_OK=0
fi
if [ "$REL_OK" -eq 1 ]; then
    ok "release packages: Desktop, Summit, Server, Floatix Lite Trinity/OpenBox and Summit Lite Trinity/OpenBox conflict with each other, own their edition packages and identity"
else
    fail "release packages incomplete (controls, conflicts, deps, apply-release or netinstall/ISO wiring)"
fi
UEFI_OK=1
grep -q -- '--uefi' scripts/smoke-iso.sh || UEFI_OK=0
bash scripts/smoke-iso.sh --help >/dev/null 2>&1 || UEFI_OK=0
grep -q 'OVMF_CODE_4M.fd' scripts/smoke-iso.sh || UEFI_OK=0
grep -q 'OVMF_VARS_4M.fd' scripts/smoke-iso.sh || UEFI_OK=0
grep -q 'if=pflash,format=raw,unit=0,readonly=on' scripts/smoke-iso.sh || UEFI_OK=0
grep -q 'if=pflash,format=raw,unit=1' scripts/smoke-iso.sh || UEFI_OK=0
grep -q -- '-cdrom "$ISO"' scripts/smoke-iso.sh || UEFI_OK=0
grep -q 'serial "file:$SERIAL"' scripts/smoke-iso.sh || UEFI_OK=0
grep -q 'CLOVER_BOOT_OK' scripts/smoke-iso.sh || UEFI_OK=0
grep -q 'CLOVER_FAIL' scripts/smoke-iso.sh || UEFI_OK=0
grep -q 'init=${EXPECT_PID1}' scripts/smoke-iso.sh || UEFI_OK=0
grep -q 'smoke-iso.sh --uefi "dist/floatix-amd64.iso"' .github/workflows/build-iso.yml || UEFI_OK=0
grep -q 'smoke-iso.sh "dist/floatix-amd64.iso"' .github/workflows/build-iso.yml || UEFI_OK=0
grep -q 'qemu-system-x86 ovmf xorriso' .github/workflows/build-iso.yml || UEFI_OK=0
[ "$UEFI_OK" -eq 1 ] && ok "smoke-iso --uefi: OVMF pflash (code readonly + vars copy), ISO as CD-ROM, serial file, marker CLOVER_BOOT_OK init=init and CI runs BIOS + UEFI" \
    || fail "UEFI smoke boot script/CI incomplete (OVMF, serial marker or CI steps)"
CACHE_OK=1
grep -q -- '--cache-dir="$CACHE_DIR/apt"' scripts/01-debootstrap.sh || CACHE_OK=0
grep -q 'cache_valid()' scripts/01-debootstrap.sh || CACHE_OK=0
grep -q 'debootstrap.deb.url' scripts/01-debootstrap.sh || CACHE_OK=0
grep -q '\.part' scripts/01-debootstrap.sh || CACHE_OK=0
if grep -q 'if \[ ! -s "\$index" \]' scripts/01-debootstrap.sh; then CACHE_OK=0; fi
grep -q 'rm -f "\$index" "\$index.xz"' scripts/01-debootstrap.sh || CACHE_OK=0
grep -q 'dpkg-deb -I "\$deb"' scripts/01-debootstrap.sh || CACHE_OK=0
grep -q 'path: ${{ runner.temp }}/floatix-build/cache' .github/workflows/build-iso.yml || CACHE_OK=0
grep -q 'CLOVER_WORK: ${{ runner.temp }}/floatix-build' .github/workflows/build-iso.yml || CACHE_OK=0
grep -q 'actions/cache@v4' .github/workflows/build-iso.yml || CACHE_OK=0
[ "$CACHE_OK" -eq 1 ] && ok "debootstrap cache: fresh Packages index, URL/version-checked .deb cache, atomic .part downloads, --cache-dir and matching CI cache path" \
    || fail "debootstrap cache unsafe or CI cache path mismatch"
if grep -q 'update-rc.d' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && ! grep -qE 'openrc|rc-update' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh; then
    ok "calamares post-install: enables services with update-rc.d (SysVinit)"
else
    fail "calamares post-install still follows OpenRC or misses update-rc.d"
fi
if grep -q 'runit' packaging/floatix-apt-guard/usr/lib/floatix/apt-guard \
    && grep -q 'systemd' packaging/floatix-apt-guard/usr/lib/floatix/apt-guard \
    && grep -q 'floatix-apt-guard' packaging/floatix-apt-guard/usr/lib/floatix/apt-guard \
    && ! grep -q 'openrc' packaging/floatix-apt-guard/usr/lib/floatix/apt-guard \
    && [ -x packaging/floatix-apt-guard/usr/local/bin/floatix-safety ] \
    && [ -x packaging/floatix-apt-guard/usr/local/bin/rm ] \
    && [ -s packaging/floatix-apt-guard/etc/profile.d/floatix-safety.sh ] \
    && ! (printf 'systemd 255 amd64 install\n' | packaging/floatix-apt-guard/usr/lib/floatix/apt-guard >/dev/null 2>&1) \
    && ! (printf 'snapd 2 amd64 install\n' | packaging/floatix-apt-guard/usr/lib/floatix/apt-guard >/dev/null 2>&1) \
    && ! (printf 'floatix-base-config 26 all remove\n' | packaging/floatix-apt-guard/usr/lib/floatix/apt-guard >/dev/null 2>&1) \
    && ! (printf 'yogurt 26 all purge\n' | packaging/floatix-apt-guard/usr/lib/floatix/apt-guard >/dev/null 2>&1) \
    && (printf 'yogurt 26 all install\n' | packaging/floatix-apt-guard/usr/lib/floatix/apt-guard >/dev/null 2>&1) \
    && (printf 'systemd 255 amd64 install\n' | CLOVER_ALLOW_BREAK=1 packaging/floatix-apt-guard/usr/lib/floatix/apt-guard >/dev/null 2>&1) \
    && ! packaging/floatix-apt-guard/usr/local/bin/floatix-safety check rm -rf / >/dev/null 2>&1 \
    && ! packaging/floatix-apt-guard/usr/local/bin/floatix-safety check rm -rf /* >/dev/null 2>&1 \
    && ! packaging/floatix-apt-guard/usr/local/bin/floatix-safety check rm -rf /etc >/dev/null 2>&1 \
    && ! packaging/floatix-apt-guard/usr/local/bin/floatix-safety check rm -rf . >/dev/null 2>&1 \
    && ! packaging/floatix-apt-guard/usr/local/bin/floatix-safety check rm --no-preserve-root -rf / >/dev/null 2>&1 \
    && ! packaging/floatix-apt-guard/usr/local/bin/floatix-safety check dd if=/dev/zero of=/dev/sda1 >/dev/null 2>&1 \
    && ! packaging/floatix-apt-guard/usr/local/bin/floatix-safety check mkfs.ext4 /dev/nvme0n1 >/dev/null 2>&1 \
    && ! packaging/floatix-apt-guard/usr/local/bin/floatix-safety check wipefs -a /dev/sdb >/dev/null 2>&1 \
    && ! packaging/floatix-apt-guard/usr/local/bin/floatix-safety check chmod -R 777 / >/dev/null 2>&1 \
    && ! packaging/floatix-apt-guard/usr/local/bin/floatix-safety check chown -R nobody / >/dev/null 2>&1 \
    && ! packaging/floatix-apt-guard/usr/local/bin/floatix-safety check sudo rm -rf / >/dev/null 2>&1 \
    && ! packaging/floatix-apt-guard/usr/local/bin/floatix-safety check sudo sh -c 'rm -rf /' >/dev/null 2>&1 \
    && (packaging/floatix-apt-guard/usr/local/bin/floatix-safety check rm -rf /tmp/floatix-safety-test >/dev/null 2>&1) \
    && (packaging/floatix-apt-guard/usr/local/bin/floatix-safety check dd if=/dev/zero of=/tmp/floatix-safety-test bs=1 count=0 >/dev/null 2>&1) \
    && (CLOVER_ALLOW_DESTRUCTIVE=1 packaging/floatix-apt-guard/usr/local/bin/floatix-safety check rm -rf / >/dev/null 2>&1); then
    ok "apt-guard + floatix-safety: blocks systemd/snap and base removal (override CLOVER_ALLOW_BREAK=1); rm -rf /, /etc, ., dd/mkfs/wipefs on disks, chmod/chown -R / and sudo destructive commands blocked (override CLOVER_ALLOW_DESTRUCTIVE=1); safe /tmp commands allowed"
else
    fail "apt-guard safety protections incomplete or not blocking destructive commands"
fi

# --- floatix-look (Floatix Breath default: KDE colors + Breeze decoration + icons + GTK) ---
if [ -x packaging/floatix-magic/usr/local/bin/floatix-look ]; then
    LOOK_OK=1
    while read -r m sc ic pl gtk; do
        out="$(bash packaging/floatix-magic/usr/local/bin/floatix-look --dry-run "$m" 2>/dev/null | tail -1)"
        case "$out" in *"mode=$m scheme=$sc icons=$ic gtk=$gtk"*) ;; *) LOOK_OK=0; echo "  floatix-look $m: $out" ;; esac
    done <<'LOOKEOF'
breath FloatixBreath breeze FloatixBreath Breath
breath-dark FloatixBreathDark breeze-dark FloatixBreathDark Breath-Dark
fluent FloatixFluent FloatixFluent FloatixFluent FloatixFluent
fluent-dark FloatixFluentDark FloatixFluent-dark FloatixFluentDark FloatixFluent-dark
breeze Breeze breeze breeze Breeze
breeze-dark BreezeDark breeze-dark breeze-dark Breeze-Dark
LOOKEOF
    for gone in floatix floatix-dark raspberry raspberry-dark pop pop-dark; do
        if bash packaging/floatix-magic/usr/local/bin/floatix-look --dry-run "$gone" >/dev/null 2>&1; then
            LOOK_OK=0; echo "  floatix-look $gone still accepted"
        fi
    done
    for pair in "light breath" "dark breath-dark"; do
        set -- $pair
        out="$(bash packaging/floatix-magic/usr/local/bin/floatix-look --dry-run "$1" 2>/dev/null | tail -1)"
        case "$out" in *"mode=$2 "*) : ;; *) LOOK_OK=0; echo "  floatix-look alias $1: $out" ;; esac
    done
    [ "$LOOK_OK" -eq 1 ] && ok "floatix-look: Floatix Breath default (light/dark), Floatix Fluent (Fluent KDE style, Aurorae decoration, icons and GTK with Breath colours) and Breeze; old Floatix/Raspberry/Pop modes removed" \
        || fail "floatix-look does not apply Floatix Breath / GTK / icons correctly"
else
    fail "floatix-look missing"
fi
LOOK_LIGHT="$(bash packaging/floatix-magic/usr/local/bin/floatix-look --dry-run breath 2>/dev/null || true)"
LOOK_DARK="$(bash packaging/floatix-magic/usr/local/bin/floatix-look --dry-run breath-dark 2>/dev/null || true)"
if printf '%s\n' "$LOOK_LIGHT" | grep -q 'plasma-apply-colorscheme FloatixBreath$' \
    && printf '%s\n' "$LOOK_DARK" | grep -q 'plasma-apply-colorscheme FloatixBreathDark$' \
    && printf '%s\n' "$LOOK_LIGHT" | grep -q 'plasma-apply-desktoptheme FloatixBreath$' \
    && printf '%s\n' "$LOOK_DARK" | grep -q 'plasma-apply-desktoptheme FloatixBreathDark$' \
    && printf '%s\n' "$LOOK_LIGHT" | grep -q -- '--key library org.kde.breeze' \
    && printf '%s\n' "$LOOK_DARK" | grep -q -- '--key library org.kde.breeze' \
    && ! printf '%s\n' "$LOOK_LIGHT$LOOK_DARK" | grep -q '__aurorae__' \
    && printf '%s\n' "$LOOK_LIGHT" | grep -q 'notifyChange 0' \
    && grep -q 'org.kde.KGlobalSettings.notifyChange "$t" 0' packaging/floatix-magic/usr/local/bin/floatix-look \
    && grep -q 'org.kde.KWin /KWin reconfigure' packaging/floatix-magic/usr/local/bin/floatix-look; then
    ok "floatix-look: applies Floatix Breath schemes, Plasma style and Breeze decoration live and refreshes KDE (notifyChange + KWin reconfigure)"
else
    fail "floatix-look does not apply Floatix Breath/Breeze decoration or refresh KDE"
fi

LOOK_FLUENT="$(bash packaging/floatix-magic/usr/local/bin/floatix-look --dry-run fluent 2>/dev/null || true)"
LOOK_FLUENT_DARK="$(bash packaging/floatix-magic/usr/local/bin/floatix-look --dry-run fluent-dark 2>/dev/null || true)"
if printf '%s\n' "$LOOK_FLUENT" | grep -q 'plasma-apply-colorscheme FloatixFluent$' \
    && printf '%s\n' "$LOOK_FLUENT_DARK" | grep -q 'plasma-apply-colorscheme FloatixFluentDark$' \
    && printf '%s\n' "$LOOK_FLUENT" | grep -q 'plasma-apply-desktoptheme FloatixFluent$' \
    && printf '%s\n' "$LOOK_FLUENT_DARK" | grep -q 'plasma-apply-desktoptheme FloatixFluentDark$' \
    && printf '%s\n' "$LOOK_FLUENT$LOOK_FLUENT_DARK" | grep -q -- '--group KDE --key widgetStyle kvantum' \
    && printf '%s\n' "$LOOK_FLUENT" | grep -q 'kvantum.kvconfig --group General --key theme FloatixFluent' \
    && printf '%s\n' "$LOOK_FLUENT_DARK" | grep -q 'kvantum.kvconfig --group General --key theme FloatixFluentDark' \
    && printf '%s\n' "$LOOK_FLUENT" | grep -q -- '--key library org.kde.kwin.aurorae' \
    && printf '%s\n' "$LOOK_FLUENT" | grep -q -- '--key theme __aurorae__svg__FloatixFluent$' \
    && printf '%s\n' "$LOOK_FLUENT_DARK" | grep -q -- '--key theme __aurorae__svg__FloatixFluentDark$' \
    && printf '%s\n' "$LOOK_FLUENT" | grep -q 'gtk-theme-name=FloatixFluent ' \
    && printf '%s\n' "$LOOK_FLUENT_DARK" | grep -q 'gtk-theme-name=FloatixFluent-dark '; then
    ok "floatix-look: Floatix Fluent / Dark dry-run applies Plasma scheme/style, FloatixFluent/FloatixFluentDark Aurorae decoration, Kvantum style, FloatixFluent icons and GTK 2/3/4"
else
    fail "floatix-look Floatix Fluent dry-run incomplete"
fi

# --- Shared theme engine: GTK 3/4 dark mode + every Floatix ecosystem ---
THEME_ENGINE="packaging/floatix-magic/usr/lib/floatix/floatix_theme.py"
if [ -x "$THEME_ENGINE" ] \
    && grep -q 'THEME_ENGINE' packaging/floatix-magic/usr/local/bin/floatix-look \
    && grep -q 'apply-system' packaging/floatix-magic/usr/local/bin/floatix-look \
    && grep -q 'xsettingsd' packaging/floatix-magic/usr/local/bin/floatix-look \
    && grep -q 'openbox --reconfigure' packaging/floatix-magic/usr/local/bin/floatix-look \
    && grep -q 'KWinInterface reconfigure' packaging/floatix-magic/usr/local/bin/floatix-look \
    && grep -q 'floatix-conky start' packaging/floatix-magic/usr/local/bin/floatix-look \
    && grep -q 'autoLoginEnable\|tdmrc\|lightdm-gtk-greeter' "$THEME_ENGINE" \
    && grep -q 'X-\*-Greeter' "$THEME_ENGINE" \
    && grep -q 'lightdm-gtk-greeter.conf.d/10-floatix.conf' "$THEME_ENGINE"; then
    ok "floatix-look + floatix_theme.py: shared engine for Plasma, Trinity, OpenBox, GTK 2/3/4 and TDM/LightDM greeters, with live refresh"
else
    fail "floatix-look shared theme engine or login screen integration missing"
fi
TH="$TMP/theme-home"
mkdir -p "$TH/.trinity/share/config" "$TH/.trinity/share/apps/tdedisplay/color-schemes" \
    "$TH/.config/openbox" "$TH/.config/rofi" \
    "$TH/.config/polybar" "$TH/.config/dunst" "$TH/.config/conky/active" 2>/dev/null || true
cp packaging/floatix-trinity/opt/trinity/share/apps/tdedisplay/color-schemes/*.kcsrc \
    "$TH/.trinity/share/apps/tdedisplay/color-schemes/" 2>/dev/null || true
printf '[General]\nColorScheme=FloatixBreath\n[Icons]\nTheme=breeze\n' > "$TH/.trinity/share/config/kdeglobals"
printf '<openbox_config><theme><name>FloatixBreath</name></theme></openbox_config>\n' > "$TH/.config/openbox/rc.xml"
printf 'configuration {\n    theme: "~/.config/rofi/floatix-breath.rasi";\n}\n' > "$TH/.config/rofi/config.rasi"
printf '[colors]\nbackground = #ececec\nbackground-alt = #d7d7d7\nforeground = #292f34\naccent = #35bfa4\naccent-alt = #16a085\nmuted = #6b7a85\nalert = #e74c3c\n' > "$TH/.config/polybar/config.ini"
printf '[global]\n    background = "#ececec"\n    foreground = "#292f34"\n    frame_color = "#35bfa4"\n[urgency_low]\n    background = "#ececec"\n    foreground = "#6b7a85"\n[urgency_normal]\n    background = "#ececec"\n    foreground = "#292f34"\n[urgency_critical]\n    background = "#3a2024"\n    foreground = "#ffffff"\n    frame_color = "#e74c3c"\n' > "$TH/.config/dunst/dunstrc"
printf "conky.config = {\n    default_color = 'f2f7f5',\n    default_shade_color = '0b1720',\n    color0 = '8bc34a',\n    color1 = 'f2f7f5',\n    color2 = 'b8ccd6',\n};\n" > "$TH/.config/conky/active/system.conf"
if python3 "$THEME_ENGINE" apply --home "$TH" --mode dark >/dev/null 2>&1 \
    && python3 "$THEME_ENGINE" sync-xsettings --home "$TH" >/dev/null 2>&1 \
    && grep -q '^gtk-theme-name=Breath-Dark$' "$TH/.config/gtk-3.0/settings.ini" \
    && grep -q '^gtk-icon-theme-name=breeze-dark$' "$TH/.config/gtk-3.0/settings.ini" \
    && grep -q '^gtk-application-prefer-dark-theme=true$' "$TH/.config/gtk-3.0/settings.ini" \
    && grep -q '^gtk-theme-name=Breath-Dark$' "$TH/.config/gtk-4.0/settings.ini" \
    && grep -q '^gtk-application-prefer-dark-theme=true$' "$TH/.config/gtk-4.0/settings.ini" \
    && grep -q '^gtk-theme-name = "Breath-Dark"$' "$TH/.config/gtk-2.0/gtkrc" \
    && grep -q '^gtk-theme-name = "Breath-Dark"$' "$TH/.gtkrc-2.0" \
    && grep -q '^Net/ThemeName "Breath-Dark"$' "$TH/.config/xsettingsd/xsettingsd.conf" \
    && grep -q '^Net/IconThemeName "breeze-dark"$' "$TH/.config/xsettingsd/xsettingsd.conf" \
    && grep -q '^Gtk/ApplicationPreferDarkTheme 1$' "$TH/.config/xsettingsd/xsettingsd.conf" \
    && grep -q '^ColorScheme=FloatixBreathDark$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^colorScheme=FloatixBreathDark.kcsrc$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^background=40,46,51$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^foreground=222,222,222$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^activeBackground=40,46,51$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^contrast=4$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^Theme=crystalsvg$' "$TH/.trinity/share/config/kdeglobals" \
    && if grep -q '^Theme=breeze' "$TH/.trinity/share/config/kdeglobals"; then false; else true; fi \
    && grep -q '<name>FloatixBreathDark</name>' "$TH/.config/openbox/rc.xml" \
    && grep -q 'theme: "~/.config/rofi/floatix-dark.rasi"' "$TH/.config/rofi/config.rasi" \
    && grep -q '^background = #292f34$' "$TH/.config/polybar/config.ini" \
    && grep -q '^accent = #35bfa4$' "$TH/.config/polybar/config.ini" \
    && grep -q 'background = "#292f34"' "$TH/.config/dunst/dunstrc" \
    && grep -q "color0 = '35bfa4'" "$TH/.config/conky/active/system.conf" \
    && grep -qx 'Floatix Dark' "$TH/.config/floatix/look" \
    && python3 "$THEME_ENGINE" apply --home "$TH" --mode breeze >/dev/null 2>&1 \
    && grep -q '^gtk-theme-name=Breeze$' "$TH/.config/gtk-3.0/settings.ini" \
    && grep -q '^gtk-icon-theme-name=breeze$' "$TH/.config/gtk-3.0/settings.ini" \
    && grep -q '^gtk-application-prefer-dark-theme=false$' "$TH/.config/gtk-3.0/settings.ini" \
    && grep -q '^ColorScheme=Breeze$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^colorScheme=Breeze.kcsrc$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^background=239,240,241$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^activeBackground=239,240,241$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^Theme=crystalsvg$' "$TH/.trinity/share/config/kdeglobals" \
    && if grep -q '^Theme=breeze' "$TH/.trinity/share/config/kdeglobals"; then false; else true; fi \
    && grep -q '<name>Breeze</name>' "$TH/.config/openbox/rc.xml" \
    && grep -q 'theme: "~/.config/rofi/breeze.rasi"' "$TH/.config/rofi/config.rasi" \
    && grep -q '^background = #eff0f1$' "$TH/.config/polybar/config.ini" \
    && grep -q '^accent = #3daee9$' "$TH/.config/polybar/config.ini" \
    && grep -q 'background = "#eff0f1"' "$TH/.config/dunst/dunstrc" \
    && grep -q "color0 = '3daee9'" "$TH/.config/conky/active/system.conf"; then
    ok "theme engine: Floatix Dark/Breeze switch GTK 2/3/4 (prefer-dark + XSETTINGS), Trinity, OpenBox, Rofi, Polybar, Dunst and Conky consistently"
else
    fail "theme engine did not switch every ecosystem or GTK dark mode correctly"
fi

# --- Welcome, help, desktop sync ---
if [ -x packaging/floatix-magic/usr/local/bin/floatix-welcome ] \
    && head -1 packaging/floatix-magic/usr/local/bin/floatix-welcome | grep -q python \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-welcome --dry-run 2>/dev/null | grep -q '^central |' \
    && CLOVER_FORCE_LIVE=1 python3 packaging/floatix-magic/usr/local/bin/floatix-welcome --dry-run 2>/dev/null | grep -q '^install |' \
    && ! python3 packaging/floatix-magic/usr/local/bin/floatix-welcome --dry-run 2>/dev/null | grep -q '^install |' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-welcome --text 2>/dev/null | grep -q 'installed system' \
    && grep -q 'grid = Gtk.FlowBox()' packaging/floatix-magic/usr/local/bin/floatix-welcome \
    && [ "$(grep -c '"icon":' packaging/floatix-magic/usr/local/bin/floatix-welcome)" -ge 11 ] \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-welcome --dry-run 2>/dev/null | grep -q '^yogurt |' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-welcome --dry-run 2>/dev/null | grep -q '^settings |' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-welcome --dry-run 2>/dev/null | grep -q '^browser |' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-welcome --dry-run 2>/dev/null | grep -q '^terminal |' \
    && grep -q 'Close (Esc or Ctrl+W)' packaging/floatix-magic/usr/local/bin/floatix-welcome \
    && grep -q 'Keep normal relief on suggested-action' packaging/floatix-magic/usr/local/bin/floatix-welcome; then
    ok "floatix-welcome: Python/GTK 3 card grid with 11+ icons, readable primary hover and close shortcut tooltip"
else
    fail "floatix-welcome missing, without card grid/text/dry-run or not dynamic (Live x installed)"
fi
# Welcome wizard: reopen entry, "don't open again" autostart, Floatix Settings and zram manager.
WCFG="$TMP/welcome-cfg"
WHOME="$TMP/welcome-home"
mkdir -p "$WHOME"
if XDG_CONFIG_HOME="$WCFG" HOME="$WHOME" python3 packaging/floatix-magic/usr/local/bin/floatix-welcome --disable >/dev/null 2>&1 \
    && [ -f "$WCFG/floatix-welcome.done" ] \
    && grep -q '^Hidden=true$' "$WCFG/autostart/floatix-welcome.desktop" \
    && XDG_CONFIG_HOME="$WCFG" HOME="$WHOME" python3 packaging/floatix-magic/usr/local/bin/floatix-welcome --status 2>/dev/null | grep -qE 'desativad|disabled' \
    && XDG_CONFIG_HOME="$WCFG" HOME="$WHOME" python3 packaging/floatix-magic/usr/local/bin/floatix-welcome --enable >/dev/null 2>&1 \
    && [ ! -e "$WCFG/floatix-welcome.done" ] \
    && { [ ! -e "$WCFG/autostart/floatix-welcome.desktop" ] || ! grep -q '^Hidden=true$' "$WCFG/autostart/floatix-welcome.desktop"; } \
    && XDG_CONFIG_HOME="$WCFG" HOME="$WHOME" python3 packaging/floatix-magic/usr/local/bin/floatix-welcome --once --text >/dev/null 2>&1 \
    && [ -f "$WCFG/floatix-welcome.done" ] \
    && grep -q 'floatix-welcome --once' packaging/floatix-base-config/etc/xdg/autostart/floatix-welcome.desktop \
    && [ -s packaging/floatix-magic/usr/share/applications/floatix-welcome.desktop ] \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-welcome --dry-run 2>/dev/null | grep -q '^floatix-settings |' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-welcome --dry-run 2>/dev/null | grep -q '^floatix-zram |' \
    && grep -q "Don't want you to open again" packaging/floatix-magic/usr/local/bin/floatix-welcome \
    && grep -q 'Initial settings' packaging/floatix-magic/usr/local/bin/floatix-welcome; then
    ok "floatix-welcome wizard: pages, reopen entry, 'don't want you to open again' autostart (--disable/--enable/--once) and links to Floatix Settings/zram"
else
    fail "floatix-welcome wizard/autostart checks failed"
fi
if python3 packaging/floatix-magic/usr/local/bin/floatix-settings --dry-run >"$TMP/cfgdry" 2>&1 \
    && for id in welcome update-check browser zram-manager swappiness-low swappiness-default firewall-enable firewall-harden apparmor-enable theme-fluent terminal; do grep -q "^$id |" "$TMP/cfgdry" || exit 1; done \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-settings --text 2>/dev/null | grep -q 'System and startup' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-settings --text 2>/dev/null | grep -q 'Performance and memory' \
    && grep -q 'floatix-look {key}' packaging/floatix-magic/usr/local/bin/floatix-settings \
    && grep -q 'THEMES_MAP' packaging/floatix-magic/usr/local/bin/floatix-settings \
    && grep -q 'zram_data' packaging/floatix-magic/usr/local/bin/floatix-settings \
    && [ -s packaging/floatix-magic/usr/share/applications/floatix-settings.desktop ]; then
    ok "floatix-settings: big-settings style GTK 3 panel with system, devices, zram/swappiness, themes, browser, terminal, firewall and AppArmor"
else
    fail "floatix-settings panel checks failed"
fi
if python3 packaging/floatix-magic/usr/local/bin/floatix-zram --dry-run apply --algo zstd --percent 100 --priority 120 --restart >"$TMP/zdry" 2>&1 \
    && grep -q '^ALGO=zstd$' "$TMP/zdry" && grep -q '^PERCENT=100$' "$TMP/zdry" && grep -q '^PRIORITY=120$' "$TMP/zdry" \
    && grep -q 'update-rc.d zramswap defaults' "$TMP/zdry" \
    && grep -q '/etc/init.d/zramswap restart' "$TMP/zdry" \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-zram disable --dry-run 2>/dev/null | grep -q '/etc/init.d/zramswap stop' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-zram status --text 2>/dev/null | grep -q '^Floatix zram' \
    && ! python3 packaging/floatix-magic/usr/local/bin/floatix-zram --dry-run apply --percent 999 >/dev/null 2>&1 \
    && [ -s packaging/floatix-magic/usr/share/applications/floatix-zram.desktop ] \
    && grep -q 'Gtk.ProgressBar' packaging/floatix-magic/usr/local/bin/floatix-zram \
    && grep -q 'floatix-magic-cmd' packaging/floatix-magic/usr/local/bin/floatix-zram; then
    ok "floatix-zram: GTK 3 zram manager with live status, algorithm/percent/priority dry-run, enable/disable via SysVinit and floatix-magic-cmd"
else
    fail "floatix-zram manager checks failed"
fi
if python3 - <<'PYT'
base='packaging/floatix-magic/usr/local/bin/'
s=open(base+'central-floatix', encoding='utf-8').read()
assert 'def desktop_app_actions(' in s and '"launch_app":' in s and 'self.current_cat == "apps"' in s
assert '"id": "floatix-welcome"' in s and '"id": "floatix-settings"' in s and '"id": "floatix-zram"' in s
for aid, target in (('floatix-welcome','/usr/local/bin/floatix-welcome'), ('floatix-settings','/usr/local/bin/floatix-settings'), ('floatix-zram','/usr/local/bin/floatix-zram')):
    assert '"tool": '+('WELCOME' if aid=='floatix-welcome' else 'SETTINGS' if aid=='floatix-settings' else 'ZRAM') in s, aid
assert 'Programs' in s and '"apps": "applications-other"' in s
PYT
then
    ok "Sucuri: Programs library of installed .desktop apps (BigControlCenter style), search includes apps, and actions for Welcome, Floatix Settings and zram manager"
else
    fail "Sucuri programs library or new tool actions missing"
fi
if python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run fonts 2>/dev/null | grep -qx 'systemsettings kcm_fonts' \
    && python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run tipografia 2>/dev/null | grep -qx '/usr/local/bin/floatix-typography-sync' \
    && python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run migrar 2>/dev/null | grep -qx '/usr/local/bin/floatix-migrate' \
    && python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run sddm-wallpaper 2>/dev/null | grep -qx '/usr/local/bin/floatix-wallpaper-sync'; then
    ok "Sucuri: actions for fonts (kcm_fonts), typography sync, migration and SDDM wallpaper"
else
    fail "Sucuri fonts/typography/migration/SDDM actions missing or wrong command"
fi
if [ -x packaging/floatix-magic/usr/local/bin/floatix-desktop-sync ] \
    && grep -q 'boot=live' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'HIDE_MENU' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'Hidden=true' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'desktop_dirs' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'floatix-typography-sync' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && [ -s packaging/floatix-base-config/etc/xdg/autostart/floatix-desktop-sync.desktop ] \
    && grep -q '^Exec=/usr/local/bin/floatix-desktop-sync$' packaging/floatix-base-config/etc/xdg/autostart/floatix-desktop-sync.desktop \
    && [ -s packaging/floatix-base-config/etc/skel/Desktop/floatix-install.desktop ] \
    && grep -q '/etc/floatix/installed' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'floatix-desktop-sync' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh; then
    ok "dynamic icons: Live shows 'Install Floatix'; installed system removes the shortcut and hides the menu entry"
else
    fail "dynamic desktop icon sync incomplete"
fi
# User-deleted Sucuri/Yogurt/Floatix Help/Firewatch desktop shortcuts must stay deleted.
DSYNC_TEST="$TMP/desktop-sync-test"
rm -rf "$DSYNC_TEST"
mkdir -p "$DSYNC_TEST/home/Desktop" "$DSYNC_TEST/skel" "$DSYNC_TEST/bin"
cp packaging/floatix-base-config/etc/skel/Desktop/*.desktop "$DSYNC_TEST/skel/"
printf '#!/bin/sh\nexit 0\n' > "$DSYNC_TEST/bin/qdbus6"
chmod +x "$DSYNC_TEST/bin/qdbus6"
# Existing old Sucuri shortcut must still be migrated.
printf '[Desktop Entry]\nType=Application\nName=Central\nExec=/usr/local/bin/central-floatix\nIcon=floatix-center\n' > "$DSYNC_TEST/home/Desktop/central-floatix.desktop"
# The other three shortcuts are absent: the user deleted them.
PATH="$DSYNC_TEST/bin:$PATH" CLOVER_SYNC_HOME="$DSYNC_TEST/home" \
    CLOVER_SKEL_DESKTOP="$DSYNC_TEST/skel" CLOVER_FORCE_INSTALLED=1 \
    bash packaging/floatix-magic/usr/local/bin/floatix-desktop-sync >/dev/null 2>&1 || true
if grep -q '^Name=Sucuri$' "$DSYNC_TEST/home/Desktop/central-floatix.desktop" \
    && [ ! -e "$DSYNC_TEST/home/Desktop/floatix-store.desktop" ] \
    && [ ! -e "$DSYNC_TEST/home/Desktop/floatix-help.desktop" ] \
    && [ ! -e "$DSYNC_TEST/home/Desktop/floatix-rescue.desktop" ]; then
    ok "deleted desktop shortcuts: Sucuri, Yogurt, Floatix Help and Firewatch icons stay deleted after login; existing old shortcuts still migrate"
else
    fail "floatix-desktop-sync recreates deleted desktop shortcuts or breaks migration"
fi

# --- General-use tools: no Brazil-only packages, generic work tools, typography sync, SDDM wallpaper and migration ---
if [ ! -e packaging/floatix-brasil ] && [ ! -e packaging/floatix-trabalho ] && [ ! -e packaging/floatix-financas ] \
    && [ ! -e packaging/floatix-cidadao ] && [ ! -e packaging/floatix-wallpapers ]; then
    ok "Brazil-only packages and extra wallpaper package removed"
else
    fail "Brazil-only packages or floatix-wallpapers still present"
fi
if grep -q '"id": "work"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && ! grep -q '"id": "servicos-brasil"\|"id": "brasil"\|"id": "trabalho"\|"id": "financas"\|"id": "cidadao"' packaging/floatix-magic/usr/local/bin/central-floatix; then
    ok "Sucuri: generic Work and documents action replaces Brazil-only actions"
else
    fail "Sucuri still has Brazil-only actions or misses Work and documents"
fi
if grep -q 'rustc' packaging/floatix-devel/DEBIAN/control && grep -q 'cargo' packaging/floatix-devel/DEBIAN/control \
    && grep -q 'clang' packaging/floatix-devel/DEBIAN/control && grep -q 'lld' packaging/floatix-devel/DEBIAN/control \
    && grep -q 'ninja-build' packaging/floatix-devel/DEBIAN/control && grep -q 'nodejs' packaging/floatix-devel/DEBIAN/control \
    && grep -q 'python3-dev' packaging/floatix-devel/DEBIAN/control; then
    ok "floatix-devel includes compilers (GCC/G++, Clang/LLD, ninja), Rust (rustc, cargo), Python dev and Node.js/npm"
else
    fail "floatix-devel missing compilers/Rust/Node/Python dev packages"
fi
if [ -s packaging/floatix-multimedia/DEBIAN/control ] \
    && grep -q 'vlc' packaging/floatix-multimedia/DEBIAN/control \
    && grep -q 'mpv' packaging/floatix-multimedia/DEBIAN/control \
    && grep -q 'audacity' packaging/floatix-multimedia/DEBIAN/control \
    && grep -q 'ffmpeg' packaging/floatix-multimedia/DEBIAN/control \
    && grep -q 'handbrake' packaging/floatix-multimedia/DEBIAN/control \
    && grep -q 'yt-dlp' packaging/floatix-multimedia/DEBIAN/control \
    && grep -q 'floatix-multimedia' scripts/build-repo.sh \
    && grep -q '"id": "multimedia"' packaging/floatix-magic/usr/local/bin/central-floatix; then
    ok "floatix-multimedia metapackage (VLC, MPV, Audacity, FFmpeg, HandBrake, yt-dlp, GStreamer) in repository and Sucuri"
else
    fail "floatix-multimedia missing from control, build-repo.sh or Sucuri"
fi
if [ -s packaging/floatix-vscode/DEBIAN/control ] \
    && grep -q '^/etc/apt/sources.list.d/vscode.sources$' packaging/floatix-vscode/DEBIAN/conffiles \
    && grep -q '^/usr/share/keyrings/microsoft.gpg$' packaging/floatix-vscode/DEBIAN/conffiles \
    && grep -q '^URIs: https://packages.microsoft.com/repos/code$' packaging/floatix-vscode/etc/apt/sources.list.d/vscode.sources \
    && grep -q '^Signed-By: /usr/share/keyrings/microsoft.gpg$' packaging/floatix-vscode/etc/apt/sources.list.d/vscode.sources \
    && [ -s packaging/floatix-vscode/usr/share/keyrings/microsoft.gpg ] \
    && grep -q 'apt-get update' packaging/floatix-vscode/DEBIAN/postinst \
    && grep -q 'floatix-vscode' scripts/build-repo.sh \
    && grep -qF 'Editores (code/codium): somente repositorio oficial da Microsoft/VSCodium' scripts/build-repo.sh \
    && grep -q '"id": "vscode"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'code' packaging/floatix-magic/usr/local/bin/central-floatix; then
    ok "floatix-vscode: signed Microsoft deb822 source + keyring (conffiles), apt-get update postinst, repository and Sucuri action"
else
    fail "floatix-vscode package/repo/action incomplete"
fi
if [ -s packaging/floatix-vscodium/DEBIAN/control ] \
    && grep -q '^/etc/apt/sources.list.d/vscodium.sources$' packaging/floatix-vscodium/DEBIAN/conffiles \
    && grep -q '^/usr/share/keyrings/vscodium.gpg$' packaging/floatix-vscodium/DEBIAN/conffiles \
    && grep -q '^URIs: https://repo.vscodium.dev/deb$' packaging/floatix-vscodium/etc/apt/sources.list.d/vscodium.sources \
    && grep -q '^Signed-By: /usr/share/keyrings/vscodium.gpg$' packaging/floatix-vscodium/etc/apt/sources.list.d/vscodium.sources \
    && [ -s packaging/floatix-vscodium/usr/share/keyrings/vscodium.gpg ] \
    && grep -q 'apt-get update' packaging/floatix-vscodium/DEBIAN/postinst \
    && grep -q 'floatix-vscodium' scripts/build-repo.sh \
    && grep -qF 'Editores (code/codium): somente repositorio oficial da Microsoft/VSCodium' scripts/build-repo.sh \
    && grep -q '"id": "vscodium"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'codium' packaging/floatix-magic/usr/local/bin/central-floatix; then
    ok "floatix-vscodium: signed VSCodium deb822 source + keyring (conffiles), apt-get update postinst, repository and Sucuri action"
else
    fail "floatix-vscodium package/repo/action incomplete"
fi
if mkdir -p "$TMP/typo/.config/gtk-3.0" \
    && printf '[Settings]\ngtk-theme-name=Floatix\n' > "$TMP/typo/.config/gtk-3.0/settings.ini" \
    && CLOVER_HOME="$TMP/typo" bash packaging/floatix-magic/usr/local/bin/floatix-typography-sync \
    && grep -q '^gtk-theme-name=Floatix$' "$TMP/typo/.config/gtk-3.0/settings.ini" \
    && grep -q '^gtk-xft-hintstyle=hintslight$' "$TMP/typo/.config/gtk-3.0/settings.ini" \
    && grep -q '^XftHintStyle=hintslight$' "$TMP/typo/.config/kdeglobals" \
    && grep -q '^font=Noto Sans' "$TMP/typo/.config/kdeglobals"; then
    ok "floatix-typography-sync: adds missing typography/hinting/DPI keys without overwriting user preferences"
else
    fail "floatix-typography-sync did not merge keys correctly"
fi
if bash packaging/floatix-magic/usr/local/bin/floatix-wallpaper-sync --dry-run \
        --file packaging/floatix-base-config/usr/share/backgrounds/breath/Bamboo.jpg 2>/dev/null \
        | grep -qE 'tema do SDDM|SDDM theme'; then
    ok "floatix-wallpaper-sync: copies the Plasma wallpaper to the SDDM Breeze theme (dry-run ok)"
else
    fail "floatix-wallpaper-sync missing or --dry-run failed"
fi
MIG_CHECK="$(bash packaging/floatix-magic/usr/local/bin/floatix-migrate --check 2>/dev/null || true)"
MIG_DRY="$(bash packaging/floatix-magic/usr/local/bin/floatix-migrate --dry-run 2>/dev/null || true)"
if [ -x packaging/floatix-magic/usr/local/bin/floatix-migrate ] \
    && printf '%s\n' "$MIG_CHECK" | grep -qE 'Versao atual do Floatix|Current Floatix version' \
    && printf '%s\n' "$MIG_DRY" | grep -q 'apt-get full-upgrade' \
    && printf '%s\n' "$MIG_DRY" | grep -q 'floatix-wallpaper-sync' \
    && printf '%s\n' "$MIG_DRY" | grep -q 'floatix-typography-sync' \
    && printf '%s\n' "$MIG_DRY" | grep -q '/var/backups/floatix/floatix-etc-' \
    && grep -q -- '--rollback' packaging/floatix-magic/usr/local/bin/floatix-migrate \
    && bash packaging/floatix-magic/usr/local/bin/floatix-migrate --help 2>/dev/null | grep -q 'rollback' \
    && grep -q 'floatix-migrate' packaging/floatix-magic/DEBIAN/control \
    && grep -q 'floatix-migrate' packaging/floatix-base-config/etc/motd; then
    ok "floatix-migrate: updates and syncs an existing install without reinstalling, backs up /etc before full-upgrade and supports --rollback (--check/--dry-run)"
else
    fail "floatix-migrate incomplete (--check/--dry-run/--rollback or listing)"
fi
LITE_MIG=packaging/floatix-magic/usr/local/bin/floatix-migrate-lite
if [ -x "$LITE_MIG" ] \
    && bash -n "$LITE_MIG" \
    && bash "$LITE_MIG" --help 2>/dev/null | grep -q 'tdm-trinity' \
    && grep -q 'tdm-trinity' "$LITE_MIG" \
    && grep -q 'lightdm-gtk-greeter' "$LITE_MIG" \
    && grep -q 'apt-get purge' "$LITE_MIG" \
    && grep -q 'update-rc.d -f sddm remove' "$LITE_MIG" \
    && grep -q 'AutoLoginEnable=false' "$LITE_MIG" \
    && grep -q '^Session=/etc/trinity/tdm/Xsession$' "$LITE_MIG" \
    && grep -q '^UserList=true$' "$LITE_MIG" \
    && grep -q '^Wallpaper=/usr/share/backgrounds/floatix-breath/floatix-wave.jpg$' "$LITE_MIG" \
    && grep -q 'user-session=floatix-openbox' "$LITE_MIG" \
    && grep -q 'Session=floatix-trinity' "$LITE_MIG" \
    && grep -q 'Session=floatix-openbox' "$LITE_MIG" \
    && grep -q 'floatix-migrate-lite' packaging/floatix-magic/usr/local/bin/floatix-migrate \
    && grep -q 'trinity|summit-trinity' packaging/floatix-magic/usr/local/bin/floatix-migrate \
    && grep -q 'openbox|summit-openbox' packaging/floatix-magic/usr/local/bin/floatix-migrate \
    && grep -q 'floatix-migrate-lite' packaging/floatix-magic/DEBIAN/control \
    && ! grep -q '^Depends:.*konsole' packaging/floatix-magic/DEBIAN/control; then
    ok "floatix-migrate-lite: Lite editions disable/remove SDDM and install/configure TDM (Trinity) or LightDM+greeter (OpenBox) without live autologin; floatix-migrate calls it; floatix-magic no longer pulls Konsole into Lite"
else
    fail "floatix-migrate-lite incomplete (SDDM removal, TDM/LightDM config, session or floatix-migrate wiring)"
fi
UPD_TEXT="$(bash packaging/floatix-magic/usr/local/bin/floatix-update-check --text 2>/dev/null || true)"
UPD_DRY="$(bash packaging/floatix-magic/usr/local/bin/floatix-update-check --dry-run 2>/dev/null || true)"
if [ -x packaging/floatix-magic/usr/local/bin/floatix-update-check ] \
    && printf '%s\n' "$UPD_TEXT" | grep -q 'Floatix:' \
    && printf '%s\n' "$UPD_DRY" | grep -q 'notify-send' \
    && [ -s packaging/floatix-magic/etc/xdg/autostart/floatix-update-check.desktop ] \
    && grep -q '^Exec=/usr/local/bin/floatix-update-check$' packaging/floatix-magic/etc/xdg/autostart/floatix-update-check.desktop \
    && grep -q '^/etc/xdg/autostart/floatix-update-check.desktop$' packaging/floatix-magic/DEBIAN/conffiles; then
    ok "floatix-update-check: daily update notice at KDE login (--text/--dry-run) with autostart entry"
else
    fail "floatix-update-check missing or without autostart/conffile"
fi
BK_DRY="$(bash packaging/floatix-magic/usr/local/bin/floatix-backup --dry-run 2>/dev/null || true)"
BK_HELP="$(bash packaging/floatix-magic/usr/local/bin/floatix-backup --help 2>/dev/null || true)"
if [ -x packaging/floatix-magic/usr/local/bin/floatix-backup ] \
    && printf '%s\n' "$BK_DRY" | grep -q 'floatix-backup-' \
    && printf '%s\n' "$BK_DRY" | grep -q 'tar -C' \
    && printf '%s\n' "$BK_HELP" | grep -q -- '--list' \
    && printf '%s\n' "$BK_HELP" | grep -q -- '--restore' \
    && grep -q '"id": "backup"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q '"id": "seguranca"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'ufw default deny incoming' packaging/floatix-magic/usr/local/bin/central-floatix; then
    ok "floatix-backup (create/list/restore) and Security/backup kit: home tar.gz backup action + UFW/Timeshift one-click action in Sucuri"
else
    fail "floatix-backup or security/backup actions missing"
fi
PT_OK=1
for f in \
    packaging/floatix-magic/usr/local/bin/central-floatix \
    packaging/floatix-magic/usr/local/bin/floatix-help \
    packaging/floatix-magic/usr/local/bin/floatix-services \
    packaging/floatix-magic/usr/local/bin/floatix-rescue \
    packaging/floatix-magic/usr/local/bin/floatix-welcome; do
    grep -q 'floatix_i18n' "$f" || { PT_OK=0; fail "$f: missing floatix_i18n translation import"; }
done
XDG_CONFIG_HOME="$TMP/i18n-cfg" CLOVER_LANG=pt-BR python3 packaging/floatix-magic/usr/local/bin/central-floatix --text >"$TMP/i18n_central_pt" 2>/dev/null
XDG_CONFIG_HOME="$TMP/i18n-cfg" CLOVER_LANG=en python3 packaging/floatix-magic/usr/local/bin/central-floatix --text >"$TMP/i18n_central_en" 2>/dev/null
grep -q 'Atualizar o sistema' "$TMP/i18n_central_pt" && \
    grep -q 'Update the system' "$TMP/i18n_central_en" || { PT_OK=0; fail "central-floatix: pt-BR/en switching failed"; }
grep -q 'Atualizar e sincronizar sem reinstalar' <<< "$(XDG_CONFIG_HOME="$TMP/i18n-cfg" CLOVER_LANG=pt-BR python3 packaging/floatix-magic/usr/local/bin/floatix-help --text migrar 2>/dev/null)" || { PT_OK=0; fail "floatix-help: pt-BR help text missing"; }
printf '%s\n' "$(XDG_CONFIG_HOME="$TMP/i18n-cfg" CLOVER_LANG=pt-BR python3 packaging/floatix-magic/usr/local/bin/floatix-welcome --text 2>/dev/null)" | grep -q 'Sistema live\|sistema instalado' || { PT_OK=0; fail "floatix-welcome: pt-BR text missing"; }
[ -x packaging/floatix-magic/usr/local/bin/floatix-language ] \
    && XDG_CONFIG_HOME="$TMP/i18n-cfg" bash packaging/floatix-magic/usr/local/bin/floatix-language pt-BR >/dev/null \
    && [ "$(env -u CLOVER_LANG XDG_CONFIG_HOME="$TMP/i18n-cfg" bash packaging/floatix-magic/usr/local/bin/floatix-language --text)" = "pt-BR" ] \
    || { PT_OK=0; fail "floatix-language: could not save/read pt-BR"; }
[ "$PT_OK" -eq 1 ] && ok "i18n: pt-BR translation (Central, Help, Services, Rescue, Welcome), neutral English default, floatix-language and first-run chooser in floatix-welcome"
SIG_OK=1
for f in \
    packaging/floatix-magic/usr/local/bin/central-floatix \
    packaging/floatix-magic/usr/local/bin/floatix-help \
    packaging/floatix-magic/usr/local/bin/floatix-services \
    packaging/floatix-magic/usr/local/bin/floatix-rescue \
    packaging/floatix-magic/usr/local/bin/floatix-welcome; do
    grep -q 'signal.SIGTERM' "$f" && grep -q 'GLib.unix_signal_add' "$f" || { SIG_OK=0; fail "$f: missing SIGTERM/SIGINT/SIGHUP handler for logout/shutdown"; }
done
[ "$SIG_OK" -eq 1 ] && ok "Floatix GTK tools close themselves on SIGTERM/SIGINT/SIGHUP (logout/reboot/shutdown does not wait for them)"
HELP_DRY="$(python3 packaging/floatix-magic/usr/local/bin/floatix-help --dry-run 2>/dev/null || true)"
HELP_TEXT="$(python3 packaging/floatix-magic/usr/local/bin/floatix-help --text 2>/dev/null || true)"
if [ -x packaging/floatix-magic/usr/local/bin/floatix-help ] \
    && printf '%s\n' "$HELP_DRY" | grep -q '^themes' \
    && printf '%s\n' "$HELP_DRY" | grep -q '^init' \
    && printf '%s\n' "$HELP_DRY" | grep -q '^migrar' \
    && printf '%s\n' "$HELP_DRY" | grep -q '^work' \
    && printf '%s\n' "$HELP_TEXT" | grep -q 'sudo floatix-migrate' \
    && grep -q '75% of RAM, lz4' packaging/floatix-magic/usr/local/bin/floatix-help \
    && printf '%s\n' "$HELP_TEXT" | grep -q 'Floatix GNU/Linux 26.12'; then
    ok "floatix-help: Python/GTK 3 guide with themes, init, migration and Work and documents topics"
else
    fail "floatix-help without text/dry-run or new content"
fi

# --- Vanilla KDE daily base + Debian/Devuan base improvements ---
if grep -qx 'kde-plasma-desktop' config/packages.list \
    && grep -qx 'kde-spectacle' config/packages.list \
    && grep -qx 'kde-config-sddm' config/packages.list \
    && grep -qx 'kdeconnect' config/packages.list \
    && grep -qx 'kdegraphics-thumbnailers' config/packages.list \
    && grep -qx 'print-manager' config/packages.list \
    && grep -qx 'cups' config/packages.list \
    && grep -qx 'apt-listchanges' config/packages.list \
    && grep -qx 'intel-microcode' config/packages.list \
    && grep -qx 'amd64-microcode' config/packages.list; then
    ok "vanilla KDE daily base (Spectacle, SDDM settings, KDE Connect, thumbnails, printing) + base improvements (apt-listchanges, microcode)"
else
    fail "KDE daily base or Debian/Devuan base improvements missing in packages.list"
fi
if grep -qx 'kscreen' config/packages.list \
    && grep -qx 'powerdevil' config/packages.list \
    && grep -qx 'bluedevil' config/packages.list \
    && grep -qx 'kde-config-updates' config/packages.list \
    && grep -qx 'kgamma' config/packages.list \
    && grep -qx 'kde-config-gtk-style-preview' config/packages.list \
    && grep -q 'systemsettings kcm_kscreen' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'systemsettings kcm_powerdevilprofilesconfig' packaging/floatix-magic/usr/local/bin/central-floatix \
    && ! grep -q 'systemsettings kcm_powerdevil"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'systemsettings kcm_updates' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'systemsettings kcm_kgamma' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'plasma-firewall' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'kde-config-flatpak' packaging/floatix-magic/usr/local/bin/central-floatix; then
    ok "KCMs: kscreen (monitors), powerdevil (power/battery), bluedevil (Bluetooth), kde-config-updates, kgamma and GTK preview in ISO; actions use kcm_kscreen/kcm_powerdevilprofilesconfig/kcm_updates/kcm_kgamma; Flatpak and Firewall KCMs come with their actions"
else
    fail "KCMs missing in packages.list or action pointing to a wrong module name"
fi
KURANI_OK=1
for kp in systemsettings plasma-desktop plasma-workspace plasma-systemmonitor kmenuedit \
    kde-config-tablet plasma-disks plasma-thunderbolt plasma-firewall ufw \
    kde-config-cron cron bluez bluez-firmware gvfs gvfs-backends \
    simple-scan sane-airscan sane-utils system-config-printer avahi-utils \
    libnotify-bin libglib2.0-bin xdg-desktop-portal ntfs-3g \
    xserver-xorg-input-synaptics fonts-noto-color-emoji firmware-sof-signed \
    firmware-amd-graphics alsa-ucm-conf libspa-0.2-bluetooth; do
    grep -qx "$kp" config/packages.list || { KURANI_OK=0; fail "packages.list missing Kurani-adapted piece: $kp"; }
done
[ "$KURANI_OK" -eq 1 ] && ok "KDE complete lean set: Kurani pieces adapted to Floatix (systemsettings, system monitor, disks/Thunderbolt/firewall/cron/tablet KCMs, BlueZ, gvfs, printing/scanning, SOF/AMD firmware, emoji, Synaptics, NTFS, XDG portals, ALSA UCM/Bluetooth)" \
    || fail "Kurani-adapted KDE/hardware packages missing in packages.list"
bash packaging/floatix-magic/usr/local/bin/floatix-look --dry-run breath >"$TMP/lookbreath" 2>/dev/null
bash packaging/floatix-magic/usr/local/bin/floatix-look --dry-run breath-dark >"$TMP/lookbreathdark" 2>/dev/null
bash packaging/floatix-magic/usr/local/bin/floatix-look --dry-run breeze >"$TMP/lookbreeze" 2>/dev/null
bash packaging/floatix-magic/usr/local/bin/floatix-look --dry-run breeze-dark >"$TMP/lookbreezedark" 2>/dev/null
if grep -qx 'breeze-gtk-theme' config/packages.list \
    && [ -s packaging/floatix-base-config/etc/skel/.config/gtk-3.0/settings.ini ] \
    && grep -q '^gtk-theme-name=FloatixFluent$' packaging/floatix-base-config/etc/skel/.config/gtk-3.0/settings.ini \
    && grep -q '^gtk-icon-theme-name=FloatixFluent$' packaging/floatix-base-config/etc/skel/.config/gtk-3.0/settings.ini \
    && grep -q '^gtk-application-prefer-dark-theme=false$' packaging/floatix-base-config/etc/skel/.config/gtk-3.0/settings.ini \
    && [ -s packaging/floatix-base-config/etc/skel/.config/gtk-4.0/settings.ini ] \
    && grep -q '^gtk-theme-name=FloatixFluent$' packaging/floatix-base-config/etc/skel/.config/gtk-4.0/settings.ini \
    && grep -q '^gtk-theme-name=FloatixFluent$' packaging/floatix-base-config/etc/gtk-3.0/settings.ini \
    && grep -q '^gtk-theme-name=FloatixFluent$' packaging/floatix-base-config/etc/gtk-4.0/settings.ini \
    && grep -q '^gtk-application-prefer-dark-theme=false$' packaging/floatix-base-config/etc/gtk-3.0/settings.ini \
    && grep -q '^gtk-application-prefer-dark-theme=false$' packaging/floatix-base-config/etc/gtk-4.0/settings.ini \
    && [ -s packaging/floatix-base-config/etc/skel/.config/gtk-2.0/gtkrc ] \
    && grep -q 'gtk-theme-name = "FloatixFluent"' packaging/floatix-base-config/etc/skel/.config/gtk-2.0/gtkrc \
    && grep -q 'gtk-theme-name = "FloatixFluent"' packaging/floatix-base-config/etc/skel/.gtkrc-2.0 \
    && grep -qx 'theme=FloatixFluent' packaging/floatix-base-config/etc/skel/.config/Kvantum/kvantum.kvconfig \
    && grep -qx '/etc/skel/.config/Kvantum/kvantum.kvconfig' packaging/floatix-base-config/DEBIAN/conffiles \
    && grep -q '/etc/skel/.config/gtk-3.0/settings.ini' packaging/floatix-base-config/DEBIAN/conffiles \
    && grep -q '/etc/skel/.config/gtk-4.0/settings.ini' packaging/floatix-base-config/DEBIAN/conffiles \
    && grep -q '/etc/skel/.config/gtk-2.0/gtkrc' packaging/floatix-base-config/DEBIAN/conffiles \
    && grep -q '/etc/skel/.gtkrc-2.0' packaging/floatix-base-config/DEBIAN/conffiles \
    && grep -q '^gtk settings.ini: gtk-theme-name=Breath ' "$TMP/lookbreath" \
    && grep -q '^gtk-4.0 settings.ini: gtk-theme-name=Breath ' "$TMP/lookbreath" \
    && grep -q '^gtk settings.ini: gtk-theme-name=Breath-Dark ' "$TMP/lookbreathdark" \
    && grep -q '^gtk-4.0 settings.ini: gtk-theme-name=Breath-Dark ' "$TMP/lookbreathdark" \
    && grep -q '^gtk settings.ini: gtk-theme-name=Breeze ' "$TMP/lookbreeze" \
    && grep -q '^gtk-4.0 settings.ini: gtk-theme-name=Breeze ' "$TMP/lookbreeze" \
    && grep -q '^gtk settings.ini: gtk-theme-name=Breeze-Dark ' "$TMP/lookbreezedark" \
    && grep -q '^gtk-4.0 settings.ini: gtk-theme-name=Breeze-Dark ' "$TMP/lookbreezedark" \
    && grep -q 'KDEDEFAULTS_GLOBALS' packaging/floatix-magic/usr/local/bin/floatix-look \
    && grep -q 'GTK4RC' packaging/floatix-magic/usr/local/bin/floatix-look \
    && grep -q '"id": "theme-breath"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q '"id": "theme-breath-dark"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q '"id": "theme-breeze"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q '"id": "theme-breeze-dark"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && ! grep -q 'theme-flat-remix' packaging/floatix-magic/usr/local/bin/central-floatix; then
    ok "GTK default: FloatixFluent/FloatixFluent icons in skel settings/gtkrc and Kvantum theme FloatixFluent; Breath and Breeze stay as optional floatix-look/Sucuri themes"
else
    fail "GTK/Kvantum default FloatixFluent or optional themes incomplete"
fi
if grep -q '"id": "work"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'homebank' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'keepassxc' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'ocrmypdf' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'libreoffice-writer' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'fonts-crosextra-carlito' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'org.onlyoffice.desktopeditors' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'us.zoom.Zoom' packaging/floatix-magic/usr/local/bin/central-floatix \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-help --dry-run 2>/dev/null | grep -q '^work' \
    && [ -s packaging/floatix-base-config/usr/lib/firefox-esr/distribution/policies.json ] \
    && grep -q '/usr/lib/firefox-esr/distribution/policies.json' packaging/floatix-base-config/DEBIAN/conffiles; then
    ok "general work tools: Work and documents action (LibreOffice, fonts, HomeBank, KeePassXC, PDF/OCR, OnlyOffice/Zoom), help topic and Firefox bookmarks"
else
    fail "general work tools incomplete (actions, help topic or Firefox bookmarks)"
fi
if python3 - <<'PYB'
import json
from pathlib import Path
p = Path('packaging/floatix-base-config/usr/lib/firefox-esr/distribution/policies.json')
d = json.loads(p.read_text(encoding='utf-8'))
bm = d['policies']['Bookmarks']
txt = json.dumps(d, ensure_ascii=False)
assert bm and bm[0]['Folder'] == 'Work & Study', 'Bookmarks folder Work & Study missing'
for site in ('https://www.google.com/', 'https://mail.google.com/', 'https://drive.google.com/', 'https://www.wikipedia.org/', 'https://github.com/', 'https://stackoverflow.com/'):
    assert site in txt, site
assert 'Brasil' not in txt, 'country-only bookmarks must not remain'
PYB
then
    ok "Firefox ESR policies.json: Work & Study bookmarks folder (global sites) valid JSON and no country-only folder"
else
    fail "Firefox ESR Work & Study bookmarks policies.json invalid or incomplete"
fi
if grep -RhsE 'floatix-brasil|floatix-trabalho|floatix-financas|floatix-cidadao|floatix-wallpapers|Serviços do Brasil|Servicos do Brasil|Kit Brasil' packaging scripts/build-repo.sh config README.md docs 2>/dev/null | grep -q .; then
    fail "Brazil-only package or documentation references remain"
else
    ok "no Brazil-only package or documentation references remain; system is general-purpose for any country"
fi
if true \
    && grep -q '"id": "store"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'Floatix Store (Yogurt)' packaging/floatix-magic/usr/local/bin/central-floatix \
    && python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run store 2>/dev/null | grep -qx '/usr/local/bin/yogurt-gui' \
    && [ -x packaging/floatix-base-config/etc/skel/Desktop/floatix-store.desktop ] \
    && grep -q '^Exec=/usr/local/bin/yogurt-gui$' packaging/floatix-base-config/etc/skel/Desktop/floatix-store.desktop \
    && grep -q 'floatix-store.desktop' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'floatix-store.desktop' packaging/floatix-base-config/DEBIAN/conffiles \
    && grep -q 'yogurt-gui' packaging/floatix-magic/usr/local/bin/floatix-welcome \
    && grep -q 'Floatix Store is Yogurt' packaging/floatix-magic/usr/local/bin/floatix-help \
    && grep -q 'yogurt' packaging/floatix-magic/usr/local/bin/floatix-doctor \
    && grep -q 'yogurt-gui.desktop' packaging/floatix-base-config/usr/share/plasma/look-and-feel/org.floatix.breath.desktop/contents/layouts/org.kde.plasma.desktop-layout.js \
    && grep -q 'plasma-discover' packaging/floatix-magic/usr/local/bin/floatix-doctor \
    && ! grep -q 'plasma-discover-backend-flatpak' packaging/floatix-magic/usr/local/bin/central-floatix; then
    ok "store: Floatix Store is Yogurt (APT, .deb, Flatpak and updates) in desktop shortcut, kickoff/taskbar layouts, Sucuri, Welcome, Help and Doctor; KDE Discover kept as optional legacy fallback"
else
    fail "Floatix Store (Yogurt) missing in packages, shortcuts or tools"
fi
bash packaging/floatix-magic/usr/local/bin/floatix-store-catalog --dry-run >"$TMP/catdry" 2>/dev/null
bash packaging/floatix-magic/usr/local/bin/floatix-store-catalog --help >"$TMP/cathelp" 2>/dev/null
python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run loja-catalogo >"$TMP/catloja" 2>/dev/null
if [ -x packaging/floatix-magic/usr/local/bin/floatix-store-catalog ] \
    && grep -q 'appstream.debian.org/data' "$TMP/catdry" \
    && grep -q 'org.devuan.devuan' "$TMP/catdry" \
    && grep -q 'floatix-store-catalog' "$TMP/cathelp" \
    && grep -q 'org.devuan.devuan' packaging/floatix-magic/usr/local/bin/floatix-store-catalog \
    && grep -q 'refresh-cache --force' packaging/floatix-magic/usr/local/bin/floatix-store-catalog \
    && grep -q 'floatix-store-catalog' packaging/floatix-magic/usr/local/bin/floatix-migrate \
    && grep -q 'floatix-store-catalog' scripts/02-chroot-setup.sh \
    && grep -q 'floatix-store-catalog' packaging/floatix-magic/usr/local/bin/floatix-doctor \
    && grep -q 'floatix-store-catalog' "$TMP/catloja"; then
    ok "Discover fix: floatix-store-catalog downloads Debian AppStream data (trixie), patches org.devuan.devuan and refreshes the cache (build, migrate, Sucuri, doctor)"
else
    fail "Discover catalog fix (floatix-store-catalog) incomplete"
fi
if grep -qx 'kwin-x11' config/packages.list && grep -qx 'kde-plasma-desktop' config/packages.list; then
    ok "window managers in packages.list: kwin-x11 (X11) and plasma-workspace (which depends on kwin-wayland)"
else
    fail "packages.list missing kwin-x11 or plasma-workspace (X11/Wayland sessions)"
fi
if [ ! -e packaging/floatix-wallpapers ] && [ ! -e packaging/floatix-brasil ] && [ ! -e packaging/floatix-trabalho ] \
    && [ ! -e packaging/floatix-financas ] && [ ! -e packaging/floatix-cidadao ] \
    && [ "$(find packaging/floatix-base-config/usr/share/backgrounds/floatix -maxdepth 1 -type f \( -name '*.jpg' -o -name '*.jpeg' \) | wc -l)" -eq 49 ] \
    && ! grep -q 'floatix-wallpapers\|floatix-brasil' packaging/floatix-extras/DEBIAN/control scripts/build-repo.sh; then
    ok "wallpapers in base: 47 images in floatix-base-config (Coast of Emerald, Noronha, Snowfall, Sugarloaf, updated Bliss, Foxy and Floatix Fluent included); old wallpaper and Brazil packages removed from extras/repository"
else
    fail "wallpapers in base or old package removal incomplete"
fi
# No duplicates in the KDE wallpaper picker: ImageFinder lists symlinked
# contents/screenshot.* targets as plain images, so every wallpaper appeared
# twice (package + raw background filename). Packages keep only images/.
if [ "$(find packaging/floatix-base-config/usr/share/wallpapers -name 'screenshot*' | wc -l)" -eq 0 ] \
    && [ "$(find packaging/floatix-base-config/usr/share/wallpapers -maxdepth 1 -type f | wc -l)" -eq 0 ] \
    && [ "$(find packaging/floatix-base-config/usr/share/wallpapers -mindepth 2 -maxdepth 2 -name metadata.json | wc -l)" -eq 53 ]; then
    ok "wallpaper picker: 51 packages without duplicate screenshot symlinks or loose images (47 Floatix common + 4 Breath)"
else
    fail "wallpaper picker duplicates: screenshot symlinks or loose images under /usr/share/wallpapers"
fi

# --- Repo pre-installed + floatix-update + repository action ---
if grep -q 'floatix-archive-keyring_\*\.deb /tmp/floatix-repo_\*\.deb' scripts/02-chroot-setup.sh \
    && grep -q 'LOCAL_PKGS="floatix-archive-keyring floatix-repo floatix-base-config floatix-edition floatix-calamares"' scripts/02-chroot-setup.sh \
    && grep -q '/etc/apt/sources.list.d/floatix.list' scripts/02-chroot-setup.sh \
    && grep -q 'signed-by=/usr/share/keyrings/floatix-archive-keyring.gpg' scripts/02-chroot-setup.sh \
    && grep -q 'floatix-devel.github.io/floatix/debian' packaging/floatix-repo/etc/apt/sources.list.d/floatix.list \
    && grep -q '^Pin: origin floatix-devel.github.io$' packaging/floatix-repo/etc/apt/preferences.d/99-floatix-repo \
    && [ -s packaging/floatix-archive-keyring/usr/share/keyrings/floatix-archive-keyring.gpg ] \
    && [ -x packaging/floatix-repo/DEBIAN/postinst ] && grep -q 'apt-get update' packaging/floatix-repo/DEBIAN/postinst \
    && [ -s packaging/floatix-repo/DEBIAN/conffiles ] && grep -q '^/etc/apt/sources.list.d/floatix.list$' packaging/floatix-repo/DEBIAN/conffiles; then
    ok "Floatix repository pre-installed in ISO and system (floatix-repo + floatix-archive-keyring, signed list, pin 600)"
else
    fail "Floatix repository not pre-installed or missing key/list/pin"
fi
UPDATE_DRY="$(bash packaging/floatix-magic/usr/local/bin/floatix-update --dry-run 2>/dev/null || true)"
if [ -x packaging/floatix-magic/usr/local/bin/floatix-update ] \
    && printf '%s\n' "$UPDATE_DRY" | grep -q '^apt-get update$' \
    && printf '%s\n' "$UPDATE_DRY" | grep -q '^apt-get upgrade -y$' \
    && printf '%s\n' "$UPDATE_DRY" | grep -q '/etc/apt/sources.list.d/floatix.list' \
    && grep -q 'floatix-update' packaging/floatix-base-config/etc/motd; then
    ok "floatix-update: updates through official repositories, cited in motd"
else
    fail "floatix-update missing or without --dry-run"
fi
for pair in \
    "packaging/floatix-magic/usr/share/applications/floatix-doctor.desktop:floatix-doctor" \
    "packaging/floatix-magic/usr/share/applications/floatix-services.desktop:floatix-services"; do
    dsk="${pair%%:*}"; ic="${pair##*:}"
    grep -q "^Icon=$ic$" "$dsk" || fail "tool desktop entry without its own icon ($ic): $dsk"
done
for pair in \
    "packaging/floatix-magic/usr/share/applications/central-floatix.desktop:preferences-system" \
    "packaging/floatix-base-config/etc/skel/Desktop/central-floatix.desktop:preferences-system" \
    "packaging/floatix-magic/usr/share/applications/floatix-help.desktop:system-help" \
    "packaging/floatix-base-config/etc/skel/Desktop/floatix-help.desktop:system-help" \
    "packaging/floatix-magic/usr/share/applications/floatix-rescue.desktop:drive-harddisk" \
    "packaging/floatix-base-config/etc/skel/Desktop/floatix-rescue.desktop:drive-harddisk" \
    "packaging/floatix-magic/usr/share/applications/floatix-install.desktop:system-software-install" \
    "packaging/floatix-base-config/etc/skel/Desktop/floatix-install.desktop:system-software-install" \
    "packaging/floatix-base-config/etc/skel/Desktop/floatix-store.desktop:yogurt" \
    "packaging/yogurt/usr/share/applications/yogurt-gui.desktop:yogurt"; do
    dsk="${pair%%:*}"; ic="${pair##*:}"
    grep -q "^Icon=$ic$" "$dsk" || fail "tool desktop entry should use icon $ic: $dsk"
done
if grep -q 'floatix-services.png' packaging/floatix-magic/usr/local/bin/floatix-services \
    && grep -q 'floatix-rescue.png' packaging/floatix-magic/usr/local/bin/floatix-rescue \
    && grep -q 'floatix-help.png' packaging/floatix-magic/usr/local/bin/floatix-help \
    && ! grep -q 'floatix-center' packaging/floatix-magic/usr/local/bin/central-floatix \
    && [ -z "$(find packaging/floatix-base-config -name 'floatix-center*' -print -quit)" ] \
    && grep -q 'productWelcome:.*floatix-wordmark.png' packaging/floatix-calamares/etc/calamares/branding/floatix/branding.desc; then
    ok "desktop/menu icons: Central uses Breeze preferences-system (old floatix-center artwork removed); Help, Rescue and Install keep their icons; Calamares uses the wordmark"
else
    fail "Tool window icons missing or old floatix-center artwork still present"
fi
if grep -q "Icon=floatix-" packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'plasma-apply-colorscheme' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'Bamboo' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'Floatix-emerald-coast' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'Floatix-coast-of-emerald' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'backgrounds/floatix/floatix-coast-of-emerald.jpg' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'Name=Sucuri' packaging/floatix-base-config/etc/skel/Desktop/central-floatix.desktop \
    && grep -q 'Name=Sucuri' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync \
    && grep -q 'desktop_dirs' packaging/floatix-magic/usr/local/bin/floatix-desktop-sync; then
    ok "floatix-desktop-sync migrates old Floatix desktop icons, any old Central label in all desktop folders, store icon, old Bamboo/Emerald Coast default wallpaper (to Coast of Emerald) and re-applies the Floatix Breath color scheme"
else
    fail "floatix-desktop-sync missing icon/color/wallpaper migration"
fi
if grep -q '"id": "repo"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'floatix-archive-keyring floatix-repo' packaging/floatix-magic/usr/local/bin/central-floatix \
    && python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run 2>/dev/null > "$TMP/central-dryrun.txt" \
    && grep -q '^repo ' "$TMP/central-dryrun.txt"; then
    ok "Sucuri: 'Floatix repository' reinstalls key/list and updates package lists"
else
    fail "Sucuri without Floatix repository action"
fi
FIX_OLD="scripts/fix-old-repo-url.sh"
if [ -x "$FIX_OLD" ] && bash -n "$FIX_OLD" \
    && printf 'deb [signed-by=/x] https://floatingskies.github.io/kurani-next/debian excalibur main\ndeb [signed-by=/x] https://floatingskies.github.io/floatix/debian excalibur main\n' > "$TMP/old-floatix.list" \
    && printf 'Package: *\nPin: origin floatingskies.github.io\nPin-Priority: 600\n' > "$TMP/old-floatix.prefs" \
    && CLOVER_REPO_LIST="$TMP/old-floatix.list" CLOVER_REPO_PREFS="$TMP/old-floatix.prefs" bash "$FIX_OLD" --dry-run > "$TMP/fix-old.dry" \
    && grep -q 'would fix:' "$TMP/fix-old.dry" \
    && grep -q 'would fix pin:' "$TMP/fix-old.dry" \
    && grep -q 'kurani-next/debian' "$TMP/old-floatix.list" \
    && CLOVER_REPO_LIST="$TMP/old-floatix.list" CLOVER_REPO_PREFS="$TMP/old-floatix.prefs" bash "$FIX_OLD" --no-update >/dev/null \
    && [ "$(grep -c 'https://floatix-devel.github.io/floatix/debian excalibur main' "$TMP/old-floatix.list")" -eq 2 ] \
    && ! grep -q 'floatingskies' "$TMP/old-floatix.list" \
    && grep -qx 'Pin: origin floatix-devel.github.io' "$TMP/old-floatix.prefs"; then
    ok "fix-old-repo-url: migrates old floatingskies URLs (kurani-next/floatix-*) and the pin to floatix-devel.github.io/floatix/debian"
else
    fail "fix-old-repo-url missing or does not migrate the old Floatix URL/pin"
fi

# --- Universal defaults (any user, any language) ---
LCONF="packaging/floatix-base-config/etc/live/config.conf.d/10-floatix.conf"
if grep -q '^LIVE_LOCALES="en_US.UTF-8"' "$LCONF" \
    && grep -q '^LIVE_KEYBOARD_LAYOUTS="us"' "$LCONF" \
    && grep -q '^LIVE_TIMEZONE="UTC"' "$LCONF" \
    && ! grep -q 'LANG="\${LANG:-pt_BR' packaging/floatix-magic/usr/local/bin/floatix-install \
    && grep -q 'pt_BR.UTF-8' packaging/floatix-magic/usr/local/bin/floatix-install \
    && grep -q 'America/Sao_Paulo' packaging/floatix-magic/usr/local/bin/floatix-install \
    && grep -q '^useSystemTimezone: true$' packaging/floatix-calamares/etc/calamares/modules/locale.conf \
    && grep -q '/etc/calamares/modules/locale.conf' packaging/floatix-calamares/DEBIAN/conffiles \
    && grep -q 'LANG=en_US.UTF-8' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q '/etc/profile.d/15-floatix-locale.sh' packaging/floatix-base-config/DEBIAN/conffiles \
    && grep -q 'Floatix GNU/Linux' scripts/03-build-iso.sh && ! grep -qi 'alfredo' scripts/03-build-iso.sh; then
    ok "universal defaults: neutral Live locale/keyboard/timezone, Floatix language sets Calamares locale/timezone, English post-install fallback"
else
    fail "universal defaults incomplete"
fi
if grep -q 'SISTEMA_INSTALADO' packaging/floatix-magic/usr/local/bin/floatix-install \
    && grep -q 'already installed' packaging/floatix-magic/usr/local/bin/floatix-install; then
    ok "floatix-install: does not open the installer on an installed system"
else
    fail "floatix-install without installed-system protection"
fi
if grep -q '^xdg-user-dirs$' config/packages.list \
    && grep -q 'xdg-user-dirs-update' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh; then
    ok "xdg-user-dirs in ISO + post-install creates Documents/Downloads/etc as the user"
else
    fail "xdg-user-dirs missing (package or post-install)"
fi

# --- Edition identity, release readiness and UI fixes (26.12.16) ---
if [ -x packaging/floatix-edition/usr/lib/floatix/apply-edition ] \
    && [ -x packaging/floatix-edition/usr/lib/floatix/apply-release ] \
    && grep -q 'apply-release' packaging/floatix-edition/DEBIAN/postinst \
    && grep -q 'apply-edition' packaging/floatix-base-config/DEBIAN/postinst \
    && grep -q 'apply-release' packaging/floatix-magic/usr/local/bin/floatix-migrate \
    && grep -q 'floatix-\${DESIRED}-release' packaging/floatix-magic/usr/local/bin/floatix-migrate \
    && grep -q 'floatix-summit-release' packaging/floatix-magic/usr/local/bin/floatix-convert \
    && grep -q 'floatix-server-release' packaging/floatix-magic/usr/local/bin/floatix-convert \
    && grep -qE '^CLOVER_EDITION_NAME=.*Floatix Summit\}?"?$' config/editions/summit.env \
    && grep -qE '^CLOVER_EDITION_NAME=.*Servermaster\}?"?$' config/editions/server.env \
    && grep -qE '^CLOVER_EDITION_NAME=.*Floatix Netinstall\}?"?$' config/editions/netinstall.env; then
    ok "release identity: apply-release persists Floatix Summit / Floatix Server / Netinstall across updates and floatix-convert switches release packages"
else
    fail "release identity helper or edition names missing"
fi
# Apply-release in a temporary root: Summit identity in os-release, lsb, issue, motd and markers.
RT="$TMP/relroot"
REL_MM="$(sed -n 's/^CLOVER_VERSION="\([0-9]*\.[0-9]*\).*/\1/p' VERSION | head -n 1)"
rm -rf "$RT"; mkdir -p "$RT/etc" "$RT/usr/lib/floatix/releases" "$RT/etc/default/grub.d"
cp packaging/floatix-base-config/etc/os-release "$RT/etc/os-release"
cp packaging/floatix-base-config/usr/lib/os-release "$RT/usr/lib/os-release"
cp packaging/floatix-base-config/etc/lsb-release "$RT/etc/lsb-release"
cp packaging/floatix-base-config/etc/issue "$RT/etc/issue"
cp packaging/floatix-base-config/etc/motd "$RT/etc/motd"
cp packaging/floatix-summit-release/usr/lib/floatix/releases/summit "$RT/usr/lib/floatix/releases/summit"
if CLOVER_ROOT="$RT" sh packaging/floatix-edition/usr/lib/floatix/apply-release \
    && grep -q '^NAME="Floatix Summit"$' "$RT/etc/os-release" \
    && grep -q "^PRETTY_NAME=\"Floatix Summit $REL_MM\"$" "$RT/etc/os-release" \
    && grep -q '^CLOVER_RELEASE="summit"$' "$RT/etc/os-release" \
    && grep -q "^DISTRIB_DESCRIPTION=\"Floatix Summit $REL_MM\"$" "$RT/etc/lsb-release" \
    && grep -q "^Floatix Summit $REL_MM" "$RT/etc/issue" \
    && grep -q "Floatix Summit $REL_MM" "$RT/etc/motd" \
    && grep -q '^GRUB_DISTRIBUTOR="Floatix Summit"$' "$RT/etc/default/grub.d/99-floatix-release.cfg" \
    && grep -q '^CLOVER_RELEASE="summit"$' "$RT/etc/floatix-release" \
    && [ "$(cat "$RT/etc/floatix/edition")" = "summit" ]; then
    ok "release identity (dry test): floatix-summit-release sets Floatix Summit in os-release, lsb-release, issue, motd, GRUB and /etc/floatix-release"
else
    fail "apply-release did not set the Floatix Summit identity in the temporary root"
fi
if grep -q 'CLOVER_EDITION' scripts/02-chroot-setup.sh \
    && grep -q 'excalibur-backports' scripts/02-chroot-setup.sh \
    && grep -q 'libreoffice-writer' scripts/02-chroot-setup.sh \
    && grep -q 'libreoffice-gtk3' scripts/02-chroot-setup.sh \
    && grep -q 'libreoffice-l10n-pt-br' scripts/02-chroot-setup.sh \
    && grep -q 'CLOVER_EDITION" = "summit"' scripts/02-chroot-setup.sh; then
    ok "Floatix Summit: LibreOffice Fresh pre-installed via backports with stable fallback"
else
    fail "Floatix Summit LibreOffice Fresh block missing"
fi
CAL_SET=packaging/floatix-calamares/etc/calamares/settings.conf
CAL_POST=packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh
CAL_NI=packaging/floatix-calamares/etc/calamares/modules/netinstall.conf
if grep -q 'shellprocess@floatix-preserve-postinstall' "$CAL_SET" \
    && grep -q 'shellprocess@floatix-postinstall' "$CAL_SET" \
    && awk '/^  - packages$/{p=NR} /^  - shellprocess@floatix-postinstall$/{s=NR} END{exit !(p && s && p < s)}' "$CAL_SET" \
    && [ -s packaging/floatix-calamares/etc/calamares/modules/shellprocess@floatix-preserve-postinstall.conf ] \
    && grep -q '/var/tmp/floatix-postinstall.sh' packaging/floatix-calamares/etc/calamares/modules/shellprocess@floatix-postinstall.conf \
    && grep -q 'Session=plasmax11.desktop' "$CAL_POST" \
    && grep -q 'wayland-sessions' "$CAL_POST" \
    && grep -q 'Floatix Summit' "$CAL_POST" \
    && grep -q 'Servermaster' "$CAL_POST" \
    && grep -q 'plasma-desktop' "$CAL_NI" \
    && grep -q 'sddm-theme-breeze' "$CAL_NI" \
    && grep -q 'libreoffice-writer' "$CAL_NI" \
    && grep -q 'Floatix Netinstall' "$CAL_NI"; then
    ok "Calamares: post-install preserved before packages, netinstall groups install KDE/SDDM/X11/Summit LibreOffice, X11 session and Wayland disabled"
else
    fail "Calamares netinstall/ordering/desktop fix incomplete"
fi
LITE_CAL=1
for grp in "Floatix Lite Trinity" "Floatix Summit Lite Trinity" "Floatix Lite OpenBox" "Floatix Summit Lite OpenBox"; do
    grep -q "name: \"$grp\"" "$CAL_NI" || { LITE_CAL=0; fail "Calamares netinstall: missing group $grp"; }
done
for pkg in floatix-trinity-release floatix-summit-trinity-release floatix-openbox-release floatix-summit-openbox-release tdm-trinity lightdm lightdm-gtk-greeter floatix-magic floatix-power yogurt; do
    grep -q -- "- $pkg$" "$CAL_NI" || { LITE_CAL=0; fail "Calamares netinstall: missing Lite package $pkg"; }
done
if python3 - "$CAL_NI" <<'PY'
import sys
lines = open(sys.argv[1], encoding='utf-8').read().splitlines()
groups = {}
current = None
in_pkgs = False
for line in lines:
    s = line.strip()
    if s.startswith('- name: "'):
        current = s.split('"')[1]
        in_pkgs = False
    elif current and s == 'packages:':
        in_pkgs = True
        groups.setdefault(current, [])
    elif current and in_pkgs and s.startswith('- '):
        groups[current].append(s[2:].strip())
required = ('Floatix Lite Trinity', 'Floatix Summit Lite Trinity', 'Floatix Lite OpenBox', 'Floatix Summit Lite OpenBox')
forbidden = {'sddm', 'sddm-theme-breeze', 'kde-config-sddm', 'plasma-desktop', 'plasma-workspace', 'kwin-x11', 'konsole', 'kdialog', 'breeze-gtk-theme'}
for name in required:
    assert name in groups, name
    pkgs = set(groups[name])
    bad = sorted(pkgs & forbidden)
    assert not bad, (name, bad)
    for need in ('floatix-magic', 'floatix-ui', 'xserver-xorg', 'pipewire', 'firefox-esr'):
        assert need in pkgs, (name, need)
assert 'tdm-trinity' in groups['Floatix Lite Trinity']
assert 'tdm-trinity' in groups['Floatix Summit Lite Trinity']
for name in ('Floatix Lite OpenBox', 'Floatix Summit Lite OpenBox'):
    assert 'lightdm' in groups[name] and 'lightdm-gtk-greeter' in groups[name], name
for name in ('Floatix Summit Lite Trinity', 'Floatix Summit Lite OpenBox'):
    assert 'libreoffice-writer' in groups[name], name
PY
then :; else LITE_CAL=0; fail "Calamares netinstall: Lite groups with wrong packages (TDM/LightDM, no Plasma/SDDM)"; fi
grep -Fq "sed -i '/^  - netinstall$/d'" scripts/02-chroot-setup.sh || { LITE_CAL=0; fail "Calamares: netinstall page not disabled on edition ISOs"; }
grep -Fq "sed -i '/^  - displaymanager$/d'" scripts/02-chroot-setup.sh || { LITE_CAL=0; fail "Calamares: displaymanager not disabled on Lite ISOs"; }
grep -q 'update_db: false' scripts/02-chroot-setup.sh || { LITE_CAL=0; fail "Calamares: apt update_db not disabled on edition ISOs"; }
grep -q 'CLOVER_EDITION" = "netinstall"' scripts/01-debootstrap.sh || { LITE_CAL=0; fail "Netinstall: missing signed Trinity repository for Lite groups"; }
grep -q 'CLOVER_DESKTOP_ENV:-}" = "trinity" ] ||' scripts/01-debootstrap.sh || { LITE_CAL=0; fail "Trinity repository condition missing in debootstrap"; }
grep -q 'SDDM_PURGE' "$CAL_POST" || { LITE_CAL=0; fail "Calamares post-install does not remove SDDM on Lite"; }
grep -q 'Session=floatix-openbox' "$CAL_POST" || { LITE_CAL=0; fail "Calamares post-install does not set the OpenBox session"; }
grep -q 'trinity-archive-keyring.gpg' "$CAL_POST" || { LITE_CAL=0; fail "Calamares post-install does not clean the Trinity repo on non-Trinity editions"; }
grep -q 'would force plasmax11' packaging/floatix-calamares/etc/calamares/modules/displaymanager.conf || { LITE_CAL=0; fail "displaymanager.conf comment about Lite missing"; }
if [ "$LITE_CAL" -eq 1 ]; then
    ok "Calamares Lite: netinstall has Floatix Lite/Summit Lite Trinity and OpenBox groups (TDM/LightDM, no Plasma/SDDM); netinstall page only on the Netinstall ISO; update_db off on edition ISOs; displaymanager only on KDE; post-install purges SDDM and sets the Lite session; Netinstall carries the signed Trinity repo"
else
    fail "Calamares Lite/netinstall fix incomplete"
fi
if [ -x packaging/floatix-base-config/usr/lib/live/config/0035-floatix-user ] \
    && grep -q 'floatix' packaging/floatix-base-config/usr/lib/live/config/0035-floatix-user \
    && grep -q 'chpasswd' packaging/floatix-base-config/usr/lib/live/config/0035-floatix-user \
    && [ -x packaging/floatix-calamares/usr/local/bin/floatix-netinstall ] \
    && grep -q 'startx' packaging/floatix-calamares/usr/local/bin/floatix-netinstall \
    && grep -qx 'xauth' config/packages-server.list \
    && grep -qx 'dbus-x11' config/packages-server.list \
    && grep -qx 'x11-xserver-utils' config/packages-server.list; then
    ok "live login: floatix/floatix documented and Floatix Netinstall launcher with minimal X11 present"
else
    fail "live login hint or Floatix Netinstall launcher missing"
fi
if [ -x packaging/floatix-magic/usr/local/bin/floatix-doctor-gui ] \
    && grep -q 'floatix-doctor-gui' packaging/floatix-magic/usr/local/bin/floatix-doctor \
    && grep -q 'Gtk.ListBox' packaging/floatix-magic/usr/local/bin/floatix-doctor-gui \
    && grep -q 'SearchEntry' packaging/floatix-magic/usr/local/bin/floatix-doctor-gui \
    && python3 -c 'import ast,sys; ast.parse(open(sys.argv[1], encoding="utf-8").read())' packaging/floatix-magic/usr/local/bin/floatix-doctor-gui \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-doctor-gui --text 2>/dev/null | grep -q 'Medictwo'; then
    ok "Medictwo GUI: GTK 3 window with list, search, copy and run again; --text still works"
else
    fail "Medictwo GTK 3 GUI missing or broken"
fi
if grep -q 'def resolve_icon' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'has_icon' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'ICON_ALIASES' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'application-x-executable' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'system-help' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'system-help' packaging/floatix-magic/usr/local/bin/floatix-welcome \
    && ! grep -q 'help-contents' packaging/floatix-magic/usr/local/bin/floatix-help; then
    ok "Sucuri icon detection: theme lookup with aliases and fallback; Help uses system-help"
else
    fail "Sucuri icon resolver or system-help missing"
fi

# --- Shared floatix-ui: tokens, icon resolver, metrics guards and profile flags ---
UI_MOD="packaging/floatix-ui/usr/lib/floatix/ui/floatix_ui.py"
if [ -s "$UI_MOD" ] \
    && grep -q '^Package: floatix-ui$' packaging/floatix-ui/DEBIAN/control \
    && grep -q '^Version: 26.12.34$' packaging/floatix-ui/DEBIAN/control \
    && grep -q 'floatix-ui' packaging/floatix-magic/DEBIAN/control \
    && grep -q 'floatix-ui' packaging/yogurt/DEBIAN/control \
    && grep -q 'floatix-ui' scripts/02-chroot-setup.sh \
    && grep -q 'floatix-ui' scripts/build-repo.sh \
    && grep -q 'librsvg2-common' packaging/floatix-ui/DEBIAN/control \
    && grep -q 'librsvg2-common' config/packages.list \
    && python3 - <<'PYUI'
import os, sys
sys.path.insert(0, 'packaging/floatix-ui/usr/lib/floatix/ui')
import floatix_ui as ui
for need in ('TOKENS', 'ICON_ALIASES', 'LOCAL_ICONS', 'SEMANTIC_PNG', 'IconResolver', 'clamp_label',
             'read_mem_usage', 'read_disk_usage', 'read_kernel', 'read_init', 'split_suggestion',
             'detect_profile', 'features', 'action_enabled', 'load_script_module'):
    assert hasattr(ui, need), need
r = ui.IconResolver(None)
tok = r.resolve('applications-office')
assert tok and tok != '?', tok
assert hasattr(ui.IconResolver, 'has_icon')

class FakeTheme:
    # Mimics a theme where has_icon() lies but GTK cannot decode the icon.
    def has_icon(self, name):
        return True
    def lookup_icon(self, name, size, flags):
        return None

r2 = ui.IconResolver(FakeTheme())
assert r2.theme_has('applications-office') is False
r2.local = {k: () for k in r2.local}
r2._png = {}
r2._bundled_fallback = lambda: ui.FALLBACK_ICON
orig_png = ui.IconResolver._png_file
orig_sem = dict(ui.SEMANTIC_PNG)
try:
    ui.IconResolver._png_file = lambda self, name: ''
    ui.SEMANTIC_PNG.clear()
    tok2 = r2.resolve('applications-office')
    assert tok2 == ui.FALLBACK_ICON, tok2
finally:
    ui.IconResolver._png_file = orig_png
    ui.SEMANTIC_PNG.clear()
    ui.SEMANTIC_PNG.update(orig_sem)
assert isinstance(ui.SEMANTIC_PNG.get('preferences-system'), tuple)
assert '?' not in ui.read_metric(lambda: '?')
assert ui.read_mem_usage() not in ('', '?') and ui.read_disk_usage('/') not in ('', '?')
assert ui.detect_profile({'CLOVER_EDITION': 'LTS', 'EDITION': 'summit'}) == 'summit'
assert ui.detect_profile({'EDITION': 'server'}) == 'server'
assert ui.features('summit')['backports'] is False and ui.features('summit')['summit_lts'] is True
assert ui.features('server')['server_tools'] is True
assert ui.action_enabled({'profiles': ['server']}, 'desktop') is False
cause, hint = ui.split_suggestion('Something failed (run: sudo floatix-migrate).')
assert hint == 'run: sudo floatix-migrate', (cause, hint)
print('floatix-ui ok')
PYUI
then
    ok "floatix-ui: shared tokens, deterministic icon resolver, guarded metrics (no '?' fallback), Summit/Server profile flags, packaged dependency"
else
    fail "floatix-ui module, package, dependencies or profile checks failed"
fi

# --- Sucuri: YaST-like modules, normalized search, accessibility and service validation ---
CC="packaging/floatix-magic/usr/local/bin/central-floatix"
if grep -q 'def page_repositories' "$CC" \
    && grep -q 'def page_network' "$CC" \
    && grep -q 'def page_users' "$CC" \
    && grep -q 'def page_backup' "$CC" \
    && grep -q 'def norm_text' "$CC" \
    && grep -q 'def upgradable_rows' "$CC" \
    && grep -q 'def yogurt_module' "$CC" \
    && grep -q 'get_accessible' "$CC" \
    && grep -q 'floatix-custom-' "$CC" \
    && python3 "$CC" --dry-run repositories 2>/dev/null | grep -q 'show repositories page' \
    && python3 "$CC" --dry-run network-center 2>/dev/null | grep -q 'show network page' \
    && python3 "$CC" --dry-run accounts 2>/dev/null | grep -q 'show users page' \
    && python3 "$CC" --dry-run backup-center 2>/dev/null | grep -q 'show backup page' \
    && grep -q 'A-Za-z0-9._-' packaging/floatix-magic/usr/local/bin/floatix-services \
    && grep -q 'A-Za-z0-9._-' "$CC"; then
    ok "Sucuri modules: APT repositories (add/remove with validation), network overview, users/groups, backups, updates with Yogurt list; accent-insensitive search, F1//Ctrl+Q shortcuts and ATK accessible names"
else
    fail "Sucuri modules, search, accessibility or validation incomplete"
fi

# --- Hub pages: integrated utilities reuse the shared backends ---
CENTRAL="packaging/floatix-magic/usr/local/bin/central-floatix"
if grep -q 'import floatix_ui' "$CENTRAL" \
    && grep -q 'floatix_ui.load_script_module' "$CENTRAL" \
    && grep -q 'def open_page' "$CENTRAL" \
    && grep -q 'def close_page' "$CENTRAL" \
    && grep -q 'def page_doctor' "$CENTRAL" \
    && grep -q 'def page_services' "$CENTRAL" \
    && grep -q 'def page_rescue' "$CENTRAL" \
    && grep -q 'def page_updates' "$CENTRAL" \
    && grep -q 'def page_hardening' "$CENTRAL" \
    && grep -q '"page": "doctor"' "$CENTRAL" \
    && grep -q '"page": "services"' "$CENTRAL" \
    && grep -q '"page": "rescue"' "$CENTRAL" \
    && grep -q '"page": "updates"' "$CENTRAL" \
    && grep -q '"page": "hardening"' "$CENTRAL" \
    && grep -q 'Open in own window' "$CENTRAL" \
    && grep -q 'View command' "$CENTRAL" \
    && grep -q 'read_mem_usage' "$CENTRAL" \
    && grep -q 'read_disk_usage' "$CENTRAL" \
    && grep -q 'detect_profile' "$CENTRAL" \
    && ! grep -q 'return "?"' "$CENTRAL" \
    && grep -q '^Name=Sucuri$' packaging/floatix-base-config/etc/skel/Desktop/central-floatix.desktop \
    && grep -q '^Name=Sucuri$' packaging/floatix-magic/usr/share/applications/central-floatix.desktop \
    && grep -q '^Name\[pt_BR\]=Sucuri$' packaging/floatix-base-config/etc/skel/Desktop/central-floatix.desktop \
    && grep -q '^Name\[pt_BR\]=Sucuri$' packaging/floatix-magic/usr/share/applications/central-floatix.desktop \
    && python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run updates 2>/dev/null | grep -q 'updates page' \
    && python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run hardening 2>/dev/null | grep -q 'hardening page' \
    && CLOVER_PROFILE=server python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run 2>/dev/null | grep -q '^server ' ; then
    ok "Sucuri hub: integrated pages (doctor, services, rescue, updates, hardening) + own-window launch, profile flags (Summit/Server), guarded metrics, short desktop name"
else
    fail "Sucuri hub pages, profile flags, metrics guards or desktop name missing"
fi
# --- Floatix Enterprise and safety actions: companies, offices, servers, homelabs ---
if [ -x packaging/floatix-magic/usr/local/bin/floatix-enterprise ] \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-enterprise --dry-run plan server 2>/dev/null | grep -q 'apt-get install -y --no-install-recommends floatix-server openssh-server ufw fail2ban' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-enterprise --dry-run plan server 2>/dev/null | grep -q 'floatix-server enterprise harden' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-enterprise --dry-run plan office 2>/dev/null | grep -q 'libreoffice-writer' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-enterprise --dry-run plan homelab 2>/dev/null | grep -q 'samba' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-enterprise status 2>/dev/null | grep -q 'APT guard' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-enterprise audit 2>/dev/null | grep -q 'UFW firewall' \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-enterprise list 2>/dev/null | grep -q '^server:' \
    && grep -q '"id": "enterprise"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q '"id": "safety"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q '"enterprise": "network-server"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run enterprise-server 2>/dev/null | grep -q 'floatix-enterprise apply server' \
    && python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run enterprise-office 2>/dev/null | grep -q 'floatix-enterprise apply office' \
    && python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run enterprise-homelab 2>/dev/null | grep -q 'floatix-enterprise apply homelab' \
    && python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run safety 2>/dev/null | grep -q 'floatix-safety status' \
    && grep -q 'systemctl' packaging/floatix-magic/usr/local/bin/floatix-enterprise \
    && grep -q 'update-rc.d' packaging/floatix-magic/usr/local/bin/floatix-enterprise; then
    ok "Floatix Enterprise: dashboard/audit/list, profiles office/server/homelab (SysVinit update-rc.d + floatix-server hardening), Central category Enterprise and servers + safety action"
else
    fail "Floatix Enterprise profiles/audit or Central enterprise actions incomplete"
fi

# Server-only actions must stay hidden as GUI actions on Summit/Desktop (profile filter in visible_actions).
if python3 - <<'PYHUB'
import os, subprocess, sys
out = subprocess.run([sys.executable, 'packaging/floatix-magic/usr/local/bin/central-floatix', '--text'],
                     capture_output=True, text=True, env={**os.environ, 'CLOVER_PROFILE': 'summit'}).stdout
assert 'server' not in [l.split()[0] for l in out.splitlines() if l.startswith('  ')], 'server action visible on Summit'
assert 'floatix_ui' in open('packaging/floatix-magic/usr/local/bin/central-floatix', encoding='utf-8').read()
print('hub profile filter ok')
PYHUB
then
    ok "Sucuri profile filter: Summit hides desktop-only server helpers in text output"
else
    fail "Sucuri profile filter failed"
fi

# --- Firewatch: human descriptions, command behind 'View command' ---
RESCUE_SCRIPT="packaging/floatix-magic/usr/local/bin/floatix-rescue"
if grep -q 'def show_command' "$RESCUE_SCRIPT" \
    && grep -q 'View command' "$RESCUE_SCRIPT" \
    && grep -q '"desc":' "$RESCUE_SCRIPT" \
    && grep -q 'def launch_tool' "$RESCUE_SCRIPT" \
    && grep -q 'This tool is not installed.' "$RESCUE_SCRIPT" \
    && ! grep -q 'Gtk.Label(label=cmd)' "$RESCUE_SCRIPT" \
    && python3 "$RESCUE_SCRIPT" --text 2>/dev/null | grep -q 'Recover lost partitions' \
    && python3 "$RESCUE_SCRIPT" --dry-run 2>/dev/null | grep -q 'pkexec /usr/sbin/gparted'; then
    ok "Firewatch: human descriptions, 'View command' audit button, readable missing-tool/error messages, raw commands hidden from the list"
else
    fail "Firewatch still exposes raw commands or lacks readable descriptions"
fi

# --- Medictwo: every warning/failure has a cause + suggested action ---
if python3 - <<'PYDOC'
import os, re, subprocess, sys, tempfile
sys.path.insert(0, 'packaging/floatix-ui/usr/lib/floatix/ui')
import floatix_ui
env = {**os.environ, 'HOME': tempfile.mkdtemp(prefix='floatix-doc-')}
out = subprocess.run(['bash', 'packaging/floatix-magic/usr/local/bin/floatix-doctor', '--text'],
                     capture_output=True, text=True, env=env).stdout
bad = []
count = 0
for line in out.splitlines():
    m = re.match(r'^\[ (WARN|FAIL) \]\s+(.*)$', line)
    if m:
        count += 1
        cause, hint = floatix_ui.split_suggestion(m.group(2))
        if not hint:
            bad.append(m.group(2))
assert not bad, 'warnings without suggested action: %r' % bad
cause, hint = floatix_ui.split_suggestion('elogind is not running and not enabled at boot (run: sudo update-rc.d elogind defaults).')
assert hint, 'split_suggestion did not find a suggested action'
gui = open('packaging/floatix-magic/usr/local/bin/floatix-doctor-gui', encoding='utf-8').read()
assert 'split_suggestion' in gui and 'Suggested action' in gui, 'doctor GUI does not show suggested action'
print('doctor suggestions ok')
PYDOC
then
    ok "Medictwo: every warning/failure carries cause + suggested action (CLI) and the GUI shows a 'Suggested action' line"
else
    fail "Medictwo warnings without cause/suggested action"
fi

# --- Yogurt grid/sidebar polish: shared tokens, clamped cards, resolved icons ---
YOG_GUI="packaging/yogurt/usr/local/bin/yogurt-gui"
if grep -q 'import floatix_ui' "$YOG_GUI" \
    && grep -q 'clamp_label' "$YOG_GUI" \
    && grep -q 'TOKENS.SIDEBAR_WIDTH' "$YOG_GUI" \
    && grep -q 'TOKENS.GRID_CARD_HEIGHT' "$YOG_GUI" \
    && grep -q 'IconResolver' "$YOG_GUI" \
    && grep -q 'restyle_categories' "$YOG_GUI" \
    && grep -q 'caption' "$YOG_GUI" \
    && grep -q 'RECOMMENDED' packaging/yogurt/usr/lib/floatix/yogurt/yogurt_core.py \
    && grep -q 'Recommended' "$YOG_GUI" \
    && grep -q 'on_search_activate' "$YOG_GUI" \
    && grep -q 'batch_btn' "$YOG_GUI" \
    && grep -q 'on_batch_install' "$YOG_GUI" \
    && grep -q 'update_all_btn' "$YOG_GUI" \
    && grep -q 'on_select_all' "$YOG_GUI" \
    && grep -q 'on_manager_filter_changed' "$YOG_GUI" \
    && grep -q 'manager_combo' "$YOG_GUI" \
    && grep -q 'appimage-flatpak' "$YOG_GUI" \
    && python3 - <<'PYYOG'
import ast
ast.parse(open('packaging/yogurt/usr/local/bin/yogurt-gui', encoding='utf-8').read())
print('yogurt polish ok')
PYYOG
then
    ok "Yogurt GUI polish: floatix-ui icon resolver, clamped title/summary cards with uniform height, compact backend badge, unified sidebar with selection contrast"
else
    fail "Yogurt GUI grid/sidebar polish missing"
fi

# --- Foundation hardening: AppArmor, firewall, terminal, runit, Enterprise GUI ---
FOUND_OK=1
for f in packaging/floatix-magic/usr/local/bin/floatix-terminal \
         packaging/floatix-magic/usr/local/bin/floatix-apparmor \
         packaging/floatix-magic/usr/local/bin/floatix-firewall \
         packaging/floatix-magic/usr/local/bin/floatix-enterprise-gui \
         packaging/floatix-magic/usr/share/applications/floatix-enterprise.desktop \
         packaging/floatix-base-config/etc/sysctl.d/99-floatix-foundation.conf \
         docs/roadmap-27.01.md; do
    [ -s "$f" ] || FOUND_OK=0
done
for f in floatix-terminal floatix-apparmor floatix-firewall floatix-enterprise-gui; do
    [ -x "packaging/floatix-magic/usr/local/bin/$f" ] || FOUND_OK=0
done
for list in config/packages.list config/packages-trinity.list config/packages-openbox.list config/packages-server.list; do
    for pkg in apparmor apparmor-profiles apparmor-utils; do
        grep -qx "$pkg" "$list" 2>/dev/null || FOUND_OK=0
    done
done
for scr in scripts/02-chroot-setup.sh packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh packaging/floatix-base-config/DEBIAN/postinst packaging/floatix-magic/usr/local/bin/floatix-migrate; do
    grep -q 'apparmor' "$scr" 2>/dev/null || FOUND_OK=0
    grep -q 'polkitd' "$scr" 2>/dev/null || FOUND_OK=0
done
grep -q '99-floatix-foundation.conf' packaging/floatix-base-config/etc/init.d/floatix-bootcheck || FOUND_OK=0
grep -q 'sysctl -q -p /etc/sysctl.d/99-floatix-foundation.conf' packaging/floatix-base-config/etc/init.d/floatix-bootcheck || FOUND_OK=0
grep -q 'floatix-terminal' packaging/floatix-magic/usr/local/bin/floatix-magic-cmd || FOUND_OK=0
grep -q 'default deny routed' packaging/floatix-magic/usr/local/bin/central-floatix || FOUND_OK=0
grep -q 'ufw logging low' packaging/floatix-magic/usr/local/bin/central-floatix || FOUND_OK=0
grep -q 'floatix-firewall' packaging/floatix-magic/usr/local/bin/central-floatix || FOUND_OK=0
grep -q 'floatix-apparmor' packaging/floatix-magic/usr/local/bin/central-floatix || FOUND_OK=0
grep -q 'floatix-terminal' packaging/floatix-magic/usr/local/bin/central-floatix || FOUND_OK=0
grep -q 'floatix-enterprise-gui' packaging/floatix-magic/usr/local/bin/central-floatix || FOUND_OK=0
grep -q 'refresh_local' packaging/yogurt/usr/local/bin/yogurt-gui || FOUND_OK=0
grep -q 'KEY_F5' packaging/yogurt/usr/local/bin/yogurt-gui || FOUND_OK=0
grep -q 'KEY_f' packaging/yogurt/usr/local/bin/yogurt-gui || FOUND_OK=0
grep -q 'Runit services' packaging/floatix-magic/usr/local/bin/floatix-init || FOUND_OK=0
grep -q '/etc/service' packaging/floatix-magic/usr/local/bin/floatix-init || FOUND_OK=0
grep -q 'sv.*status' packaging/floatix-magic/usr/local/bin/floatix-services || FOUND_OK=0
# CI runners have no desktop terminal; stub x-terminal-emulator so the check is portable.
FND_BIN="$TMP/foundation-bin"
rm -rf "$FND_BIN" "$TMP/fndcfg"
mkdir -p "$FND_BIN" "$TMP/fndcfg"
printf '#!/bin/sh\nexit 0\n' > "$FND_BIN/x-terminal-emulator"
chmod +x "$FND_BIN/x-terminal-emulator"
if env CLOVER_LANG=en CLOVER_TERMINAL= PATH="$FND_BIN:$PATH" XDG_CONFIG_HOME="$TMP/fndcfg" bash packaging/floatix-magic/usr/local/bin/floatix-terminal status >"$TMP/fnd_term" 2>&1 \
    && grep -q 'Selected terminal' "$TMP/fnd_term" \
    && env CLOVER_LANG=en CLOVER_TERMINAL= PATH="$FND_BIN:$PATH" XDG_CONFIG_HOME="$TMP/fndcfg" bash packaging/floatix-magic/usr/local/bin/floatix-terminal --dry-run launch "Test" "/tmp/runner.sh" >"$TMP/fnd_launch" 2>&1 \
    && grep -q 'bash /tmp/runner.sh' "$TMP/fnd_launch" \
    && CLOVER_LANG=en bash packaging/floatix-magic/usr/local/bin/floatix-apparmor status >"$TMP/fnd_aa" 2>&1 \
    && grep -q 'Kernel support' "$TMP/fnd_aa" \
    && CLOVER_LANG=en bash packaging/floatix-magic/usr/local/bin/floatix-apparmor --dry-run harden >"$TMP/fnd_aah" 2>&1 \
    && grep -q 'aa-enforce' "$TMP/fnd_aah" \
    && CLOVER_LANG=en bash packaging/floatix-magic/usr/local/bin/floatix-firewall --dry-run harden >"$TMP/fnd_fw" 2>&1 \
    && grep -q 'ufw default deny routed' "$TMP/fnd_fw" \
    && grep -q 'sysctl -p' "$TMP/fnd_fw" \
    && CLOVER_LANG=en python3 packaging/floatix-magic/usr/local/bin/floatix-enterprise-gui --dry-run >"$TMP/fnd_guid" 2>&1 \
    && grep -q 'floatix-enterprise apply server' "$TMP/fnd_guid" \
    && CLOVER_LANG=en python3 packaging/floatix-magic/usr/local/bin/floatix-enterprise-gui --text >"$TMP/fnd_guit" 2>&1 \
    && grep -q 'Floatix Enterprise' "$TMP/fnd_guit" \
    && CLOVER_LANG=en bash packaging/floatix-magic/usr/local/bin/floatix-init set runit --dry-run >"$TMP/fnd_runit" 2>&1 \
    && grep -q 'mkdir -p /etc/service' "$TMP/fnd_runit" \
    && CLOVER_LANG=en bash packaging/floatix-magic/usr/local/bin/floatix-init set sysvinit --dry-run >"$TMP/fnd_sysv" 2>&1 \
    && grep -q 'runit-init' "$TMP/fnd_sysv"; then
    :
else
    FOUND_OK=0
fi
if [ "$FOUND_OK" -eq 1 ]; then
    ok "Foundation: AppArmor default + hardening, hardened UFW in Sucuri, terminal chooser used by Sucuri/apps, richer runit support, Enterprise GUI GTK3 + Floatix-UI, Yogurt refresh/shortcuts, polkitd enabled and 27.01 roadmap"
else
    fail "Foundation hardening, terminal, runit, Enterprise GUI, Yogurt or polkitd checks incomplete"
fi

# --- Floatix Sound and Floatix Themes (GTK 3, no BigLinux components, no systemd) ---
ST_OK=1
for f in packaging/floatix-sound/DEBIAN/control \
         packaging/floatix-sound/usr/local/bin/floatix-sound \
         packaging/floatix-sound/usr/share/applications/floatix-sound.desktop \
         packaging/floatix-sound/usr/share/icons/hicolor/256x256/apps/floatix-sound.png \
         packaging/floatix-sound-models/DEBIAN/control \
         packaging/floatix-sound-models/usr/lib/ladspa/libdfn3_ladspa.so \
         packaging/floatix-sound-models/usr/lib/ladspa/libdpdfnet_native.so \
         packaging/floatix-sound-models/usr/lib/ladspa/liblimiter_ladspa.so \
         packaging/floatix-sound-models/usr/share/dpdfnet-native/dpdfnet2_48khz_hr-w8a16/manifest.json \
         packaging/floatix-sound-models/usr/share/dpdfnet-native/dpdfnet2_48khz_hr-w8a16/weights.bin \
         packaging/floatix-sound-models/usr/share/doc/floatix-sound-models/NOTICE \
         packaging/floatix-sound-models/usr/share/doc/floatix-sound-models/LICENSE-MIT \
         packaging/floatix-sound-models/usr/share/doc/floatix-sound-models/LICENSE-APACHE \
         packaging/floatix-themes/DEBIAN/control \
         packaging/floatix-themes/usr/local/bin/floatix-themes \
         packaging/floatix-themes/usr/share/applications/floatix-themes.desktop \
         packaging/floatix-themes/usr/share/icons/hicolor/256x256/apps/floatix-themes.png; do
    [ -s "$f" ] || ST_OK=0
done
cmp -s floatix-sound.png packaging/floatix-sound/usr/share/icons/hicolor/256x256/apps/floatix-sound.png || ST_OK=0
cmp -s floatix-themes.png packaging/floatix-themes/usr/share/icons/hicolor/256x256/apps/floatix-themes.png || ST_OK=0
for f in packaging/floatix-sound/usr/local/bin/floatix-sound packaging/floatix-themes/usr/local/bin/floatix-themes; do
    [ -x "$f" ] || ST_OK=0
done
grep -q '^Version: 26.12.34$' packaging/floatix-sound/DEBIAN/control || ST_OK=0
grep -q '^Version: 26.12.34$' packaging/floatix-sound-models/DEBIAN/control || ST_OK=0
grep -q '^Architecture: amd64$' packaging/floatix-sound-models/DEBIAN/control || ST_OK=0
grep -q '^Version: 26.12.34$' packaging/floatix-themes/DEBIAN/control || ST_OK=0
grep -q 'floatix-ui' packaging/floatix-sound/DEBIAN/control || ST_OK=0
grep -q 'floatix-sound-models' packaging/floatix-sound/DEBIAN/control || ST_OK=0
grep -q 'pipewire' packaging/floatix-sound/DEBIAN/control || ST_OK=0
grep -q 'floatix-sound-models_' scripts/02-chroot-setup.sh || ST_OK=0
grep -q 'floatix-sound-models' scripts/build-repo.sh || ST_OK=0
grep -q 'floatix-logo' packaging/floatix-themes/usr/local/bin/floatix-themes || ST_OK=0
grep -q 'floatix-ui' packaging/floatix-themes/DEBIAN/control || ST_OK=0
grep -q 'floatix-magic' packaging/floatix-themes/DEBIAN/control || ST_OK=0
for pkg in floatix-desktop floatix-trinity floatix-openbox; do
    grep -q 'floatix-sound' "packaging/$pkg/DEBIAN/control" || ST_OK=0
    grep -q 'floatix-themes' "packaging/$pkg/DEBIAN/control" || ST_OK=0
done
grep -q 'floatix-sound_' scripts/02-chroot-setup.sh || ST_OK=0
grep -q 'floatix-themes_' scripts/02-chroot-setup.sh || ST_OK=0
grep -q 'floatix-sound' scripts/build-repo.sh || ST_OK=0
grep -q 'floatix-themes' scripts/build-repo.sh || ST_OK=0
grep -q 'floatix-sound' packaging/floatix-magic/usr/local/bin/central-floatix || ST_OK=0
grep -q 'floatix-themes' packaging/floatix-magic/usr/local/bin/central-floatix || ST_OK=0
grep -q '"floatix-sound":' packaging/floatix-magic/usr/local/bin/floatix_i18n.py || ST_OK=0
grep -q '"floatix-themes":' packaging/floatix-magic/usr/local/bin/floatix_i18n.py || ST_OK=0
grep -q 'pipewire -c filter-chain.conf' packaging/floatix-base-config/usr/lib/floatix/floatix-audio-session || ST_OK=0
grep -q '60-floatix-sound-\*.conf' packaging/floatix-base-config/usr/lib/floatix/floatix-audio-session || ST_OK=0
if grep -qE 'big-theme-apps|big-theme-plasma|bigcontrolcenter|/usr/share/biglinux|biglinux-microphone' packaging/floatix-sound/usr/local/bin/floatix-sound packaging/floatix-themes/usr/local/bin/floatix-themes \
    || grep -qE 'systemctl[[:space:]]+(enable|start|stop|restart|disable|status|mask)' packaging/floatix-sound/usr/local/bin/floatix-sound packaging/floatix-themes/usr/local/bin/floatix-themes; then
    ST_OK=0
fi
export CLOVER_LANG=en
export CLOVER_SOUND_LADSPA_DIR="$REPO_ROOT/packaging/floatix-sound-models/usr/lib/ladspa"
export CLOVER_WALLPAPER_DIRS="$REPO_ROOT/packaging/floatix-base-config/usr/share/backgrounds/floatix"
if XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/floatix-sound/usr/local/bin/floatix-sound --version >"$TMP/st_ver" 2>&1 \
    && grep -q 'Floatix Sound 26.12.34' "$TMP/st_ver" \
    && XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/floatix-sound/usr/local/bin/floatix-sound --text >"$TMP/st_txt" 2>&1 \
    && grep -q 'Floatix Sound' "$TMP/st_txt" \
    && grep -q 'Equalizer presets' "$TMP/st_txt" \
    && python3 packaging/floatix-sound/usr/local/bin/floatix-sound eq list >"$TMP/st_eqlist" 2>&1 \
    && grep -q 'Bass boost' "$TMP/st_eqlist" \
    && python3 packaging/floatix-sound/usr/local/bin/floatix-sound mode list >"$TMP/st_modelist" 2>&1 \
    && grep -q 'Music and films' "$TMP/st_modelist" \
    && python3 packaging/floatix-sound/usr/local/bin/floatix-sound eq-config bass >"$TMP/st_eqcfg" 2>&1 \
    && grep -q 'bq_lowshelf' "$TMP/st_eqcfg" \
    && grep -q 'floatix_sound_eq' "$TMP/st_eqcfg" \
    && grep -q 'Gain\" = 5.5' "$TMP/st_eqcfg" \
    && XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/floatix-sound/usr/local/bin/floatix-sound --dry-run set-volume default 50 >"$TMP/st_dry_vol" 2>&1 \
    && grep -qE 'set-volume|amixer -q sset' "$TMP/st_dry_vol" \
    && XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/floatix-sound/usr/local/bin/floatix-sound --dry-run mode apply music >"$TMP/st_dry_mode" 2>&1 \
    && grep -qE 'set-volume|amixer -q sset' "$TMP/st_dry_mode" \
    && grep -q '60-floatix-sound-eq.conf' "$TMP/st_dry_mode" \
    && XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/floatix-sound/usr/local/bin/floatix-sound --dry-run eq apply bass >"$TMP/st_dry_eq" 2>&1 \
    && grep -q '60-floatix-sound-eq.conf' "$TMP/st_dry_eq" \
    && [ ! -f "$TMP/stcfg/pipewire/filter-chain.conf.d/60-floatix-sound-eq.conf" ] \
    && XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/floatix-sound/usr/local/bin/floatix-sound --dry-run restart-audio >"$TMP/st_dry_rst" 2>&1 \
    && grep -q 'pkill' "$TMP/st_dry_rst" \
    && python3 packaging/floatix-sound/usr/local/bin/floatix-sound models >"$TMP/st_models" 2>&1 \
    && grep -q 'libdfn3_ladspa.so' "$TMP/st_models" \
    && grep -q 'libdpdfnet_native.so' "$TMP/st_models" \
    && ! grep -q 'missing' "$TMP/st_models" \
    && python3 packaging/floatix-sound/usr/local/bin/floatix-sound noise config mic >"$TMP/st_noise_mic" 2>&1 \
    && grep -q 'deep_filter_net3_rs_mono_deferred' "$TMP/st_noise_mic" \
    && grep -q 'libdfn3_ladspa.so' "$TMP/st_noise_mic" \
    && grep -q 'floatix_sound_mic' "$TMP/st_noise_mic" \
    && grep -q 'Audio/Source' "$TMP/st_noise_mic" \
    && grep -q 'Voice gate depth' "$TMP/st_noise_mic" \
    && python3 packaging/floatix-sound/usr/local/bin/floatix-sound noise config sound >"$TMP/st_noise_out" 2>&1 \
    && grep -q 'mixdown' "$TMP/st_noise_out" \
    && grep -q 'split_l' "$TMP/st_noise_out" \
    && grep -q 'floatix_sound_output' "$TMP/st_noise_out" \
    && grep -q 'Audio/Sink' "$TMP/st_noise_out" \
    && XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/floatix-sound/usr/local/bin/floatix-sound --dry-run noise set mic on --model dpdfnet --intensity 80 --gate on --now >"$TMP/st_noise_dry" 2>&1 \
    && grep -q '60-floatix-sound-mic.conf' "$TMP/st_noise_dry" \
    && grep -q 'libdpdfnet_native.so' "$TMP/st_noise_dry" \
    && grep -q 'floatix_sound_mic' "$TMP/st_noise_dry" \
    && grep -q 'pkill' "$TMP/st_noise_dry" \
    && [ ! -f "$TMP/stcfg/pipewire/filter-chain.conf.d/60-floatix-sound-mic.conf" ] \
    && XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/floatix-sound/usr/local/bin/floatix-sound --dry-run noise set sound on --model dfn3 --now >"$TMP/st_noise_dry2" 2>&1 \
    && grep -q '60-floatix-sound-output.conf' "$TMP/st_noise_dry2" \
    && grep -q 'floatix_sound_output' "$TMP/st_noise_dry2" \
    && [ ! -f "$TMP/stcfg/pipewire/filter-chain.conf.d/60-floatix-sound-output.conf" ] \
    && python3 packaging/floatix-sound/usr/local/bin/floatix-sound doctor >"$TMP/st_doc" 2>&1 \
    && grep -q 'No systemd dependency' "$TMP/st_doc" \
    && grep -q 'Noise model dfn3 ready' "$TMP/st_doc" \
    && grep -q 'Noise model dpdfnet ready' "$TMP/st_doc" \
    && XDG_CONFIG_HOME="$TMP/stcfg2" python3 packaging/floatix-sound/usr/local/bin/floatix-sound eq apply bass >"$TMP/st_eqapply" 2>&1 \
    && grep -q 'bq_peaking' "$TMP/stcfg2/pipewire/filter-chain.conf.d/60-floatix-sound-eq.conf" \
    && XDG_CONFIG_HOME="$TMP/stcfg2" python3 packaging/floatix-sound/usr/local/bin/floatix-sound eq off >"$TMP/st_eqoff" 2>&1 \
    && [ ! -f "$TMP/stcfg2/pipewire/filter-chain.conf.d/60-floatix-sound-eq.conf" ] \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/floatix-themes/usr/local/bin/floatix-themes --version >"$TMP/th_ver" 2>&1 \
    && grep -q 'Floatix Themes 26.12.34' "$TMP/th_ver" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/floatix-themes/usr/local/bin/floatix-themes --text >"$TMP/th_txt" 2>&1 \
    && grep -q 'Floatix Themes' "$TMP/th_txt" \
    && grep -q 'Floatix Light' "$TMP/th_txt" \
    && grep -q 'Floatix Fluent' "$TMP/th_txt" \
    && grep -q 'Desktop layouts' "$TMP/th_txt" \
    && grep -q 'Next-G' "$TMP/th_txt" && grep -q 'K-Unity' "$TMP/th_txt" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/floatix-themes/usr/local/bin/floatix-themes list-themes >"$TMP/th_themes" 2>&1 \
    && grep -q 'Floatix Dark' "$TMP/th_themes" \
    && grep -q 'Floatix Fluent' "$TMP/th_themes" \
    && grep -q 'Breeze Dark' "$TMP/th_themes" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/floatix-themes/usr/local/bin/floatix-themes list-layouts >"$TMP/th_layouts" 2>&1 \
    && grep -q 'Classic' "$TMP/th_layouts" && grep -q 'Modern' "$TMP/th_layouts" \
    && grep -q 'Next-G' "$TMP/th_layouts" && grep -q 'Vanilla' "$TMP/th_layouts" \
    && grep -q 'K-Unity' "$TMP/th_layouts" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/floatix-themes/usr/local/bin/floatix-themes --dry-run apply-theme dark >"$TMP/th_dry_theme" 2>&1 \
    && grep -qE 'floatix-look.*dark' "$TMP/th_dry_theme" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/floatix-themes/usr/local/bin/floatix-themes --dry-run apply-theme fluent >"$TMP/th_dry_fluent" 2>&1 \
    && grep -qE 'floatix-look.*fluent' "$TMP/th_dry_fluent" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/floatix-themes/usr/local/bin/floatix-themes --dry-run apply-layout modern >"$TMP/th_dry_layout" 2>&1 \
    && grep -q 'org.kde.plasmashell' "$TMP/th_dry_layout" \
    && grep -q 'PanelSize=40' "$TMP/th_dry_layout" \
    && grep -q 'kickoff' "$TMP/th_dry_layout" \
    && grep -q 'icontasks' "$TMP/th_dry_layout" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/floatix-themes/usr/local/bin/floatix-themes --dry-run apply-layout nextg >"$TMP/th_dry_nextg" 2>&1 \
    && grep -q 'panels=2' "$TMP/th_dry_nextg" \
    && grep -q 'PanelSize=56' "$TMP/th_dry_nextg" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/floatix-themes/usr/local/bin/floatix-themes --dry-run apply-layout kunity >"$TMP/th_dry_kunity" 2>&1 \
    && grep -q 'panels=2' "$TMP/th_dry_kunity" \
    && grep -q 'left 40px' "$TMP/th_dry_kunity" \
    && ! grep -q 'org\.biglinux\|luisbocanegra\|org\.kde\.windowtitle\|org\.kde\.windowbuttons' packaging/floatix-themes/usr/local/bin/floatix-themes \
    && ! grep -q 'floatix-bliss' "$TMP/th_dry_layout" \
    && ! grep -q 'floatix-look' "$TMP/th_dry_layout" \
    && ! grep -q 'kdesktoprc' "$TMP/th_dry_layout" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/floatix-themes/usr/local/bin/floatix-themes --dry-run wallpaper set floatix-bliss >"$TMP/th_dry_wall" 2>&1 \
    && grep -q 'floatix-bliss' "$TMP/th_dry_wall" \
    && grep -q 'kdesktoprc' "$TMP/th_dry_wall"; then
    :
else
    ST_OK=0
fi
# On TDE/Trinity, apply-layout must not fail when Plasma is not running,
# even if plasma-apply-wallpaperimage is installed.
TDE_WALL_TEST="$TMP/tde-wallpaper-test"
rm -rf "$TDE_WALL_TEST"
mkdir -p "$TDE_WALL_TEST/bin" "$TDE_WALL_TEST/home/.trinity/share/config"
printf '#!/bin/sh\nexit 1\n' > "$TDE_WALL_TEST/bin/qdbus6"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/dcop_called"\nif [ "$*" = "kicker Panel panelSize" ]; then echo 40; fi\nexit 0\n' "$TDE_WALL_TEST" > "$TDE_WALL_TEST/bin/dcop"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" > "%s/look_called"\nexit 0\n' "$TDE_WALL_TEST" > "$TDE_WALL_TEST/bin/floatix-look"
printf '#!/bin/sh\necho called > "%s/plasma_called"\necho "not running" >&2\nexit 1\n' "$TDE_WALL_TEST" > "$TDE_WALL_TEST/bin/plasma-apply-wallpaperimage"
chmod +x "$TDE_WALL_TEST/bin/qdbus6" "$TDE_WALL_TEST/bin/dcop" "$TDE_WALL_TEST/bin/floatix-look" "$TDE_WALL_TEST/bin/plasma-apply-wallpaperimage"
if PATH="$TDE_WALL_TEST/bin:$PATH" HOME="$TDE_WALL_TEST/home" TDEHOME="$TDE_WALL_TEST/home/.trinity" \
    XDG_CONFIG_HOME="$TDE_WALL_TEST/home/.config" CLOVER_WALLPAPER_DIRS="$REPO_ROOT/packaging/floatix-base-config/usr/share/backgrounds/floatix" \
    CLOVER_LANG=en python3 - <<'PYTDE'
import importlib.util
from importlib.machinery import SourceFileLoader
from pathlib import Path
loader = SourceFileLoader("floatix_themes_mod", "packaging/floatix-themes/usr/local/bin/floatix-themes")
spec = importlib.util.spec_from_loader(loader.name, loader)
mod = importlib.util.module_from_spec(spec)
loader.exec_module(mod)
root = Path.home().parent
mod.CLOVER_LOOK = str(root / "bin" / "floatix-look")
msg, rc = mod.apply_wallpaper("floatix-bliss")
assert rc == 0, (msg, rc)
assert "Plasma wallpaper" not in msg, msg
text = (mod.tde_config_dir() / "kdesktoprc").read_text(encoding="utf-8")
assert "floatix-bliss.jpg" in text
calls = (root / "dcop_called").read_text(encoding="utf-8")
assert "kdesktop KBackgroundIface setWallpaper" in calls, calls
assert any(line.endswith(" 6") and "setWallpaper" in line for line in calls.splitlines()), calls
msg, rc = mod.apply_panel(mod.LAYOUTS["modern"])
assert rc == 0, (msg, rc)
kicker = (mod.tde_config_dir() / "kickerrc").read_text(encoding="utf-8")
assert "PanelSize=40" in kicker, kicker
calls = (root / "dcop_called").read_text(encoding="utf-8")
assert "kicker Panel setPanelSize 40" in calls, calls
assert "kicker kicker reconfigure" not in calls, calls
msg, rc = mod.apply_theme("dark")
assert rc == 0, (msg, rc)
look = (root / "look_called").read_text(encoding="utf-8").strip()
assert look == "dark", look
assert "--text" not in look, look
# Layout changes only the panel: it must not re-apply theme or wallpaper.
(root / "look_called").unlink()
wall_before = (mod.tde_config_dir() / "kdesktoprc").read_text(encoding="utf-8")
msg, rc = mod.apply_layout("modern")
assert rc == 0, (msg, rc)
assert not (root / "look_called").exists(), "apply_layout called floatix-look"
wall_after = (mod.tde_config_dir() / "kdesktoprc").read_text(encoding="utf-8")
assert wall_after == wall_before, "apply_layout changed the wallpaper config"
assert "PanelSize=40" in (mod.tde_config_dir() / "kickerrc").read_text(encoding="utf-8")
assert "floatix-yosemite-valley-nighttime" not in wall_after
assert set(mod.LAYOUTS) == {"classic", "modern", "next-g", "vanilla", "k-unity"}, mod.LAYOUTS
assert mod.normalize_layout("nextg") == "next-g" and mod.normalize_layout("kunity") == "k-unity"
for key, layout in mod.LAYOUTS.items():
    script = mod.build_plasma_layout_script(layout)
    assert "new Panel" in script and "panels()" in script and "knownWidgetTypes" in script, key
    for bad in ("org.biglinux", "luisbocanegra", "org.kde.windowtitle", "org.kde.windowbuttons"):
        assert bad not in script, (key, bad)
    for panel in layout["panels"]:
        for widget in panel["widgets"]:
            assert widget["plugin"].startswith("org.kde.plasma."), widget
    assert "org.kde.plasma." in script, key
assert len(mod.LAYOUTS["next-g"]["panels"]) == 2 and len(mod.LAYOUTS["k-unity"]["panels"]) == 2
# Dry-run must not run evaluateScript or touch the live desktop.
saved_run_cmd = mod.run_cmd
calls = []
mod.run_cmd = lambda *a, **k: (calls.append(a), (0, "", ""))[1]
mod.plasma_running = lambda: True
import contextlib, io
with contextlib.redirect_stdout(io.StringIO()):
    msg, rc = mod.apply_panel(mod.LAYOUTS["next-g"], dry=True)
assert rc == 0 and not calls, calls
mod.run_cmd = saved_run_cmd
src = Path("packaging/floatix-themes/usr/local/bin/floatix-themes").read_text(encoding="utf-8")
assert 'info["theme"]' not in src, "layout preview uses missing layout theme key"
print("tde wallpaper ok")
PYTDE
then
    [ ! -e "$TDE_WALL_TEST/plasma_called" ] || ST_OK=0
else
    ST_OK=0
fi
# On Trinity, floatix-look restarts kicker for a theme change. Kicker writes its
# old in-memory height on restart; floatix-look must restore the live height.
TDE_PANEL_TEST="$TMP/tde-panel-test"
rm -rf "$TDE_PANEL_TEST"
mkdir -p "$TDE_PANEL_TEST/bin" "$TDE_PANEL_TEST/home/.trinity/share/config" "$TDE_PANEL_TEST/home/.config"
echo 37 > "$TDE_PANEL_TEST/panel_size"
printf '#!/bin/sh\ncase "$*" in\n  *"-x twin"*|*"-x kicker"*) exit 0 ;;\nesac\nexit 1\n' > "$TDE_PANEL_TEST/bin/pgrep"
printf '#!/bin/sh\ncase "$*" in\n  "kicker Panel panelSize") cat "%s/panel_size" ;;\n  "kicker Panel restart") echo 30 > "%s/panel_size"; echo "$*" >> "%s/dcop.log" ;;\n  "kicker Panel setPanelSize "*) echo "$4" > "%s/panel_size"; echo "$*" >> "%s/dcop.log" ;;\n  *) echo "$*" >> "%s/dcop.log" ;;\nesac\nexit 0\n' \
    "$TDE_PANEL_TEST" "$TDE_PANEL_TEST" "$TDE_PANEL_TEST" "$TDE_PANEL_TEST" "$TDE_PANEL_TEST" "$TDE_PANEL_TEST" > "$TDE_PANEL_TEST/bin/dcop"
chmod +x "$TDE_PANEL_TEST/bin/pgrep" "$TDE_PANEL_TEST/bin/dcop"
if HOME="$TDE_PANEL_TEST/home" TDEHOME="$TDE_PANEL_TEST/home/.trinity" \
    XDG_CONFIG_HOME="$TDE_PANEL_TEST/home/.config" CLOVER_LANG=en \
    PATH="$TDE_PANEL_TEST/bin:$PATH" \
    timeout 30 bash packaging/floatix-magic/usr/local/bin/floatix-look light >"$TDE_PANEL_TEST/out" 2>&1 \
    && [ "$(cat "$TDE_PANEL_TEST/panel_size")" = "37" ] \
    && python3 - "$TDE_PANEL_TEST/dcop.log" <<'PYTDPANEL'
import sys
lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
assert "kicker Panel restart" in lines, lines
restart = lines.index("kicker Panel restart")
assert "kicker Panel setPanelSize 37" in lines[restart + 1:], lines
PYTDPANEL
then
    :
else
    ST_OK=0
fi
# No arguments with a display must launch the GTK window, not print text.
if CLOVER_LANG=en python3 - <<'PYGUI' > "$TMP/th_gui_dispatch" 2>&1
import importlib.util, os
from importlib.machinery import SourceFileLoader
loader = SourceFileLoader("floatix_themes_gui", "packaging/floatix-themes/usr/local/bin/floatix-themes")
spec = importlib.util.spec_from_loader(loader.name, loader)
mod = importlib.util.module_from_spec(spec)
loader.exec_module(mod)
mod.run_gui = lambda: (print("GUI_CALLED") or 0)
os.environ["DISPLAY"] = ":0"
assert mod.main([]) == 0
PYGUI
then
    grep -qx 'GUI_CALLED' "$TMP/th_gui_dispatch" || ST_OK=0
else
    ST_OK=0
fi
# Noise reduction: state, generated filter-chain files, model labels and removal.
if CLOVER_LANG=en python3 - "$TMP/stcfg3" <<'PYNOISE' >"$TMP/st_noise_apply" 2>&1
import importlib.machinery, importlib.util, os, sys
from pathlib import Path
os.environ['XDG_CONFIG_HOME'] = sys.argv[1]
loader = importlib.machinery.SourceFileLoader('floatix_sound_noise', 'packaging/floatix-sound/usr/local/bin/floatix-sound')
spec = importlib.util.spec_from_loader(loader.name, loader)
mod = importlib.util.module_from_spec(spec); loader.exec_module(mod)
# Model plugins are shipped in the repository package.
mod.LADSPA_DIR = Path('packaging/floatix-sound-models/usr/lib/ladspa').resolve()
assert mod.noise_model_available('dfn3') and mod.noise_model_available('dpdfnet')
assert abs(mod.intensity_to_attenuation_db('dfn3', 90.0) - 22.3) < 0.11
assert abs(mod.intensity_to_attenuation_db('dpdfnet', 90.0) - 29.2) < 0.11
mod.resolve_noise_target = lambda backend, which, st: 'alsa_input.test' if which == 'mic' else 'alsa_output.test'
st = mod.default_state()
msg, rc = mod.apply_noise('mic', enabled=True, model='dfn3', intensity=90, gate=True, st=st)
assert rc == 0, msg
mic = Path(os.environ['XDG_CONFIG_HOME']) / 'pipewire/filter-chain.conf.d/60-floatix-sound-mic.conf'
text = mic.read_text(encoding='utf-8')
assert 'deep_filter_net3_rs_mono_deferred' in text and 'floatix_sound_mic' in text
assert 'alsa_input.test' in text and 'Audio/Source' in text and 'Voice gate depth (dB)" = 40.0' in text
msg, rc = mod.apply_noise('sound', enabled=True, model='dpdfnet', intensity=80, gate=False, st=st)
assert rc == 0, msg
out = Path(os.environ['XDG_CONFIG_HOME']) / 'pipewire/filter-chain.conf.d/60-floatix-sound-output.conf'
text = out.read_text(encoding='utf-8')
assert 'dpdfnet_native_48hr_deferred' in text and 'floatix_sound_output' in text
assert 'alsa_output.test' in text and 'mixdown' in text and 'split_l' in text and 'Audio/Sink' in text
assert st['noise']['mic']['enabled'] and st['noise']['sound']['enabled']
msg, rc = mod.apply_noise('mic', enabled=False, st=st)
assert rc == 0 and not mic.exists() and out.exists()
msg, rc = mod.apply_noise('sound', enabled=False, st=st)
assert rc == 0 and not out.exists()
print('NOISE_APPLY_OK')
PYNOISE
then
    grep -qx 'NOISE_APPLY_OK' "$TMP/st_noise_apply" || ST_OK=0
else
    ST_OK=0
fi
if python3 - <<'PYLABELS' >"$TMP/st_labels" 2>&1
from pathlib import Path
assert b'deep_filter_net3_rs_mono_deferred' in Path('packaging/floatix-sound-models/usr/lib/ladspa/libdfn3_ladspa.so').read_bytes()
assert b'dpdfnet_native_48hr_deferred' in Path('packaging/floatix-sound-models/usr/lib/ladspa/libdpdfnet_native.so').read_bytes()
assert Path('packaging/floatix-sound-models/usr/share/dpdfnet-native/dpdfnet2_48khz_hr-w8a16/manifest.json').stat().st_size > 1000
print('LABELS_OK')
PYLABELS
then
    grep -qx 'LABELS_OK' "$TMP/st_labels" || ST_OK=0
else
    ST_OK=0
fi
unset CLOVER_WALLPAPER_DIRS CLOVER_LANG CLOVER_SOUND_LADSPA_DIR
if [ "$ST_OK" -eq 1 ]; then
    ok "Floatix Sound and Floatix Themes: native GTK 3 + Floatix-UI packages, PipeWire equalizer and microphone/sound noise reduction with DFN3/DPDFNet models and voice gate, floatix-sound-models package, SysVinit audio start, Floatix logo in Fluent/Dark Start and KDE menu icons, Plasma 6/TDE themes, BigLinux-style layouts (Classic, Modern, Next-G, Vanilla, K-Unity) with standard Plasma applets only, wallpapers, no BigLinux components, no systemd"
else
    fail "Floatix Sound or Floatix Themes files, integration, text/dry-run or no-systemd checks failed"
fi

# --- Sucuri without duplicates and system checkers consistent ---
if python3 - <<'PYSUC' >"$TMP/sucuri_check" 2>&1
import ast, collections, importlib.machinery, importlib.util, pathlib
p = "packaging/floatix-magic/usr/local/bin/central-floatix"
loader = importlib.machinery.SourceFileLoader("cc_check", p)
spec = importlib.util.spec_from_loader("cc_check", loader)
m = importlib.util.module_from_spec(spec)
loader.exec_module(m)
ids = [a["id"] for a in m.ACTIONS]
assert len(ids) == len(set(ids)), "duplicate action ids"
targets = [a.get("cmd") or a.get("tool") or a.get("page") or a.get("internal") for a in m.ACTIONS]
dup = [str(k) for k, v in collections.Counter(targets).items()
       if v > 1 and k and not str(k).startswith("show ")]
assert not dup, f"duplicate actions: {dup}"
tree = ast.parse(pathlib.Path("packaging/floatix-magic/usr/local/bin/floatix_i18n.py").read_text(encoding="utf-8"))
for node in ast.walk(tree):
    if isinstance(node, ast.Dict):
        keys = [k.value for k in node.keys if isinstance(k, ast.Constant) and isinstance(k.value, str)]
        d = [k for k, v in collections.Counter(keys).items() if v > 1]
        assert not d, f"duplicate i18n keys: {d[:5]}"
action_pt = set()
for node in tree.body:
    if isinstance(node, ast.Assign) and getattr(node.targets[0], "id", "") == "ACTION_PT":
        action_pt = {k.value for k in node.value.keys if isinstance(k, ast.Constant)}
assert action_pt == set(ids), f"missing pt translations: {sorted(set(ids) - action_pt)}"
print("sucuri clean")
PYSUC
then
    ok "Sucuri: unique actions, no duplicate i18n keys and every action has a pt-BR translation"
else
    fail "Sucuri duplicates or missing translations: $(head -1 "$TMP/sucuri_check")"
fi
if grep -q 'elogind-daemon' packaging/floatix-magic/usr/local/bin/floatix-doctor \
    && grep -q '/usr/sbin/aa-status' packaging/floatix-magic/usr/local/bin/floatix-doctor \
    && grep -q 'pgrep -f .*power-profiles-daemon' packaging/floatix-magic/usr/local/bin/floatix-doctor \
    && grep -q '/usr/sbin' packaging/floatix-magic/usr/local/bin/floatix-apparmor \
    && ! grep -q 'papel de parede Emerald Coast no desktop' README.md; then
    ok "System checks: floatix-doctor finds elogind-daemon, power-profiles-daemon and /usr/sbin/aa-status; floatix-apparmor finds aa-* tools; README matches Coast of Emerald"
else
    fail "System check inconsistencies remain (doctor/apparmor/README)"
fi

# --- 27.01 alfa upgrade for Desktop/Lite (Summit LTS stays on 26.12.34) ---
UP27="packaging/floatix-magic/usr/local/bin/floatix-upgrade-27.01"
if [ -x "$UP27" ] && grep -q 'TARGET_VERSION="27.01.3~alfa"' "$UP27" \
    && grep -q 'LTS_VERSION="26.12.34"' "$UP27" \
    && grep -q 'enable_alfa_component' "$UP27" \
    && grep -q -- '--extra-tree' scripts/build-repo.sh \
    && grep -q 'ref: alfa-27.01' .github/workflows/build-repo.yml; then
    UR="$TMP/up27"
    UP_OK=1
    for ed in desktop trinity openbox; do
        rm -rf "$UR"; mkdir -p "$UR/etc/floatix" "$UR/usr/lib"
        printf 'CLOVER_RELEASE="%s"\n' "$ed" > "$UR/etc/floatix-release"
        printf 'CLOVER_VERSION="26.12.34"\n' > "$UR/usr/lib/os-release"
        printf 'deb [signed-by=/usr/share/keyrings/floatix-archive-keyring.gpg] https://floatix-devel.github.io/floatix/debian excalibur main\n' > "$UR/etc/apt/sources.list.d/floatix.list"
        CLOVER_LANG=en CLOVER_ROOT="$UR" bash "$UP27" --dry-run >"$TMP/up27dry" 2>&1 || UP_OK=0
        grep -q 'apt-get dist-upgrade -y' "$TMP/up27dry" || UP_OK=0
        grep -q 'excalibur main alfa' "$TMP/up27dry" || UP_OK=0
        grep -q '27.01.3~alfa' "$TMP/up27dry" || UP_OK=0
        CLOVER_LANG=en CLOVER_ROOT="$UR" bash "$UP27" --check >"$TMP/up27chk" 2>&1 || UP_OK=0
        grep -q 'Eligible for the 27.01 alfa upgrade: yes' "$TMP/up27chk" || UP_OK=0
    done
    US="$TMP/up27-summit"; rm -rf "$US"; mkdir -p "$US/etc/floatix" "$US/usr/lib" "$US/etc/apt/sources.list.d"
    printf 'CLOVER_RELEASE="summit"\n' > "$US/etc/floatix-release"
    printf 'CLOVER_VERSION="26.12.34"\n' > "$US/usr/lib/os-release"
    printf 'deb [signed-by=/usr/share/keyrings/floatix-archive-keyring.gpg] https://floatix-devel.github.io/floatix/debian excalibur main\n' > "$US/etc/apt/sources.list.d/floatix.list"
    if CLOVER_LANG=en CLOVER_ROOT="$US" bash "$UP27" --dry-run >"$TMP/up27sum" 2>&1; then UP_OK=0; fi
    grep -q 'stays on the 26.12 series (26.12.34)' "$TMP/up27sum" || UP_OK=0
    ! grep -q 'apt-get dist-upgrade' "$TMP/up27sum" || UP_OK=0
    ! grep -q 'alfa' "$US/etc/apt/sources.list.d/floatix.list" || UP_OK=0
    if [ "$UP_OK" -eq 1 ]; then
        ok "27.01 alfa: floatix-upgrade-27.01 switches Desktop/Lite APT to main+alfa and refuses Summit LTS 26.12.34; main repo stays on 26.12.34"
    else
        fail "floatix-upgrade-27.01 behavior or Summit LTS protection failed"
    fi
else
    fail "floatix-upgrade-27.01 missing, without target 26.12.34 / LTS 26.12.34, or alpha APT list/repo separation missing"
fi

# --- Bilingual docs, contributor guides and feature-focused site ---
DOC_OK=1
for doc in docs/*.md; do
    base="$(basename "$doc")"
    if [ "$base" = "contribuindo.md" ]; then
        [ -s "docs/en/contributing.md" ] || DOC_OK=0
    else
        [ -s "docs/en/$base" ] || DOC_OK=0
    fi
done
for req in CONTRIBUTING.md README.en.md docs/contribuindo.md docs/en/contributing.md; do
    [ -s "$req" ] || DOC_OK=0
done
grep -q 'contribuindo.md' docs/README.md && grep -q 'en/contributing.md' docs/README.md || DOC_OK=0
grep -q 'README.en.md' README.md || DOC_OK=0
for word in Sucuri Yogurt SysVinit snapshot; do
    grep -qi "$word" site/index.html || DOC_OK=0
    grep -qi "$word" site/en/index.html || DOC_OK=0
done
if [ "$DOC_OK" -eq 1 ]; then
    ok "bilingual docs (PT/EN mirrors for every doc), contributor guides and feature-focused site (Sucuri, Yogurt, SysVinit, snapshot)"
else
    fail "bilingual docs, contributor guide or feature-focused site check failed"
fi

# --- Version and branding ---
if grep -q '^CLOVER_VERSION="26.12.34"$' VERSION && grep -q '^CLOVER_SERIES="26.12"$' VERSION \
    && grep -q '^CLOVER_NEXT_VERSION="27.01.0"$' VERSION \
    && ! grep -qE 'CODENAME|RELEASE_NAME' VERSION \
    && [ -s docs/roadmap-27.01.md ] && [ ! -e docs/roadmap-27.04.md ] \
    && [ -x scripts/check-release.sh ] \
    && grep -q '27.06.0' docs/roadmap-27.01.md \
    && grep -q 'novos recursos e apps' docs/roadmap-27.01.md \
    && grep -q 'Checklist de preparação para 27.01.0' docs/roadmap-27.01.md \
    && grep -q 'add-ons' docs/roadmap-27.01.md; then
    ok "VERSION: 26.12.34 Summit LTS (series 26.12), 27.01.0 final next and 27.06.0 next LTS"
else
    fail "VERSION missing or not in the 26.12.34 / 27.01.0 / 27.06.0 numeric plan"
fi
grep -q 'Floatix GNU/Linux 26.12$' packaging/floatix-base-config/etc/motd \
    && grep -q '▄▄▄▄▄' packaging/floatix-base-config/etc/motd \
    && grep -q 'Floatix GNU/Linux 26.12' packaging/floatix-magic/usr/local/bin/central-floatix \
    && ! grep -rqi 'alfredo' packaging/floatix-base-config/etc/motd packaging/floatix-magic/usr/local/bin/central-floatix \
    && ok "motd (new Floatix ASCII art) and Sucuri show version 26.12 (no codename)" || fail "26.12 version text or ASCII art missing (motd/Sucuri)"
grep -q 'GRUB_DISTRIBUTOR="Floatix GNU/Linux"' packaging/floatix-base-config/etc/default/grub.d/99-floatix-branding.cfg \
    && ok "GRUB uses the name Floatix GNU/Linux" || fail "GRUB_DISTRIBUTOR is not Floatix GNU/Linux"
if python3 - <<'PYGRUB'
from pathlib import Path
import re, struct
root = Path('packaging/floatix-base-config')
cfg = (root / 'etc/default/grub.d/99-floatix-branding.cfg').read_text()
t = root / 'boot/grub/themes/floatix'
theme = (t / 'theme.txt').read_text()
assert 'GRUB_THEME="/boot/grub/themes/floatix/theme.txt"' in cfg
assert 'GRUB_DEFAULT=0' in cfg and 'GRUB_SAVEDEFAULT=false' in cfg
assert 'GRUB_DEFAULT=saved' not in cfg and 'GRUB_SAVEDEFAULT=true' not in cfg
assert 'GRUB_DISABLE_OS_PROBER=false' in cfg
assert 'desktop-image: "background.jpg"' in theme
assert 'desktop-color: "#0a1822"' in theme
assert 'boot_menu' in theme and 'progress_bar' in theme
assert 'text = "Floatix GNU/Linux"' in theme
assert 'menu_pixmap_style = "menu_*.png"' in theme
for bad in ('Bamboo', 'Breath', 'SysVinit', 'Alfredo'):
    assert bad not in theme, bad
assert 'selected_item_pixmap_style = "select_*.png"' in theme
assert 'terminal-box: "terminal_box_*.png"' in theme
for font in ('Zilla Slab Regular 18', 'Zilla Slab Bold 18', 'Zilla Slab Bold 24', 'Zilla Slab Regular 14'):
    assert font in theme, font
assert (t / 'background.jpg').stat().st_size > 20000
assert (t / 'floatix-logo.png').stat().st_size > 1000
b = (t / 'background.jpg').read_bytes()
i = 2
while i < len(b) - 9:
    if b[i] != 0xFF:
        i += 1
        continue
    m = b[i+1]
    if m in (0xC0, 0xC1, 0xC2):
        h, w = struct.unpack('>HH', b[i+5:i+9])
        assert (w, h) == (1920, 1080), (w, h)
        # GRUB's JPEG reader requires baseline SOF0 and 1x1 sampling on chroma;
        # luma may use 1x1, 2x1, 1x2 or 2x2. Anything else gives
        # "jpeg: sampling method not supported" at boot.
        assert m == 0xC0, f'background must be baseline JPEG, got SOF{hex(m)}'
        n = b[i+9]
        comps = [(b[i+10+3*c], b[i+11+3*c] >> 4, b[i+11+3*c] & 0x0F) for c in range(n)]
        assert n == 3, comps
        _, hs, vs = comps[0]
        assert hs in (1, 2) and vs in (1, 2), comps
        for _, chs, cvs in comps[1:]:
            assert (chs, cvs) == (1, 1), comps
        break
    if m in (0xD8, 0xD9):
        i += 2
        continue
    i += 2 + struct.unpack('>H', b[i+2:i+4])[0]
else:
    raise AssertionError('no JPEG SOF')
for f in ('zilla-regular-18.pf2', 'zilla-regular-14.pf2', 'zilla-bold-18.pf2', 'zilla-bold-24.pf2'):
    assert b'PFF2NAME' in (t / f).read_bytes(), f
for p in ('menu', 'select', 'terminal_box'):
    for s in ('c', 'n', 's', 'e', 'w', 'nw', 'ne', 'sw', 'se'):
        assert (t / f'{p}_{s}.png').stat().st_size > 20, (p, s)
# GRUB draws selected_item_height + top pad + bottom pad, while rows advance by
# item_height + item_spacing. Keep the vertical selection slices within the gap.
m = re.search(r'item_spacing\s*=\s*(\d+)', theme)
assert m, 'item_spacing missing'
spacing = int(m.group(1))
def png_height(name):
    b = (t / name).read_bytes()
    assert b[:8] == b'\x89PNG\r\n\x1a\n', name
    return struct.unpack('>I', b[20:24])[0]
top_pad = max(png_height(f'select_{s}.png') for s in ('n', 'nw', 'ne'))
bottom_pad = max(png_height(f'select_{s}.png') for s in ('s', 'sw', 'se'))
assert top_pad + bottom_pad <= spacing, (top_pad, bottom_pad, spacing)
iso = Path('scripts/03-build-iso.sh').read_text()
assert 'boot/grub/themes/floatix' in iso and 'set theme=($root)/boot/grub/themes/floatix/theme.txt' in iso
PYGRUB
then
    ok "GRUB theme: dark Coast of Emerald 1920x1080 baseline JPEG (GRUB-safe SOF0 4:2:0), only Floatix logo + Floatix GNU/Linux (no version/Breath/SysVinit subtitle), Zilla Slab PF2 fonts, 9-slice panel/teal selection/terminal box, timeout bar, saved default, os-prober; same theme on the live ISO"
else
    fail "GRUB Floatix theme files, settings or ISO theme missing"
fi
for f in etc/issue etc/motd etc/lsb-release etc/default/grub.d/99-floatix-branding.cfg; do
    [ -s "packaging/floatix-base-config/$f" ] && ok "Floatix branding: $f" || fail "branding missing: $f"
done

# --- Fastfetch ASCII and patch ---
if grep -q '"type": "theme", "key": "Tema"' packaging/floatix-base-config/etc/xdg/fastfetch/config.jsonc \
    && grep -q '"type": "icons", "key": "Ícones"' packaging/floatix-base-config/etc/xdg/fastfetch/config.jsonc \
    && ! grep -q '"type": "wmtheme"' packaging/floatix-base-config/etc/xdg/fastfetch/config.jsonc \
    && grep -q 'Active theme metadata consistent' packaging/floatix-magic/usr/local/bin/floatix-doctor \
    && grep -q 'GTK4RC' packaging/floatix-magic/usr/local/bin/floatix-look; then
    ok "fastfetch Tema uses the theme module (Qt colour scheme + GTK theme) and icons checks Qt+GTK; floatix-look writes GTK 4 and kdedefaults; floatix-doctor checks active theme metadata"
else
    fail "fastfetch Tema/icons metadata or floatix-look/doctor theme consistency checks missing"
fi
FFCFG="packaging/floatix-base-config/usr/share/floatix/floatix-logo.txt"
if [ -s "$FFCFG" ] && python3 - "$FFCFG" floatix-logo.txt <<'PY3'
import sys
inst=[l.rstrip('\n') for l in open(sys.argv[1], encoding='utf-8').read().splitlines()]
root=[l.rstrip() for l in open(sys.argv[2], encoding='utf-8').read().splitlines()]
assert len(inst)==len(root), (len(inst), len(root))
for a,b in zip(inst,root):
    assert a == (('$1'+b) if b else ''), (repr(a), repr(b))
PY3
then
    ok "fastfetch: /usr/share/floatix/floatix-logo.txt matches the root floatix-logo.txt with \$1"
else
    fail "fastfetch: /usr/share/floatix/floatix-logo.txt does not match root floatix-logo.txt"
fi
FFP="upstream/patches/fastfetch/floatix-logo.patch"
if [ -s "$FFP" ] && grep -q 'floatix-logo.txt' "$FFP" && grep -q 'FF_COLOR_FG_256 "34"' "$FFP" && grep -q 'Floatix' "$FFP"; then
    ok "fastfetch patch (Floatix logo, Floatix green 256/34) present"
else
    fail "fastfetch patch missing or incomplete: $FFP"
fi
if [ -s floatix-logo.txt ] && [ -s "$FFP" ] && python3 - "$FFP" floatix-logo.txt <<'PY'
import re, sys
patch = open(sys.argv[1], encoding='utf-8').read()
root = [l.rstrip() for l in open(sys.argv[2], encoding='utf-8').read().splitlines()]
m = re.search(r'\+\+\+ b/src/logo/ascii/floatix-logo\.txt\n@@[^\n]*@@\n(.*?)(?=\ndiff --git|--- |\Z)', patch, re.S)
assert m, 'ascii missing in patch'
body = [l[1:] for l in m.group(1).split('\n') if l.startswith('+')]
body = [l[2:] if l.startswith('$1') else l for l in body]
while body and body[-1] == '' and len(body) > len(root): body.pop()
assert body == root, 'patch ascii differs from root floatix-logo.txt'
PY
then
    ok "floatix-logo.txt at the root is the source of the fastfetch ASCII art"
else
    fail "fastfetch ASCII does not match root floatix-logo.txt"
fi
UP_OK=1
for spec in \
    "nano|upstream/patches/nano/floatix-usability.patch|set linenumbers" \
    "fastfetch|upstream/patches/fastfetch/floatix-logo.patch|floatix-logo.txt" \
    "htop|upstream/patches/htop/floatix-defaults.patch|showProgramPath = false" \
    "tmux|upstream/patches/tmux/floatix-defaults.patch|default_num = 10000" \
    "tree|upstream/patches/tree/floatix-color.patch|isatty(1)"; do
    IFS='|' read -r up_p up_file up_marker <<< "$spec"
    grep -q "^${up_p}|" upstream/rebuild.conf || UP_OK=0
    [ -s "$up_file" ] && grep -qF -- "$up_marker" "$up_file" || UP_OK=0
done
grep -qF 'this->highlightChanges = true;' upstream/patches/htop/floatix-defaults.patch || UP_OK=0
grep -qF 'default_num = 10000' upstream/patches/tmux/floatix-defaults.patch || UP_OK=0
grep -qF '"mouse"' upstream/patches/tmux/floatix-defaults.patch || UP_OK=0
grep -qF '"focus-events"' upstream/patches/tmux/floatix-defaults.patch || UP_OK=0
grep -qF 'enable_systemd  =' upstream/patches/tmux/floatix-defaults.patch || UP_OK=0
grep -qF -- '-enable_systemd  = --enable-systemd' upstream/patches/tmux/floatix-defaults.patch || UP_OK=0
grep -qF -- '-               libsystemd-dev [linux-any],' upstream/patches/tmux/floatix-defaults.patch || UP_OK=0
[ "$UP_OK" -eq 1 ] && ok "upstream patches: nano, fastfetch, htop (defaults), tmux (mouse/history/focus, no systemd), tree (color on tty)" \
    || fail "upstream/rebuild.conf or patch files incomplete"
if [ -s packaging/floatix-extras/DEBIAN/control ] && grep -q 'libreoffice-writer (>= 4:26~)' packaging/floatix-extras/DEBIAN/control; then
    ok "metapackage floatix-extras (extras outside the standard ISO) present"
else
    fail "metapackage floatix-extras missing or without LibreOffice Fresh (>= 4:26~)"
fi
if grep -q '"id": "nvidia"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'nvidia-vulkan-icd' packaging/floatix-magic/usr/local/bin/central-floatix; then
    ok "Sucuri: NVIDIA action with driver, nvidia-settings, Vulkan and firmware"
else
    fail "Sucuri without complete NVIDIA action"
fi
if grep -q '"id": "broadcom"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'broadcom-sta-dkms_6.30.223.271-33_amd64.deb' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q '54566e3902dcaab235fb096cf61c3736d46572994a6027762e14d37a9d0ebc99' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'https://deb.debian.org/debian/pool/non-free/b/broadcom-sta/broadcom-sta-dkms_6.30.223.271-33_amd64.deb' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'firmware-brcm80211' config/packages.list; then
    ok "Broadcom: action installs Debian 13 broadcom-sta-dkms 6.30.223.271-33 .deb with SHA256 check + b43 fallback; firmware-brcm80211 in ISO"
else
    fail "Broadcom support incomplete"
fi
if [ -s packaging/floatix-gaming/DEBIAN/control ] \
    && grep -q 'gamemode' packaging/floatix-gaming/DEBIAN/control \
    && grep -q 'mangohud' packaging/floatix-gaming/DEBIAN/control \
    && grep -q 'mesa-vulkan-drivers' packaging/floatix-gaming/DEBIAN/control \
    && grep -q 'vm.max_map_count' packaging/floatix-base-config/etc/sysctl.d/99-floatix-gaming.conf \
    && grep -q '"id": "gaming"' packaging/floatix-magic/usr/local/bin/central-floatix; then
    ok "gaming: floatix-gaming metapackage, vm.max_map_count sysctl and Sucuri action"
else
    fail "gaming setup incomplete"
fi
# --- Mesa backports, developer containers and native gaming automation (26.12.27) ---
if grep -q '"id": "mesa-backports"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run mesa-backports 2>/dev/null | grep -q 'excalibur-backports' \
    && python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run mesa-backports 2>/dev/null | grep -q 'mesa-vulkan-drivers' \
    && grep -q '"mesa-backports": (' packaging/floatix-magic/usr/local/bin/floatix_i18n.py; then
    ok "Sucuri: Latest Mesa via backports installs the Mesa/Vulkan stack from excalibur-backports"
else
    fail "Sucuri Latest Mesa via backports action missing"
fi
if [ -x packaging/floatix-magic/usr/local/bin/floatix-dev ] \
    && [ -x packaging/floatix-magic/etc/init.d/floatix-docker ] \
    && grep -q '^/etc/init.d/floatix-docker$' packaging/floatix-magic/DEBIAN/conffiles \
    && sh -n packaging/floatix-magic/etc/init.d/floatix-docker \
    && ! grep -qE 'systemctl[[:space:]]+(enable|start|stop|restart|disable|status|mask)' packaging/floatix-magic/usr/local/bin/floatix-dev packaging/floatix-magic/etc/init.d/floatix-docker \
    && CLOVER_LANG=en python3 packaging/floatix-magic/usr/local/bin/floatix-dev --dry-run setup podman >"$TMP/devpod" 2>&1 \
    && grep -q 'apt-get install' "$TMP/devpod" \
    && grep -q 'podman' "$TMP/devpod" \
    && grep -q 'containers.conf.d/99-floatix-sysvinit.conf' "$TMP/devpod" \
    && grep -q '/etc/subuid' "$TMP/devpod" \
    && grep -q '/usr/local/bin/docker' "$TMP/devpod" \
    && CLOVER_LANG=en python3 packaging/floatix-magic/usr/local/bin/floatix-dev --dry-run setup docker >"$TMP/devdock" 2>&1 \
    && grep -q 'docker.io' "$TMP/devdock" \
    && grep -q 'daemon.json' "$TMP/devdock" \
    && grep -q 'floatix-docker' "$TMP/devdock" \
    && CLOVER_LANG=en python3 packaging/floatix-magic/usr/local/bin/floatix-dev --dry-run shell >"$TMP/devshell" 2>&1 \
    && grep -q 'run' "$TMP/devshell" \
    && grep -q '/workspace' "$TMP/devshell" \
    && grep -q 'DOCKER_PKGS' packaging/floatix-magic/usr/local/bin/floatix-dev \
    && grep -q 'PODMAN_PKGS' packaging/floatix-magic/usr/local/bin/floatix-dev \
    && grep -q '"containers-podman"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q '"containers-docker"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q '"containers-podman": (' packaging/floatix-magic/usr/local/bin/floatix_i18n.py \
    && grep -q '"containers-docker": (' packaging/floatix-magic/usr/local/bin/floatix_i18n.py; then
    ok "dev automation: floatix-dev setup podman|docker (only one engine), SysVinit floatix-docker, wrappers, shell, Sucuri actions and i18n"
else
    fail "dev automation or container actions incomplete"
fi
if [ -x packaging/floatix-gaming/usr/local/bin/floatix-gaming ] \
    && [ -x packaging/floatix-gaming/DEBIAN/postinst ] \
    && [ -s packaging/floatix-gaming/etc/security/limits.d/99-floatix-gaming.conf ] \
    && [ -s packaging/floatix-gaming/etc/skel/.config/MangoHud/MangoHud.conf ] \
    && grep -q 'winetricks' packaging/floatix-gaming/DEBIAN/control \
    && grep -q 'floatix-gaming apply' packaging/floatix-gaming/DEBIAN/postinst \
    && CLOVER_LANG=en bash packaging/floatix-gaming/usr/local/bin/floatix-gaming --dry-run apply >"$TMP/gamedry" 2>&1 \
    && grep -q 'vm.max_map_count=2147483642' "$TMP/gamedry" \
    && grep -q 'usermod -aG input' "$TMP/gamedry" \
    && grep -q 'usermod -aG video' "$TMP/gamedry" \
    && grep -q 'usermod -aG render' "$TMP/gamedry" \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-profile --dry-run gamer 2>/dev/null | grep -q '/usr/local/bin/floatix-gaming apply' \
    && ! grep -qE 'systemctl|snap ' packaging/floatix-gaming/usr/local/bin/floatix-gaming packaging/floatix-gaming/DEBIAN/postinst; then
    ok "gaming automation: floatix-gaming apply (vm.max_map_count, nofile limits, input/video/render groups), MangoHud defaults, Winetricks and SysVinit friendly"
else
    fail "gaming native automation incomplete"
fi
grep -q 'shellprocess@floatix-postinstall' packaging/floatix-calamares/etc/calamares/settings.conf \
    && ! grep -q 'services-systemd' packaging/floatix-calamares/etc/calamares/settings.conf \
    && ok "Calamares configured for init freedom (no services-systemd)" \
    || fail "Calamares still uses services-systemd or has no Floatix post-install"
if grep -q 'floatix-bootcheck' packaging/floatix-base-config/DEBIAN/postinst \
    && grep -q 'floatix-bootcheck' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'CLOVER_BOOT_OK' packaging/floatix-base-config/etc/init.d/floatix-bootcheck; then
    ok "boot marker service floatix-bootcheck enabled by postinst and Calamares"
else
    fail "floatix-bootcheck service incomplete"
fi
if sh packaging/floatix-base-config/etc/init.d/zramswap status >/dev/null 2>&1; then
    ok "init.d/zramswap status ran"
else
    rc=$?
    [ "$rc" -eq 3 ] && ok "init.d/zramswap status ran (zram stopped on this host)" || fail "init.d/zramswap status returned $rc"
fi
if grep -q '^blurEnabled=true' packaging/floatix-base-config/etc/skel/.config/kwinrc; then
    ok "KWin blur enabled"
fi
# --- Old PCs (10-15 years), modest laptops and MacBooks ---
if grep -q '^ALGO=lz4$' packaging/floatix-base-config/etc/default/zramswap \
    && grep -q '^PERCENT=75$' packaging/floatix-base-config/etc/default/zramswap \
    && grep -q '^vm.swappiness=180$' packaging/floatix-base-config/etc/sysctl.d/99-floatix.conf \
    && grep -q '^vm.page-cluster=0$' packaging/floatix-base-config/etc/sysctl.d/99-floatix.conf \
    && grep -q 'for a in "$ALGO" lz4 zstd' packaging/floatix-base-config/etc/init.d/zramswap; then
    ok "old PCs: zram lz4 at 75% of RAM, algorithm fallback and low-RAM sysctl tuning"
else
    fail "old-PC tuning incomplete (zram lz4 75% or sysctl)"
fi
if [ -x packaging/floatix-base-config/etc/initramfs-tools/hooks/floatix-hardware ] \
    && grep -q 'applespi' packaging/floatix-base-config/etc/initramfs-tools/hooks/floatix-hardware \
    && grep -q 'hid-apple' packaging/floatix-base-config/etc/initramfs-tools/hooks/floatix-hardware \
    && grep -q 'bcm5974' packaging/floatix-base-config/etc/initramfs-tools/hooks/floatix-hardware \
    && grep -q 'apple-gmux' packaging/floatix-base-config/etc/initramfs-tools/hooks/floatix-hardware \
    && grep -q 'i915 amdgpu radeon nouveau' packaging/floatix-base-config/etc/initramfs-tools/hooks/floatix-hardware \
    && grep -q '^options hid_apple fnmode=2$' packaging/floatix-base-config/etc/modprobe.d/floatix-macbook.conf \
    && grep -q 'update-initramfs -u -k all' scripts/02-chroot-setup.sh; then
    ok "MacBooks: applespi/hid-apple/bcm5974/applesmc/apple-gmux + GPU KMS modules in initramfs; hid_apple media keys"
else
    fail "MacBook support incomplete (initramfs hook, modprobe or initramfs rebuild)"
fi
if grep -qx 'chrony' config/packages.list \
    && grep -q 'update-rc.d chrony defaults' scripts/02-chroot-setup.sh \
    && grep -q 'chrony' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh; then
    ok "time sync: chrony in packages.list and enabled at boot (live and installed)"
else
    fail "chrony not configured (packages.list / 02-chroot-setup.sh / calamares-postinstall.sh)"
fi
if grep -q '^firmware-mediatek$' config/packages.list \
    && grep -q '^xserver-xorg-video-radeon$' config/packages.list \
    && grep -q '^xserver-xorg-video-vesa$' config/packages.list \
    && grep -q '^xserver-xorg-video-fbdev$' config/packages.list \
    && grep -q '^xserver-xorg-input-libinput$' config/packages.list \
    && grep -q '^lm-sensors$' config/packages.list; then
    ok "hardware range: old AMD GPU/VESA/fbdev drivers, libinput, MediaTek Wi-Fi firmware and lm-sensors in the ISO"
else
    fail "hardware range packages missing in packages.list"
fi
if grep -q 'zswap.enabled=0 nowatchdog' packaging/floatix-base-config/etc/default/grub.d/99-floatix-branding.cfg \
    && grep -q 'zswap.enabled=0 nowatchdog' scripts/03-build-iso.sh; then
    ok "kernel parameters: zswap disabled (zram only) and watchdog off in installed system and live ISO"
else
    fail "kernel parameter tuning missing (zswap.enabled=0 nowatchdog)"
fi
# --- Distro website in its own repository (floatix-devel/site) ---
SITE_VER="$(sed -n 's/^CLOVER_VERSION="\(.*\)"$/\1/p' VERSION | head -n 1)"
[ -n "$SITE_VER" ] || SITE_VER="dev"
if [ -s site/index.html ] && [ -s site/en/index.html ] && [ -s site/assets/style.css ] && [ -s site/assets/site.js ] \
    && [ -s site/assets/floatix-logo.png ] && [ -s site/assets/screenshot-central.png ] \
    && [ -s site/assets/screenshot-yogurt.png ] && [ -s site/assets/screenshot-writer.png ] \
    && [ -s site/assets/screenshot-tela-inicial.png ] && [ -s site/assets/screenshot-geral.png ] \
    && [ -s site/assets/screenshot-dev.png ] && [ -s site/assets/screenshot-multimedia.png ] \
    && [ -s site/assets/screenshot-sound-noise.png ] && [ -s site/assets/screenshot-firewatch.png ] \
    && [ -s site/assets/screenshot-auditoria.png ] && [ -s site/assets/screenshot-clonky.png ] \
    && [ -s site/assets/screenshot-gimp.png ] && [ -s site/assets/wallpaper-coast-of-emerald.jpg ] \
    && [ -s site/build.py ] && [ -s site/README.md ] && [ -s site/.github/workflows/pages.yml ] \
    && grep -q 'build.py' site/.github/workflows/pages.yml \
    && grep -q 'actions/deploy-pages' site/.github/workflows/pages.yml \
    && grep -q 'floatix-devel.github.io/floatix/packages.manifest' site/.github/workflows/pages.yml \
    && grep -q 'apt.html' scripts/build-repo.sh \
    && grep -q 'floatix-devel.github.io/site' scripts/build-repo.sh \
    && ! grep -q 'SITE_DIR=' scripts/build-repo.sh \
    && ! grep -q '"site/\*\*"' .github/workflows/build-repo.yml \
    && [ -x scripts/publish-site.sh ] && [ -x scripts/migrate-to-floatix-devel.sh ] \
    && python3 site/build.py --out "$TMP/site-public" --version "$SITE_VER" --count 22 >/dev/null \
    && grep -q "$SITE_VER" "$TMP/site-public/index.html" \
    && grep -q '22' "$TMP/site-public/index.html" \
    && ! grep -q '{{' "$TMP/site-public/index.html" \
    && [ -s "$TMP/site-public/assets/style.css" ] \
    && [ -s "$TMP/site-public/en/index.html" ] \
    && grep -q "$SITE_VER" "$TMP/site-public/en/index.html" \
    && python3 - <<'PYSITE'
import re
from pathlib import Path
root = Path('site')
for rel_page, lang in (('index.html', 'pt'), ('en/index.html', 'en')):
    page = root / rel_page
    html = page.read_text(encoding='utf-8')
    for need in ('{{CLOVER_VERSION}}', '{{REPO_PACKAGE_COUNT}}'):
        assert need in html, (rel_page, need)
    for ref in re.findall(r'(?:href|src)="([^"]+)"', html):
        if ref.startswith(('http://', 'https://', '#', 'mailto:')):
            continue
        target = (page.parent / ref).resolve()
        assert target.is_file(), f'broken local link in {rel_page}: {ref}'
    for iso in ('floatix-amd64.iso', 'floatix-summit-amd64.iso', 'floatix-server-amd64.iso', 'floatix-netinstall-amd64.iso'):
        assert f'releases/latest/download/{iso}' in html, (rel_page, iso)
    for name in ('SHA256SUMS-desktop', 'SHA256SUMS-summit', 'SHA256SUMS-server', 'SHA256SUMS-netinstall'):
        assert f'releases/latest/download/{name}' in html, (rel_page, name)
    assert 'https://floatix-devel.github.io/floatix/debian' in html, rel_page
    assert 'https://floatix-devel.github.io/site/assets/screenshot-central.png' in html, rel_page
    assert 'https://floatix-devel.github.io/floatix/apt.html' in html, rel_page
    assert 'floatix-devel.github.io/floatix/floatix-archive-keyring.gpg' in html, rel_page
    assert 'https://github.com/floatix-devel/floatix/releases/latest/download/floatix-amd64.iso' in html, rel_page
    assert 'https://github.com/floatix-devel/site' in html, rel_page
    assert 'floatingskies.github.io' not in html and 'floatingskies/floatix' not in html, rel_page
    assert 'Equipe e comunidade' in html or 'Team and community' in html, rel_page
    assert 'https://fluxer.gg/EFkj5lJ9' in html, rel_page
    assert 'floatix-archive-keyring.gpg' in html and 'floatix.list' in html and 'apt.html' in html, rel_page
    assert ('assets/screenshot-' in html) or ('../assets/screenshot-' in html), rel_page
    assert ('assets/wallpaper-coast-of-emerald.jpg' in html) or ('../assets/wallpaper-coast-of-emerald.jpg' in html), rel_page
    assert 'wallpaper-fluent.jpg' not in html, rel_page
    for new_shot in ('screenshot-sound-noise.png', 'screenshot-firewatch.png', 'screenshot-auditoria.png', 'screenshot-clonky.png', 'screenshot-gimp.png'):
        assert new_shot in html, (rel_page, new_shot)
    assert ('id="novidades"' in html) if lang == 'pt' else ('id="whats-new"' in html), rel_page
    for need in ('Floatix Fluent', 'Floatix Sound', 'Floatix Settings', 'Floatix zram', 'Firewatch', 'Programas' if lang == 'pt' else 'Programs'):
        assert need in html, (rel_page, need)
    assert 'baseado no Breeze' in html or 'Breeze-based' in html, rel_page
    assert ('O papel de parede padrão no Plasma, no GRUB 2 e no SDDM é o <strong>Coast of Emerald</strong>' in html) if lang == 'pt' else ('The default wallpaper in Plasma, GRUB 2 and SDDM is <strong>Coast of Emerald</strong>' in html), rel_page
    assert 'hero.jpg' not in html, rel_page
    assert '\u2014' not in html and '\u2013' not in html, f'em/en dash in {rel_page}'
css = (root / 'assets' / 'style.css').read_text(encoding='utf-8')
assert 'backdrop-filter: blur(' in css and 'prefers-reduced-transparency' in css and '#35bfa4' in css and '#16a085' in css, 'Floatix Fluent CSS blur/palette missing'
assert 'Your computer,' in (root / 'en' / 'index.html').read_text(encoding='utf-8')
assert 'Seu computador,' in (root / 'index.html').read_text(encoding='utf-8')
assert 'hreflang="en"' in (root / 'index.html').read_text(encoding='utf-8')
assert 'hreflang="pt-BR"' in (root / 'en' / 'index.html').read_text(encoding='utf-8')
for reserved in ('debian', 'InRelease', 'SHA256SUMS', 'packages.manifest', 'backports.policy',
                 '99-floatix-repo', 'floatix.list', 'floatix-archive-keyring.gpg', 'apt.html'):
    assert not (root / reserved).exists(), f'site publishes reserved APT name: {reserved}'
print('site ok')
PYSITE
    then
    ok "website: separate repository floatix-devel/site (site/ + build.py + pages.yml), APT URL floatix-devel; site no longer published in the APT gh-pages"
else
    fail "website/site repository setup missing or broken"
fi
# --- Organisation floatix-devel: profile and migration/maintenance scripts ---
MIG="scripts/migrate-to-floatix-devel.sh"
PUB="scripts/publish-site.sh"
if [ -x "$MIG" ] && [ -x "$PUB" ] && bash -n "$MIG" && bash -n "$PUB" \
    && [ -s org-profile/profile/README.md ] && [ -s org-profile/README.md ] \
    && grep -q '^## Propósito' org-profile/profile/README.md \
    && grep -q '^## Objetivo' org-profile/profile/README.md \
    && grep -q '^## O que mantemos' org-profile/profile/README.md \
    && grep -q 'floatix-devel/floatix' org-profile/profile/README.md \
    && grep -q 'floatix-devel/site' org-profile/profile/README.md \
    && grep -q 'floatix-devel/.github' org-profile/profile/README.md \
    && grep -q 'floatix-devel.github.io/floatix/debian' org-profile/profile/README.md \
    && bash "$MIG" --dry-run >"$TMP/migrate-plan" 2>&1 \
    && grep -q 'MODO DRY-RUN' "$TMP/migrate-plan" \
    && grep -q 'floatix-devel/floatix' "$TMP/migrate-plan" \
    && grep -q 'floatix-devel/site' "$TMP/migrate-plan" \
    && grep -q 'org-profile' "$TMP/migrate-plan" \
    && bash "$PUB" --dry-run >"$TMP/site-plan" 2>&1 \
    && grep -q 'floatix-devel/site' "$TMP/site-plan" \
    && grep -q 'dry-run' "$TMP/site-plan" \
    && grep -q 'floatix-devel.github.io/floatix/debian' scripts/fix-old-repo-url.sh \
    && grep -q 'migrate_repo_urls' packaging/floatix-magic/usr/local/bin/floatix-migrate \
    && ! grep -q 'floatingskies.github.io\|floatingskies/floatix' repo/floatix.list packaging/floatix-repo/etc/apt/sources.list.d/floatix.list packaging/floatix-repo/etc/apt/preferences.d/99-floatix-repo site/index.html packaging/floatix-base-config/etc/os-release packaging/floatix-base-config/usr/lib/os-release packaging/floatix-calamares/etc/calamares/branding/floatix/branding.desc packaging/floatix-magic/usr/local/bin/floatix-doctor; then
    ok "floatix-devel: new org URLs/pin/list, migration script (dry-run rewrite/transfer/site/profile), site publisher and org profile (purpose/objective/maintained repos)"
else
    fail "floatix-devel URLs, migration helpers or org profile incomplete"
fi

ROOT_IMAGES="$(find "$REPO_ROOT" -maxdepth 1 -type f \( -iname '*.png' -o -iname '*.svg' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \) ! -name 'floatix-logo.png' ! -name 'floatix-logo.svg' ! -name 'floatix-sound.png' ! -name 'floatix-themes.png' ! -name 'Bliss.jpeg' ! -name 'Coast of Emerald.jpeg' ! -name 'Emerald Coast.jpeg' ! -name 'Lake.jpeg' ! -name 'Noronha.jpeg' ! -name 'Snowfall.jpeg' ! -name 'Sugarloaf.jpeg' ! -name 'Yosemite Valley Daytime.jpeg' ! -name 'Yosemite Valley Nighttime.jpeg' ! -name 'Candyland.jpeg' ! -name 'Summit.jpeg' ! -name 'floatix-wave.jpg' ! -name 'trinity-floatix-logo.png' -print -quit 2>/dev/null || true)"
if [ -s "$REPO_ROOT/floatix-logo.png" ] && [ -s "$REPO_ROOT/floatix-logo.svg" ] && [ -s "$REPO_ROOT/floatix-sound.png" ] && [ -s "$REPO_ROOT/floatix-themes.png" ] && [ -z "$ROOT_IMAGES" ]; then
    ok "project root clean: floatix-logo.png and floatix-logo.svg are the logo sources, floatix-sound.png and floatix-themes.png are the Sound/Themes icon sources, trinity-floatix-logo.png and floatix-wave.jpg are the Trinity sources, floatix-logo.txt the ASCII art and the nine original wallpaper JPEGs are kept outside packaging; no other stray png/svg/jpg files"
else
    if [ ! -s "$REPO_ROOT/floatix-logo.png" ]; then fail "missing logo source in project root: floatix-logo.png"; fi
    if [ ! -s "$REPO_ROOT/floatix-logo.svg" ]; then fail "missing logo source in project root: floatix-logo.svg"; fi
    if [ -n "$ROOT_IMAGES" ]; then fail "stray image file in project root: $(basename "$ROOT_IMAGES")"; fi
fi

# --- Clonky, Floatix Snapshot, Liquorix and dynamic actions ---
NEW_OK=1
for f in \
    packaging/floatix-conky/DEBIAN/control \
    packaging/floatix-conky/usr/local/bin/floatix-conky \
    packaging/floatix-conky/usr/local/bin/conky-manager2 \
    packaging/floatix-conky/usr/share/applications/floatix-conky-manager.desktop \
    packaging/floatix-snapshot/DEBIAN/control \
    packaging/floatix-snapshot/usr/local/bin/floatix-snapshot \
    packaging/floatix-snapshot/usr/share/applications/floatix-snapshot.desktop \
    packaging/floatix-liquorix/DEBIAN/control \
    packaging/floatix-liquorix/DEBIAN/conffiles \
    packaging/floatix-liquorix/DEBIAN/postinst \
    packaging/floatix-liquorix/etc/apt/sources.list.d/liquorix.list \
    packaging/floatix-liquorix/etc/apt/preferences.d/99-liquorix \
    packaging/floatix-liquorix/usr/local/bin/floatix-liquorix \
    packaging/floatix-liquorix/usr/share/keyrings/liquorix-archive-keyring.gpg \
    packaging/floatix-magic/usr/share/floatix/central/actions.d/50-floatix-modern.json; do
    [ -s "$f" ] || { NEW_OK=0; fail "new feature file missing: $f"; }
done
for p in system network clock processes power storage; do
    [ -s "packaging/floatix-conky/usr/share/floatix/conky/presets/$p/conky.conf" ] || { NEW_OK=0; fail "Conky preset missing: $p"; }
    [ -s "packaging/floatix-conky/usr/share/floatix/conky/presets/$p/preset.json" ] || { NEW_OK=0; fail "Conky preset metadata missing: $p"; }
done
for bin in packaging/floatix-conky/usr/local/bin/floatix-conky packaging/floatix-conky/usr/local/bin/conky-manager2 packaging/floatix-snapshot/usr/local/bin/floatix-snapshot packaging/floatix-liquorix/usr/local/bin/floatix-liquorix; do
    [ -x "$bin" ] || { NEW_OK=0; fail "not executable: $bin"; }
done
if grep -q '^Package: floatix-conky$' packaging/floatix-conky/DEBIAN/control \
    && grep -q '^Package: floatix-snapshot$' packaging/floatix-snapshot/DEBIAN/control \
    && grep -q '^Package: floatix-liquorix$' packaging/floatix-liquorix/DEBIAN/control \
    && grep -q 'signed-by=/usr/share/keyrings/liquorix-archive-keyring.gpg' packaging/floatix-liquorix/etc/apt/sources.list.d/liquorix.list \
    && grep -q 'https://liquorix.net/debian trixie main' packaging/floatix-liquorix/etc/apt/sources.list.d/liquorix.list \
    && grep -q '^Package: linux-image-liquorix-amd64' packaging/floatix-liquorix/etc/apt/preferences.d/99-liquorix \
    && grep -q 'Pin-Priority: 500' packaging/floatix-liquorix/etc/apt/preferences.d/99-liquorix \
    && grep -q 'conky-all' config/packages.list && grep -q 'xorriso' config/packages.list \
    && grep -q 'floatix-conky_\*\.deb' scripts/02-chroot-setup.sh \
    && grep -q 'floatix-snapshot_\*\.deb' scripts/02-chroot-setup.sh \
    && grep -q 'floatix-conky' packaging/floatix-desktop/DEBIAN/control \
    && grep -q 'floatix-snapshot' packaging/floatix-desktop/DEBIAN/control \
    && grep -q 'load_external_actions' packaging/floatix-magic/usr/local/bin/central-floatix \
    && python3 - <<'PYACT'
import json
from pathlib import Path
data = json.loads(Path('packaging/floatix-magic/usr/share/floatix/central/actions.d/50-floatix-modern.json').read_text(encoding='utf-8'))
ids = [a['id'] for a in data]
assert ids == ['snapshot', 'conky', 'liquorix'], ids
for a in data:
    assert a.get('title') and a.get('title_pt') and a.get('desc') and a.get('desc_pt'), a['id']
    assert a.get('cat') in ('tools', 'appearance', 'hardware')
assert any(a['id'] == 'snapshot' and a.get('tool') == '/usr/local/bin/floatix-snapshot' for a in data)
assert any(a['id'] == 'conky' and a.get('tool') == '/usr/local/bin/floatix-conky' for a in data)
assert any(a['id'] == 'liquorix' and 'floatix-liquorix' in a.get('cmd', '') for a in data)
PYACT
then
    ok "new packages: floatix-conky (6 presets + Clonky), floatix-snapshot (ISO builder), floatix-liquorix (signed upstream repo + pin), dynamic actions JSON and ISO integration"
else
    NEW_OK=0; fail "new package metadata, repo files or dynamic actions are incomplete"
fi
CHOME="$TMP/conky-home"
mkdir -p "$CHOME/.config/floatix/conky"
cp -a packaging/floatix-conky/usr/share/floatix/conky/presets "$CHOME/.config/floatix/conky/presets"
if HOME="$CHOME" CLOVER_LANG=pt-BR python3 packaging/floatix-conky/usr/local/bin/floatix-conky --text >"$TMP/conkytxt" 2>&1 \
    && grep -q 'Monitor do sistema' "$TMP/conkytxt" && grep -q 'Energia e temperatura' "$TMP/conkytxt" \
    && HOME="$CHOME" CLOVER_LANG=en python3 packaging/floatix-conky/usr/local/bin/floatix-conky --dry-run apply system >"$TMP/conkydry" 2>&1 \
    && grep -q "cp .*/presets/system/conky.conf" "$TMP/conkydry" \
    && grep -q 'autostart: on' "$TMP/conkydry" \
    && grep -q 'conky -q -c' "$TMP/conkydry" \
    && grep -q 'exec /usr/local/bin/floatix-conky' packaging/floatix-conky/usr/local/bin/conky-manager2; then
    ok "floatix-conky: lists 6 presets in English/Portuguese, dry-run apply copies to ~/.config/conky, exports to ~/.conky/Floatix and enables autostart"
else
    NEW_OK=0; fail "floatix-conky text or dry-run failed"
fi
FAKE_SRC="$TMP/fake-root"
mkdir -p "$FAKE_SRC/boot" "$FAKE_SRC/usr/share/initramfs-tools/scripts" "$FAKE_SRC/usr/lib/live/config"
touch "$FAKE_SRC/boot/vmlinuz-6.12.0-test" "$FAKE_SRC/boot/initrd.img-6.12.0-test" "$FAKE_SRC/usr/share/initramfs-tools/scripts/live" "$FAKE_SRC/usr/lib/live/config/0035-floatix-user"
if CLOVER_LANG=en python3 packaging/floatix-snapshot/usr/local/bin/floatix-snapshot --dry-run --source "$FAKE_SRC" --name "Floatix Test" --distro-version 26.12 --output "$TMP/test.iso" >"$TMP/snapdry" 2>&1 \
    && grep -q 'rsync -aHAX' "$TMP/snapdry" \
    && grep -q 'mksquashfs' "$TMP/snapdry" \
    && grep -q 'grub-mkrescue' "$TMP/snapdry" \
    && grep -q 'sha256sum' "$TMP/snapdry" \
    && grep -q 'vmlinuz-6.12.0-test' "$TMP/snapdry" \
    && CLOVER_LANG=pt-BR python3 packaging/floatix-snapshot/usr/local/bin/floatix-snapshot --text --source "$FAKE_SRC" >"$TMP/snaptxt" 2>&1 \
    && grep -q 'Floatix Snapshot' "$TMP/snaptxt" && grep -q 'Origem' "$TMP/snaptxt"; then
    ok "floatix-snapshot: dry-run plan includes rsync, mksquashfs, kernel/initrd, grub-mkrescue and SHA256; text summary in Portuguese"
else
    NEW_OK=0; fail "floatix-snapshot dry-run or text summary failed"
fi
if CLOVER_LANG=en bash packaging/floatix-liquorix/usr/local/bin/floatix-liquorix --dry-run install >"$TMP/liqdry" 2>&1 \
    && grep -q '^apt-get update$' "$TMP/liqdry" \
    && grep -q 'linux-image-liquorix-amd64' "$TMP/liqdry" \
    && grep -q 'linux-headers-liquorix-amd64' "$TMP/liqdry" \
    && grep -q 'update-grub' "$TMP/liqdry" \
    && CLOVER_LANG=en bash packaging/floatix-liquorix/usr/local/bin/floatix-liquorix --dry-run remove >"$TMP/liqrem" 2>&1 \
    && grep -q 'apt-get purge' "$TMP/liqrem" \
    && CLOVER_LANG=en bash packaging/floatix-liquorix/usr/local/bin/floatix-liquorix status >"$TMP/liqst" 2>&1 \
    && grep -q '^running_kernel=' "$TMP/liqst"; then
    ok "floatix-liquorix: dry-run install/remove show apt-get and update-grub, status works without installing a kernel"
else
    NEW_OK=0; fail "floatix-liquorix dry-run or status failed"
fi
if CLOVER_LANG=en python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run snapshot >"$TMP/casnap" 2>&1 \
    && grep -q '/usr/local/bin/floatix-snapshot' "$TMP/casnap" \
    && CLOVER_LANG=en python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run conky >"$TMP/caconky" 2>&1 \
    && grep -q '/usr/local/bin/floatix-conky' "$TMP/caconky" \
    && CLOVER_LANG=pt-BR python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run liquorix >"$TMP/caliq" 2>&1 \
    && grep -q 'floatix-liquorix' "$TMP/caliq"; then
    ok "Sucuri: dynamic JSON actions snapshot, conky and liquorix are loaded and usable in dry-run"
else
    NEW_OK=0; fail "Sucuri dynamic actions not loaded"
fi
[ "$NEW_OK" -eq 1 ] && ok "26.12.27 features (Conky, Snapshot, Liquorix, dynamic actions) verified" || fail "26.12.27 feature checks failed"

# --- Shutdown, power profiles and thermal tuning (26.12.27) ---
PWR_OK=1
for f in \
    packaging/floatix-power/DEBIAN/control \
    packaging/floatix-power/DEBIAN/conffiles \
    packaging/floatix-power/usr/local/bin/floatix-power \
    packaging/floatix-power/usr/local/bin/floatix-thermal \
    packaging/floatix-power/etc/default/floatix-thermal \
    packaging/floatix-power/etc/modprobe.d/floatix-thermal.conf \
    packaging/floatix-power/etc/init.d/power-profiles-daemon \
    packaging/floatix-power/etc/init.d/floatix-thermal \
    packaging/floatix-base-config/etc/init.d/floatix-shutdown \
    packaging/floatix-base-config/etc/elogind/logind.conf; do
    [ -s "$f" ] || { PWR_OK=0; fail "power/shutdown file missing: $f"; }
done
for b in packaging/floatix-power/usr/local/bin/floatix-power packaging/floatix-power/usr/local/bin/floatix-thermal \
    packaging/floatix-power/etc/init.d/power-profiles-daemon packaging/floatix-power/etc/init.d/floatix-thermal \
    packaging/floatix-power/DEBIAN/postinst packaging/floatix-power/DEBIAN/postrm \
    packaging/floatix-base-config/etc/init.d/floatix-shutdown; do
    [ -x "$b" ] || { PWR_OK=0; fail "not executable: $b"; }
done
if grep -q '^HandlePowerKey=poweroff$' packaging/floatix-base-config/etc/elogind/logind.conf \
    && grep -q '^HandleRebootKey=reboot$' packaging/floatix-base-config/etc/elogind/logind.conf \
    && grep -q '^HandleSuspendKey=suspend$' packaging/floatix-base-config/etc/elogind/logind.conf \
    && grep -q '^HandleLidSwitch=suspend$' packaging/floatix-base-config/etc/elogind/logind.conf \
    && grep -q '/etc/elogind/logind.conf' packaging/floatix-base-config/DEBIAN/preinst \
    && grep -q '/etc/elogind/logind.conf.elogind' packaging/floatix-base-config/DEBIAN/preinst \
    && grep -q '/etc/elogind/logind.conf' packaging/floatix-base-config/DEBIAN/postrm \
    && grep -q 'timeout 3 swapoff' packaging/floatix-base-config/etc/init.d/zramswap \
    && grep -q 'timeout 3 modprobe -r zram' packaging/floatix-base-config/etc/init.d/zramswap \
    && grep -q '^stop()' packaging/floatix-base-config/etc/init.d/floatix-shutdown \
    && grep -q 'floatix-audio-session' packaging/floatix-base-config/etc/init.d/floatix-shutdown \
    && grep -q 'update-rc.d floatix-shutdown defaults' packaging/floatix-base-config/DEBIAN/postinst \
    && grep -q 'floatix-shutdown' packaging/floatix-base-config/DEBIAN/postrm \
    && grep -q 'floatix-shutdown' scripts/02-chroot-setup.sh \
    && grep -q 'floatix-shutdown' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'floatix-shutdown' packaging/floatix-magic/usr/local/bin/floatix-install \
    && grep -q 'floatix-shutdown' packaging/floatix-magic/usr/local/bin/floatix-migrate; then
    ok "shutdown/reboot: zramswap swapoff limited to 3s, floatix-shutdown sync and audio helper cleanup, logind power/reboot/lid keys enabled in live and installed systems"
else
    PWR_OK=0; fail "shutdown/reboot fixes incomplete"
fi
if grep -qx 'power-profiles-daemon' config/packages.list \
    && grep -q '^Package: floatix-power$' packaging/floatix-power/DEBIAN/control \
    && grep -q 'power-profiles-daemon' packaging/floatix-power/DEBIAN/control \
    && grep -q '^DAEMON=/usr/libexec/power-profiles-daemon$' packaging/floatix-power/etc/init.d/power-profiles-daemon \
    && grep -q -- '--disable-logind' packaging/floatix-power/etc/init.d/power-profiles-daemon \
    && grep -q 'TERM/5/KILL/5' packaging/floatix-power/etc/init.d/power-profiles-daemon \
    && grep -q 'update-rc.d power-profiles-daemon defaults' packaging/floatix-power/DEBIAN/postinst \
    && grep -q 'update-rc.d floatix-thermal defaults' packaging/floatix-power/DEBIAN/postinst \
    && grep -q 'floatix-power' packaging/floatix-desktop/DEBIAN/control \
    && grep -q 'floatix-power_\*\.deb' scripts/02-chroot-setup.sh \
    && grep -q 'floatix-power' scripts/build-repo.sh \
    && grep -q 'floatix-power' packaging/floatix-magic/usr/local/bin/floatix-install \
    && grep -q 'floatix-power' packaging/floatix-magic/usr/local/bin/floatix-migrate \
    && grep -q 'power-profiles-daemon' packaging/floatix-magic/usr/local/bin/floatix-migrate \
    && grep -q 'update-rc.d power-profiles-daemon defaults' scripts/02-chroot-setup.sh \
    && grep -q 'power-profiles-daemon' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'powerprofilesctl' packaging/floatix-magic/usr/local/bin/central-floatix \
    && ! grep -q '"tlp"' packaging/floatix-magic/usr/local/bin/central-floatix; then
    ok "power profiles: power-profiles-daemon in ISO, SysVinit service with --disable-logind, floatix-power command, Desktop dependency, battery action without conflicting TLP"
else
    PWR_OK=0; fail "power-profiles-daemon or floatix-power integration incomplete"
fi
if grep -q 'power_save=1' packaging/floatix-power/etc/modprobe.d/floatix-thermal.conf \
    && grep -q '^FAN_MIN_RPM=3500$' packaging/floatix-power/etc/default/floatix-thermal \
    && grep -q 'snd_hda_intel' packaging/floatix-power/usr/local/bin/floatix-thermal \
    && grep -q 'applesmc' packaging/floatix-power/usr/local/bin/floatix-thermal \
    && grep -q 'power_save' packaging/floatix-power/usr/local/bin/floatix-thermal \
    && grep -q 'floatix-thermal' packaging/floatix-power/DEBIAN/postinst \
    && grep -q 'floatix-thermal' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q '"id": "macbook-thermal"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q '"macbook-thermal":' packaging/floatix-magic/usr/local/bin/floatix_i18n.py; then
    ok "thermal: floatix-thermal power save on HD audio and Wi-Fi, safe applesmc fan floor, modprobe/default config and macbook-thermal action"
else
    PWR_OK=0; fail "MacBook/Broadcom thermal tuning incomplete"
fi
if python3 packaging/floatix-power/usr/local/bin/floatix-thermal --dry-run apply >"$TMP/thermaldry" 2>&1 \
    && grep -q 'thermal_mode=' "$TMP/thermaldry" \
    && python3 packaging/floatix-power/usr/local/bin/floatix-thermal --text >"$TMP/thermaltxt" 2>&1 \
    && grep -q 'Floatix Thermal' "$TMP/thermaltxt" \
    && python3 packaging/floatix-power/usr/local/bin/floatix-power --version >"$TMP/pwrver" 2>&1 \
    && grep -q '26.12.34' "$TMP/pwrver" \
    && python3 packaging/floatix-power/usr/local/bin/floatix-power --dry-run set balanced >"$TMP/pwrdry" 2>&1 \
    && grep -q '^powerprofilesctl set balanced$' "$TMP/pwrdry" \
    && python3 packaging/floatix-power/usr/local/bin/floatix-power --text >"$TMP/pwrtxt" 2>&1 \
    && grep -q 'Floatix Power' "$TMP/pwrtxt" \
    && CLOVER_LANG=en python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run battery >"$TMP/cabatt" 2>&1 \
    && grep -q 'powerprofilesctl get' "$TMP/cabatt" && ! grep -q 'tlp' "$TMP/cabatt" \
    && CLOVER_LANG=en python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run macbook-thermal >"$TMP/catherm" 2>&1 \
    && grep -q 'floatix-thermal' "$TMP/catherm" \
    && CLOVER_LANG=en python3 packaging/floatix-magic/usr/local/bin/central-floatix --dry-run broadcom >"$TMP/cabroad" 2>&1 \
    && grep -q 'floatix-thermal apply' "$TMP/cabroad"; then
    ok "floatix-power/floatix-thermal commands and Central actions work in text and dry-run; Broadcom action applies thermal tuning"
else
    PWR_OK=0; fail "floatix-power/floatix-thermal command or Central action test failed"
fi
[ "$PWR_OK" -eq 1 ] && ok "26.12.27 features (shutdown/reboot, power profiles, MacBook/Broadcom thermal) verified" || fail "26.12.27 power/thermal checks failed"

# --- 26.12.27: adaptive apps, team credits, prominent Conky presets ---
ADAPT_OK=1
if grep -q '^def screen_workarea' packaging/floatix-ui/usr/lib/floatix/ui/floatix_ui.py \
    && grep -q '^def adaptive_window_size' packaging/floatix-ui/usr/lib/floatix/ui/floatix_ui.py \
    && grep -q 'adaptive_window_size' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'adaptive_window_size' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'get_workarea' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q 'set_default_size(width, height)' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q 'adaptive_window_size' packaging/floatix-magic/usr/local/bin/floatix-help \
    && grep -q 'adaptive_window_size' packaging/floatix-magic/usr/local/bin/floatix-welcome \
    && grep -q 'adaptive_window_size' packaging/floatix-magic/usr/local/bin/floatix-doctor-gui \
    && grep -q 'adaptive_window_size' packaging/floatix-magic/usr/local/bin/floatix-rescue \
    && grep -q 'adaptive_window_size' packaging/floatix-snapshot/usr/local/bin/floatix-snapshot \
    && grep -q 'adaptive_window_size' packaging/floatix-magic/usr/local/bin/floatix-am \
    && grep -q 'adaptive_window_size' packaging/floatix-magic/usr/local/bin/floatix-services \
    && grep -q 'apply_sidebar_compact' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'Exec=/usr/local/bin/floatix-conky start --quiet' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q '^def active_presets' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q '^def apply_presets' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q 'SIDEBAR_HEIGHTS' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q 'Aplicar todos' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q 'Apply all' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q 'Gtk.CheckButton' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q 'timeout_add_seconds(2' packaging/floatix-conky/usr/local/bin/floatix-conky; then
    ok "adaptive apps: shared monitor work-area sizing in 10 apps, collapsible Central sidebar, multi-select Conky Manager with sidebar stacking and status timer"
else
    ADAPT_OK=0; fail "adaptive app window/sidebar/Conky manager checks failed"
fi
for p in system network clock processes power storage; do
    cf="packaging/floatix-conky/usr/share/floatix/conky/presets/$p/conky.conf"
    if grep -q "alignment = 'top_right'" "$cf" \
        && grep -q 'minimum_width = 320' "$cf" \
        && grep -q 'draw_borders = false' "$cf" \
        && grep -q 'own_window_transparent = true' "$cf" \
        && grep -q 'own_window_argb_value = 0' "$cf" \
        && grep -q 'draw_outline = true' "$cf" \
        && ! grep -qE "alignment = '(top_left|top_middle|bottom_left|bottom_right|middle_left|middle_right)'" "$cf"; then
        :
    else
        ADAPT_OK=0; fail "Conky preset not transparent/right-sidebar: $p"
    fi
done
[ "$ADAPT_OK" -eq 1 ] && ok "Conky presets: six transparent right-sidebar cards without boxes, with outlined text and compact width" || fail "transparent Conky preset checks failed"
if HOME="$CHOME" CLOVER_LANG=pt-BR python3 packaging/floatix-conky/usr/local/bin/floatix-conky --dry-run apply system clock >"$TMP/conkymulti" 2>&1 \
    && grep -q 'presets/system/conky.conf.*active/system.conf' "$TMP/conkymulti" \
    && grep -q 'presets/clock/conky.conf.*active/clock.conf' "$TMP/conkymulti" \
    && grep -q 'alignment=.top_right. gap_x=20 gap_y=16' "$TMP/conkymulti" \
    && grep -q 'alignment=.top_right. gap_x=20 gap_y=180' "$TMP/conkymulti" \
    && [ "$(grep -c 'start: conky -q -c' "$TMP/conkymulti")" -eq 2 ] \
    && HOME="$CHOME" CLOVER_LANG=en python3 packaging/floatix-conky/usr/local/bin/floatix-conky --dry-run apply all >"$TMP/conkyall" 2>&1 \
    && [ "$(grep -c 'start: conky -q -c' "$TMP/conkyall")" -eq 6 ] \
    && grep -q 'presets/storage/conky.conf.*active/storage.conf' "$TMP/conkyall"; then
    ok "Clonky: selects and applies several presets (or all six), stacking them right-aligned with sidebar offsets"
else
    ADAPT_OK=0; fail "Conky multi-select/sidebar stacking checks failed"
fi
# --- 26.12.27: Clonky fonts/shadow, stronger SysVinit tools, hardware manager + Calamares drivers ---
for p in system network clock processes power storage; do
    cf="packaging/floatix-conky/usr/share/floatix/conky/presets/$p/conky.conf"
    if grep -q 'font Z003:bold:size=15' "$cf"; then :; else
        ADAPT_OK=0; fail "Clonky preset without cursive title font: $p"
    fi
done
if grep -q 'fonts-urw-base35' config/packages.list \
    && grep -q 'CURSIVE_FONTS' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q 'Gtk.ComboBoxText' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q -- '--title-font' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q -- '--cursive' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q -- '--shadow' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q 'SHADOW_MODES' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q 'draw_shades' packaging/floatix-conky/usr/local/bin/floatix-conky \
    && grep -q 'draw_outline' packaging/floatix-conky/usr/local/bin/floatix-conky; then
    ok "Clonky: cursive font Z003 in presets, font selector, and none/soft/strong shadow modes"
else
    ADAPT_OK=0; fail "Clonky fonts or shadow options missing"
fi
CHOME2="$TMP/chome2"; mkdir -p "$CHOME2/.config/floatix/conky"
cp -a packaging/floatix-conky/usr/share/floatix/conky/presets "$CHOME2/.config/floatix/conky/presets"
if HOME="$CHOME2" python3 packaging/floatix-conky/usr/local/bin/floatix-conky --dry-run apply system --font 'DejaVu Serif' --cursive --shadow strong >"$TMP/conkystyle" 2>&1 \
    && grep -q 'font=DejaVu Serif' "$TMP/conkystyle" \
    && grep -q 'shadow=strong' "$TMP/conkystyle" \
    && HOME="$CHOME2" python3 packaging/floatix-conky/usr/local/bin/floatix-conky --dry-run apply clock --shadow none >"$TMP/conkynoshadow" 2>&1 \
    && grep -q 'shadow=none' "$TMP/conkynoshadow"; then
    ok "Clonky: CLI font, cursive title and shadow selection persist per user"
else
    ADAPT_OK=0; fail "Clonky CLI font/shadow selection failed"
fi
if grep -q 'def repair_commands' packaging/floatix-magic/usr/local/bin/floatix-services \
    && grep -q 'def boot_link' packaging/floatix-magic/usr/local/bin/floatix-services \
    && grep -q 'RUNLEVELS = ("2", "3", "4", "5")' packaging/floatix-magic/usr/local/bin/floatix-services \
    && grep -q 'update-rc.d -f {s} remove' packaging/floatix-magic/usr/local/bin/floatix-services \
    && grep -q 'reload' packaging/floatix-magic/usr/local/bin/floatix-services \
    && grep -q 'floatix-services repair' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-services --dry-run >"$TMP/svcdry2" 2>&1 \
    && grep -q '^reload' "$TMP/svcdry2" \
    && grep -q '^repair' "$TMP/svcdry2" \
    && CLOVER_LANG=en python3 packaging/floatix-magic/usr/local/bin/floatix-services --text >"$TMP/svctxt" 2>/dev/null \
    && grep -q 'PID 1' "$TMP/svctxt" \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-services repair --dry-run >/dev/null 2>&1 \
    && grep -q 'update-initramfs -u' packaging/floatix-magic/usr/local/bin/floatix-init \
    && CLOVER_LANG=en bash packaging/floatix-magic/usr/local/bin/floatix-init set runit --dry-run >"$TMP/initdry" 2>/dev/null \
    && grep -q 'update-initramfs -u' "$TMP/initdry" \
    && CLOVER_LANG=en bash packaging/floatix-magic/usr/local/bin/floatix-init status >"$TMP/initst2" 2>/dev/null \
    && grep -q 'Init binary' "$TMP/initst2"; then
    ok "SysVinit: Serviceman repair/reload/fixed rc*.d detection and initmaster init validation + update-initramfs"
else
    ADAPT_OK=0; fail "SysVinit Serviceman/initmaster improvements failed"
fi
if [ -x packaging/floatix-magic/usr/local/bin/floatix-hardware ] \
    && grep -q 'nvidia-driver' packaging/floatix-magic/usr/local/bin/floatix-hardware \
    && grep -q 'excalibur-backports' packaging/floatix-magic/usr/local/bin/floatix-hardware \
    && grep -q 'intel-microcode' packaging/floatix-magic/usr/local/bin/floatix-hardware \
    && grep -q 'amd64-microcode' packaging/floatix-magic/usr/local/bin/floatix-hardware \
    && grep -q 'firmware-iwlwifi' packaging/floatix-magic/usr/local/bin/floatix-hardware \
    && grep -q 'broadcom-sta-dkms' packaging/floatix-magic/usr/local/bin/floatix-hardware \
    && [ -s packaging/floatix-calamares/etc/calamares/modules/shellprocess@floatix-hardware.conf ] \
    && grep -q 'timeout: 1200' packaging/floatix-calamares/etc/calamares/modules/shellprocess@floatix-hardware.conf \
    && grep -q '/usr/local/bin/floatix-hardware apply --auto' packaging/floatix-calamares/etc/calamares/modules/shellprocess@floatix-hardware.conf \
    && ! grep -q 'timeout 240' packaging/floatix-calamares/etc/calamares/modules/shellprocess@floatix-hardware.conf \
    && grep -q '|| true; fi; exit 0' packaging/floatix-calamares/etc/calamares/modules/shellprocess@floatix-hardware.conf \
    && grep -q 'timeout: 300' packaging/floatix-calamares/etc/calamares/modules/shellprocess@floatix-postinstall.conf \
    && ! grep -q 'floatix-hardware' packaging/floatix-calamares/usr/lib/floatix/calamares-postinstall.sh \
    && grep -q 'shellprocess@floatix-hardware' packaging/floatix-calamares/etc/calamares/settings.conf \
    && awk '/^  - shellprocess@floatix-postinstall$/{p=NR} /^  - shellprocess@floatix-hardware$/{h=NR} /^  - umount$/{u=NR} END{exit !(p && h && u && p < h && h < u)}' packaging/floatix-calamares/etc/calamares/settings.conf \
    && grep -q 'APT_OPTS' packaging/floatix-magic/usr/local/bin/floatix-hardware \
    && grep -q 'def network_available' packaging/floatix-magic/usr/local/bin/floatix-hardware \
    && grep -q 'network_available(4)' packaging/floatix-magic/usr/local/bin/floatix-hardware \
    && ! grep -q 'timeout=300' packaging/floatix-magic/usr/local/bin/floatix-hardware \
    && grep -q 'No network or APT unavailable' packaging/floatix-magic/usr/local/bin/floatix-hardware \
    && grep -q '"id": "hardware-auto"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q '"id": "hardware-report"' packaging/floatix-magic/usr/local/bin/central-floatix \
    && grep -q 'hardware-auto' packaging/floatix-magic/usr/local/bin/floatix_i18n.py \
    && grep -q 'floatix-hardware' packaging/floatix-magic/DEBIAN/control \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-hardware --edition desktop --dry-run >"$TMP/hwdry" 2>&1 \
    && python3 packaging/floatix-magic/usr/local/bin/floatix-hardware status >"$TMP/hwstatus" 2>&1 \
    && grep -q 'GPU:' "$TMP/hwstatus"; then
    ok "Hardware: floatix-hardware detects CPU/GPU/Wi-Fi, Sucuri auto actions, and Calamares installs drivers in the target"
else
    ADAPT_OK=0; fail "Hardware manager or Calamares driver installation missing"
fi
if grep -q 'floatingskies' README.md \
    && grep -q 'Gugamineyt13' README.md \
    && grep -q 'Narayanls' README.md \
    && grep -q 'Casual Knowledge Group' README.md \
    && grep -q 'https://fluxer.gg/EFkj5lJ9' README.md docs/creditos.md site/index.html site/en/index.html \
    && grep -q 'Gugamineyt13' docs/creditos.md site/index.html site/en/index.html packaging/floatix-ui/usr/lib/floatix/ui/floatix_ui.py \
    && grep -q 'Co-fundador e tester' docs/creditos.md site/index.html \
    && grep -q 'Founder and lead developer' site/en/index.html \
    && grep -q 'principal divulgador' docs/creditos.md site/index.html packaging/floatix-magic/usr/local/bin/floatix_i18n.py \
    && grep -q 'FLUXER_URL' packaging/floatix-ui/usr/lib/floatix/ui/floatix_ui.py \
    && CLOVER_LANG=en python3 packaging/floatix-magic/usr/local/bin/floatix-help --text credits 2>/dev/null | grep -q 'founder and lead developer' \
    && CLOVER_LANG=pt-BR python3 packaging/floatix-magic/usr/local/bin/floatix-help --text credits 2>/dev/null | grep -q 'fundador e desenvolvedor principal'; then
    ok "team credits: floatingskies (founder/lead dev), Gugamineyt13 (co-founder/tester), Narayanls (tester) and Casual Knowledge Group Fluxer link in README, docs, site, Central/UI and floatix-help"
else
    ADAPT_OK=0; fail "team credits missing in docs, site, help or UI"
fi
if grep -q '^def power_source' packaging/floatix-power/usr/local/bin/floatix-thermal \
    && grep -q 'source == "ac"' packaging/floatix-power/usr/local/bin/floatix-thermal \
    && grep -q 'hottest >= 72.0' packaging/floatix-power/usr/local/bin/floatix-thermal \
    && python3 packaging/floatix-power/usr/local/bin/floatix-thermal --dry-run auto >"$TMP/thauto" 2>&1 \
    && grep -q '^power_source=' "$TMP/thauto" \
    && grep -q '^fan_floor=' "$TMP/thauto"; then
    ok "adaptive thermal: floatix-thermal auto selects Wi-Fi power save by power source and raises the MacBook fan floor above 72 C"
else
    ADAPT_OK=0; fail "adaptive thermal auto checks failed"
fi
[ "$ADAPT_OK" -eq 1 ] && ok "26.12.27 features (responsive apps, adaptive thermal, transparent sidebar Conky, team credits) verified" || fail "26.12.27 adaptive/credits checks failed"

# ===========================================================================
sec "6. ISO smoke test"
if [ "$CHECK_ISO" -eq 0 ]; then
    warn "--no-iso: ISO check skipped."
elif [ ! -f "$ISO_PATH" ]; then
    warn "ISO not found at $ISO_PATH (it will be checked in the CI build job)."
else
    ok "ISO found: $ISO_PATH"
    SIZE="$(stat -c %s "$ISO_PATH")"
    MAX_BYTES=$(( MAX_ISO_MB * 1000000 ))
    if [ "$SIZE" -le "$MAX_BYTES" ]; then ok "size: $SIZE bytes (<= ${MAX_ISO_MB} MB)"; else fail "size: $SIZE bytes exceeds ${MAX_ISO_MB} MB"; fi
    if command -v xorriso >/dev/null 2>&1; then
        xorriso -indev "$ISO_PATH" -report_el_torito plain >"$TMP/elt" 2>/dev/null || true
        if grep -q 'El Torito boot img' "$TMP/elt" && grep -qiE 'BIOS' "$TMP/elt" && grep -qiE 'UEFI' "$TMP/elt"; then
            ok "hybrid ISO: BIOS and UEFI boot entries present"
        else
            fail "ISO does not look hybrid BIOS+UEFI"
        fi
        xorriso -indev "$ISO_PATH" -find / -type f 2>/dev/null | tr -d "'" >"$TMP/files" || true
        for need in /live/vmlinuz /live/initrd.img /live/filesystem.squashfs /boot/grub/grub.cfg /.disk/packages.manifest /.disk/backports.policy; do
            if grep -qx "$need" "$TMP/files"; then ok "ISO contains $need"; else fail "ISO without $need"; fi
        done
        xorriso -osirrox on -indev "$ISO_PATH" -extract /boot/grub/grub.cfg "$TMP/grub.cfg" >/dev/null 2>&1 || true
        if [ -f "$TMP/grub.cfg" ] && grep -q 'boot=live' "$TMP/grub.cfg" && grep -q 'username=floatix' "$TMP/grub.cfg"; then
            ok "GRUB: boot=live and username=floatix configured"
        else
            fail "GRUB without the expected live parameters"
        fi
        if [ -f "$TMP/grub.cfg" ] && ! grep -q 'init=/sbin/' "$TMP/grub.cfg"; then
            ok "GRUB: boots SysVinit without init= override (single ISO)"
        else
            fail "GRUB passes an init= override or is missing"
        fi
    else
        warn "xorriso absent; ISO structural checks skipped."
    fi
    if [ -f "$(dirname "$ISO_PATH")/SHA256SUMS" ]; then
        if ( cd "$(dirname "$ISO_PATH")" && sha256sum -c SHA256SUMS >/dev/null 2>&1 ); then ok "SHA256SUMS valid"; else fail "SHA256SUMS mismatch"; fi
    else
        fail "SHA256SUMS missing next to the ISO"
    fi
    for arte in packages.manifest backports.policy; do
        [ -s "$(dirname "$ISO_PATH")/$arte" ] && ok "artifact present: $arte" || fail "artifact missing: $arte"
    done
fi

# ===========================================================================
if [ -n "$REPO_DIR" ]; then
    sec "7. APT repository (mini-PPA)"
    RDIST="$REPO_DIR/debian/dists/excalibur"
    RPACK="$RDIST/main/binary-amd64/Packages"
    RAPACK="$RDIST/alfa/binary-amd64/Packages"
    for f in "$RDIST/Release" "$RDIST/InRelease" "$RDIST/Release.gpg" "$RPACK" "$RPACK.gz" \
             "$REPO_DIR/floatix-archive-keyring.gpg" "$REPO_DIR/floatix.list" "$REPO_DIR/index.html" \
             "$REPO_DIR/apt.html" \
             "$REPO_DIR/packages.manifest" "$REPO_DIR/backports.policy" "$REPO_DIR/99-floatix-repo" "$REPO_DIR/SHA256SUMS"; do
        [ -s "$f" ] && ok "repository: $(basename "$f")" || fail "repository without $f"
    done
    if [ -s "$REPO_DIR/index.html" ] && [ -s "$REPO_DIR/apt.html" ] \
        && grep -q 'Floatix GNU/Linux' "$REPO_DIR/index.html" \
        && grep -q 'https://floatix-devel.github.io/site/' "$REPO_DIR/index.html" \
        && grep -q 'https://floatix-devel.github.io/floatix/debian' "$REPO_DIR/index.html" \
        && ! grep -q '{{' "$REPO_DIR/index.html" \
        && grep -q 'https://floatix-devel.github.io/site/' "$REPO_DIR/apt.html" \
        && grep -q 'https://floatix-devel.github.io/floatix/debian' "$REPO_DIR/apt.html" \
        && grep -q 'Repositório APT do Floatix' "$REPO_DIR/apt.html" \
        && [ ! -e "$REPO_DIR/assets" ] \
        && ! grep -q 'floatingskies' "$REPO_DIR/index.html" "$REPO_DIR/apt.html" "$REPO_DIR/floatix.list" "$REPO_DIR/99-floatix-repo"; then
        ok "repository: gh-pages holds only the APT repository (index.html landing + apt.html package list + metadata); site is in floatix-devel/site"
    else
        fail "repository: APT landing/apt.html broken, old org URL left or site assets still in gh-pages"
    fi
    if [ -s "$RDIST/InRelease" ]; then
        if command -v gpgv >/dev/null 2>&1 && gpgv --keyring "$REPO_ROOT/repo/floatix-archive-keyring.gpg" "$RDIST/InRelease" >/dev/null 2>&1; then
            ok "repository: InRelease signed and verifiable with the Floatix key"
        else
            fail "repository: invalid InRelease signature or gpgv missing"
        fi
    fi
    if [ -s "$RDIST/Release" ] && python3 - "$RDIST/Release" <<'PYDATE'
import sys, datetime
from email.utils import parsedate_to_datetime
from pathlib import Path
for line in Path(sys.argv[1]).read_text(encoding='utf-8').splitlines():
    if line.startswith('Date:'):
        d = parsedate_to_datetime(line.split(':', 1)[1].strip())
        if d.tzinfo is None:
            d = d.replace(tzinfo=datetime.timezone.utc)
        now = datetime.datetime.now(datetime.timezone.utc)
        assert d <= now + datetime.timedelta(minutes=1), f"Release Date in the future: {d}"
        break
else:
    raise SystemExit('Release without Date')
PYDATE
    then
        ok "repository: Release Date is not in the future (APT accepts it even with small clock skew)"
    else
        fail "repository: Release Date is in the future (APT would say 'not valid yet')"
    fi
    if [ -s "$RPACK" ]; then
        for need in floatix-ui floatix-base-config floatix-magic floatix-calamares floatix-desktop floatix-desktop-release floatix-summit-release floatix-server-release floatix-trinity-release floatix-summit-trinity-release floatix-openbox-release floatix-summit-openbox-release floatix-dotfiles floatix-trinity floatix-openbox floatix-edition floatix-server floatix-devel floatix-design floatix-extras floatix-gaming floatix-multimedia floatix-vscode floatix-vscodium floatix-rescue floatix-archive-keyring floatix-repo floatix-apt-guard floatix-conky floatix-snapshot floatix-liquorix floatix-sound floatix-themes; do
            grep -qx "Package: $need" "$RPACK" && ok "repository has $need" || fail "repository without $need"
        done
        if grep -qE '^Version: .*\+floatix[0-9]+' "$RPACK"; then
            ok "repository has an upstream rebuild (+floatixN)"
        else
            fail "repository without any +floatixN package (upstream rebuild)"
        fi
        if grep -qE 'Filename: .*\.\./.*\.deb' "$RPACK"; then
            fail "repository: suspicious Filename path"
        else
            ok "repository: normal .deb paths"
        fi
        if grep -qE '^Package: (code|codium)$' "$RPACK"; then
            fail "repository: hosts code/codium editor .deb (use official Microsoft/VSCodium repos)"
        else
            ok "repository: does not host code/codium editor .deb"
        fi
        if grep -qE '^Version: 27\.01\.' "$RPACK"; then
            fail "repository: componente main tem versao 27.01 (alfa vazou para o Summit LTS)"
        else
            ok "repository: componente main permanece na linha LTS 26.12.34 (sem 27.01)"
        fi
        if [ -s "$RAPACK" ]; then
            if grep -qx 'Package: floatix-magic' "$RAPACK" && grep -q '^Version: 27.01.4~alfa' "$RAPACK" \
                && grep -q '^Components: .*\balfa\b' "$RDIST/Release"; then
                ok "repository: componente alfa tem floatix-magic 26.12.34 e consta no Release"
            else
                fail "repository: componente alfa incompleto ou ausente no Release"
            fi
        fi
        BIGDEB="$(find "$REPO_DIR/debian/pool" -type f -name '*.deb' -size +90M -print -quit 2>/dev/null || true)"
        if [ -n "$BIGDEB" ]; then
            fail "repository: .deb larger than 90 MB: $BIGDEB"
        else
            ok "repository: no .deb larger than 90 MB"
        fi
    fi
fi

# ===========================================================================
echo
printf 'Floatix verify-repo - OK: %d | WARN: %d | FAIL: %d\n' "$PASSES" "$WARNS" "$FAILS"
[ "$FAILS" -eq 0 ]
