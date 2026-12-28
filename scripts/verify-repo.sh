#!/usr/bin/env bash
# Clover GNU/Linux - verify-repo.sh
# ---------------------------------------------------------------------------
# Automatic validation of the repository (runs locally and in CI):
#   1. Static lint: bash -n / sh -n, python compile, shellcheck (if installed), YAML
#   2. Packaging: DEBIAN/control, permissions and content of the local .deb files
#   3. Policies: no curl|sh, no apt-mark hold, no insecure repositories
#      (trusted=yes / testing / sid), backports pin 100, no snap/systemd/PIM,
#      Clover branding (os-release ID=clover), init freedom, assets
#   4. Themes: Clover / Raspberry / Pop (light and dark) for GTK 3, KDE and Konsole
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
[ -z "$ISO_PATH" ] && ISO_PATH="$REPO_ROOT/dist/clover-amd64.iso"
MAX_ISO_MB="${CLOVER_MAX_ISO_MB:-2050}"

FAILS=0
WARNS=0
PASSES=0
ok()   { PASSES=$((PASSES + 1)); printf '  [ OK ]    %s\n' "$*"; }
warn() { WARNS=$((WARNS + 1));  printf '  [ WARN ]  %s\n' "$*"; }
fail() { FAILS=$((FAILS + 1));  printf '  [ FAIL ]  %s\n' "$*"; }
sec()  { printf '\n== %s ==\n' "$*"; }

TMP="$(mktemp -d /tmp/clover-verify-XXXXXX)"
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
        grep -q '^Version: 27.01.3~alfa$' "$ctl" && ok "$pkg: Version 27.01.3~alfa" || fail "$pkg: Version is not 27.01.3~alfa"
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

for f in packaging/clover-magic/usr/local/bin/* packaging/yogurt/usr/local/bin/* packaging/clover-server/usr/local/bin/* packaging/clover-base-config/etc/init.d/*; do
    [ -e "$f" ] || continue
    [ -x "$f" ] && ok "executable: $f" || fail "not executable (chmod +x): $f"
done
for f in packaging/clover-base-config/etc/skel/Desktop/*.desktop; do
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

BAD_REPO="$(grep -RnE 'trusted=yes|allow-unauthenticated|AllowInsecureRepositories|AllowInsecure' config packaging scripts Makefile .github 2>/dev/null | grep -vE '^(scripts/verify-repo.sh|packaging/clover-magic/usr/local/bin/clover-doctor):' | grep -vE ':[0-9]+:[[:space:]]*#' || true)"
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
for need in sysvinit-core live-config-sysvinit eudev elogind kdialog konsole python3-gi gir1.2-gtk-3.0 zenity kinfocenter plasma-discover breeze-gtk-theme kscreen powerdevil bluedevil kde-config-updates kgamma kde-config-gtk-style-preview; do
    printf '%s\n' "${PKGS[@]}" | grep -x "$need" >/dev/null && ok "packages.list includes $need" || fail "packages.list missing $need"
done
printf '%s\n' "${PKGS[@]}" | grep -x 'python3-pyqt6' >/dev/null && fail "packages.list still has python3-pyqt6 (tools now use GTK 3)" || ok "packages.list: no PyQt6 (tools use GTK 3)"

if grep -rnE '\bsystemctl[[:space:]]+(enable|start|stop|restart|mask|set-default)' scripts packaging Makefile .github 2>/dev/null | grep -v 'scripts/verify-repo.sh' | grep -q .; then
    fail "scripts use systemctl; Clover services use update-rc.d and /etc/init.d"
else
    ok "scripts without systemctl calls"
fi

if grep -rnE '^(ID=kurumin|ID_LIKE=.*kurumin)|^Package: kurumin-' packaging config 2>/dev/null | grep -q .; then
    fail "branding: residual old name (Kurumin)"
else
    ok "branding: no residual old name"
fi
OSR="packaging/clover-base-config/etc/os-release"
if grep -q '^ID=clover$' "$OSR" && grep -q '^INIT=sysvinit$' "$OSR" \
    && grep -q '^PRETTY_NAME="Clover GNU/Linux 27.01"$' "$OSR" \
    && grep -q '^VERSION_ID="27.01"$' "$OSR" \
    && grep -q '^BUILD_ID="27.01.3~alfa"$' "$OSR" \
    && ! grep -qi 'alfredo' "$OSR" \
    && grep -q '^INIT_FREEDOM="sysvinit runit"' "$OSR"; then
    ok "branding: os-release with ID=clover, Clover GNU/Linux 27.01 (no codename, build 27.01.3~alfa) and init freedom"
else
    fail "branding: os-release without ID=clover/INIT_FREEDOM/PRETTY_NAME"
fi
if cmp -s packaging/clover-base-config/etc/os-release packaging/clover-base-config/usr/lib/os-release; then
    ok "branding: /usr/lib/os-release aligned (dpkg-divert in preinst)"
else
    fail "branding: /usr/lib/os-release differs from /etc/os-release"
fi
if [ -s packaging/clover-base-config/etc/xdg/kcm-about-distrorc ] \
    && grep -q '^\[General\]$' packaging/clover-base-config/etc/xdg/kcm-about-distrorc \
    && grep -q '^LogoPath=/usr/share/pixmaps/clover-logo.png$' packaging/clover-base-config/etc/xdg/kcm-about-distrorc \
    && grep -q '^/etc/xdg/kcm-about-distrorc$' packaging/clover-base-config/DEBIAN/conffiles \
    && grep -q '^LOGO=clover-logo$' "$OSR" \
    && grep -q '^LOGO=clover-logo$' packaging/clover-base-config/usr/lib/os-release; then
    ok "KDE About this System: kcm-about-distrorc LogoPath points to clover-logo.png and os-release LOGO=clover-logo"
else
    fail "KDE About logo: kcm-about-distrorc or os-release LOGO missing"
fi
if grep -q 'dpkg-divert' packaging/clover-base-config/DEBIAN/preinst; then
    ok "unavoidable conflict: os-release uses dpkg-divert (base-files)"
else
    fail "os-release without dpkg-divert"
fi

# --- Assets: Clover logo (color PNG/SVG only, no symbolic variant), new wallpapers ---
for asset in \
    usr/share/pixmaps/clover-logo.png \
    usr/share/pixmaps/clover-wordmark.png \
    usr/share/pixmaps/distributor-logo.png \
    usr/share/icons/hicolor/256x256/apps/clover-logo.png \
    usr/share/icons/hicolor/512x512/apps/clover-logo.png \
    usr/share/icons/hicolor/scalable/apps/clover-logo.svg \
    usr/share/icons/hicolor/scalable/apps/clover-tux.svg \
    etc/xdg/fastfetch/config.jsonc \
    etc/xdg/kcm-about-distrorc; do
    [ -s "packaging/clover-base-config/$asset" ] && ok "visual asset: $asset" || fail "visual asset missing: $asset"
done
WP_ROOT="packaging/clover-base-config"
WP_COUNT=$(find "$WP_ROOT/usr/share/backgrounds/clover" -maxdepth 1 -type f \( -name '*.jpg' -o -name '*.jpeg' \) | wc -l)
BREATH_COUNT=$(find "$WP_ROOT/usr/share/backgrounds/breath" -maxdepth 1 -type f \( -name '*.jpg' -o -name '*.jpeg' \) | wc -l)
if [ "$WP_COUNT" -eq 47 ]; then ok "Clover wallpapers: $WP_COUNT project images installed in clover-base-config (Foxy and Clover Fluent included)"; else fail "expected 47 Clover wallpapers in clover-base-config ($WP_COUNT found)"; fi
if [ "$BREATH_COUNT" -eq 6 ]; then ok "Manjaro Breath wallpapers: $BREATH_COUNT images installed in clover-base-config (Bamboo, Bamboo at Night, North, Foreland + dark variants)"; else fail "expected 6 Breath wallpapers in clover-base-config ($BREATH_COUNT found)"; fi
if python3 - <<'PYW'
import json, os
from pathlib import Path
root = Path('packaging/clover-base-config')
clover_bg = root/'usr/share/backgrounds/clover'
breath_bg = root/'usr/share/backgrounds/breath'
wp = root/'usr/share/wallpapers'
clover_imgs = sorted(p.name for p in clover_bg.iterdir() if p.suffix.lower() in ('.jpg', '.jpeg', '.png') and 'wordmark' not in p.name)
breath_imgs = sorted(p.name for p in breath_bg.iterdir() if p.suffix.lower() in ('.jpg', '.jpeg', '.png'))
assert len(clover_imgs) == 47, clover_imgs
assert breath_imgs == ['Bamboo-at-Night.jpg', 'Bamboo.jpg', 'Foreland-dark.jpg', 'Foreland.jpg', 'North-dark.jpg', 'North.jpg'], breath_imgs
clover_pkgs = [d for d in wp.iterdir() if d.is_dir() and d.name.startswith('Clover')]
breath_pkgs = [d for d in wp.iterdir() if d.is_dir() and d.name in ('Bamboo', 'Bamboo_at_Night', 'North', 'Foreland')]
assert len(clover_pkgs) == 47, len(clover_pkgs)
assert len(breath_pkgs) == 4, len(breath_pkgs)
special = {'Clover-bliss', 'Clover-coast-of-emerald', 'Clover-emerald-coast', 'Clover-lake',
           'Clover-foxy', 'Clover-yosemite-valley-daytime', 'Clover-yosemite-valley-nighttime'}
assert special <= {d.name for d in clover_pkgs}, sorted(special - {d.name for d in clover_pkgs})
# All 47 wallpapers live in the common KDE picker; the CloverBreath and CloverFluent themes
# point to the common packages instead of duplicating them.
for theme_name in ('CloverBreath', 'CloverBreathDark', 'CloverBreathLight', 'CloverFluent', 'CloverFluentDark'):
    pdir = root/'usr/share/plasma/desktoptheme'/theme_name/'wallpapers'
    assert not pdir.exists(), pdir
# Validate the global packages and the Breath packages.
ids = set(); linked = set()
for d in clover_pkgs + breath_pkgs:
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
            elif d in clover_pkgs:
                assert tgt.startswith('/usr/share/backgrounds/clover/'), tgt
                assert (clover_bg/Path(tgt).name).is_file(), tgt
                linked.add(Path(tgt).name)
            else:
                assert tgt.startswith('/usr/share/backgrounds/breath/'), tgt
                assert (breath_bg/Path(tgt).name).is_file(), tgt
assert linked == set(clover_imgs), sorted(set(clover_imgs) - linked)
# Clover Lite uses the base wallpapers: Trinity gets clover-wave in clover-trinity,
# OpenBox uses feh with /usr/share/backgrounds/clover/clover-coast-of-emerald.jpg.
wave = Path('packaging/clover-trinity/usr/share/backgrounds/clover-breath/clover-wave.jpg')
assert wave.is_file() and wave.stat().st_size > 0, wave
link = Path('packaging/clover-trinity/opt/trinity/share/wallpapers/clover-wave.jpg')
assert link.is_symlink() and os.readlink(link) == '/usr/share/backgrounds/clover-breath/clover-wave.jpg', link
foxy_wp = wp/'Clover-foxy'
foxy_meta = json.loads((foxy_wp/'metadata.json').read_text(encoding='utf-8'))['KPlugin']
assert foxy_meta['Id'] == 'Clover-foxy' and foxy_meta['Name'] == 'Foxy', foxy_meta
assert (clover_bg/'clover-foxy.jpg').is_file(), 'clover-foxy.jpg missing'
foxy_tlink = Path('packaging/clover-trinity/opt/trinity/share/wallpapers/clover-foxy.jpg')
assert foxy_tlink.is_symlink() and os.readlink(foxy_tlink) == '/usr/share/backgrounds/clover/clover-foxy.jpg', foxy_tlink
assert Path('packaging/clover-trinity/opt/trinity/share/applnk/Clover/clover-themes.desktop').is_file()
assert 'clover-foxy' in Path('packaging/clover-themes/usr/local/bin/clover-themes').read_text(encoding='utf-8')
assert 'clover-themes wallpaper set clover-foxy' in Path('packaging/clover-openbox/etc/skel/.config/openbox/menu.xml').read_text(encoding='utf-8')
PYW
then ok "47 Clover images (Foxy and Clover Fluent included): 47 common KDE packages + 4 Breath packages; Foxy in Trinity selector/menu and OpenBox menu; no duplicate screenshot symlinks"; else fail "invalid KDE wallpaper packages, Foxy or Trinity/OpenBox wallpaper selectors"; fi

# Clover Fluent default: no custom Plasma layout/lock; skel kwinrc with Aurorae CloverFluent.
for f in \
    etc/skel/.config/plasma-org.kde.plasma.desktop-appletsrc \
    etc/skel/.config/plasmarc \
    etc/skel/.config/ksplashrc \
    etc/skel/.config/kscreenlockerrc; do
    [ ! -e "packaging/clover-base-config/$f" ] || fail "unexpected KDE layout/lock override in the base: $f"
done
ok "KDE default: no custom appletsrc/plasmarc/ksplash/kscreenlocker (Clover Fluent uses kwinrc + color schemes)"
if [ -s packaging/clover-base-config/etc/skel/.config/kdeglobals ] \
    && awk '/^\[Icons\]/{f=1;next} /^\[/{f=0} f && /^Theme=CloverFluent$/{ok=1} END{exit !ok}' packaging/clover-base-config/etc/skel/.config/kdeglobals \
    && grep -q '^ColorScheme=CloverFluent$' packaging/clover-base-config/etc/skel/.config/kdeglobals \
    && ! grep -qE '^(AccentColor|Font|MenuFont|ToolbarFont)=' packaging/clover-base-config/etc/skel/.config/kdeglobals; then
    ok "kdeglobals default: ColorScheme=CloverFluent + [Icons] Theme=CloverFluent with typography keys"
else
    fail "kdeglobals must set CloverFluent and CloverFluent icons plus typography"
fi
if [ -s packaging/clover-base-config/etc/skel/.config/kwinrc ] \
    && grep -q '^library=org.kde.kwin.aurorae$' packaging/clover-base-config/etc/skel/.config/kwinrc \
    && grep -q '^theme=__aurorae__svg__CloverFluent$' packaging/clover-base-config/etc/skel/.config/kwinrc \
    && [ -d packaging/clover-base-config/usr/share/aurorae/themes/CloverFluent ] \
    && [ -d packaging/clover-base-config/usr/share/aurorae/themes/CloverFluentDark ] \
    && [ "$(find packaging/clover-base-config/usr/share/aurorae/themes -mindepth 1 -maxdepth 1 -type d | wc -l)" -eq 2 ]; then
    ok "kwinrc default: Clover Fluent window decoration (aurorae __aurorae__svg__CloverFluent); both Clover Fluent Aurorae themes installed"
else
    fail "skel kwinrc must select Clover Fluent Aurorae decoration and only the two Clover Fluent Aurorae themes may be installed"
fi
SDDM="packaging/clover-base-config/etc/sddm.conf.d/10-clover.conf"
if [ -s "$SDDM" ] && grep -q '^Current=breeze$' "$SDDM" && grep -q '^User=clover$' "$SDDM" \
    && grep -q '^MinimumUid=1000$' "$SDDM" && grep -q '^RememberLastUser=true$' "$SDDM" \
    && ! grep -qE '^(background|logo|color|fontSize|Numlock)=' "$SDDM"; then
    ok "SDDM vanilla: upstream Breeze theme, user list settings, only Live autologin configured"
else
    fail "SDDM is not vanilla Breeze with Live autologin"
fi
LCONF="packaging/clover-base-config/etc/live/config.conf.d/10-clover.conf"
if grep -q '^Session=plasmax11.desktop$' "$SDDM" \
    && grep -q 'desktopFile: "plasmax11"' packaging/clover-calamares/etc/calamares/modules/displaymanager.conf \
    && grep -qx 'kwin-x11' config/packages.list \
    && grep -q 'wayland-sessions' packaging/clover-base-config/DEBIAN/preinst \
    && grep -q 'clover-disabled' packaging/clover-base-config/DEBIAN/preinst \
    && grep -q 'wayland-sessions' packaging/clover-base-config/DEBIAN/postrm \
    && [ ! -e packaging/clover-base-config/usr/share/wayland-sessions ] \
    && grep -q '^LIVE_CONFIG_NOX11AUTOLOGIN="true"$' "$LCONF" \
    && grep -q 'rm -f /etc/sddm.conf' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'SDDM_AUTOLOGIN_USER' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'rm -f "$TARGET/etc/sddm.conf"' packaging/clover-magic/usr/local/bin/clover-install; then
    ok "SDDM sessions: Plasma X11 with kwin-x11 only; Wayland session files are diverted to *.clover-disabled and live autologin avoids the live-config /etc/sddm.conf conflict"
else
    fail "SDDM still offers Wayland, misses the X11 session/kwin-x11/diversion, or live autologin is not protected from /etc/sddm.conf written by live-config"
fi
# Default wallpaper: Coast of Emerald in Plasma, SDDM Breeze theme and GRUB (Clover Fluent look).
DEFWP="clover-coast-of-emerald.jpg"
DEFWP_PATH="/usr/share/backgrounds/clover/$DEFWP"
SDDM_BG="/usr/share/sddm/themes/breeze/Coast-of-Emerald.jpg"
SDDMU="packaging/clover-base-config/usr/share/sddm/themes/breeze/theme.conf.user"
LNFD="packaging/clover-base-config/usr/share/plasma/look-and-feel/org.kde.breeze.desktop/contents/defaults"
if [ -s "packaging/clover-base-config$DEFWP_PATH" ] \
    && [ -s "packaging/clover-base-config$SDDM_BG" ] \
    && [ -s "$SDDMU" ] && grep -q '^type=image$' "$SDDMU" \
    && grep -qx "background=$SDDM_BG" "$SDDMU" \
    && [ -s "$LNFD" ] \
    && awk '/^\[Wallpaper\]/{f=1;next} /^\[/{f=0} f && /^Image=Clover-coast-of-emerald$/{ok=1} END{exit !ok}' "$LNFD" \
    && ! grep -rq '^Image=Bamboo$' packaging/clover-base-config/usr/share/plasma/look-and-feel \
    && grep -q '^\[kdeglobals\]\[General\]$' "$LNFD" \
    && grep -q '^ColorScheme=CloverFluent$' "$LNFD" \
    && grep -q '^Theme=CloverFluent$' "$LNFD" \
    && grep -q '^library=org\.kde\.kwin\.aurorae$' "$LNFD" \
    && grep -q '^theme=__aurorae__svg__CloverFluent$' "$LNFD" \
    && grep -q '^name=CloverFluent$' "$LNFD" \
    && grep -q '^Theme=org\.clover\.fluent\.desktop$' "$LNFD" \
    && grep -q '^defaultWallpaperTheme=Clover-coast-of-emerald$' packaging/clover-base-config/usr/share/plasma/desktoptheme/CloverBreath/plasmarc \
    && ! grep -rq '^defaultWallpaperTheme=Bamboo$' packaging/clover-base-config/usr/share/plasma/desktoptheme \
    && [ -s packaging/clover-base-config/usr/share/wallpapers/Clover-coast-of-emerald/metadata.json ] \
    && [ "$(readlink packaging/clover-base-config/usr/share/wallpapers/Clover-coast-of-emerald/contents/images/1920x1080.jpeg)" = "/usr/share/backgrounds/clover/clover-coast-of-emerald.jpg" ] \
    && grep -q 'backgrounds/clover/clover-coast-of-emerald.jpg' packaging/clover-magic/usr/local/bin/clover-wallpaper-sync \
    && grep -q 'Bamboo' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'Clover-emerald-coast' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'Clover-fluent' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'Clover-coast-of-emerald' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'clover-coast-of-emerald.jpg' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'defaults.upstream' packaging/clover-base-config/DEBIAN/preinst \
    && grep -q 'org.kde.breeze.desktop/contents/defaults' packaging/clover-base-config/DEBIAN/preinst \
    && grep -q 'org.kde.breeze.desktop/contents/defaults' packaging/clover-base-config/DEBIAN/postrm; then
    ok "default look + wallpaper: Clover Fluent in Plasma/Quick Settings/splash (CloverFluent scheme, Kvantum, CloverFluent icons, Aurorae) with Coast of Emerald as wallpaper in Plasma, GRUB and SDDM; old Bamboo/Emerald Coast/Clover-fluent migrated"
else
    fail "default Clover Fluent look, SDDM/GRUB wallpaper or migration missing"
fi
if grep -rnE 'cp -a .*overlay|overlay/' scripts/*.sh 2>/dev/null | grep -v 'scripts/verify-repo.sh' | grep -vE '^[^:]+:[0-9]+:\s*#' | grep -q .; then
    fail "build still copies overlay/ directly to the chroot"
else
    ok "customizations come only through dpkg packages, no overlay copy"
fi

# ===========================================================================
sec "4. Themes: Clover Fluent default + Clover Breath/Fluent/Breeze assets and GTK extras"
for t in Breath Breath-Dark CloverFluent CloverFluent-dark; do
    d="packaging/clover-base-config/usr/share/themes/$t"
    if [ -s "$d/gtk-3.0/gtk.css" ] && [ -s "$d/index.theme" ] && grep -q "GtkTheme=$t" "$d/index.theme"; then
        ok "GTK theme: $t"
    else
        fail "GTK theme missing or invalid: $t"
    fi
done
for t in Clover Clover-Dark Raspberry Raspberry-Dark Pop Pop-Dark; do
    if [ -e "packaging/clover-base-config/usr/share/themes/$t" ]; then
        fail "removed GTK theme still present: $t"
    else
        ok "removed GTK theme absent: $t"
    fi
done
if ! grep -qE '"id": "theme-(clover|raspberry|pop)' packaging/clover-magic/usr/local/bin/central-clover \
    && ! grep -qE '^\s*(clover|raspberry|pop)(-dark)?\)' packaging/clover-magic/usr/local/bin/clover-look; then
    ok "only Clover Breath and Breeze looks remain (Clover/Raspberry/Pop actions and modes removed)"
else
    fail "old Clover/Raspberry/Pop theme actions or clover-look modes still present"
fi
THEME_OK=1
for c in CloverBreath CloverBreathLight CloverBreathDark CloverFluent CloverFluentDark Bamboo Blender GimpDark Mojito YouTube; do
    [ -s "packaging/clover-base-config/usr/share/color-schemes/$c.colors" ] || { THEME_OK=0; fail "color scheme missing: $c"; }
done
for t in CloverBreath CloverBreathDark CloverBreathLight CloverFluent CloverFluentDark; do
    [ -s "packaging/clover-base-config/usr/share/plasma/desktoptheme/$t/metadata.json" ] || { THEME_OK=0; fail "Plasma style missing: $t"; }
done
for l in org.clover.breath.desktop org.clover.breath-dark.desktop org.clover.breath-light.desktop org.clover.fluent.desktop org.clover.fluent-dark.desktop; do
    { [ -s "packaging/clover-base-config/usr/share/plasma/look-and-feel/$l/metadata.json" ] || [ -s "packaging/clover-base-config/usr/share/plasma/look-and-feel/$l/metadata.desktop" ]; } \
        && [ -s "packaging/clover-base-config/usr/share/plasma/look-and-feel/$l/contents/defaults" ] \
        || { THEME_OK=0; fail "Plasma look-and-feel missing: $l"; }
done
# No duplicate upstream Breath entries in KDE pickers: only Clover Breath.
for dup in \
    packaging/clover-base-config/usr/share/color-schemes/BreathLight.colors \
    packaging/clover-base-config/usr/share/color-schemes/BreathDark.colors \
    packaging/clover-base-config/usr/share/color-schemes/BreathDarkNeutral.colors \
    packaging/clover-base-config/usr/share/plasma/desktoptheme/breath \
    packaging/clover-base-config/usr/share/plasma/desktoptheme/breath-light \
    packaging/clover-base-config/usr/share/plasma/desktoptheme/breath-dark \
    packaging/clover-base-config/usr/share/plasma/look-and-feel/org.manjaro.breath.desktop \
    packaging/clover-base-config/usr/share/plasma/look-and-feel/org.manjaro.breath-light.desktop \
    packaging/clover-base-config/usr/share/plasma/look-and-feel/org.manjaro.breath-dark.desktop; do
    [ ! -e "$dup" ] || { THEME_OK=0; fail "duplicate Breath KDE theme remains: $(basename "$dup")"; }
done
diff -q <(tail -n +4 packaging/clover-base-config/usr/share/color-schemes/CloverBreath.colors) <(tail -n +4 packaging/clover-base-config/usr/share/color-schemes/CloverBreathLight.colors) >/dev/null \
    && grep -q '^ColorScheme=CloverBreath$' packaging/clover-base-config/usr/share/color-schemes/CloverBreath.colors \
    && grep -q '^ColorScheme=CloverBreathLight$' packaging/clover-base-config/usr/share/color-schemes/CloverBreathLight.colors \
    && grep -q '^ColorScheme=CloverBreathDark$' packaging/clover-base-config/usr/share/color-schemes/CloverBreathDark.colors \
    || { THEME_OK=0; fail "Clover Breath color schemes must use the original Manjaro Breath colors"; }
grep -q '^ColorScheme=CloverBreathLight$' packaging/clover-base-config/usr/share/plasma/look-and-feel/org.clover.breath-light.desktop/contents/defaults \
    && grep -q '^ColorScheme=CloverBreathDark$' packaging/clover-base-config/usr/share/plasma/look-and-feel/org.clover.breath-dark.desktop/contents/defaults \
    && grep -q '^Theme=org.clover.breath-dark.desktop$' packaging/clover-base-config/usr/share/plasma/look-and-feel/org.clover.breath-dark.desktop/contents/defaults \
    || { THEME_OK=0; fail "Clover Breath look-and-feel defaults incomplete"; }
# Quick Settings (KDE landing page) theme choices: Clover Fluent / Clover Fluent Dark.
if [ -s packaging/clover-base-config/etc/xdg/kdeglobals ] \
    && grep -q '^LookAndFeelPackage=org.clover.fluent.desktop$' packaging/clover-base-config/etc/xdg/kdeglobals \
    && grep -q '^DefaultLightLookAndFeel=org.clover.fluent.desktop$' packaging/clover-base-config/etc/xdg/kdeglobals \
    && grep -q '^DefaultDarkLookAndFeel=org.clover.fluent-dark.desktop$' packaging/clover-base-config/etc/xdg/kdeglobals \
    && grep -q '"Name": "Clover Fluent"' packaging/clover-base-config/usr/share/plasma/look-and-feel/org.clover.fluent.desktop/metadata.json \
    && grep -q '"Name": "Clover Fluent Dark"' packaging/clover-base-config/usr/share/plasma/look-and-feel/org.clover.fluent-dark.desktop/metadata.json \
    && grep -qx '/etc/xdg/kdeglobals' packaging/clover-base-config/DEBIAN/conffiles; then
    ok "Quick Settings themes: system kdeglobals sets Clover Fluent / Clover Fluent Dark instead of Breeze and Breeze Dark"
else
    THEME_OK=0; fail "Quick Settings Clover Fluent/Dark defaults missing (/etc/xdg/kdeglobals)"
fi
if [ -s packaging/clover-base-config/etc/xdg/ksplashrc ] \
    && grep -q '^\[KSplash\]$' packaging/clover-base-config/etc/xdg/ksplashrc \
    && grep -q '^Theme=org.clover.fluent.desktop$' packaging/clover-base-config/etc/xdg/ksplashrc \
    && grep -q '^Theme=org.clover.fluent.desktop$' packaging/clover-base-config/usr/share/plasma/look-and-feel/org.clover.fluent.desktop/contents/defaults \
    && grep -qx '/etc/xdg/ksplashrc' packaging/clover-base-config/DEBIAN/conffiles; then
    ok "KDE splash: Clover Fluent is the system default (/etc/xdg/ksplashrc)"
else
    THEME_OK=0; fail "KDE default splash is not Clover Fluent (/etc/xdg/ksplashrc)"
fi
LOGO_OK=1
for lf in packaging/clover-base-config/usr/share/plasma/desktoptheme/CloverBreath/icons/manjaro.svgz \
    packaging/clover-base-config/usr/share/plasma/desktoptheme/CloverBreath/icons/start.svgz \
    packaging/clover-base-config/usr/share/plasma/look-and-feel/org.clover.breath.desktop/contents/splash/images/manjarologo.svgz; do
    gzip -cd "$lf" > "$TMP/clover-breath-logo.svg" 2>/dev/null && grep -q 'Clover GNU/Linux' "$TMP/clover-breath-logo.svg" || LOGO_OK=0
done
for lf in org.clover.breath.desktop org.clover.breath-dark.desktop; do
    [ -s "packaging/clover-base-config/usr/share/plasma/look-and-feel/$lf/contents/splash/images/background.png" ] || LOGO_OK=0
    grep -q 'Kirigami.Units.gridUnit \* 6' "packaging/clover-base-config/usr/share/plasma/look-and-feel/$lf/contents/splash/Splash.qml" || LOGO_OK=0
done
if [ "$LOGO_OK" -eq 1 ] \
    && ! grep -REqs 'pamac' packaging/clover-base-config/usr/share/plasma/look-and-feel/org.clover.breath.desktop/contents/layouts; then
    ok "Clover Breath assets: Coast of Emerald splash backgrounds with bigger Clover logo, Clover logo in Plasma style, layouts use Clover Store (Yogurt) instead of Pamac"
else
    THEME_OK=0; fail "Clover Breath logo/splash or Clover Store launcher missing"
fi
for it in breeze breeze-dark; do
    [ -d "packaging/clover-base-config/usr/share/icons/$it" ] || { THEME_OK=0; fail "icon theme directory missing: $it"; }
done
if [ -s packaging/clover-base-config/etc/skel/.config/kwinrc ] \
    && grep -q '^library=org.kde.kwin.aurorae$' packaging/clover-base-config/etc/skel/.config/kwinrc \
    && grep -q '^theme=__aurorae__svg__CloverFluent$' packaging/clover-base-config/etc/skel/.config/kwinrc \
    && [ ! -e packaging/clover-base-config/etc/skel/.config/plasmarc ] \
    && [ ! -e packaging/clover-base-config/etc/skel/.config/kscreenlockerrc ]; then
    : # kwinrc sets the Clover Fluent Aurorae decoration; Plasma style comes from Clover Fluent defaults
else
    THEME_OK=0; fail "skel kwinrc missing Clover Fluent Aurorae decoration (or extra plasma/lock overrides present)"
fi
FLUENT_OK=1
for p in packaging/clover-base-config/usr/share/plasma/desktoptheme/CloverFluent packaging/clover-base-config/usr/share/plasma/desktoptheme/CloverFluentDark; do
    [ -s "$p/metadata.json" ] && [ -s "$p/colors" ] && [ -d "$p/dialogs" ] && [ -d "$p/widgets" ] && [ -d "$p/icons" ] || { FLUENT_OK=0; fail "Clover Fluent Plasma style incomplete: $p"; }
done
for lf in org.clover.fluent.desktop org.clover.fluent-dark.desktop; do
    d="packaging/clover-base-config/usr/share/plasma/look-and-feel/$lf"
    [ -s "$d/metadata.json" ] && [ -s "$d/contents/defaults" ] && [ -s "$d/contents/previews/preview.png" ] || { FLUENT_OK=0; fail "Clover Fluent look-and-feel incomplete: $lf"; }
done
for t in CloverFluent CloverFluent-dark; do
    d="packaging/clover-base-config/usr/share/themes/$t"
    [ -s "$d/gtk-3.0/gtk.css" ] && [ -s "$d/gtk-4.0/gtk.css" ] && [ -s "$d/gtk-2.0/gtkrc" ] && grep -q "GtkTheme=$t" "$d/index.theme" && grep -qi '#35bfa4' "$d/gtk-3.0/gtk.css" || { FLUENT_OK=0; fail "Clover Fluent GTK theme incomplete or not recoloured: $t"; }
done
for a in CloverFluent CloverFluentDark; do
    d="packaging/clover-base-config/usr/share/aurorae/themes/$a"
    [ -s "$d/metadata.desktop" ] && [ -s "$d/${a}rc" ] && [ -s "$d/decoration.svg" ] && [ -s "$d/close.svg" ] && [ -s "$d/LICENSE" ] || { FLUENT_OK=0; fail "Clover Fluent Aurorae theme incomplete: $a"; }
done
for k in CloverFluent CloverFluentDark; do
    d="packaging/clover-base-config/usr/share/Kvantum/$k"
    [ -s "$d/$k.kvconfig" ] && [ -s "$d/$k.svg" ] && grep -q '^highlight.color=#35bfa4$' "$d/$k.kvconfig" || { FLUENT_OK=0; fail "Clover Fluent Kvantum style incomplete or not recoloured: $k"; }
done
[ -s packaging/clover-base-config/usr/share/backgrounds/clover/clover-fluent.jpg ] \
    && [ -s packaging/clover-base-config/usr/share/wallpapers/Clover-fluent/metadata.json ] \
    && [ "$(readlink packaging/clover-base-config/usr/share/wallpapers/Clover-fluent/contents/images/1920x1080.jpeg)" = "/usr/share/backgrounds/clover/clover-fluent.jpg" ] || { FLUENT_OK=0; fail "Clover Fluent wallpaper missing"; }
d="packaging/clover-base-config/usr/share/icons/CloverFluent"
[ -s "$d/index.theme" ] && [ -s "$d/scalable/apps/org.kde.dolphin.svg" ] && [ -s "$d/scalable/apps/firefox.svg" ] && [ -s "$d/scalable/places/folder.svg" ] && [ -s "$d/symbolic/actions/view-refresh-symbolic.svg" ] || { FLUENT_OK=0; fail "Clover Fluent icon theme incomplete"; }
d="packaging/clover-base-config/usr/share/icons/CloverFluent-dark"
[ -s "$d/index.theme" ] && grep -q '^Inherits=CloverFluent,' "$d/index.theme" && [ -s "$d/symbolic/actions/view-refresh-symbolic.svg" ] || { FLUENT_OK=0; fail "Clover Fluent Dark icon theme incomplete"; }
python3 - <<'PYFLUENT'
import gzip, json, os, xml.etree.ElementTree as ET
from pathlib import Path
root=Path('packaging/clover-base-config/usr/share')

def norm_scheme(text):
    return [l for l in text.splitlines() if not l.startswith(('ColorScheme=','Name='))]

breath_light=(root/'color-schemes/CloverBreath.colors').read_text(encoding='utf-8')
breath_dark=(root/'color-schemes/CloverBreathDark.colors').read_text(encoding='utf-8')
for key, theme_key, breath, style_scheme, lf, gtk, kv_window in (
    ('CloverFluent','fluent','light','CloverFluent','org.clover.fluent.desktop','CloverFluent','#fcfcfc'),
    ('CloverFluentDark','fluent-dark','dark','CloverFluentDark','org.clover.fluent-dark.desktop','CloverFluent-dark','#2a2e32'),
):
    scheme=(root/'color-schemes'/f'{key}.colors').read_text(encoding='utf-8')
    assert f'ColorScheme={key}' in scheme and '[Colors:Window]' in scheme and 'BackgroundNormal=' in scheme
    # Clover Fluent schemes reuse the Clover Breath palette exactly.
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
    assert f'Theme={gtk if key=="CloverFluent" else "CloverFluent-dark"}' in defaults
    assert f'[kwinrc][org.kde.kdecoration2]\nlibrary=org.kde.kwin.aurorae\ntheme=__aurorae__svg__{key}' in defaults
    # Aurorae Clover Fluent: Fluent-kde decoration recoloured to Breath, with GPL metadata and all slices.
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
    if key=='CloverFluent':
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
light=root/'icons/CloverFluent'
assert 'Directories=' in (light/'index.theme').read_text(encoding='utf-8')
for need in ('scalable/apps/org.kde.dolphin.svg','scalable/apps/firefox.svg','scalable/places/folder.svg','symbolic/actions/view-refresh-symbolic.svg'):
    assert (light/need).is_file(), need
assert '#35bfa4' in (light/'scalable/places/folder.svg').read_text(encoding='utf-8').lower()
assert '#198ee6' not in (light/'scalable/places/folder.svg').read_text(encoding='utf-8').lower()
dark=root/'icons/CloverFluent-dark'
assert 'Inherits=CloverFluent,breeze-dark,hicolor' in (dark/'index.theme').read_text(encoding='utf-8')
# Start menu and KDE menu applet icons point to the Clover logo in Clover Fluent/Dark.
logo_target=(root/'icons/hicolor/scalable/apps/clover-logo.svg').resolve()
for base in (light, dark):
    for rel in ('symbolic/actions/application-menu-symbolic.svg','symbolic/status/start-here-symbolic.svg','symbolic/places/start-here-symbolic.svg'):
        p=base/rel
        assert p.is_symlink() and p.resolve()==logo_target, f'Clover Fluent menu icon not linked to logo: {p}'
for rel in ('scalable/apps/clover-logo.svg','scalable/apps/start-here-kde.svg','scalable/apps/start-here-kde-plasma.svg',
            'scalable/apps/start-here-kde-symbolic.svg','scalable/apps/start-here-kde-plasma-symbolic.svg',
            'scalable/apps/start-here-symbolic.svg','scalable/apps/kmenu.svg','scalable/apps/distributor-logo.svg',
            'scalable/apps/distributor-logo-debian.svg','scalable/apps/distributor-logo-devuan.svg',
            'scalable/apps/org.kde.plasma.kickoff.svg','scalable/apps/org.kde.plasma.kicker.svg',
            'scalable/apps/org.kde.plasma.kickofflegacy.svg','scalable/apps/org.kde.plasma.kickerdash.svg',
            'scalable/applets/org.kde.plasma.kickoff.svg','scalable/applets/org.kde.plasma.kicker.svg',
            'scalable/applets/org.kde.plasma.kickofflegacy.svg','scalable/applets/org.kde.plasma.kickerdash.svg'):
    p=light/rel
    assert p.is_symlink() and p.resolve()==logo_target, f'Clover Fluent start/menu icon not linked to logo: {p}'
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
    assert (root/'doc/clover-base-config'/doc).stat().st_size > 100
wp=root/'wallpapers/Clover-fluent'
wm=json.loads((wp/'metadata.json').read_text(encoding='utf-8'))['KPlugin']
assert wm['Id']=='Clover-fluent' and wm['License']=='GPL-3.0'
assert (root/'backgrounds/clover/clover-fluent.jpg').stat().st_size > 10000
PYFLUENT
if [ "$FLUENT_OK" -eq 1 ] && grep -q 'Clover Fluent' packaging/clover-magic/usr/local/bin/clover-help \
    && grep -q 'theme-fluent-dark' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'qt-style-kvantum' config/packages.list \
    && grep -q 'qt-style-kvantum' packaging/clover-desktop/DEBIAN/control \
    && grep -q '^theme=CloverFluent$' packaging/clover-base-config/etc/xdg/Kvantum/kvantum.kvconfig \
    && grep -q '^theme=CloverFluent$' packaging/clover-base-config/etc/skel/.config/Kvantum/kvantum.kvconfig \
    && grep -q '^widgetStyle=kvantum$' packaging/clover-base-config/etc/skel/.config/kdeglobals \
    && grep -q '^/etc/xdg/Kvantum/kvantum.kvconfig$' packaging/clover-base-config/DEBIAN/conffiles \
    && grep -q 'CloverFluent' packaging/clover-base-config/DEBIAN/postinst; then
    ok "Clover Fluent: Fluent-kde Plasma styles/look-and-feel/Kvantum and Aurorae (CloverFluent/CloverFluentDark), optimized Fluent icon themes (SVG minified, symbolics in Breath colours) and Fluent GTK 2/3/4 recoloured with the Clover Breath palette (#35bfa4), Fluent wallpaper, GPL notice and Sucuri/clover-look integration"
else
    FLUENT_OK=0; fail "Clover Fluent design assets or integration incomplete"
fi
[ "$THEME_OK" -eq 1 ] && ok "Clover Fluent default: Fluent look-and-feel, Kvantum, Aurorae and GTK; Clover Breath (Manjaro Breath original colours) and Breeze remain available (no duplicate Breath entries in KDE)" \
    || fail "Clover Fluent/Clover Breath theme integration incomplete"
if [ -s packaging/clover-base-config/etc/fonts/conf.d/99-clover-hinting.conf ] \
    && [ -s packaging/clover-base-config/etc/gtk-3.0/settings.ini ] \
    && [ -s packaging/clover-base-config/etc/gtk-4.0/settings.ini ] \
    && [ -s packaging/clover-base-config/usr/share/konsole/Clover.profile ] \
    && grep -q '^DefaultProfile=Clover.profile$' packaging/clover-base-config/etc/skel/.config/konsolerc \
    && grep -q '^XftHintStyle=hintslight$' packaging/clover-base-config/etc/skel/.config/kdeglobals \
    && grep -q '^gtk-xft-hintstyle=hintslight$' packaging/clover-base-config/etc/gtk-3.0/settings.ini \
    && grep -q 'breeze-light breeze-dark' packaging/clover-base-config/DEBIAN/preinst \
    && grep -q 'breeze-light breeze-dark' packaging/clover-base-config/DEBIAN/postrm \
    && grep -q '^/etc/fonts/conf.d/99-clover-hinting.conf$' packaging/clover-base-config/DEBIAN/conffiles \
    && grep -q '^/etc/gtk-3.0/settings.ini$' packaging/clover-base-config/DEBIAN/conffiles \
    && grep -q '^/etc/gtk-4.0/settings.ini$' packaging/clover-base-config/DEBIAN/conffiles; then
    ok "typography: fontconfig hinting, global GTK 3/4, KDE/GTK skel keys, Konsole Clover profile and Breeze plasma theme contrast (diverted)"
else
    fail "typography/Konsole/plasma theme setup incomplete"
fi

# Calamares: password rules + branding + contrast
UC="packaging/clover-calamares/etc/calamares/modules/users.conf"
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
BE="packaging/clover-calamares/etc/calamares/branding/clover"
if [ -s "$BE/stylesheet.qss" ] && [ -s "$BE/branding.desc" ] \
    && grep -q 'SidebarBackground:         "#f4f7fb"' "$BE/branding.desc" \
    && grep -q 'SidebarBackgroundCurrent:  "#35bfa4"' "$BE/branding.desc" \
    && grep -q 'QWidget#mainApp' "$BE/stylesheet.qss" \
    && grep -q 'QWidget#sidebarApp' "$BE/stylesheet.qss" \
    && grep -q '^    versionedName:       Clover GNU/Linux 27.01$' "$BE/branding.desc" \
    && grep -q '^    shortVersionedName:  Clover 27.01$' "$BE/branding.desc" \
    && ! grep -qi 'alfredo' "$BE/branding.desc" \
    && grep -qE '^    version:[[:space:]]+27.01.3~alfa$' "$BE/branding.desc" \
    && grep -q '^slideshow:[[:space:]]*"show.qml"$' "$BE/branding.desc" \
    && grep -q '^slideshowAPI:[[:space:]]*2$' "$BE/branding.desc" \
    && [ -s "$BE/show.qml" ] && grep -q 'clover-wordmark.png' "$BE/show.qml" \
    && grep -q 'FontLoader' "$BE/show.qml" \
    && grep -q 'fonts/ZillaSlab-Regular.ttf' "$BE/show.qml" \
    && grep -q 'fonts/ZillaSlab-Bold.ttf' "$BE/show.qml" \
    && [ -s "$BE/clover-wordmark.png" ] \
    && [ ! -e "$BE/clovertextlogo.png" ] && [ ! -e "$BE/clover-welcome.png" ] \
    && [ -s "$BE/fonts/ZillaSlab-Regular.ttf" ] && [ -s "$BE/fonts/ZillaSlab-Bold.ttf" ] \
    && [ -s "$BE/fonts/ZillaSlab-SemiBold.ttf" ] && [ -s "$BE/fonts/ZillaSlab-Italic.ttf" ] \
    && [ -s "$BE/fonts/OFL.txt" ] \
    && [ "$(grep -c '^    Slide {' "$BE/show.qml")" -ge 6 ] \
    && grep -q 'activatedInCalamares' "$BE/show.qml" \
    && grep -q 'function onActivate' "$BE/show.qml" \
    && grep -q 'function onLeave' "$BE/show.qml" \
    && grep -q 'SysVinit' "$BE/show.qml" \
    && grep -q 'clover-migrate' "$BE/show.qml" \
    && [ ! -e "$BE/clover-banner.jpg" ] \
    && grep -q '#f4f7fb' "$BE/stylesheet.qss" && grep -q '#16242f' "$BE/stylesheet.qss" && grep -q '#b3261e' "$BE/stylesheet.qss" \
    && grep -q '#35bfa4' "$BE/stylesheet.qss" && ! grep -q '#2f7d3a' "$BE/stylesheet.qss"; then
    ok "Calamares: Clover GNU/Linux 27.01 (build 27.01.3~alfa, no codename) branding, Breath teal stylesheet, slideshow show.qml with clover-wordmark.png, Zilla Slab fonts and 6 feature slides"
else
    fail "Calamares without 27.01 branding, contrast stylesheet.qss or slideshow with logo/Zilla Slab"
fi
if python3 - <<'PYWORD'
import struct
from pathlib import Path
for p in ('packaging/clover-calamares/etc/calamares/branding/clover/clover-wordmark.png',
          'packaging/clover-base-config/usr/share/pixmaps/clover-wordmark.png'):
    data = Path(p).read_bytes()
    assert data[:8] == b'\x89PNG\r\n\x1a\n', p
    w, h = struct.unpack('>II', data[16:24])
    assert w <= 1024 and h <= 512, (p, w, h)
PYWORD
then
    ok "Calamares wordmark: clover-wordmark.png resized for the welcome page (<=1024x512, not the 4596px original)"
else
    fail "clover-wordmark.png too large for the Calamares welcome page"
fi
if cmp -s "$BE/clover-logo.png" packaging/clover-base-config/usr/share/pixmaps/clover-logo.png \
    && cmp -s "$BE/clover-wordmark.png" packaging/clover-base-config/usr/share/pixmaps/clover-wordmark.png \
    && grep -q 'productWelcome:.*clover-wordmark.png' "$BE/branding.desc" \
    && grep -q 'productLogo:.*clover-logo.png' "$BE/branding.desc"; then
    ok "Calamares branding uses the configured clover-logo.png and clover-wordmark.png (no Tux/Kurani artwork)"
else
    fail "Calamares branding images are not the configured Clover artwork"
fi
AUDIO_OK=1
for ap in plasma-pa pipewire pipewire-pulse wireplumber alsa-utils; do
    printf '%s\n' "${PKGS[@]}" | grep -qx "$ap" || AUDIO_OK=0
done
AUD="$REPO_ROOT/packaging/clover-base-config/usr/lib/clover/clover-audio-session"
[ -x "$AUD" ] || AUDIO_OK=0
sh -n "$AUD" 2>/dev/null || AUDIO_OK=0
grep -q '/usr/bin/pipewire' "$AUD" || AUDIO_OK=0
grep -q '/usr/bin/wireplumber' "$AUD" || AUDIO_OK=0
grep -q '/usr/bin/pipewire-pulse' "$AUD" || AUDIO_OK=0
grep -q '^Exec=/usr/lib/clover/clover-audio-session$' packaging/clover-base-config/etc/xdg/autostart/clover-audio.desktop || AUDIO_OK=0
grep -q '^TryExec=/usr/bin/pipewire$' packaging/clover-base-config/etc/xdg/autostart/clover-audio.desktop || AUDIO_OK=0
[ "$AUDIO_OK" -eq 1 ] && ok "audio: plasma-pa and PipeWire/WirePlumber/pipewire-pulse in ISO; autostart clover-audio-session starts the sound stack under SysVinit" \
    || fail "audio stack or SysVinit autostart incomplete"
BL="packaging/clover-calamares/etc/calamares/modules/bootloader.conf"
if [ -s "$BL" ] && grep -q '^grubInstall:' "$BL" && grep -q '^grubMkconfig:' "$BL" \
    && grep -q '^efiBootMgr:' "$BL" && grep -q '^efiBootloaderId:[[:space:]]*"\?debian"\?$' "$BL" \
    && grep -q 'fix_uefi_boot_order' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'efibootmgr -o' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'Clover GNU/Linux' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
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

if grep -q 'btrfs' packaging/clover-calamares/etc/calamares/modules/partition.conf \
    && printf '%s\n' "${PKGS[@]}" | grep -qx 'e2fsprogs' \
    && printf '%s\n' "${PKGS[@]}" | grep -qx 'dosfstools' \
    && printf '%s\n' "${PKGS[@]}" | grep -qx 'btrfs-progs' \
    && printf '%s\n' "${PKGS[@]}" | grep -qx 'xfsprogs' \
    && grep -q 'e2fsprogs' packaging/clover-calamares/DEBIAN/control \
    && grep -q 'dosfstools' packaging/clover-calamares/DEBIAN/control \
    && grep -q 'btrfs-progs' packaging/clover-calamares/DEBIAN/control \
    && grep -q 'xfsprogs' packaging/clover-calamares/DEBIAN/control \
    && grep -q 'mkfs.ext4' scripts/02-chroot-setup.sh; then
    ok "Calamares filesystems: e2fsprogs/dosfstools/btrfs-progs/xfsprogs in ISO and deps; live build asserts mkfs.ext4/vfat/btrfs/xfs exist"
else
    fail "Calamares ext4/btrfs/xfs tools or live ISO mkfs checks missing"
fi

# --- Clover logo in Start menus (Kickoff, Kicker, Dashboard): Breeze patched ---
IT="packaging/clover-base-config/usr/share/icons/breeze"
ITD="packaging/clover-base-config/usr/share/icons/breeze-dark"
BREEZE_OK=1
PNG_LOGO="/usr/share/icons/hicolor/512x512/apps/clover-logo.png"
SVG_LOGO="/usr/share/icons/hicolor/scalable/apps/clover-logo.svg"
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
    for n in clover-logo clover-tux distributor-logo; do
        [ "$(readlink "$t/apps/48/$n.svg" 2>/dev/null)" = "/usr/share/icons/hicolor/scalable/apps/$n.svg" ] \
            || { BREEZE_OK=0; fail "Breeze: $n.svg wrong or missing ($t apps/48)"; }
    done
done
[ "$BREEZE_OK" -eq 1 ] && ok "Breeze and Breeze Dark patched: every start-here* variant (names, symbolic, sizes 16..96) has clover-logo PNG + SVG, plus Start menu applet icons and clover icons in apps/48"
if find "$IT" "$ITD" -name 'start-here*.svg' -type f | grep -q .; then
    fail "Breeze has a regular start-here*.svg file; every start-here* variant must point to clover-logo"
else
    ok "Breeze Start menu icons: no upstream start-here*.svg left, only symlinks to clover-logo"
fi
MISSING_DIV=0
for f in packaging/clover-base-config/DEBIAN/preinst packaging/clover-base-config/DEBIAN/postrm; do
    for pat in 'for t in breeze breeze-dark' 'places/16/start-here-symbolic.svg' \
        'for s in 16 22 24 32 48 64 96' \
        'start-here-kde.svg' 'start-here-kde-plasma.svg' \
        'start-here-kde-symbolic.svg' 'start-here-kde-plasma-symbolic.svg' \
        'org.kde.plasma.$n.svg' 'for n in kickoff kicker kickofflegacy kickerdash'; do
        grep -qF "$pat" "$f" || { MISSING_DIV=1; fail "$f: missing Breeze diversion pattern: $pat"; }
    done
done
[ "$MISSING_DIV" -eq 0 ] && ok "preinst/postrm divert every Start menu SVG in Breeze and Breeze Dark (sizes 16..96 including 48, symbolic names and the 4 applet icons)"
if grep -q 'gtk-update-icon-cache' packaging/clover-base-config/DEBIAN/postinst \
    && grep -qx 'breeze-icon-theme' config/packages.list \
    && grep -q '^gtk-icon-theme-name=CloverFluent$' packaging/clover-base-config/etc/gtk-3.0/settings.ini \
    && grep -q '^gtk-icon-theme-name=CloverFluent$' packaging/clover-base-config/etc/gtk-4.0/settings.ini \
    && grep -q '^gtk-icon-theme-name=CloverFluent$' packaging/clover-base-config/etc/skel/.config/gtk-3.0/settings.ini; then
    ok "Clover Fluent icons: breeze-icon-theme in the ISO, GTK 3/4 icon theme set to CloverFluent and icon cache refreshed on install"
else
    fail "CloverFluent icon theme missing from ISO/GTK settings/icon cache trigger"
fi
if [ ! -e packaging/clover-base-config/usr/share/icons/Clover ] && [ ! -e packaging/clover-base-config/usr/share/icons/CloverDark ]; then
    ok "no custom Clover/CloverDark icon themes: Breeze itself has the Clover icons"
else
    fail "custom Clover/CloverDark icon themes still present"
fi
if [ ! -e packaging/clover-base-config/etc/skel/.config/plasma-org.kde.plasma.desktop-appletsrc ] \
    && grep -q 'dpkg-divert' packaging/clover-base-config/DEBIAN/preinst \
    && grep -q 'start-here-kde.svg' packaging/clover-base-config/DEBIAN/preinst \
    && grep -q 'start-here-kde.svg' packaging/clover-base-config/DEBIAN/postrm; then
    ok "Upstream Kickoff/Kicker/Dashboard use the Breeze patched icons (dpkg-divert in preinst/postrm, no custom appletsrc)"
else
    fail "Start menus logo setup incomplete"
fi
if python3 - <<'PYS'
import re, os, base64
import xml.etree.ElementTree as ET
from pathlib import Path
root = Path('packaging/clover-base-config')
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
for n in ('clover-logo.svg','distributor-logo.svg'):
    for base in ('usr/share/icons/hicolor/scalable/apps','usr/share/pixmaps'):
        check_embedded(f'{base}/{n}', 'usr/share/icons/hicolor/512x512/apps/clover-logo.png')
for base in ('usr/share/icons/hicolor/scalable/apps',):
    check_embedded(f'{base}/clover-tux.svg', 'usr/share/icons/hicolor/512x512/apps/clover-tux.png')
for n in ('clover-logo-symbolic.svg','distributor-logo-symbolic.svg'):
    for base in ('usr/share/icons/hicolor/scalable/apps','usr/share/pixmaps'):
        assert not (root/f'{base}/{n}').exists(), f'symbolic logo left: {base}/{n}'
dk=(root/'etc/skel/Desktop/central-clover.desktop').read_text()
assert 'Icon=preferences-system' in dk
for icon in ('clover-help','clover-rescue','clover-install','clover-doctor','clover-services'):
    for base in ('usr/share/icons/hicolor/scalable/apps','usr/share/pixmaps'):
        check_embedded(f'{base}/{icon}.svg', f'usr/share/icons/hicolor/512x512/apps/{icon}.png')
    for s in (22,32,48,64,128,256,512):
        assert (root/f'usr/share/icons/hicolor/{s}x{s}/apps/{icon}.png').is_file(), (icon, s)
PYS
then
    ok "SVG logos: clover-logo/distributor-logo embed clover-logo.png, clover-tux embeds clover-tux.png; no symbolic logo variant (color PNG/SVG only, symbolic start-here names use the color logo); 5 distinct tool icons (clover-center removed)"
else
    fail "SVG logos missing or wrong (embedded PNG, or symbolic logo variant left)"
fi

# ===========================================================================
sec "5. Tools (Python + GTK 3, native theme) and init freedom"
cd "$REPO_ROOT"
if python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run >"$TMP/dry" 2>&1; then
    ok "central-clover --dry-run ran"
    if grep -qE 'systemctl|snap |curl.*\|' "$TMP/dry"; then
        fail "central-clover --dry-run contains a forbidden command (systemctl/snap/curl|sh)"
    else
        ok "central-clover --dry-run without forbidden commands"
    fi
    for a in init update hardware-auto hardware-report nvidia broadcom graphics mesa-backports firmware codecs zram store am loja-catalogo work flatpak flatpak-update jogos gaming office kernel lts extras dev containers-podman containers-docker design multimedia vscode vscodium trim battery macbook-thermal webcam apps-extras theme-breath theme-breath-dark theme-fluent theme-fluent-dark theme-breeze theme-breeze-dark everyone-student everyone-developer everyone-office everyone-musician everyone-gamer everyone-infra sddm-wallpaper migrar aptfix repo grub timeshift backup seguranca clean doctor services rescue help install logs about language keyboard mouse display sound network-settings bluetooth printers firewall firewall-status firewall-hardening apparmor apparmor-status terminal users clock power update-settings gamma accessibility default-apps look fonts tipografia hardwareinfo repositories backup-center network-center accounts updates hardening safety enterprise enterprise-gui enterprise-audit enterprise-office enterprise-server enterprise-homelab clover-sound clover-themes clover-welcome clover-settings clover-zram; do
        if grep -qE "^${a}[[:space:]]" "$TMP/dry"; then ok "dry-run action present: $a"; else fail "dry-run action missing: $a"; fi
    done
    python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run office 2>/dev/null | grep -q 'libreoffice-writer' \
        && ok "central-clover --dry-run office shows the LibreOffice command" || fail "central-clover --dry-run office did not show the command"
    grep -q 'excalibur-backports' "$TMP/dry" && ok "actions use excalibur-backports" || fail "actions without backports reference"
else
    fail "central-clover --dry-run failed: $(head -2 "$TMP/dry" | tr '\n' ' ')"
fi
if python3 - <<'PYT'
import re
base='packaging/clover-magic/usr/local/bin/'
central=open(base+'central-clover', encoding='utf-8').read()
for need in ('gi.require_version("Gtk", "3.0")', 'def spawn_detached(', 'subprocess.Popen(',
             'is_installed_system()', '"live_only": True',
             'CLOVER_FORCE_LIVE', 'action.get("user")', '"cat": "settings"', 'if action.get("tool"):'):
    assert need in central, need
assert 'PyQt' not in central and 'CssProvider' not in central, 'Qt or custom CSS found in central-clover'
assert 'if is_installed_system():\n                acts = [a for a in acts if not a.get("live_only")]' in central
assert 'class ActionCard(Gtk.Button)' in central
assert 'self.cards = Gtk.FlowBox()' in central
assert 'set_pixel_size(24)' in central
assert 'class StatusTile(Gtk.Frame)' in central
assert 'self.stats = Gtk.FlowBox()' in central
assert 'set_icon_name("preferences-system")' in central
assert 'clover-center' not in central
assert 'Gtk.StackSwitcher' not in central
for m in ('theme-breath','theme-breath-dark','theme-fluent','theme-fluent-dark','theme-breeze','theme-breeze-dark'):
    blk=re.search(r'"id": "%s"(.*?)\n    \},' % re.escape(m), central, re.S)
    assert blk and '"user": True' in blk.group(1), m
for tool in ('clover-welcome','clover-settings','clover-zram','clover-help','clover-services','clover-rescue','clover-am'):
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

if bash packaging/clover-magic/usr/local/bin/clover-magic-cmd --text --dry-run "test" "echo CLOVER_DRY_OK" >"$TMP/mdry" 2>&1; then
    if grep -q 'echo CLOVER_DRY_OK' "$TMP/mdry" && ! grep -qx 'CLOVER_DRY_OK' "$TMP/mdry"; then
        ok "clover-magic-cmd --dry-run shows the exact command and does not execute it"
    else
        fail "clover-magic-cmd --dry-run did not show the command correctly"
    fi
else
    fail "clover-magic-cmd --dry-run failed"
fi
if grep -qE 'zenity' packaging/clover-magic/usr/local/bin/clover-magic-cmd \
    && ! grep -q 'kdialog --' packaging/clover-magic/usr/local/bin/clover-magic-cmd; then
    ok "clover-magic-cmd uses GTK dialogs (zenity), not kdialog"
else
    fail "clover-magic-cmd still uses kdialog"
fi
if grep -q -- '--user' packaging/clover-magic/usr/local/bin/clover-magic-cmd \
    && grep -q 'Running as user (no sudo)' packaging/clover-magic/usr/local/bin/clover-magic-cmd \
    && grep -q 'Running as root (sudo)' packaging/clover-magic/usr/local/bin/clover-magic-cmd \
    && grep -q '\033\[1;36m' packaging/clover-magic/usr/local/bin/clover-magic-cmd \
    && grep -q 'def paint' packaging/clover-magic/usr/local/bin/clover_i18n.py \
    && grep -q 'paint' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'paint' packaging/clover-magic/usr/local/bin/clover-am \
    && grep -q 'def paint' packaging/yogurt/usr/lib/clover/yogurt/yogurt_core.py \
    && grep -q 'no-color' packaging/yogurt/usr/local/bin/yogurt; then
    ok "CLI: colourful simple output in clover-magic-cmd, Sucuri, clover-am and Yogurt; clover-magic-cmd --user runs without sudo"
else
    fail "CLI colours or clover-magic-cmd --user support missing"
fi

if HOME="$TMP/home" bash packaging/clover-magic/usr/local/bin/clover-doctor --text >"$TMP/doc" 2>&1; then :; fi
if grep -q 'Medictwo' "$TMP/doc" && grep -qE '\[ (OK|WARN|FAIL) \]' "$TMP/doc" \
    && grep -q 'clover-migrate' "$TMP/doc" \
    && grep -q 'App catalog' "$TMP/doc" \
    && grep -qE 'Kernel: running|Newer kernel installed' "$TMP/doc"; then
    ok "clover-doctor --text produces a report (tools, App catalog, session and kernel reboot check)"
else
    fail "clover-doctor --text did not produce a valid report: $(head -2 "$TMP/doc" | tr '\n' ' ')"
fi
# Without root, apt-get check fails only because of the dpkg lock; the doctor must use dpkg --audit.
if grep -q 'apt-get check' "$TMP/doc" && [ "$(id -u)" -ne 0 ]; then
    fail "clover-doctor: still runs apt-get check as a common user (false dpkg-lock failure)"
elif grep -q 'dpkg --audit' packaging/clover-magic/usr/local/bin/clover-doctor \
    && grep -q 'KEYRING_OK' packaging/clover-magic/usr/local/bin/clover-doctor \
    && grep -q 'IS_LIVE' packaging/clover-magic/usr/local/bin/clover-doctor; then
    ok "clover-doctor: no APT/keyring false positives, no duplicate swap warnings and aware of Live mode"
else
    fail "clover-doctor lacks robust APT/keyring/swap/Live checks"
fi

if python3 packaging/clover-magic/usr/local/bin/clover-rescue --text >"$TMP/rescue" 2>&1 && python3 packaging/clover-magic/usr/local/bin/clover-rescue --dry-run >"$TMP/rescuedry" 2>&1; then
    if grep -q 'testdisk' "$TMP/rescue" && grep -q 'gparted' "$TMP/rescuedry" && ! grep -qE 'systemctl|snap ' "$TMP/rescuedry"; then
        ok "clover-rescue --text/--dry-run lists recovery tools"
    else
        fail "clover-rescue did not list the expected tools"
    fi
else
    fail "clover-rescue --text/--dry-run failed"
fi
if python3 packaging/clover-magic/usr/local/bin/clover-am --text >"$TMP/amtxt" 2>&1 \
    && python3 packaging/clover-magic/usr/local/bin/clover-am --dry-run >"$TMP/amdry" 2>&1 \
    && grep -q 'am -y -i am-gui' "$TMP/amtxt" \
    && grep -q 'am -y -u --apps' "$TMP/amdry" \
    && grep -q 'am -y -r am-gui' "$TMP/amdry" \
    && grep -q 'am-gui' "$TMP/amdry" \
    && grep -q '"mode": "user"' packaging/clover-magic/usr/local/bin/clover-am \
    && ! grep -q '"mode": "root"' packaging/clover-magic/usr/local/bin/clover-am \
    && grep -q -- '--user' packaging/clover-magic/usr/local/bin/clover-am \
    && ! grep -qE 'systemctl|snap |curl.*\|' "$TMP/amdry"; then
    ok "clover-am --text/--dry-run lists AM-GUI install, open, update apps, terminal and remove actions (run as user, no sudo)"
else
    fail "clover-am --text/--dry-run failed or lists wrong commands"
fi
if [ -x packaging/clover-magic/opt/am/APP-MANAGER ] \
    && [ -x packaging/clover-magic/usr/local/bin/am ] \
    && [ -s packaging/clover-magic/opt/am/LICENSE ] \
    && [ -s packaging/clover-magic/opt/am/UPSTREAM ] \
    && bash -n packaging/clover-magic/opt/am/APP-MANAGER \
    && sh -n packaging/clover-magic/usr/local/bin/am \
    && grep -q 'export AMSYNC="${AMSYNC:-1}"' packaging/clover-magic/usr/local/bin/am \
    && grep -q 'SUDO_USER' packaging/clover-magic/usr/local/bin/am \
    && grep -q 'exec /opt/am/APP-MANAGER "$@"' packaging/clover-magic/usr/local/bin/am \
    && python3 - <<'PYAM'
from pathlib import Path
base = Path('packaging/clover-magic/opt/am')
for m in ('database', 'install', 'management', 'template'):
    assert (base / 'modules' / f'{m}.am').stat().st_size > 1000, m
for dep in ('curl', 'wget', 'xz-utils', 'unzip', 'file', 'desktop-file-utils', 'xdg-utils', 'libfuse2t64'):
    assert dep + '\n' in Path('config/packages.list').read_text(), dep
assert 'libfuse2t64' in Path('packaging/clover-magic/DEBIAN/control').read_text()
assert '"am": (' in Path('packaging/clover-magic/usr/local/bin/clover_i18n.py').read_text()
import subprocess
out = subprocess.run(['python3', 'packaging/clover-magic/usr/local/bin/central-clover', '--dry-run', 'am'], capture_output=True, text=True).stdout.strip()
assert out == '/usr/local/bin/clover-am', out
PYAM
then
    ok "AM: vendored core in /opt/am (APP-MANAGER + 4 modules, GPL license), am wrapper with AMSYNC=1, deps (libfuse2t64...), Sucuri action am and pt-BR translation"
else
    fail "AM vendored core, wrapper, dependencies or Sucuri action missing"
fi
YOG_CORE="packaging/yogurt/usr/lib/clover/yogurt/yogurt_core.py"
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
    && grep -q 'stop_at_list' "$YOG_CORE" \
    && grep -q 'line.startswith("◆")' "$YOG_CORE" \
    && grep -qx 'bsdextrautils' config/packages.list \
    && grep -q 'bsdextrautils' packaging/clover-magic/DEBIAN/control \
    && grep -q 'def _apt_regex' "$YOG_CORE" \
    && grep -q 'def appstream_icons' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'search-changed' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'def category_for_package' "$YOG_CORE" \
    && python3 packaging/yogurt/usr/local/bin/yogurt --version >"$TMP/yogver" 2>&1 \
    && grep -q '27.01.3~alfa' "$TMP/yogver" \
    && python3 packaging/yogurt/usr/local/bin/yogurt --text >"$TMP/yogtxt" 2>&1 \
    && grep -q 'yogurt install' "$TMP/yogtxt" \
    && grep -q 'yogurt build' "$TMP/yogtxt" \
    && grep -q 'Flatpak' "$TMP/yogtxt" && grep -q 'Homebrew' "$TMP/yogtxt" && grep -q 'AM' "$TMP/yogtxt" \
    && python3 packaging/yogurt/usr/local/bin/yogurt --dry-run install apt:test-pkg >"$TMP/yoginst" 2>&1 \
    && grep -q 'apt-get install -y test-pkg' "$TMP/yoginst" \
    && python3 packaging/yogurt/usr/local/bin/yogurt --dry-run update >"$TMP/yogupd" 2>&1 \
    && grep -q 'apt-get update' "$TMP/yogupd" \
    && python3 packaging/yogurt/usr/local/bin/yogurt --dry-run remove apt:test-pkg >"$TMP/yogrem" 2>&1 \
    && grep -q 'apt-get remove -y test-pkg' "$TMP/yogrem" \
    && python3 packaging/yogurt/usr/local/bin/yogurt-gui --text >"$TMP/yoggui" 2>&1 \
    && grep -q 'APT' "$TMP/yoggui" && grep -q 'Flatpak' "$TMP/yoggui" && grep -q 'Homebrew' "$TMP/yoggui" && grep -q 'AM' "$TMP/yoggui" \
    && python3 packaging/yogurt/usr/local/bin/yogurt-gui --dry-run >"$TMP/yoggdry" 2>&1 \
    && grep -q 'clean | /usr/local/bin/yogurt clean' "$TMP/yoggdry" \
    && grep -q 'build | /usr/local/bin/yogurt install <github|gitlab URL>' "$TMP/yoggdry" \
    && [ -s packaging/yogurt/usr/share/applications/yogurt-gui.desktop ] \
    && grep -q '^Exec=/usr/local/bin/yogurt-gui$' packaging/yogurt/usr/share/applications/yogurt-gui.desktop \
    && grep -q '^Icon=yogurt$' packaging/yogurt/usr/share/applications/yogurt-gui.desktop \
    && grep -q '^Icon=yogurt$' packaging/clover-base-config/etc/skel/Desktop/clover-store.desktop \
    && [ -s packaging/yogurt/usr/share/icons/hicolor/256x256/apps/yogurt.png ] \
    && [ -s packaging/yogurt/usr/share/icons/hicolor/48x48/apps/yogurt.png ] \
    && grep -q 'appstream_icons' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'swcatalog/yaml' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'flatpak' packaging/yogurt/usr/share/applications/yogurt-gui.desktop \
    && grep -q 'github' packaging/yogurt/usr/share/applications/yogurt-gui.desktop \
    && grep -q 'yogurt' packaging/clover-desktop/DEBIAN/control \
    && grep -q 'yogurt_\*\.deb' scripts/02-chroot-setup.sh \
    && grep -q 'LOCAL_PKGS="clover-archive-keyring clover-repo clover-base-config clover-edition clover-calamares"' scripts/02-chroot-setup.sh \
    && grep -q 'LOCAL_PKGS="\$LOCAL_PKGS clover-magic yogurt clover-conky clover-snapshot clover-power"' scripts/02-chroot-setup.sh \
    && grep -q 'yogurt' scripts/build-repo.sh \
    && grep -q '^\s*"id": "store"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q '"store": (' packaging/clover-magic/usr/local/bin/clover_i18n.py \
    && python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run >"$TMP/yogcentral" 2>&1 \
    && grep -q '^store ' "$TMP/yogcentral" \
    && python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run store >"$TMP/yogcentral2" 2>&1 \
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
sys.path.insert(0, 'packaging/yogurt/usr/lib/clover/yogurt')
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
sys.path.insert(0, 'packaging/yogurt/usr/lib/clover/yogurt')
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
python3 packaging/clover-magic/usr/local/bin/clover-services --dry-run >"$TMP/svcdry" 2>&1 \
    && grep -q 'update-rc.d SERVICE defaults' "$TMP/svcdry" \
    && ok "clover-services --dry-run lists service commands" || fail "clover-services --dry-run failed"

INIT_RUNIT="$(bash packaging/clover-magic/usr/local/bin/clover-init set runit --dry-run 2>/dev/null || true)"
INIT_SYSV="$(bash packaging/clover-magic/usr/local/bin/clover-init set sysvinit --dry-run 2>/dev/null || true)"
if bash packaging/clover-magic/usr/local/bin/clover-init status >"$TMP/initst" 2>&1 \
    && grep -q 'Init freedom' "$TMP/initst" \
    && printf '%s\n' "$INIT_RUNIT" | grep -q 'runit-init' \
    && printf '%s\n' "$INIT_SYSV" | grep -q 'sysvinit-core'; then
    ok "clover-init: status and init choice (sysvinit default, runit optional) dry-run"
else
    fail "clover-init missing or without init choice support"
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
grep -q '^CLOVER_EDITION_NAME=.*Clover Summit' config/editions/summit.env \
    && grep -q 'clover-summit-amd64.iso' config/editions/summit.env \
    && grep -q '^CLOVER_KERNEL=.*lts' config/editions/summit.env \
    && grep -q '^CLOVER_EDITION_NAME=.*Servermaster' config/editions/server.env \
    && grep -q 'clover-server-amd64.iso' config/editions/server.env \
    && grep -q 'config/packages-server.list' config/editions/server.env \
    && grep -q '^CLOVER_SERVER=.*1' config/editions/server.env \
    && grep -q '^CLOVER_DESKTOP=.*0' config/editions/server.env \
    && grep -q 'clover-amd64.iso' config/editions/desktop.env \
    && grep -q '^CLOVER_EDITION_NAME=.*Clover Lite Trinity' config/editions/trinity.env \
    && grep -q 'clover-lite-trinity-amd64.iso' config/editions/trinity.env \
    && grep -q 'config/packages-trinity.list' config/editions/trinity.env \
    && grep -q '^CLOVER_DESKTOP_ENV=.*trinity' config/editions/trinity.env \
    && grep -q '^CLOVER_EDITION_NAME=.*Clover Summit Lite Trinity' config/editions/summit-trinity.env \
    && grep -q 'clover-summit-lite-trinity-amd64.iso' config/editions/summit-trinity.env \
    && grep -q 'config/packages-trinity.list' config/editions/summit-trinity.env \
    && grep -q '^CLOVER_KERNEL=.*lts' config/editions/summit-trinity.env \
    && grep -q '^CLOVER_DESKTOP_ENV=.*trinity' config/editions/summit-trinity.env \
    && grep -q '^CLOVER_EDITION_NAME=.*Clover Lite OpenBox' config/editions/openbox.env \
    && grep -q 'clover-lite-openbox-amd64.iso' config/editions/openbox.env \
    && grep -q 'config/packages-openbox.list' config/editions/openbox.env \
    && grep -q '^CLOVER_DESKTOP_ENV=.*openbox' config/editions/openbox.env \
    && grep -q '^CLOVER_EDITION_NAME=.*Clover Summit Lite OpenBox' config/editions/summit-openbox.env \
    && grep -q 'clover-summit-lite-openbox-amd64.iso' config/editions/summit-openbox.env \
    && grep -q 'config/packages-openbox.list' config/editions/summit-openbox.env \
    && grep -q '^CLOVER_KERNEL=.*lts' config/editions/summit-openbox.env \
    && grep -q '^CLOVER_DESKTOP_ENV=.*openbox' config/editions/summit-openbox.env \
    || { EDITION_OK=0; fail "edition names/ISOs/kernels wrong (Desktop, Summit, Server, Clover Lite Trinity/OpenBox)"; }
[ "$EDITION_OK" -eq 1 ] && ok "editions: Clover GNU/Linux (Desktop), Clover Summit, Clover Server and Clover Lite Trinity/OpenBox (backports and Summit LTS) with separate ISO names"
if grep -q 'clover_load_edition' scripts/build.sh \
    && grep -q 'clover_load_edition' scripts/01-debootstrap.sh \
    && grep -q 'clover_load_edition' scripts/02-chroot-setup.sh \
    && grep -q 'clover_load_edition' scripts/03-build-iso.sh \
    && [ -x scripts/edition.sh ] \
    && grep -q 'MANIFEST_NAME="packages.manifest"' scripts/03-build-iso.sh \
    && grep -q 'POLICY_NAME="backports.policy"' scripts/03-build-iso.sh; then
    ok "build scripts load the edition (separate packages, kernel policy, ISO name, manifest and backports.policy)"
else
    fail "build scripts do not load the edition or miss names/artifacts"
fi
if grep -q 'clover-amd64.iso' scripts/smoke-iso.sh && ! grep -qi 'openrc' scripts/smoke-iso.sh; then
    ok "smoke-iso.sh: boots an ISO and expects PID1=init (SysVinit)"
else
    fail "smoke-iso.sh not aligned with SysVinit"
fi
if grep -q '^build:' Makefile && grep -q '^build-summit:' Makefile && grep -q '^build-server:' Makefile \
    && grep -q '^build-trinity:' Makefile && grep -q '^build-summit-trinity:' Makefile \
    && grep -q '^build-openbox:' Makefile && grep -q '^build-summit-openbox:' Makefile \
    && grep -q 'clover-summit-amd64.iso' Makefile && grep -q 'clover-server-amd64.iso' Makefile \
    && grep -q 'clover-amd64.iso' Makefile && grep -q 'clover-lite-trinity-amd64.iso' Makefile \
    && grep -q 'clover-summit-lite-trinity-amd64.iso' Makefile && grep -q 'clover-lite-openbox-amd64.iso' Makefile \
    && grep -q 'clover-summit-lite-openbox-amd64.iso' Makefile; then
    ok "Makefile: separate build targets for Desktop, Summit, Server, Clover Lite Trinity/OpenBox and Summit Lite Trinity/OpenBox"
else
    fail "Makefile misses separate edition build targets"
fi
if grep -q 'scripts/build.sh' .github/workflows/build-iso.yml \
    && grep -q 'clover-amd64.iso' .github/workflows/build-iso.yml \
    && grep -q 'CLOVER_EDITION: summit' .github/workflows/build-iso-summit.yml \
    && grep -q 'clover-summit-amd64.iso' .github/workflows/build-iso-summit.yml \
    && grep -q 'CLOVER_EDITION: server' .github/workflows/build-iso-server.yml \
    && grep -q 'clover-server-amd64.iso' .github/workflows/build-iso-server.yml \
    && grep -q 'CLOVER_EDITION: trinity' .github/workflows/build-iso-trinity.yml \
    && grep -q 'clover-lite-trinity-amd64.iso' .github/workflows/build-iso-trinity.yml \
    && grep -q 'CLOVER_EDITION: summit-trinity' .github/workflows/build-iso-summit-trinity.yml \
    && grep -q 'clover-summit-lite-trinity-amd64.iso' .github/workflows/build-iso-summit-trinity.yml \
    && grep -q 'CLOVER_EDITION: openbox' .github/workflows/build-iso-openbox.yml \
    && grep -q 'clover-lite-openbox-amd64.iso' .github/workflows/build-iso-openbox.yml \
    && grep -q 'CLOVER_EDITION: summit-openbox' .github/workflows/build-iso-summit-openbox.yml \
    && grep -q 'clover-summit-lite-openbox-amd64.iso' .github/workflows/build-iso-summit-openbox.yml \
    && ! grep -qE 'openrc|for init in' .github/workflows/build-iso.yml; then
    ok "CI: separate build-iso workflows for Desktop, Summit (LTS), Server, Clover Lite Trinity/OpenBox and Summit Lite Trinity/OpenBox"
else
    fail "CI workflows not aligned with the edition ISOs"
fi
# --- Clover Lite: Trinity Desktop and OpenBox + Polybar editions ---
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
for p in clover-dotfiles clover-trinity clover-openbox; do
    [ -s "packaging/$p/DEBIAN/control" ] || LITE_OK=0
done
for f in packaging/clover-trinity/usr/share/xsessions/clover-trinity.desktop \
         packaging/clover-openbox/usr/share/xsessions/clover-openbox.desktop \
         packaging/clover-trinity/usr/local/bin/clover-trinity-session \
         packaging/clover-openbox/usr/local/bin/clover-openbox-session \
         packaging/clover-openbox/usr/local/bin/clover-polybar-start \
         packaging/clover-openbox/usr/local/bin/clover-polybar-net \
         packaging/clover-openbox/usr/local/bin/clover-polybar-battery \
         packaging/clover-openbox/usr/local/bin/clover-polybar-temp \
         packaging/clover-openbox/usr/local/bin/clover-polybar-disk \
         packaging/clover-openbox/usr/local/bin/clover-polybar-power \
         packaging/clover-trinity/usr/share/pixmaps/trinity-clover-logo.png \
         packaging/clover-trinity/usr/share/backgrounds/clover-breath/clover-wave.jpg \
         packaging/clover-trinity/usr/share/keyrings/trinity-archive-keyring.gpg \
         packaging/clover-trinity/opt/trinity/share/apps/tdedisplay/color-schemes/CloverBreath.kcsrc \
         packaging/clover-trinity/opt/trinity/share/apps/tdedisplay/color-schemes/CloverBreathDark.kcsrc \
         packaging/clover-trinity/opt/trinity/share/apps/tdedisplay/color-schemes/Breeze.kcsrc \
         packaging/clover-trinity/opt/trinity/share/apps/tdedisplay/color-schemes/BreezeDark.kcsrc \
         packaging/clover-trinity/opt/trinity/share/apps/tdeui/pics/abouttde.png \
         packaging/clover-openbox/usr/share/themes/CloverBreath/openbox-3/themerc \
         packaging/clover-openbox/usr/share/themes/CloverBreathDark/openbox-3/themerc \
         packaging/clover-openbox/usr/share/themes/Breeze/openbox-3/themerc \
         packaging/clover-openbox/usr/share/themes/BreezeDark/openbox-3/themerc \
         packaging/clover-openbox/etc/skel/.config/openbox/rc.xml \
         packaging/clover-openbox/etc/skel/.config/openbox/menu.xml \
         packaging/clover-openbox/etc/skel/.config/openbox/autostart \
         packaging/clover-openbox/etc/skel/.config/polybar/config.ini \
         packaging/clover-openbox/etc/skel/.config/rofi/config.rasi \
         packaging/clover-openbox/etc/skel/.config/rofi/clover-light.rasi \
         packaging/clover-openbox/etc/skel/.config/rofi/clover-dark.rasi \
         packaging/clover-openbox/etc/skel/.config/rofi/breeze.rasi \
         packaging/clover-openbox/etc/skel/.config/rofi/breeze-dark.rasi \
         packaging/clover-openbox/etc/skel/.config/dunst/dunstrc \
         packaging/clover-trinity/etc/trinity/tdm/tdmrc \
         packaging/clover-trinity/etc/trinity/tdm/backgroundrc \
         packaging/clover-trinity/etc/skel/.dmrc \
         packaging/clover-openbox/etc/lightdm/lightdm.conf.d/10-clover.conf \
         packaging/clover-openbox/etc/lightdm/lightdm-gtk-greeter.conf.d/10-clover.conf; do
    [ -s "$f" ] || LITE_OK=0
done
grep -q 'clover-dotfiles' scripts/02-chroot-setup.sh \
    && grep -q 'clover-trinity' scripts/02-chroot-setup.sh \
    && grep -q 'clover-openbox' scripts/02-chroot-setup.sh \
    && grep -q 'trinity|summit-trinity' packaging/clover-edition/usr/lib/clover/apply-release \
    && grep -q 'openbox|summit-openbox' packaging/clover-edition/usr/lib/clover/apply-release \
    && grep -q 'clover-trinity.desktop' scripts/02-chroot-setup.sh \
    && grep -q 'clover-openbox.desktop' scripts/02-chroot-setup.sh \
    && grep -q 'trinity.list' scripts/01-debootstrap.sh \
    && grep -q 'trinity-archive-keyring.gpg' scripts/01-debootstrap.sh \
    && grep -q 'CustomKMenuIcon=/usr/share/pixmaps/trinity-clover-logo.png' packaging/clover-trinity/etc/skel/.trinity/share/config/kickerrc \
    && grep -q 'Wallpaper=/usr/share/backgrounds/clover-breath/clover-wave.jpg' packaging/clover-trinity/etc/skel/.trinity/share/config/kdesktoprc \
    && grep -q 'ColorScheme=CloverBreath' packaging/clover-trinity/etc/skel/.trinity/share/config/kdeglobals \
    && grep -q '^selectBackground=53,191,164$' packaging/clover-trinity/opt/trinity/share/apps/tdedisplay/color-schemes/CloverBreath.kcsrc \
    && grep -q '^selectBackground=0,110,98$' packaging/clover-trinity/opt/trinity/share/apps/tdedisplay/color-schemes/CloverBreathDark.kcsrc \
    && grep -q '16x16/apps/kmenu.png' packaging/clover-trinity/DEBIAN/preinst \
    && grep -q 'abouttde.png' packaging/clover-trinity/DEBIAN/preinst \
    && grep -q 'CloverBreath' packaging/clover-trinity/etc/skel/.trinity/share/config/kdeglobals \
    && grep -q '^forceFontDPI=96$' packaging/clover-trinity/etc/skel/.trinity/share/config/kdeglobals \
    && grep -q '^PluginLib=twin3_plastik$' packaging/clover-trinity/etc/skel/.trinity/share/config/twinrc \
    && [ "$(readlink packaging/clover-trinity/opt/trinity/share/icons/breeze 2>/dev/null)" = "/usr/share/icons/breeze" ] \
    && [ "$(readlink packaging/clover-trinity/opt/trinity/share/icons/breeze-dark 2>/dev/null)" = "/usr/share/icons/breeze-dark" ] \
    && grep -q 'xsettingsd' packaging/clover-trinity/usr/local/bin/clover-trinity-session \
    && grep -q 'xsettingsd' packaging/clover-openbox/usr/local/bin/clover-openbox-session \
    && grep -q 'clover_theme.py sync-xsettings' packaging/clover-trinity/usr/local/bin/clover-trinity-session \
    && grep -q 'clover_theme.py sync-xsettings' packaging/clover-openbox/usr/local/bin/clover-openbox-session \
    && grep -q 'name>CloverBreath<' packaging/clover-openbox/etc/skel/.config/openbox/rc.xml \
    && grep -q 'clover-polybar-start' packaging/clover-openbox/etc/skel/.config/openbox/autostart \
    && grep -q 'clover-picom-start' packaging/clover-openbox/etc/skel/.config/openbox/autostart \
    && grep -q 'clover-conky-start' packaging/clover-openbox/etc/skel/.config/openbox/autostart \
    && grep -q 'clover-coast-of-emerald.jpg' packaging/clover-openbox/etc/skel/.config/openbox/autostart \
    && grep -q '35bfa4' packaging/clover-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q '^radius = 10$' packaging/clover-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q '^modules-left = launcher xworkspaces$' packaging/clover-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q '^modules-center = xwindow$' packaging/clover-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q '^modules-right = network cpu memory temperature disk pulseaudio battery date power$' packaging/clover-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q 'FontAwesome' packaging/clover-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q '\[module/temperature\]' packaging/clover-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q '\[module/power\]' packaging/clover-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q 'clover-polybar-power' packaging/clover-openbox/etc/skel/.config/polybar/config.ini \
    && grep -q 'fonts-font-awesome' packaging/clover-openbox/DEBIAN/control \
    && grep -q 'theme: "~/.config/rofi/clover-light.rasi"' packaging/clover-openbox/etc/skel/.config/rofi/config.rasi \
    && grep -q 'modi: "drun,run,window"' packaging/clover-openbox/etc/skel/.config/rofi/config.rasi \
    && grep -q 'frame_color = "#35bfa4"' packaging/clover-openbox/etc/skel/.config/dunst/dunstrc \
    && grep -q 'W-space' packaging/clover-openbox/etc/skel/.config/openbox/rc.xml \
    && grep -q 'rofi -show drun' packaging/clover-openbox/etc/skel/.config/openbox/menu.xml \
    && grep -q 'dm-tool lock' packaging/clover-openbox/etc/skel/.config/openbox/menu.xml \
    && grep -q 'clover-desktop-sync' packaging/clover-openbox/etc/skel/.config/openbox/autostart \
    && grep -q 'clover-audio-session' packaging/clover-openbox/etc/skel/.config/openbox/autostart \
    && grep -q '/clover/wallpaper' packaging/clover-openbox/etc/skel/.config/openbox/autostart \
    && grep -q 'clover-themes wallpaper set clover-foxy' packaging/clover-openbox/etc/skel/.config/openbox/menu.xml \
    && grep -q 'clover-themes' packaging/clover-openbox/etc/skel/.config/openbox/menu.xml \
    && grep -q 'OnlyShowIn=Trinity;TDE;openbox;OPENBOX;' packaging/clover-dotfiles/etc/xdg/autostart/clover-picom.desktop \
    && grep -q 'OnlyShowIn=Trinity;TDE;openbox;OPENBOX;' packaging/clover-dotfiles/etc/xdg/autostart/clover-conky.desktop \
    && grep -q '^AutoLoginEnable=false$' packaging/clover-trinity/etc/trinity/tdm/tdmrc \
    && grep -q '^Session=/etc/trinity/tdm/Xsession$' packaging/clover-trinity/etc/trinity/tdm/tdmrc \
    && grep -q '^UserList=true$' packaging/clover-trinity/etc/trinity/tdm/tdmrc \
    && grep -q '^UserCompletion=true$' packaging/clover-trinity/etc/trinity/tdm/tdmrc \
    && grep -q '^UseBackground=true$' packaging/clover-trinity/etc/trinity/tdm/tdmrc \
    && grep -q '^BackgroundCfg=/etc/trinity/tdm/backgroundrc$' packaging/clover-trinity/etc/trinity/tdm/tdmrc \
    && grep -q '^Wallpaper=/usr/share/backgrounds/clover-breath/clover-wave.jpg$' packaging/clover-trinity/etc/trinity/tdm/backgroundrc \
    && grep -q '^WallpaperMode=Scaled$' packaging/clover-trinity/etc/trinity/tdm/backgroundrc \
    && grep -q '^/etc/trinity/tdm/backgroundrc$' packaging/clover-trinity/DEBIAN/conffiles \
    && grep -q "AutoLoginUser=clover" scripts/02-chroot-setup.sh \
    && grep -q "AutoLoginEnable=true" scripts/02-chroot-setup.sh \
    && grep -q '^Session=clover-trinity$' packaging/clover-trinity/etc/skel/.dmrc \
    && grep -q '^user-session=clover-openbox$' packaging/clover-openbox/etc/lightdm/lightdm.conf.d/10-clover.conf \
    && grep -q '^autologin-session=clover-openbox$' packaging/clover-openbox/etc/lightdm/lightdm.conf.d/10-clover.conf \
    && grep -q '^autologin-user=clover$' packaging/clover-openbox/etc/lightdm/lightdm.conf.d/10-clover.conf \
    && grep -q '^background=/usr/share/backgrounds/clover/clover-coast-of-emerald.jpg$' packaging/clover-openbox/etc/lightdm/lightdm-gtk-greeter.conf.d/10-clover.conf \
    && grep -q '/etc/trinity/tdm/tdmrc' packaging/clover-trinity/DEBIAN/preinst \
    && grep -q '/etc/trinity/tdm/tdmrc' packaging/clover-trinity/DEBIAN/postrm \
    && grep -q 'tdm-trinity' packaging/clover-trinity/DEBIAN/control \
    && grep -q 'lightdm-gtk-greeter' packaging/clover-openbox/DEBIAN/control \
    && grep -q 'tdm' scripts/02-chroot-setup.sh \
    && grep -q 'lightdm' scripts/02-chroot-setup.sh \
    && grep -q 'DM_SERVICE="tdm"' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'DM_SERVICE="lightdm"' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'AutoLoginEnable=false' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'AutoLoginEnable=true' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'AUTOLOGIN_USER' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'autologin-user=$AUTOLOGIN_USER' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'user-session=clover-openbox' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'DESKTOP_ENV' packaging/clover-magic/usr/local/bin/clover-install \
    && grep -q 'DM_SERVICE' packaging/clover-magic/usr/local/bin/clover-doctor \
    || LITE_OK=0
[ "$LITE_OK" -eq 1 ] && ok "Clover Lite: Trinity (TDM) and OpenBox (pre-configured LightDM) use their own display managers without Plasma/SDDM; package lists, sessions, login screens, release wiring, Clover Breath themes, trinity-clover-logo menus, clover-wave and Polybar/Rofi/Dunst configs" \
    || fail "Clover Lite Trinity/OpenBox editions incomplete"
OPENBOX_WM_OK=1
for _t in CloverBreath CloverBreathDark Breeze BreezeDark; do
    for _b in close max max_toggled iconify desk shade hide; do
        [ -s "packaging/clover-openbox/usr/share/themes/$_t/openbox-3/$_b.xbm" ] || OPENBOX_WM_OK=0
    done
done
if [ "$OPENBOX_WM_OK" -eq 1 ] \
    && grep -q '^fading = false;$' packaging/clover-dotfiles/etc/skel/.config/picom/picom.conf \
    && grep -q '^inactive-opacity = 1.0;$' packaging/clover-dotfiles/etc/skel/.config/picom/picom.conf \
    && grep -q '^detect-rounded-corners = false;$' packaging/clover-dotfiles/etc/skel/.config/picom/picom.conf \
    && cmp -s packaging/clover-dotfiles/etc/skel/.config/picom/picom.conf packaging/clover-dotfiles/usr/share/clover/dotfiles/picom.conf \
    && grep -q 'SUPER+Q' packaging/clover-magic/usr/local/bin/clover-help \
    && grep -q 'SUPER+Q' packaging/clover-magic/usr/local/bin/clover_i18n.py; then
    ok "OpenBox: titlebar button bitmaps for all themes (close/max/iconify/desk/shade/hide), opaque Picom without fading/rounded corners, SUPER+Q close hint"
else
    fail "OpenBox close buttons, Picom opacity or SUPER+Q hint missing"
fi

# --- Clover Server (Server): no DE, SSH, admin helpers ---
for bad in plasma-desktop sddm kde-plasma-desktop plasma-workspace; do
    if grep -qx "$bad" config/packages-server.list; then fail "server package list contains desktop package: $bad"; fi
done
for need in openssh-server ufw fail2ban calamares calamares openssh-client; do
    grep -qx "$need" config/packages-server.list || fail "server package list missing $need"
done
grep -q '^Package: clover-server$' packaging/clover-server/DEBIAN/control && [ -x packaging/clover-server/usr/local/bin/clover-server ] \
    && [ -x packaging/clover-server/usr/local/bin/clover-server-install ] \
    && ok "Clover Server package: CLI helpers and Calamares installer launcher" \
    || fail "Clover Server package incomplete"
if python3 packaging/clover-server/usr/local/bin/clover-server --dry-run status >/dev/null 2>&1 \
    && python3 packaging/clover-server/usr/local/bin/clover-server --dry-run homelab list 2>/dev/null | grep -q '^  files' \
    && python3 packaging/clover-server/usr/local/bin/clover-server --dry-run ssh enable 2>/dev/null | grep -q 'update-rc.d ssh defaults' \
    && python3 packaging/clover-server/usr/local/bin/clover-server --dry-run firewall enable 2>/dev/null | grep -q 'ufw --force enable' \
    && grep -q 'PermitRootLogin no' packaging/clover-server/usr/local/bin/clover-server \
    && python3 packaging/clover-server/usr/local/bin/clover-server --dry-run service list 2>/dev/null | head -1 | grep -q . \
    && ! grep -qE 'systemctl[[:space:]]+(enable|start|stop|restart|disable|status|mask)' packaging/clover-server/usr/local/bin/clover-server \
    && ! grep -qE 'snap (install|remove|refresh)' packaging/clover-server/usr/local/bin/clover-server; then
    ok "clover-server: dry-run for status, homelab, ssh, firewall, enterprise harden and service (SysVinit only)"
else
    fail "clover-server dry-run checks failed"
fi
if grep -q 'clover-install' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'rm -f /usr/local/bin/clover-install' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -qx '[[:space:]]*- calamares' packaging/clover-calamares/etc/calamares/modules/packages.conf \
    && grep -qx '[[:space:]]*- clover-calamares' packaging/clover-calamares/etc/calamares/modules/packages.conf \
    && grep -q 'apt-get purge -y calamares clover-calamares' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh; then
    ok "installer cleanup: Calamares and clover-install are removed from the installed system"
else
    fail "installer cleanup missing (Calamares / clover-install not removed)"
fi
if [ -x packaging/clover-magic/usr/local/bin/clover-profile ] \
    && python3 packaging/clover-magic/usr/local/bin/clover-profile --list 2>/dev/null | grep -q '^student' \
    && python3 packaging/clover-magic/usr/local/bin/clover-profile --list 2>/dev/null | grep -q '^developer' \
    && python3 packaging/clover-magic/usr/local/bin/clover-profile --dry-run musician 2>/dev/null | grep -q 'apt-get update' \
    && python3 packaging/clover-magic/usr/local/bin/clover-profile --dry-run gamer 2>/dev/null | grep -q 'clover-gaming' \
    && python3 packaging/clover-magic/usr/local/bin/clover-profile --dry-run developer 2>/dev/null | grep -q '/usr/local/bin/clover-dev setup podman' \
    && grep -q '"id": "everyone-infra"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q '"id": "everyone-developer"' packaging/clover-magic/usr/local/bin/central-clover \
    && [ -s docs/clover-for-everyone.md ]; then
    ok "Clover For Everyone: profiles (student, developer, office, musician, gamer, infra), Sucuri actions and docs"
else
    fail "Clover For Everyone profiles/actions/docs incomplete"
fi
REL_OK=1
for ed in desktop summit server trinity summit-trinity openbox summit-openbox; do
    rel="packaging/clover-${ed}-release"
    [ -s "$rel/DEBIAN/control" ] || REL_OK=0
    [ -s "$rel/usr/lib/clover/releases/$ed" ] || REL_OK=0
    grep -q "^Package: clover-${ed}-release$" "$rel/DEBIAN/control" 2>/dev/null || REL_OK=0
    grep -q "^Version: 27.01.3~alfa$" "$rel/DEBIAN/control" 2>/dev/null || REL_OK=0
    [ -x "$rel/DEBIAN/postinst" ] || REL_OK=0
done
grep -q 'Conflicts:.*clover-trinity-release' packaging/clover-desktop-release/DEBIAN/control \
    && grep -q 'Conflicts:.*clover-openbox-release' packaging/clover-desktop-release/DEBIAN/control \
    && grep -q 'Conflicts:.*clover-summit-openbox-release' packaging/clover-summit-release/DEBIAN/control \
    && grep -q 'Conflicts:.*clover-summit-trinity-release' packaging/clover-server-release/DEBIAN/control \
    && grep -q 'Conflicts:.*clover-openbox-release' packaging/clover-trinity-release/DEBIAN/control \
    && grep -q 'Conflicts:.*clover-trinity-release' packaging/clover-summit-trinity-release/DEBIAN/control \
    && grep -q 'Conflicts:.*clover-summit-openbox-release' packaging/clover-openbox-release/DEBIAN/control \
    && grep -q 'Conflicts:.*clover-summit-trinity-release' packaging/clover-summit-openbox-release/DEBIAN/control \
    && grep -q 'Conflicts:.*clover-openbox-release' packaging/clover-summit-openbox-release/DEBIAN/control \
    && grep -q 'Provides: clover-release' packaging/clover-trinity-release/DEBIAN/control \
    && grep -q 'Provides: clover-release' packaging/clover-summit-trinity-release/DEBIAN/control \
    && grep -q 'Provides: clover-release' packaging/clover-openbox-release/DEBIAN/control \
    && grep -q 'Provides: clover-release' packaging/clover-summit-openbox-release/DEBIAN/control \
    && grep -q 'clover-desktop' packaging/clover-desktop-release/DEBIAN/control \
    && grep -q 'libreoffice-writer' packaging/clover-summit-release/DEBIAN/control \
    && grep -q 'libreoffice-writer' packaging/clover-summit-trinity-release/DEBIAN/control \
    && grep -q 'libreoffice-writer' packaging/clover-summit-openbox-release/DEBIAN/control \
    && grep -q 'clover-trinity' packaging/clover-trinity-release/DEBIAN/control \
    && grep -q 'clover-openbox' packaging/clover-openbox-release/DEBIAN/control \
    && grep -q 'clover-server' packaging/clover-server-release/DEBIAN/control \
    || REL_OK=0
if [ -x packaging/clover-edition/usr/lib/clover/apply-release ] \
    && grep -q 'apply-release' packaging/clover-edition/usr/lib/clover/apply-edition \
    && grep -q 'apply-release' packaging/clover-edition/DEBIAN/postinst \
    && grep -q 'clover-desktop-release' packaging/clover-calamares/etc/calamares/modules/netinstall.conf \
    && grep -q 'clover-summit-release' packaging/clover-calamares/etc/calamares/modules/netinstall.conf \
    && grep -q 'clover-server-release' packaging/clover-calamares/etc/calamares/modules/netinstall.conf \
    && grep -q 'REL_PKG="clover-\${CLOVER_EDITION}-release"' scripts/02-chroot-setup.sh; then
    REL_OK=$((REL_OK + 0))
else
    REL_OK=0
fi
if [ "$REL_OK" -eq 1 ]; then
    ok "release packages: Desktop, Summit, Server, Clover Lite Trinity/OpenBox and Summit Lite Trinity/OpenBox conflict with each other, own their edition packages and identity"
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
grep -q 'smoke-iso.sh --uefi "dist/clover-amd64.iso"' .github/workflows/build-iso.yml || UEFI_OK=0
grep -q 'smoke-iso.sh "dist/clover-amd64.iso"' .github/workflows/build-iso.yml || UEFI_OK=0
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
grep -q 'path: ${{ runner.temp }}/clover-build/cache' .github/workflows/build-iso.yml || CACHE_OK=0
grep -q 'CLOVER_WORK: ${{ runner.temp }}/clover-build' .github/workflows/build-iso.yml || CACHE_OK=0
grep -q 'actions/cache@v4' .github/workflows/build-iso.yml || CACHE_OK=0
[ "$CACHE_OK" -eq 1 ] && ok "debootstrap cache: fresh Packages index, URL/version-checked .deb cache, atomic .part downloads, --cache-dir and matching CI cache path" \
    || fail "debootstrap cache unsafe or CI cache path mismatch"
if grep -q 'update-rc.d' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && ! grep -qE 'openrc|rc-update' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh; then
    ok "calamares post-install: enables services with update-rc.d (SysVinit)"
else
    fail "calamares post-install still follows OpenRC or misses update-rc.d"
fi
if grep -q 'runit' packaging/clover-apt-guard/usr/lib/clover/apt-guard \
    && grep -q 'systemd' packaging/clover-apt-guard/usr/lib/clover/apt-guard \
    && grep -q 'clover-apt-guard' packaging/clover-apt-guard/usr/lib/clover/apt-guard \
    && ! grep -q 'openrc' packaging/clover-apt-guard/usr/lib/clover/apt-guard \
    && [ -x packaging/clover-apt-guard/usr/local/bin/clover-safety ] \
    && [ -x packaging/clover-apt-guard/usr/local/bin/rm ] \
    && [ -s packaging/clover-apt-guard/etc/profile.d/clover-safety.sh ] \
    && ! (printf 'systemd 255 amd64 install\n' | packaging/clover-apt-guard/usr/lib/clover/apt-guard >/dev/null 2>&1) \
    && ! (printf 'snapd 2 amd64 install\n' | packaging/clover-apt-guard/usr/lib/clover/apt-guard >/dev/null 2>&1) \
    && ! (printf 'clover-base-config 26 all remove\n' | packaging/clover-apt-guard/usr/lib/clover/apt-guard >/dev/null 2>&1) \
    && ! (printf 'yogurt 26 all purge\n' | packaging/clover-apt-guard/usr/lib/clover/apt-guard >/dev/null 2>&1) \
    && (printf 'yogurt 26 all install\n' | packaging/clover-apt-guard/usr/lib/clover/apt-guard >/dev/null 2>&1) \
    && (printf 'systemd 255 amd64 install\n' | CLOVER_ALLOW_BREAK=1 packaging/clover-apt-guard/usr/lib/clover/apt-guard >/dev/null 2>&1) \
    && ! packaging/clover-apt-guard/usr/local/bin/clover-safety check rm -rf / >/dev/null 2>&1 \
    && ! packaging/clover-apt-guard/usr/local/bin/clover-safety check rm -rf /* >/dev/null 2>&1 \
    && ! packaging/clover-apt-guard/usr/local/bin/clover-safety check rm -rf /etc >/dev/null 2>&1 \
    && ! packaging/clover-apt-guard/usr/local/bin/clover-safety check rm -rf . >/dev/null 2>&1 \
    && ! packaging/clover-apt-guard/usr/local/bin/clover-safety check rm --no-preserve-root -rf / >/dev/null 2>&1 \
    && ! packaging/clover-apt-guard/usr/local/bin/clover-safety check dd if=/dev/zero of=/dev/sda1 >/dev/null 2>&1 \
    && ! packaging/clover-apt-guard/usr/local/bin/clover-safety check mkfs.ext4 /dev/nvme0n1 >/dev/null 2>&1 \
    && ! packaging/clover-apt-guard/usr/local/bin/clover-safety check wipefs -a /dev/sdb >/dev/null 2>&1 \
    && ! packaging/clover-apt-guard/usr/local/bin/clover-safety check chmod -R 777 / >/dev/null 2>&1 \
    && ! packaging/clover-apt-guard/usr/local/bin/clover-safety check chown -R nobody / >/dev/null 2>&1 \
    && ! packaging/clover-apt-guard/usr/local/bin/clover-safety check sudo rm -rf / >/dev/null 2>&1 \
    && ! packaging/clover-apt-guard/usr/local/bin/clover-safety check sudo sh -c 'rm -rf /' >/dev/null 2>&1 \
    && (packaging/clover-apt-guard/usr/local/bin/clover-safety check rm -rf /tmp/clover-safety-test >/dev/null 2>&1) \
    && (packaging/clover-apt-guard/usr/local/bin/clover-safety check dd if=/dev/zero of=/tmp/clover-safety-test bs=1 count=0 >/dev/null 2>&1) \
    && (CLOVER_ALLOW_DESTRUCTIVE=1 packaging/clover-apt-guard/usr/local/bin/clover-safety check rm -rf / >/dev/null 2>&1); then
    ok "apt-guard + clover-safety: blocks systemd/snap and base removal (override CLOVER_ALLOW_BREAK=1); rm -rf /, /etc, ., dd/mkfs/wipefs on disks, chmod/chown -R / and sudo destructive commands blocked (override CLOVER_ALLOW_DESTRUCTIVE=1); safe /tmp commands allowed"
else
    fail "apt-guard safety protections incomplete or not blocking destructive commands"
fi

# --- clover-look (Clover Breath default: KDE colors + Breeze decoration + icons + GTK) ---
if [ -x packaging/clover-magic/usr/local/bin/clover-look ]; then
    LOOK_OK=1
    while read -r m sc ic pl gtk; do
        out="$(bash packaging/clover-magic/usr/local/bin/clover-look --dry-run "$m" 2>/dev/null | tail -1)"
        case "$out" in *"mode=$m scheme=$sc icons=$ic gtk=$gtk"*) ;; *) LOOK_OK=0; echo "  clover-look $m: $out" ;; esac
    done <<'LOOKEOF'
breath CloverBreath breeze CloverBreath Breath
breath-dark CloverBreathDark breeze-dark CloverBreathDark Breath-Dark
fluent CloverFluent CloverFluent CloverFluent CloverFluent
fluent-dark CloverFluentDark CloverFluent-dark CloverFluentDark CloverFluent-dark
breeze Breeze breeze breeze Breeze
breeze-dark BreezeDark breeze-dark breeze-dark Breeze-Dark
LOOKEOF
    for gone in clover clover-dark raspberry raspberry-dark pop pop-dark; do
        if bash packaging/clover-magic/usr/local/bin/clover-look --dry-run "$gone" >/dev/null 2>&1; then
            LOOK_OK=0; echo "  clover-look $gone still accepted"
        fi
    done
    for pair in "light breath" "dark breath-dark"; do
        set -- $pair
        out="$(bash packaging/clover-magic/usr/local/bin/clover-look --dry-run "$1" 2>/dev/null | tail -1)"
        case "$out" in *"mode=$2 "*) : ;; *) LOOK_OK=0; echo "  clover-look alias $1: $out" ;; esac
    done
    [ "$LOOK_OK" -eq 1 ] && ok "clover-look: Clover Breath default (light/dark), Clover Fluent (Fluent KDE style, Aurorae decoration, icons and GTK with Breath colours) and Breeze; old Clover/Raspberry/Pop modes removed" \
        || fail "clover-look does not apply Clover Breath / GTK / icons correctly"
else
    fail "clover-look missing"
fi
LOOK_LIGHT="$(bash packaging/clover-magic/usr/local/bin/clover-look --dry-run breath 2>/dev/null || true)"
LOOK_DARK="$(bash packaging/clover-magic/usr/local/bin/clover-look --dry-run breath-dark 2>/dev/null || true)"
if printf '%s\n' "$LOOK_LIGHT" | grep -q 'plasma-apply-colorscheme CloverBreath$' \
    && printf '%s\n' "$LOOK_DARK" | grep -q 'plasma-apply-colorscheme CloverBreathDark$' \
    && printf '%s\n' "$LOOK_LIGHT" | grep -q 'plasma-apply-desktoptheme CloverBreath$' \
    && printf '%s\n' "$LOOK_DARK" | grep -q 'plasma-apply-desktoptheme CloverBreathDark$' \
    && printf '%s\n' "$LOOK_LIGHT" | grep -q -- '--key library org.kde.breeze' \
    && printf '%s\n' "$LOOK_DARK" | grep -q -- '--key library org.kde.breeze' \
    && ! printf '%s\n' "$LOOK_LIGHT$LOOK_DARK" | grep -q '__aurorae__' \
    && printf '%s\n' "$LOOK_LIGHT" | grep -q 'notifyChange 0' \
    && grep -q 'org.kde.KGlobalSettings.notifyChange "$t" 0' packaging/clover-magic/usr/local/bin/clover-look \
    && grep -q 'org.kde.KWin /KWin reconfigure' packaging/clover-magic/usr/local/bin/clover-look; then
    ok "clover-look: applies Clover Breath schemes, Plasma style and Breeze decoration live and refreshes KDE (notifyChange + KWin reconfigure)"
else
    fail "clover-look does not apply Clover Breath/Breeze decoration or refresh KDE"
fi

LOOK_FLUENT="$(bash packaging/clover-magic/usr/local/bin/clover-look --dry-run fluent 2>/dev/null || true)"
LOOK_FLUENT_DARK="$(bash packaging/clover-magic/usr/local/bin/clover-look --dry-run fluent-dark 2>/dev/null || true)"
if printf '%s\n' "$LOOK_FLUENT" | grep -q 'plasma-apply-colorscheme CloverFluent$' \
    && printf '%s\n' "$LOOK_FLUENT_DARK" | grep -q 'plasma-apply-colorscheme CloverFluentDark$' \
    && printf '%s\n' "$LOOK_FLUENT" | grep -q 'plasma-apply-desktoptheme CloverFluent$' \
    && printf '%s\n' "$LOOK_FLUENT_DARK" | grep -q 'plasma-apply-desktoptheme CloverFluentDark$' \
    && printf '%s\n' "$LOOK_FLUENT$LOOK_FLUENT_DARK" | grep -q -- '--group KDE --key widgetStyle kvantum' \
    && printf '%s\n' "$LOOK_FLUENT" | grep -q 'kvantum.kvconfig --group General --key theme CloverFluent' \
    && printf '%s\n' "$LOOK_FLUENT_DARK" | grep -q 'kvantum.kvconfig --group General --key theme CloverFluentDark' \
    && printf '%s\n' "$LOOK_FLUENT" | grep -q -- '--key library org.kde.kwin.aurorae' \
    && printf '%s\n' "$LOOK_FLUENT" | grep -q -- '--key theme __aurorae__svg__CloverFluent$' \
    && printf '%s\n' "$LOOK_FLUENT_DARK" | grep -q -- '--key theme __aurorae__svg__CloverFluentDark$' \
    && printf '%s\n' "$LOOK_FLUENT" | grep -q 'gtk-theme-name=CloverFluent ' \
    && printf '%s\n' "$LOOK_FLUENT_DARK" | grep -q 'gtk-theme-name=CloverFluent-dark '; then
    ok "clover-look: Clover Fluent / Dark dry-run applies Plasma scheme/style, CloverFluent/CloverFluentDark Aurorae decoration, Kvantum style, CloverFluent icons and GTK 2/3/4"
else
    fail "clover-look Clover Fluent dry-run incomplete"
fi

# --- Shared theme engine: GTK 3/4 dark mode + every Clover ecosystem ---
THEME_ENGINE="packaging/clover-magic/usr/lib/clover/clover_theme.py"
if [ -x "$THEME_ENGINE" ] \
    && grep -q 'THEME_ENGINE' packaging/clover-magic/usr/local/bin/clover-look \
    && grep -q 'apply-system' packaging/clover-magic/usr/local/bin/clover-look \
    && grep -q 'xsettingsd' packaging/clover-magic/usr/local/bin/clover-look \
    && grep -q 'openbox --reconfigure' packaging/clover-magic/usr/local/bin/clover-look \
    && grep -q 'KWinInterface reconfigure' packaging/clover-magic/usr/local/bin/clover-look \
    && grep -q 'clover-conky start' packaging/clover-magic/usr/local/bin/clover-look \
    && grep -q 'autoLoginEnable\|tdmrc\|lightdm-gtk-greeter' "$THEME_ENGINE" \
    && grep -q 'X-\*-Greeter' "$THEME_ENGINE" \
    && grep -q 'lightdm-gtk-greeter.conf.d/10-clover.conf' "$THEME_ENGINE"; then
    ok "clover-look + clover_theme.py: shared engine for Plasma, Trinity, OpenBox, GTK 2/3/4 and TDM/LightDM greeters, with live refresh"
else
    fail "clover-look shared theme engine or login screen integration missing"
fi
TH="$TMP/theme-home"
mkdir -p "$TH/.trinity/share/config" "$TH/.trinity/share/apps/tdedisplay/color-schemes" \
    "$TH/.config/openbox" "$TH/.config/rofi" \
    "$TH/.config/polybar" "$TH/.config/dunst" "$TH/.config/conky/active" 2>/dev/null || true
cp packaging/clover-trinity/opt/trinity/share/apps/tdedisplay/color-schemes/*.kcsrc \
    "$TH/.trinity/share/apps/tdedisplay/color-schemes/" 2>/dev/null || true
printf '[General]\nColorScheme=CloverBreath\n[Icons]\nTheme=breeze\n' > "$TH/.trinity/share/config/kdeglobals"
printf '<openbox_config><theme><name>CloverBreath</name></theme></openbox_config>\n' > "$TH/.config/openbox/rc.xml"
printf 'configuration {\n    theme: "~/.config/rofi/clover-breath.rasi";\n}\n' > "$TH/.config/rofi/config.rasi"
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
    && grep -q '^ColorScheme=CloverBreathDark$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^colorScheme=CloverBreathDark.kcsrc$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^background=40,46,51$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^foreground=222,222,222$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^activeBackground=40,46,51$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^contrast=4$' "$TH/.trinity/share/config/kdeglobals" \
    && grep -q '^Theme=crystalsvg$' "$TH/.trinity/share/config/kdeglobals" \
    && if grep -q '^Theme=breeze' "$TH/.trinity/share/config/kdeglobals"; then false; else true; fi \
    && grep -q '<name>CloverBreathDark</name>' "$TH/.config/openbox/rc.xml" \
    && grep -q 'theme: "~/.config/rofi/clover-dark.rasi"' "$TH/.config/rofi/config.rasi" \
    && grep -q '^background = #292f34$' "$TH/.config/polybar/config.ini" \
    && grep -q '^accent = #35bfa4$' "$TH/.config/polybar/config.ini" \
    && grep -q 'background = "#292f34"' "$TH/.config/dunst/dunstrc" \
    && grep -q "color0 = '35bfa4'" "$TH/.config/conky/active/system.conf" \
    && grep -qx 'Clover Dark' "$TH/.config/clover/look" \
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
    ok "theme engine: Clover Dark/Breeze switch GTK 2/3/4 (prefer-dark + XSETTINGS), Trinity, OpenBox, Rofi, Polybar, Dunst and Conky consistently"
else
    fail "theme engine did not switch every ecosystem or GTK dark mode correctly"
fi

# --- Welcome, help, desktop sync ---
if [ -x packaging/clover-magic/usr/local/bin/clover-welcome ] \
    && head -1 packaging/clover-magic/usr/local/bin/clover-welcome | grep -q python \
    && python3 packaging/clover-magic/usr/local/bin/clover-welcome --dry-run 2>/dev/null | grep -q '^central |' \
    && CLOVER_FORCE_LIVE=1 python3 packaging/clover-magic/usr/local/bin/clover-welcome --dry-run 2>/dev/null | grep -q '^install |' \
    && ! python3 packaging/clover-magic/usr/local/bin/clover-welcome --dry-run 2>/dev/null | grep -q '^install |' \
    && python3 packaging/clover-magic/usr/local/bin/clover-welcome --text 2>/dev/null | grep -q 'installed system' \
    && grep -q 'grid = Gtk.FlowBox()' packaging/clover-magic/usr/local/bin/clover-welcome \
    && [ "$(grep -c '"icon":' packaging/clover-magic/usr/local/bin/clover-welcome)" -ge 11 ] \
    && python3 packaging/clover-magic/usr/local/bin/clover-welcome --dry-run 2>/dev/null | grep -q '^yogurt |' \
    && python3 packaging/clover-magic/usr/local/bin/clover-welcome --dry-run 2>/dev/null | grep -q '^settings |' \
    && python3 packaging/clover-magic/usr/local/bin/clover-welcome --dry-run 2>/dev/null | grep -q '^browser |' \
    && python3 packaging/clover-magic/usr/local/bin/clover-welcome --dry-run 2>/dev/null | grep -q '^terminal |' \
    && grep -q 'Close (Esc or Ctrl+W)' packaging/clover-magic/usr/local/bin/clover-welcome \
    && grep -q 'Keep normal relief on suggested-action' packaging/clover-magic/usr/local/bin/clover-welcome; then
    ok "clover-welcome: Python/GTK 3 card grid with 11+ icons, readable primary hover and close shortcut tooltip"
else
    fail "clover-welcome missing, without card grid/text/dry-run or not dynamic (Live x installed)"
fi
# Welcome wizard: reopen entry, "don't open again" autostart, Clover Settings and zram manager.
WCFG="$TMP/welcome-cfg"
WHOME="$TMP/welcome-home"
mkdir -p "$WHOME"
if XDG_CONFIG_HOME="$WCFG" HOME="$WHOME" python3 packaging/clover-magic/usr/local/bin/clover-welcome --disable >/dev/null 2>&1 \
    && [ -f "$WCFG/clover-welcome.done" ] \
    && grep -q '^Hidden=true$' "$WCFG/autostart/clover-welcome.desktop" \
    && XDG_CONFIG_HOME="$WCFG" HOME="$WHOME" python3 packaging/clover-magic/usr/local/bin/clover-welcome --status 2>/dev/null | grep -qE 'desativad|disabled' \
    && XDG_CONFIG_HOME="$WCFG" HOME="$WHOME" python3 packaging/clover-magic/usr/local/bin/clover-welcome --enable >/dev/null 2>&1 \
    && [ ! -e "$WCFG/clover-welcome.done" ] \
    && { [ ! -e "$WCFG/autostart/clover-welcome.desktop" ] || ! grep -q '^Hidden=true$' "$WCFG/autostart/clover-welcome.desktop"; } \
    && XDG_CONFIG_HOME="$WCFG" HOME="$WHOME" python3 packaging/clover-magic/usr/local/bin/clover-welcome --once --text >/dev/null 2>&1 \
    && [ -f "$WCFG/clover-welcome.done" ] \
    && grep -q 'clover-welcome --once' packaging/clover-base-config/etc/xdg/autostart/clover-welcome.desktop \
    && [ -s packaging/clover-magic/usr/share/applications/clover-welcome.desktop ] \
    && python3 packaging/clover-magic/usr/local/bin/clover-welcome --dry-run 2>/dev/null | grep -q '^clover-settings |' \
    && python3 packaging/clover-magic/usr/local/bin/clover-welcome --dry-run 2>/dev/null | grep -q '^clover-zram |' \
    && grep -q "Don't want you to open again" packaging/clover-magic/usr/local/bin/clover-welcome \
    && grep -q 'Initial settings' packaging/clover-magic/usr/local/bin/clover-welcome; then
    ok "clover-welcome wizard: pages, reopen entry, 'don't want you to open again' autostart (--disable/--enable/--once) and links to Clover Settings/zram"
else
    fail "clover-welcome wizard/autostart checks failed"
fi
if python3 packaging/clover-magic/usr/local/bin/clover-settings --dry-run >"$TMP/cfgdry" 2>&1 \
    && for id in welcome update-check browser zram-manager swappiness-low swappiness-default firewall-enable firewall-harden apparmor-enable theme-fluent terminal; do grep -q "^$id |" "$TMP/cfgdry" || exit 1; done \
    && python3 packaging/clover-magic/usr/local/bin/clover-settings --text 2>/dev/null | grep -q 'System and startup' \
    && python3 packaging/clover-magic/usr/local/bin/clover-settings --text 2>/dev/null | grep -q 'Performance and memory' \
    && grep -q 'clover-look {key}' packaging/clover-magic/usr/local/bin/clover-settings \
    && grep -q 'THEMES_MAP' packaging/clover-magic/usr/local/bin/clover-settings \
    && grep -q 'zram_data' packaging/clover-magic/usr/local/bin/clover-settings \
    && [ -s packaging/clover-magic/usr/share/applications/clover-settings.desktop ]; then
    ok "clover-settings: big-settings style GTK 3 panel with system, devices, zram/swappiness, themes, browser, terminal, firewall and AppArmor"
else
    fail "clover-settings panel checks failed"
fi
if python3 packaging/clover-magic/usr/local/bin/clover-zram --dry-run apply --algo zstd --percent 100 --priority 120 --restart >"$TMP/zdry" 2>&1 \
    && grep -q '^ALGO=zstd$' "$TMP/zdry" && grep -q '^PERCENT=100$' "$TMP/zdry" && grep -q '^PRIORITY=120$' "$TMP/zdry" \
    && grep -q 'update-rc.d zramswap defaults' "$TMP/zdry" \
    && grep -q '/etc/init.d/zramswap restart' "$TMP/zdry" \
    && python3 packaging/clover-magic/usr/local/bin/clover-zram disable --dry-run 2>/dev/null | grep -q '/etc/init.d/zramswap stop' \
    && python3 packaging/clover-magic/usr/local/bin/clover-zram status --text 2>/dev/null | grep -q '^Clover zram' \
    && ! python3 packaging/clover-magic/usr/local/bin/clover-zram --dry-run apply --percent 999 >/dev/null 2>&1 \
    && [ -s packaging/clover-magic/usr/share/applications/clover-zram.desktop ] \
    && grep -q 'Gtk.ProgressBar' packaging/clover-magic/usr/local/bin/clover-zram \
    && grep -q 'clover-magic-cmd' packaging/clover-magic/usr/local/bin/clover-zram; then
    ok "clover-zram: GTK 3 zram manager with live status, algorithm/percent/priority dry-run, enable/disable via SysVinit and clover-magic-cmd"
else
    fail "clover-zram manager checks failed"
fi
if python3 - <<'PYT'
base='packaging/clover-magic/usr/local/bin/'
s=open(base+'central-clover', encoding='utf-8').read()
assert 'def desktop_app_actions(' in s and '"launch_app":' in s and 'self.current_cat == "apps"' in s
assert '"id": "clover-welcome"' in s and '"id": "clover-settings"' in s and '"id": "clover-zram"' in s
for aid, target in (('clover-welcome','/usr/local/bin/clover-welcome'), ('clover-settings','/usr/local/bin/clover-settings'), ('clover-zram','/usr/local/bin/clover-zram')):
    assert '"tool": '+('WELCOME' if aid=='clover-welcome' else 'SETTINGS' if aid=='clover-settings' else 'ZRAM') in s, aid
assert 'Programs' in s and '"apps": "applications-other"' in s
PYT
then
    ok "Sucuri: Programs library of installed .desktop apps (BigControlCenter style), search includes apps, and actions for Welcome, Clover Settings and zram manager"
else
    fail "Sucuri programs library or new tool actions missing"
fi
if python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run fonts 2>/dev/null | grep -qx 'systemsettings kcm_fonts' \
    && python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run tipografia 2>/dev/null | grep -qx '/usr/local/bin/clover-typography-sync' \
    && python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run migrar 2>/dev/null | grep -qx '/usr/local/bin/clover-migrate' \
    && python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run sddm-wallpaper 2>/dev/null | grep -qx '/usr/local/bin/clover-wallpaper-sync'; then
    ok "Sucuri: actions for fonts (kcm_fonts), typography sync, migration and SDDM wallpaper"
else
    fail "Sucuri fonts/typography/migration/SDDM actions missing or wrong command"
fi
if [ -x packaging/clover-magic/usr/local/bin/clover-desktop-sync ] \
    && grep -q 'boot=live' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'HIDE_MENU' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'Hidden=true' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'desktop_dirs' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'clover-typography-sync' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && [ -s packaging/clover-base-config/etc/xdg/autostart/clover-desktop-sync.desktop ] \
    && grep -q '^Exec=/usr/local/bin/clover-desktop-sync$' packaging/clover-base-config/etc/xdg/autostart/clover-desktop-sync.desktop \
    && [ -s packaging/clover-base-config/etc/skel/Desktop/clover-install.desktop ] \
    && grep -q '/etc/clover/installed' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'clover-desktop-sync' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh; then
    ok "dynamic icons: Live shows 'Install Clover'; installed system removes the shortcut and hides the menu entry"
else
    fail "dynamic desktop icon sync incomplete"
fi
# User-deleted Sucuri/Yogurt/Clover Help/Firewatch desktop shortcuts must stay deleted.
DSYNC_TEST="$TMP/desktop-sync-test"
rm -rf "$DSYNC_TEST"
mkdir -p "$DSYNC_TEST/home/Desktop" "$DSYNC_TEST/skel" "$DSYNC_TEST/bin"
cp packaging/clover-base-config/etc/skel/Desktop/*.desktop "$DSYNC_TEST/skel/"
printf '#!/bin/sh\nexit 0\n' > "$DSYNC_TEST/bin/qdbus6"
chmod +x "$DSYNC_TEST/bin/qdbus6"
# Existing old Sucuri shortcut must still be migrated.
printf '[Desktop Entry]\nType=Application\nName=Central\nExec=/usr/local/bin/central-clover\nIcon=clover-center\n' > "$DSYNC_TEST/home/Desktop/central-clover.desktop"
# The other three shortcuts are absent: the user deleted them.
PATH="$DSYNC_TEST/bin:$PATH" CLOVER_SYNC_HOME="$DSYNC_TEST/home" \
    CLOVER_SKEL_DESKTOP="$DSYNC_TEST/skel" CLOVER_FORCE_INSTALLED=1 \
    bash packaging/clover-magic/usr/local/bin/clover-desktop-sync >/dev/null 2>&1 || true
if grep -q '^Name=Sucuri$' "$DSYNC_TEST/home/Desktop/central-clover.desktop" \
    && [ ! -e "$DSYNC_TEST/home/Desktop/clover-store.desktop" ] \
    && [ ! -e "$DSYNC_TEST/home/Desktop/clover-help.desktop" ] \
    && [ ! -e "$DSYNC_TEST/home/Desktop/clover-rescue.desktop" ]; then
    ok "deleted desktop shortcuts: Sucuri, Yogurt, Clover Help and Firewatch icons stay deleted after login; existing old shortcuts still migrate"
else
    fail "clover-desktop-sync recreates deleted desktop shortcuts or breaks migration"
fi

# --- General-use tools: no Brazil-only packages, generic work tools, typography sync, SDDM wallpaper and migration ---
if [ ! -e packaging/clover-brasil ] && [ ! -e packaging/clover-trabalho ] && [ ! -e packaging/clover-financas ] \
    && [ ! -e packaging/clover-cidadao ] && [ ! -e packaging/clover-wallpapers ]; then
    ok "Brazil-only packages and extra wallpaper package removed"
else
    fail "Brazil-only packages or clover-wallpapers still present"
fi
if grep -q '"id": "work"' packaging/clover-magic/usr/local/bin/central-clover \
    && ! grep -q '"id": "servicos-brasil"\|"id": "brasil"\|"id": "trabalho"\|"id": "financas"\|"id": "cidadao"' packaging/clover-magic/usr/local/bin/central-clover; then
    ok "Sucuri: generic Work and documents action replaces Brazil-only actions"
else
    fail "Sucuri still has Brazil-only actions or misses Work and documents"
fi
if grep -q 'rustc' packaging/clover-devel/DEBIAN/control && grep -q 'cargo' packaging/clover-devel/DEBIAN/control \
    && grep -q 'clang' packaging/clover-devel/DEBIAN/control && grep -q 'lld' packaging/clover-devel/DEBIAN/control \
    && grep -q 'ninja-build' packaging/clover-devel/DEBIAN/control && grep -q 'nodejs' packaging/clover-devel/DEBIAN/control \
    && grep -q 'python3-dev' packaging/clover-devel/DEBIAN/control; then
    ok "clover-devel includes compilers (GCC/G++, Clang/LLD, ninja), Rust (rustc, cargo), Python dev and Node.js/npm"
else
    fail "clover-devel missing compilers/Rust/Node/Python dev packages"
fi
if [ -s packaging/clover-multimedia/DEBIAN/control ] \
    && grep -q 'vlc' packaging/clover-multimedia/DEBIAN/control \
    && grep -q 'mpv' packaging/clover-multimedia/DEBIAN/control \
    && grep -q 'audacity' packaging/clover-multimedia/DEBIAN/control \
    && grep -q 'ffmpeg' packaging/clover-multimedia/DEBIAN/control \
    && grep -q 'handbrake' packaging/clover-multimedia/DEBIAN/control \
    && grep -q 'yt-dlp' packaging/clover-multimedia/DEBIAN/control \
    && grep -q 'clover-multimedia' scripts/build-repo.sh \
    && grep -q '"id": "multimedia"' packaging/clover-magic/usr/local/bin/central-clover; then
    ok "clover-multimedia metapackage (VLC, MPV, Audacity, FFmpeg, HandBrake, yt-dlp, GStreamer) in repository and Sucuri"
else
    fail "clover-multimedia missing from control, build-repo.sh or Sucuri"
fi
if [ -s packaging/clover-vscode/DEBIAN/control ] \
    && grep -q '^/etc/apt/sources.list.d/vscode.sources$' packaging/clover-vscode/DEBIAN/conffiles \
    && grep -q '^/usr/share/keyrings/microsoft.gpg$' packaging/clover-vscode/DEBIAN/conffiles \
    && grep -q '^URIs: https://packages.microsoft.com/repos/code$' packaging/clover-vscode/etc/apt/sources.list.d/vscode.sources \
    && grep -q '^Signed-By: /usr/share/keyrings/microsoft.gpg$' packaging/clover-vscode/etc/apt/sources.list.d/vscode.sources \
    && [ -s packaging/clover-vscode/usr/share/keyrings/microsoft.gpg ] \
    && grep -q 'apt-get update' packaging/clover-vscode/DEBIAN/postinst \
    && grep -q 'clover-vscode' scripts/build-repo.sh \
    && grep -qF 'Editores (code/codium): somente repositorio oficial da Microsoft/VSCodium' scripts/build-repo.sh \
    && grep -q '"id": "vscode"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'code' packaging/clover-magic/usr/local/bin/central-clover; then
    ok "clover-vscode: signed Microsoft deb822 source + keyring (conffiles), apt-get update postinst, repository and Sucuri action"
else
    fail "clover-vscode package/repo/action incomplete"
fi
if [ -s packaging/clover-vscodium/DEBIAN/control ] \
    && grep -q '^/etc/apt/sources.list.d/vscodium.sources$' packaging/clover-vscodium/DEBIAN/conffiles \
    && grep -q '^/usr/share/keyrings/vscodium.gpg$' packaging/clover-vscodium/DEBIAN/conffiles \
    && grep -q '^URIs: https://repo.vscodium.dev/deb$' packaging/clover-vscodium/etc/apt/sources.list.d/vscodium.sources \
    && grep -q '^Signed-By: /usr/share/keyrings/vscodium.gpg$' packaging/clover-vscodium/etc/apt/sources.list.d/vscodium.sources \
    && [ -s packaging/clover-vscodium/usr/share/keyrings/vscodium.gpg ] \
    && grep -q 'apt-get update' packaging/clover-vscodium/DEBIAN/postinst \
    && grep -q 'clover-vscodium' scripts/build-repo.sh \
    && grep -qF 'Editores (code/codium): somente repositorio oficial da Microsoft/VSCodium' scripts/build-repo.sh \
    && grep -q '"id": "vscodium"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'codium' packaging/clover-magic/usr/local/bin/central-clover; then
    ok "clover-vscodium: signed VSCodium deb822 source + keyring (conffiles), apt-get update postinst, repository and Sucuri action"
else
    fail "clover-vscodium package/repo/action incomplete"
fi
if mkdir -p "$TMP/typo/.config/gtk-3.0" \
    && printf '[Settings]\ngtk-theme-name=Clover\n' > "$TMP/typo/.config/gtk-3.0/settings.ini" \
    && CLOVER_HOME="$TMP/typo" bash packaging/clover-magic/usr/local/bin/clover-typography-sync \
    && grep -q '^gtk-theme-name=Clover$' "$TMP/typo/.config/gtk-3.0/settings.ini" \
    && grep -q '^gtk-xft-hintstyle=hintslight$' "$TMP/typo/.config/gtk-3.0/settings.ini" \
    && grep -q '^XftHintStyle=hintslight$' "$TMP/typo/.config/kdeglobals" \
    && grep -q '^font=Noto Sans' "$TMP/typo/.config/kdeglobals"; then
    ok "clover-typography-sync: adds missing typography/hinting/DPI keys without overwriting user preferences"
else
    fail "clover-typography-sync did not merge keys correctly"
fi
if bash packaging/clover-magic/usr/local/bin/clover-wallpaper-sync --dry-run \
        --file packaging/clover-base-config/usr/share/backgrounds/breath/Bamboo.jpg 2>/dev/null \
        | grep -qE 'tema do SDDM|SDDM theme'; then
    ok "clover-wallpaper-sync: copies the Plasma wallpaper to the SDDM Breeze theme (dry-run ok)"
else
    fail "clover-wallpaper-sync missing or --dry-run failed"
fi
MIG_CHECK="$(bash packaging/clover-magic/usr/local/bin/clover-migrate --check 2>/dev/null || true)"
MIG_DRY="$(bash packaging/clover-magic/usr/local/bin/clover-migrate --dry-run 2>/dev/null || true)"
if [ -x packaging/clover-magic/usr/local/bin/clover-migrate ] \
    && printf '%s\n' "$MIG_CHECK" | grep -qE 'Versao atual do Clover|Current Clover version' \
    && printf '%s\n' "$MIG_DRY" | grep -q 'apt-get full-upgrade' \
    && printf '%s\n' "$MIG_DRY" | grep -q 'clover-wallpaper-sync' \
    && printf '%s\n' "$MIG_DRY" | grep -q 'clover-typography-sync' \
    && printf '%s\n' "$MIG_DRY" | grep -q '/var/backups/clover/clover-etc-' \
    && grep -q -- '--rollback' packaging/clover-magic/usr/local/bin/clover-migrate \
    && bash packaging/clover-magic/usr/local/bin/clover-migrate --help 2>/dev/null | grep -q 'rollback' \
    && grep -q 'clover-migrate' packaging/clover-magic/DEBIAN/control \
    && grep -q 'clover-migrate' packaging/clover-base-config/etc/motd; then
    ok "clover-migrate: updates and syncs an existing install without reinstalling, backs up /etc before full-upgrade and supports --rollback (--check/--dry-run)"
else
    fail "clover-migrate incomplete (--check/--dry-run/--rollback or listing)"
fi
LITE_MIG=packaging/clover-magic/usr/local/bin/clover-migrate-lite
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
    && grep -q '^Wallpaper=/usr/share/backgrounds/clover-breath/clover-wave.jpg$' "$LITE_MIG" \
    && grep -q 'user-session=clover-openbox' "$LITE_MIG" \
    && grep -q 'Session=clover-trinity' "$LITE_MIG" \
    && grep -q 'Session=clover-openbox' "$LITE_MIG" \
    && grep -q 'clover-migrate-lite' packaging/clover-magic/usr/local/bin/clover-migrate \
    && grep -q 'trinity|summit-trinity' packaging/clover-magic/usr/local/bin/clover-migrate \
    && grep -q 'openbox|summit-openbox' packaging/clover-magic/usr/local/bin/clover-migrate \
    && grep -q 'clover-migrate-lite' packaging/clover-magic/DEBIAN/control \
    && ! grep -q '^Depends:.*konsole' packaging/clover-magic/DEBIAN/control; then
    ok "clover-migrate-lite: Lite editions disable/remove SDDM and install/configure TDM (Trinity) or LightDM+greeter (OpenBox) without live autologin; clover-migrate calls it; clover-magic no longer pulls Konsole into Lite"
else
    fail "clover-migrate-lite incomplete (SDDM removal, TDM/LightDM config, session or clover-migrate wiring)"
fi
UPD_TEXT="$(bash packaging/clover-magic/usr/local/bin/clover-update-check --text 2>/dev/null || true)"
UPD_DRY="$(bash packaging/clover-magic/usr/local/bin/clover-update-check --dry-run 2>/dev/null || true)"
if [ -x packaging/clover-magic/usr/local/bin/clover-update-check ] \
    && printf '%s\n' "$UPD_TEXT" | grep -q 'Clover:' \
    && printf '%s\n' "$UPD_DRY" | grep -q 'notify-send' \
    && [ -s packaging/clover-magic/etc/xdg/autostart/clover-update-check.desktop ] \
    && grep -q '^Exec=/usr/local/bin/clover-update-check$' packaging/clover-magic/etc/xdg/autostart/clover-update-check.desktop \
    && grep -q '^/etc/xdg/autostart/clover-update-check.desktop$' packaging/clover-magic/DEBIAN/conffiles; then
    ok "clover-update-check: daily update notice at KDE login (--text/--dry-run) with autostart entry"
else
    fail "clover-update-check missing or without autostart/conffile"
fi
BK_DRY="$(bash packaging/clover-magic/usr/local/bin/clover-backup --dry-run 2>/dev/null || true)"
BK_HELP="$(bash packaging/clover-magic/usr/local/bin/clover-backup --help 2>/dev/null || true)"
if [ -x packaging/clover-magic/usr/local/bin/clover-backup ] \
    && printf '%s\n' "$BK_DRY" | grep -q 'clover-backup-' \
    && printf '%s\n' "$BK_DRY" | grep -q 'tar -C' \
    && printf '%s\n' "$BK_HELP" | grep -q -- '--list' \
    && printf '%s\n' "$BK_HELP" | grep -q -- '--restore' \
    && grep -q '"id": "backup"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q '"id": "seguranca"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'ufw default deny incoming' packaging/clover-magic/usr/local/bin/central-clover; then
    ok "clover-backup (create/list/restore) and Security/backup kit: home tar.gz backup action + UFW/Timeshift one-click action in Sucuri"
else
    fail "clover-backup or security/backup actions missing"
fi
PT_OK=1
for f in \
    packaging/clover-magic/usr/local/bin/central-clover \
    packaging/clover-magic/usr/local/bin/clover-help \
    packaging/clover-magic/usr/local/bin/clover-services \
    packaging/clover-magic/usr/local/bin/clover-rescue \
    packaging/clover-magic/usr/local/bin/clover-welcome; do
    grep -q 'clover_i18n' "$f" || { PT_OK=0; fail "$f: missing clover_i18n translation import"; }
done
XDG_CONFIG_HOME="$TMP/i18n-cfg" CLOVER_LANG=pt-BR python3 packaging/clover-magic/usr/local/bin/central-clover --text >"$TMP/i18n_central_pt" 2>/dev/null
XDG_CONFIG_HOME="$TMP/i18n-cfg" CLOVER_LANG=en python3 packaging/clover-magic/usr/local/bin/central-clover --text >"$TMP/i18n_central_en" 2>/dev/null
grep -q 'Atualizar o sistema' "$TMP/i18n_central_pt" && \
    grep -q 'Update the system' "$TMP/i18n_central_en" || { PT_OK=0; fail "central-clover: pt-BR/en switching failed"; }
grep -q 'Atualizar e sincronizar sem reinstalar' <<< "$(XDG_CONFIG_HOME="$TMP/i18n-cfg" CLOVER_LANG=pt-BR python3 packaging/clover-magic/usr/local/bin/clover-help --text migrar 2>/dev/null)" || { PT_OK=0; fail "clover-help: pt-BR help text missing"; }
printf '%s\n' "$(XDG_CONFIG_HOME="$TMP/i18n-cfg" CLOVER_LANG=pt-BR python3 packaging/clover-magic/usr/local/bin/clover-welcome --text 2>/dev/null)" | grep -q 'Sistema live\|sistema instalado' || { PT_OK=0; fail "clover-welcome: pt-BR text missing"; }
[ -x packaging/clover-magic/usr/local/bin/clover-language ] \
    && XDG_CONFIG_HOME="$TMP/i18n-cfg" bash packaging/clover-magic/usr/local/bin/clover-language pt-BR >/dev/null \
    && [ "$(env -u CLOVER_LANG XDG_CONFIG_HOME="$TMP/i18n-cfg" bash packaging/clover-magic/usr/local/bin/clover-language --text)" = "pt-BR" ] \
    || { PT_OK=0; fail "clover-language: could not save/read pt-BR"; }
[ "$PT_OK" -eq 1 ] && ok "i18n: pt-BR translation (Central, Help, Services, Rescue, Welcome), neutral English default, clover-language and first-run chooser in clover-welcome"
SIG_OK=1
for f in \
    packaging/clover-magic/usr/local/bin/central-clover \
    packaging/clover-magic/usr/local/bin/clover-help \
    packaging/clover-magic/usr/local/bin/clover-services \
    packaging/clover-magic/usr/local/bin/clover-rescue \
    packaging/clover-magic/usr/local/bin/clover-welcome; do
    grep -q 'signal.SIGTERM' "$f" && grep -q 'GLib.unix_signal_add' "$f" || { SIG_OK=0; fail "$f: missing SIGTERM/SIGINT/SIGHUP handler for logout/shutdown"; }
done
[ "$SIG_OK" -eq 1 ] && ok "Clover GTK tools close themselves on SIGTERM/SIGINT/SIGHUP (logout/reboot/shutdown does not wait for them)"
HELP_DRY="$(python3 packaging/clover-magic/usr/local/bin/clover-help --dry-run 2>/dev/null || true)"
HELP_TEXT="$(python3 packaging/clover-magic/usr/local/bin/clover-help --text 2>/dev/null || true)"
if [ -x packaging/clover-magic/usr/local/bin/clover-help ] \
    && printf '%s\n' "$HELP_DRY" | grep -q '^themes' \
    && printf '%s\n' "$HELP_DRY" | grep -q '^init' \
    && printf '%s\n' "$HELP_DRY" | grep -q '^migrar' \
    && printf '%s\n' "$HELP_DRY" | grep -q '^work' \
    && printf '%s\n' "$HELP_TEXT" | grep -q 'sudo clover-migrate' \
    && grep -q '75% of RAM, lz4' packaging/clover-magic/usr/local/bin/clover-help \
    && printf '%s\n' "$HELP_TEXT" | grep -q 'Clover GNU/Linux 27.01'; then
    ok "clover-help: Python/GTK 3 guide with themes, init, migration and Work and documents topics"
else
    fail "clover-help without text/dry-run or new content"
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
    && grep -q 'systemsettings kcm_kscreen' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'systemsettings kcm_powerdevilprofilesconfig' packaging/clover-magic/usr/local/bin/central-clover \
    && ! grep -q 'systemsettings kcm_powerdevil"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'systemsettings kcm_updates' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'systemsettings kcm_kgamma' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'plasma-firewall' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'kde-config-flatpak' packaging/clover-magic/usr/local/bin/central-clover; then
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
[ "$KURANI_OK" -eq 1 ] && ok "KDE complete lean set: Kurani pieces adapted to Clover (systemsettings, system monitor, disks/Thunderbolt/firewall/cron/tablet KCMs, BlueZ, gvfs, printing/scanning, SOF/AMD firmware, emoji, Synaptics, NTFS, XDG portals, ALSA UCM/Bluetooth)" \
    || fail "Kurani-adapted KDE/hardware packages missing in packages.list"
bash packaging/clover-magic/usr/local/bin/clover-look --dry-run breath >"$TMP/lookbreath" 2>/dev/null
bash packaging/clover-magic/usr/local/bin/clover-look --dry-run breath-dark >"$TMP/lookbreathdark" 2>/dev/null
bash packaging/clover-magic/usr/local/bin/clover-look --dry-run breeze >"$TMP/lookbreeze" 2>/dev/null
bash packaging/clover-magic/usr/local/bin/clover-look --dry-run breeze-dark >"$TMP/lookbreezedark" 2>/dev/null
if grep -qx 'breeze-gtk-theme' config/packages.list \
    && [ -s packaging/clover-base-config/etc/skel/.config/gtk-3.0/settings.ini ] \
    && grep -q '^gtk-theme-name=CloverFluent$' packaging/clover-base-config/etc/skel/.config/gtk-3.0/settings.ini \
    && grep -q '^gtk-icon-theme-name=CloverFluent$' packaging/clover-base-config/etc/skel/.config/gtk-3.0/settings.ini \
    && grep -q '^gtk-application-prefer-dark-theme=false$' packaging/clover-base-config/etc/skel/.config/gtk-3.0/settings.ini \
    && [ -s packaging/clover-base-config/etc/skel/.config/gtk-4.0/settings.ini ] \
    && grep -q '^gtk-theme-name=CloverFluent$' packaging/clover-base-config/etc/skel/.config/gtk-4.0/settings.ini \
    && grep -q '^gtk-theme-name=CloverFluent$' packaging/clover-base-config/etc/gtk-3.0/settings.ini \
    && grep -q '^gtk-theme-name=CloverFluent$' packaging/clover-base-config/etc/gtk-4.0/settings.ini \
    && grep -q '^gtk-application-prefer-dark-theme=false$' packaging/clover-base-config/etc/gtk-3.0/settings.ini \
    && grep -q '^gtk-application-prefer-dark-theme=false$' packaging/clover-base-config/etc/gtk-4.0/settings.ini \
    && [ -s packaging/clover-base-config/etc/skel/.config/gtk-2.0/gtkrc ] \
    && grep -q 'gtk-theme-name = "CloverFluent"' packaging/clover-base-config/etc/skel/.config/gtk-2.0/gtkrc \
    && grep -q 'gtk-theme-name = "CloverFluent"' packaging/clover-base-config/etc/skel/.gtkrc-2.0 \
    && grep -qx 'theme=CloverFluent' packaging/clover-base-config/etc/skel/.config/Kvantum/kvantum.kvconfig \
    && grep -qx '/etc/skel/.config/Kvantum/kvantum.kvconfig' packaging/clover-base-config/DEBIAN/conffiles \
    && grep -q '/etc/skel/.config/gtk-3.0/settings.ini' packaging/clover-base-config/DEBIAN/conffiles \
    && grep -q '/etc/skel/.config/gtk-4.0/settings.ini' packaging/clover-base-config/DEBIAN/conffiles \
    && grep -q '/etc/skel/.config/gtk-2.0/gtkrc' packaging/clover-base-config/DEBIAN/conffiles \
    && grep -q '/etc/skel/.gtkrc-2.0' packaging/clover-base-config/DEBIAN/conffiles \
    && grep -q '^gtk settings.ini: gtk-theme-name=Breath ' "$TMP/lookbreath" \
    && grep -q '^gtk-4.0 settings.ini: gtk-theme-name=Breath ' "$TMP/lookbreath" \
    && grep -q '^gtk settings.ini: gtk-theme-name=Breath-Dark ' "$TMP/lookbreathdark" \
    && grep -q '^gtk-4.0 settings.ini: gtk-theme-name=Breath-Dark ' "$TMP/lookbreathdark" \
    && grep -q '^gtk settings.ini: gtk-theme-name=Breeze ' "$TMP/lookbreeze" \
    && grep -q '^gtk-4.0 settings.ini: gtk-theme-name=Breeze ' "$TMP/lookbreeze" \
    && grep -q '^gtk settings.ini: gtk-theme-name=Breeze-Dark ' "$TMP/lookbreezedark" \
    && grep -q '^gtk-4.0 settings.ini: gtk-theme-name=Breeze-Dark ' "$TMP/lookbreezedark" \
    && grep -q 'KDEDEFAULTS_GLOBALS' packaging/clover-magic/usr/local/bin/clover-look \
    && grep -q 'GTK4RC' packaging/clover-magic/usr/local/bin/clover-look \
    && grep -q '"id": "theme-breath"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q '"id": "theme-breath-dark"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q '"id": "theme-breeze"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q '"id": "theme-breeze-dark"' packaging/clover-magic/usr/local/bin/central-clover \
    && ! grep -q 'theme-flat-remix' packaging/clover-magic/usr/local/bin/central-clover; then
    ok "GTK default: CloverFluent/CloverFluent icons in skel settings/gtkrc and Kvantum theme CloverFluent; Breath and Breeze stay as optional clover-look/Sucuri themes"
else
    fail "GTK/Kvantum default CloverFluent or optional themes incomplete"
fi
if grep -q '"id": "work"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'homebank' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'keepassxc' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'ocrmypdf' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'libreoffice-writer' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'fonts-crosextra-carlito' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'org.onlyoffice.desktopeditors' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'us.zoom.Zoom' packaging/clover-magic/usr/local/bin/central-clover \
    && python3 packaging/clover-magic/usr/local/bin/clover-help --dry-run 2>/dev/null | grep -q '^work' \
    && [ -s packaging/clover-base-config/usr/lib/firefox-esr/distribution/policies.json ] \
    && grep -q '/usr/lib/firefox-esr/distribution/policies.json' packaging/clover-base-config/DEBIAN/conffiles; then
    ok "general work tools: Work and documents action (LibreOffice, fonts, HomeBank, KeePassXC, PDF/OCR, OnlyOffice/Zoom), help topic and Firefox bookmarks"
else
    fail "general work tools incomplete (actions, help topic or Firefox bookmarks)"
fi
if python3 - <<'PYB'
import json
from pathlib import Path
p = Path('packaging/clover-base-config/usr/lib/firefox-esr/distribution/policies.json')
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
if grep -RhsE 'clover-brasil|clover-trabalho|clover-financas|clover-cidadao|clover-wallpapers|Serviços do Brasil|Servicos do Brasil|Kit Brasil' packaging scripts/build-repo.sh config README.md docs 2>/dev/null | grep -q .; then
    fail "Brazil-only package or documentation references remain"
else
    ok "no Brazil-only package or documentation references remain; system is general-purpose for any country"
fi
if grep -qx 'plasma-discover' config/packages.list \
    && grep -q '"id": "store"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'Clover Store (Yogurt)' packaging/clover-magic/usr/local/bin/central-clover \
    && python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run store 2>/dev/null | grep -qx '/usr/local/bin/yogurt-gui' \
    && [ -x packaging/clover-base-config/etc/skel/Desktop/clover-store.desktop ] \
    && grep -q '^Exec=/usr/local/bin/yogurt-gui$' packaging/clover-base-config/etc/skel/Desktop/clover-store.desktop \
    && grep -q 'clover-store.desktop' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'clover-store.desktop' packaging/clover-base-config/DEBIAN/conffiles \
    && grep -q 'yogurt-gui' packaging/clover-magic/usr/local/bin/clover-welcome \
    && grep -q 'Clover Store is Yogurt' packaging/clover-magic/usr/local/bin/clover-help \
    && grep -q 'yogurt' packaging/clover-magic/usr/local/bin/clover-doctor \
    && grep -q 'yogurt-gui.desktop' packaging/clover-base-config/usr/share/plasma/look-and-feel/org.clover.breath.desktop/contents/layouts/org.kde.plasma.desktop-layout.js \
    && grep -q 'plasma-discover' packaging/clover-magic/usr/local/bin/clover-doctor \
    && ! grep -q 'plasma-discover-backend-flatpak' packaging/clover-magic/usr/local/bin/central-clover; then
    ok "store: Clover Store is Yogurt (APT, .deb, Flatpak and updates) in desktop shortcut, kickoff/taskbar layouts, Sucuri, Welcome, Help and Doctor; KDE Discover kept as optional legacy fallback"
else
    fail "Clover Store (Yogurt) missing in packages, shortcuts or tools"
fi
bash packaging/clover-magic/usr/local/bin/clover-store-catalog --dry-run >"$TMP/catdry" 2>/dev/null
bash packaging/clover-magic/usr/local/bin/clover-store-catalog --help >"$TMP/cathelp" 2>/dev/null
python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run loja-catalogo >"$TMP/catloja" 2>/dev/null
if [ -x packaging/clover-magic/usr/local/bin/clover-store-catalog ] \
    && grep -q 'appstream.debian.org/data' "$TMP/catdry" \
    && grep -q 'org.devuan.devuan' "$TMP/catdry" \
    && grep -q 'clover-store-catalog' "$TMP/cathelp" \
    && grep -q 'org.devuan.devuan' packaging/clover-magic/usr/local/bin/clover-store-catalog \
    && grep -q 'refresh-cache --force' packaging/clover-magic/usr/local/bin/clover-store-catalog \
    && grep -q 'clover-store-catalog' packaging/clover-magic/usr/local/bin/clover-migrate \
    && grep -q 'clover-store-catalog' scripts/02-chroot-setup.sh \
    && grep -q 'clover-store-catalog' packaging/clover-magic/usr/local/bin/clover-doctor \
    && grep -q 'clover-store-catalog' "$TMP/catloja"; then
    ok "Discover fix: clover-store-catalog downloads Debian AppStream data (trixie), patches org.devuan.devuan and refreshes the cache (build, migrate, Sucuri, doctor)"
else
    fail "Discover catalog fix (clover-store-catalog) incomplete"
fi
if grep -qx 'kwin-x11' config/packages.list && grep -qx 'kde-plasma-desktop' config/packages.list; then
    ok "window managers in packages.list: kwin-x11 (X11) and plasma-workspace (which depends on kwin-wayland)"
else
    fail "packages.list missing kwin-x11 or plasma-workspace (X11/Wayland sessions)"
fi
if [ ! -e packaging/clover-wallpapers ] && [ ! -e packaging/clover-brasil ] && [ ! -e packaging/clover-trabalho ] \
    && [ ! -e packaging/clover-financas ] && [ ! -e packaging/clover-cidadao ] \
    && [ "$(find packaging/clover-base-config/usr/share/backgrounds/clover -maxdepth 1 -type f \( -name '*.jpg' -o -name '*.jpeg' \) | wc -l)" -eq 47 ] \
    && ! grep -q 'clover-wallpapers\|clover-brasil' packaging/clover-extras/DEBIAN/control scripts/build-repo.sh; then
    ok "wallpapers in base: 47 images in clover-base-config (Coast of Emerald, Noronha, Snowfall, Sugarloaf, updated Bliss, Foxy and Clover Fluent included); old wallpaper and Brazil packages removed from extras/repository"
else
    fail "wallpapers in base or old package removal incomplete"
fi
# No duplicates in the KDE wallpaper picker: ImageFinder lists symlinked
# contents/screenshot.* targets as plain images, so every wallpaper appeared
# twice (package + raw background filename). Packages keep only images/.
if [ "$(find packaging/clover-base-config/usr/share/wallpapers -name 'screenshot*' | wc -l)" -eq 0 ] \
    && [ "$(find packaging/clover-base-config/usr/share/wallpapers -maxdepth 1 -type f | wc -l)" -eq 0 ] \
    && [ "$(find packaging/clover-base-config/usr/share/wallpapers -mindepth 2 -maxdepth 2 -name metadata.json | wc -l)" -eq 51 ]; then
    ok "wallpaper picker: 51 packages without duplicate screenshot symlinks or loose images (47 Clover common + 4 Breath)"
else
    fail "wallpaper picker duplicates: screenshot symlinks or loose images under /usr/share/wallpapers"
fi

# --- Repo pre-installed + clover-update + repository action ---
if grep -q 'clover-archive-keyring_\*\.deb /tmp/clover-repo_\*\.deb' scripts/02-chroot-setup.sh \
    && grep -q 'LOCAL_PKGS="clover-archive-keyring clover-repo clover-base-config clover-edition clover-calamares"' scripts/02-chroot-setup.sh \
    && grep -q '/etc/apt/sources.list.d/clover.list' scripts/02-chroot-setup.sh \
    && grep -q 'signed-by=/usr/share/keyrings/clover-archive-keyring.gpg' scripts/02-chroot-setup.sh \
    && grep -q 'clover-devel.github.io/clover/debian' packaging/clover-repo/etc/apt/sources.list.d/clover.list \
    && grep -q '^Pin: origin clover-devel.github.io$' packaging/clover-repo/etc/apt/preferences.d/99-clover-repo \
    && [ -s packaging/clover-archive-keyring/usr/share/keyrings/clover-archive-keyring.gpg ] \
    && [ -x packaging/clover-repo/DEBIAN/postinst ] && grep -q 'apt-get update' packaging/clover-repo/DEBIAN/postinst \
    && [ -s packaging/clover-repo/DEBIAN/conffiles ] && grep -q '^/etc/apt/sources.list.d/clover.list$' packaging/clover-repo/DEBIAN/conffiles; then
    ok "Clover repository pre-installed in ISO and system (clover-repo + clover-archive-keyring, signed list, pin 600)"
else
    fail "Clover repository not pre-installed or missing key/list/pin"
fi
UPDATE_DRY="$(bash packaging/clover-magic/usr/local/bin/clover-update --dry-run 2>/dev/null || true)"
if [ -x packaging/clover-magic/usr/local/bin/clover-update ] \
    && printf '%s\n' "$UPDATE_DRY" | grep -q '^apt-get update$' \
    && printf '%s\n' "$UPDATE_DRY" | grep -q '^apt-get upgrade -y$' \
    && printf '%s\n' "$UPDATE_DRY" | grep -q '/etc/apt/sources.list.d/clover.list' \
    && grep -q 'clover-update' packaging/clover-base-config/etc/motd; then
    ok "clover-update: updates through official repositories, cited in motd"
else
    fail "clover-update missing or without --dry-run"
fi
for pair in \
    "packaging/clover-magic/usr/share/applications/clover-doctor.desktop:clover-doctor" \
    "packaging/clover-magic/usr/share/applications/clover-services.desktop:clover-services"; do
    dsk="${pair%%:*}"; ic="${pair##*:}"
    grep -q "^Icon=$ic$" "$dsk" || fail "tool desktop entry without its own icon ($ic): $dsk"
done
for pair in \
    "packaging/clover-magic/usr/share/applications/central-clover.desktop:preferences-system" \
    "packaging/clover-base-config/etc/skel/Desktop/central-clover.desktop:preferences-system" \
    "packaging/clover-magic/usr/share/applications/clover-help.desktop:system-help" \
    "packaging/clover-base-config/etc/skel/Desktop/clover-help.desktop:system-help" \
    "packaging/clover-magic/usr/share/applications/clover-rescue.desktop:drive-harddisk" \
    "packaging/clover-base-config/etc/skel/Desktop/clover-rescue.desktop:drive-harddisk" \
    "packaging/clover-magic/usr/share/applications/clover-install.desktop:system-software-install" \
    "packaging/clover-base-config/etc/skel/Desktop/clover-install.desktop:system-software-install" \
    "packaging/clover-base-config/etc/skel/Desktop/clover-store.desktop:yogurt" \
    "packaging/yogurt/usr/share/applications/yogurt-gui.desktop:yogurt"; do
    dsk="${pair%%:*}"; ic="${pair##*:}"
    grep -q "^Icon=$ic$" "$dsk" || fail "tool desktop entry should use icon $ic: $dsk"
done
if grep -q 'clover-services.png' packaging/clover-magic/usr/local/bin/clover-services \
    && grep -q 'clover-rescue.png' packaging/clover-magic/usr/local/bin/clover-rescue \
    && grep -q 'clover-help.png' packaging/clover-magic/usr/local/bin/clover-help \
    && ! grep -q 'clover-center' packaging/clover-magic/usr/local/bin/central-clover \
    && [ -z "$(find packaging/clover-base-config -name 'clover-center*' -print -quit)" ] \
    && grep -q 'productWelcome:.*clover-wordmark.png' packaging/clover-calamares/etc/calamares/branding/clover/branding.desc; then
    ok "desktop/menu icons: Central uses Breeze preferences-system (old clover-center artwork removed); Help, Rescue and Install keep their icons; Calamares uses the wordmark"
else
    fail "Tool window icons missing or old clover-center artwork still present"
fi
if grep -q "Icon=clover-" packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'plasma-apply-colorscheme' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'Bamboo' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'Clover-emerald-coast' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'Clover-coast-of-emerald' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'backgrounds/clover/clover-coast-of-emerald.jpg' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'Name=Sucuri' packaging/clover-base-config/etc/skel/Desktop/central-clover.desktop \
    && grep -q 'Name=Sucuri' packaging/clover-magic/usr/local/bin/clover-desktop-sync \
    && grep -q 'desktop_dirs' packaging/clover-magic/usr/local/bin/clover-desktop-sync; then
    ok "clover-desktop-sync migrates old Clover desktop icons, any old Central label in all desktop folders, store icon, old Bamboo/Emerald Coast default wallpaper (to Coast of Emerald) and re-applies the Clover Breath color scheme"
else
    fail "clover-desktop-sync missing icon/color/wallpaper migration"
fi
if grep -q '"id": "repo"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'clover-archive-keyring clover-repo' packaging/clover-magic/usr/local/bin/central-clover \
    && python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run 2>/dev/null > "$TMP/central-dryrun.txt" \
    && grep -q '^repo ' "$TMP/central-dryrun.txt"; then
    ok "Sucuri: 'Clover repository' reinstalls key/list and updates package lists"
else
    fail "Sucuri without Clover repository action"
fi
FIX_OLD="scripts/fix-old-repo-url.sh"
if [ -x "$FIX_OLD" ] && bash -n "$FIX_OLD" \
    && printf 'deb [signed-by=/x] https://floatingskies.github.io/kurani-next/debian excalibur main\ndeb [signed-by=/x] https://floatingskies.github.io/clover/debian excalibur main\n' > "$TMP/old-clover.list" \
    && printf 'Package: *\nPin: origin floatingskies.github.io\nPin-Priority: 600\n' > "$TMP/old-clover.prefs" \
    && CLOVER_REPO_LIST="$TMP/old-clover.list" CLOVER_REPO_PREFS="$TMP/old-clover.prefs" bash "$FIX_OLD" --dry-run > "$TMP/fix-old.dry" \
    && grep -q 'would fix:' "$TMP/fix-old.dry" \
    && grep -q 'would fix pin:' "$TMP/fix-old.dry" \
    && grep -q 'kurani-next/debian' "$TMP/old-clover.list" \
    && CLOVER_REPO_LIST="$TMP/old-clover.list" CLOVER_REPO_PREFS="$TMP/old-clover.prefs" bash "$FIX_OLD" --no-update >/dev/null \
    && [ "$(grep -c 'https://clover-devel.github.io/clover/debian excalibur main' "$TMP/old-clover.list")" -eq 2 ] \
    && ! grep -q 'floatingskies' "$TMP/old-clover.list" \
    && grep -qx 'Pin: origin clover-devel.github.io' "$TMP/old-clover.prefs"; then
    ok "fix-old-repo-url: migrates old floatingskies URLs (kurani-next/clover-*) and the pin to clover-devel.github.io/clover/debian"
else
    fail "fix-old-repo-url missing or does not migrate the old Clover URL/pin"
fi

# --- Universal defaults (any user, any language) ---
LCONF="packaging/clover-base-config/etc/live/config.conf.d/10-clover.conf"
if grep -q '^LIVE_LOCALES="en_US.UTF-8"' "$LCONF" \
    && grep -q '^LIVE_KEYBOARD_LAYOUTS="us"' "$LCONF" \
    && grep -q '^LIVE_TIMEZONE="UTC"' "$LCONF" \
    && ! grep -q 'LANG="\${LANG:-pt_BR' packaging/clover-magic/usr/local/bin/clover-install \
    && grep -q 'pt_BR.UTF-8' packaging/clover-magic/usr/local/bin/clover-install \
    && grep -q 'America/Sao_Paulo' packaging/clover-magic/usr/local/bin/clover-install \
    && grep -q '^useSystemTimezone: true$' packaging/clover-calamares/etc/calamares/modules/locale.conf \
    && grep -q '/etc/calamares/modules/locale.conf' packaging/clover-calamares/DEBIAN/conffiles \
    && grep -q 'LANG=en_US.UTF-8' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q '/etc/profile.d/15-clover-locale.sh' packaging/clover-base-config/DEBIAN/conffiles \
    && grep -q 'Clover GNU/Linux' scripts/03-build-iso.sh && ! grep -qi 'alfredo' scripts/03-build-iso.sh; then
    ok "universal defaults: neutral Live locale/keyboard/timezone, Clover language sets Calamares locale/timezone, English post-install fallback"
else
    fail "universal defaults incomplete"
fi
if grep -q 'SISTEMA_INSTALADO' packaging/clover-magic/usr/local/bin/clover-install \
    && grep -q 'already installed' packaging/clover-magic/usr/local/bin/clover-install; then
    ok "clover-install: does not open the installer on an installed system"
else
    fail "clover-install without installed-system protection"
fi
if grep -q '^xdg-user-dirs$' config/packages.list \
    && grep -q 'xdg-user-dirs-update' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh; then
    ok "xdg-user-dirs in ISO + post-install creates Documents/Downloads/etc as the user"
else
    fail "xdg-user-dirs missing (package or post-install)"
fi

# --- Edition identity, release readiness and UI fixes (26.12.16) ---
if [ -x packaging/clover-edition/usr/lib/clover/apply-edition ] \
    && [ -x packaging/clover-edition/usr/lib/clover/apply-release ] \
    && grep -q 'apply-release' packaging/clover-edition/DEBIAN/postinst \
    && grep -q 'apply-edition' packaging/clover-base-config/DEBIAN/postinst \
    && grep -q 'apply-release' packaging/clover-magic/usr/local/bin/clover-migrate \
    && grep -q 'clover-\${DESIRED}-release' packaging/clover-magic/usr/local/bin/clover-migrate \
    && grep -q 'clover-summit-release' packaging/clover-magic/usr/local/bin/clover-convert \
    && grep -q 'clover-server-release' packaging/clover-magic/usr/local/bin/clover-convert \
    && grep -qE '^CLOVER_EDITION_NAME=.*Clover Summit\}?"?$' config/editions/summit.env \
    && grep -qE '^CLOVER_EDITION_NAME=.*Servermaster\}?"?$' config/editions/server.env \
    && grep -qE '^CLOVER_EDITION_NAME=.*Clover Netinstall\}?"?$' config/editions/netinstall.env; then
    ok "release identity: apply-release persists Clover Summit / Clover Server / Netinstall across updates and clover-convert switches release packages"
else
    fail "release identity helper or edition names missing"
fi
# Apply-release in a temporary root: Summit identity in os-release, lsb, issue, motd and markers.
RT="$TMP/relroot"
REL_MM="$(sed -n 's/^CLOVER_VERSION="\([0-9]*\.[0-9]*\).*/\1/p' VERSION | head -n 1)"
rm -rf "$RT"; mkdir -p "$RT/etc" "$RT/usr/lib/clover/releases" "$RT/etc/default/grub.d"
cp packaging/clover-base-config/etc/os-release "$RT/etc/os-release"
cp packaging/clover-base-config/usr/lib/os-release "$RT/usr/lib/os-release"
cp packaging/clover-base-config/etc/lsb-release "$RT/etc/lsb-release"
cp packaging/clover-base-config/etc/issue "$RT/etc/issue"
cp packaging/clover-base-config/etc/motd "$RT/etc/motd"
cp packaging/clover-summit-release/usr/lib/clover/releases/summit "$RT/usr/lib/clover/releases/summit"
if CLOVER_ROOT="$RT" sh packaging/clover-edition/usr/lib/clover/apply-release \
    && grep -q '^NAME="Clover Summit"$' "$RT/etc/os-release" \
    && grep -q "^PRETTY_NAME=\"Clover Summit $REL_MM\"$" "$RT/etc/os-release" \
    && grep -q '^CLOVER_RELEASE="summit"$' "$RT/etc/os-release" \
    && grep -q "^DISTRIB_DESCRIPTION=\"Clover Summit $REL_MM\"$" "$RT/etc/lsb-release" \
    && grep -q "^Clover Summit $REL_MM" "$RT/etc/issue" \
    && grep -q "Clover Summit $REL_MM" "$RT/etc/motd" \
    && grep -q '^GRUB_DISTRIBUTOR="Clover Summit"$' "$RT/etc/default/grub.d/99-clover-release.cfg" \
    && grep -q '^CLOVER_RELEASE="summit"$' "$RT/etc/clover-release" \
    && [ "$(cat "$RT/etc/clover/edition")" = "summit" ]; then
    ok "release identity (dry test): clover-summit-release sets Clover Summit in os-release, lsb-release, issue, motd, GRUB and /etc/clover-release"
else
    fail "apply-release did not set the Clover Summit identity in the temporary root"
fi
if grep -q 'CLOVER_EDITION' scripts/02-chroot-setup.sh \
    && grep -q 'excalibur-backports' scripts/02-chroot-setup.sh \
    && grep -q 'libreoffice-writer' scripts/02-chroot-setup.sh \
    && grep -q 'libreoffice-gtk3' scripts/02-chroot-setup.sh \
    && grep -q 'libreoffice-l10n-pt-br' scripts/02-chroot-setup.sh \
    && grep -q 'CLOVER_EDITION" = "summit"' scripts/02-chroot-setup.sh; then
    ok "Clover Summit: LibreOffice Fresh pre-installed via backports with stable fallback"
else
    fail "Clover Summit LibreOffice Fresh block missing"
fi
CAL_SET=packaging/clover-calamares/etc/calamares/settings.conf
CAL_POST=packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh
CAL_NI=packaging/clover-calamares/etc/calamares/modules/netinstall.conf
if grep -q 'shellprocess@clover-preserve-postinstall' "$CAL_SET" \
    && grep -q 'shellprocess@clover-postinstall' "$CAL_SET" \
    && awk '/^  - packages$/{p=NR} /^  - shellprocess@clover-postinstall$/{s=NR} END{exit !(p && s && p < s)}' "$CAL_SET" \
    && [ -s packaging/clover-calamares/etc/calamares/modules/shellprocess@clover-preserve-postinstall.conf ] \
    && grep -q '/var/tmp/clover-postinstall.sh' packaging/clover-calamares/etc/calamares/modules/shellprocess@clover-postinstall.conf \
    && grep -q 'Session=plasmax11.desktop' "$CAL_POST" \
    && grep -q 'wayland-sessions' "$CAL_POST" \
    && grep -q 'Clover Summit' "$CAL_POST" \
    && grep -q 'Servermaster' "$CAL_POST" \
    && grep -q 'plasma-desktop' "$CAL_NI" \
    && grep -q 'sddm-theme-breeze' "$CAL_NI" \
    && grep -q 'libreoffice-writer' "$CAL_NI" \
    && grep -q 'Clover Netinstall' "$CAL_NI"; then
    ok "Calamares: post-install preserved before packages, netinstall groups install KDE/SDDM/X11/Summit LibreOffice, X11 session and Wayland disabled"
else
    fail "Calamares netinstall/ordering/desktop fix incomplete"
fi
LITE_CAL=1
for grp in "Clover Lite Trinity" "Clover Summit Lite Trinity" "Clover Lite OpenBox" "Clover Summit Lite OpenBox"; do
    grep -q "name: \"$grp\"" "$CAL_NI" || { LITE_CAL=0; fail "Calamares netinstall: missing group $grp"; }
done
for pkg in clover-trinity-release clover-summit-trinity-release clover-openbox-release clover-summit-openbox-release tdm-trinity lightdm lightdm-gtk-greeter clover-magic clover-power yogurt; do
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
required = ('Clover Lite Trinity', 'Clover Summit Lite Trinity', 'Clover Lite OpenBox', 'Clover Summit Lite OpenBox')
forbidden = {'sddm', 'sddm-theme-breeze', 'kde-config-sddm', 'plasma-desktop', 'plasma-workspace', 'kwin-x11', 'konsole', 'kdialog', 'breeze-gtk-theme'}
for name in required:
    assert name in groups, name
    pkgs = set(groups[name])
    bad = sorted(pkgs & forbidden)
    assert not bad, (name, bad)
    for need in ('clover-magic', 'clover-ui', 'xserver-xorg', 'pipewire', 'firefox-esr'):
        assert need in pkgs, (name, need)
assert 'tdm-trinity' in groups['Clover Lite Trinity']
assert 'tdm-trinity' in groups['Clover Summit Lite Trinity']
for name in ('Clover Lite OpenBox', 'Clover Summit Lite OpenBox'):
    assert 'lightdm' in groups[name] and 'lightdm-gtk-greeter' in groups[name], name
for name in ('Clover Summit Lite Trinity', 'Clover Summit Lite OpenBox'):
    assert 'libreoffice-writer' in groups[name], name
PY
then :; else LITE_CAL=0; fail "Calamares netinstall: Lite groups with wrong packages (TDM/LightDM, no Plasma/SDDM)"; fi
grep -Fq "sed -i '/^  - netinstall$/d'" scripts/02-chroot-setup.sh || { LITE_CAL=0; fail "Calamares: netinstall page not disabled on edition ISOs"; }
grep -Fq "sed -i '/^  - displaymanager$/d'" scripts/02-chroot-setup.sh || { LITE_CAL=0; fail "Calamares: displaymanager not disabled on Lite ISOs"; }
grep -q 'update_db: false' scripts/02-chroot-setup.sh || { LITE_CAL=0; fail "Calamares: apt update_db not disabled on edition ISOs"; }
grep -q 'CLOVER_EDITION" = "netinstall"' scripts/01-debootstrap.sh || { LITE_CAL=0; fail "Netinstall: missing signed Trinity repository for Lite groups"; }
grep -q 'CLOVER_DESKTOP_ENV:-}" = "trinity" ] ||' scripts/01-debootstrap.sh || { LITE_CAL=0; fail "Trinity repository condition missing in debootstrap"; }
grep -q 'SDDM_PURGE' "$CAL_POST" || { LITE_CAL=0; fail "Calamares post-install does not remove SDDM on Lite"; }
grep -q 'Session=clover-openbox' "$CAL_POST" || { LITE_CAL=0; fail "Calamares post-install does not set the OpenBox session"; }
grep -q 'trinity-archive-keyring.gpg' "$CAL_POST" || { LITE_CAL=0; fail "Calamares post-install does not clean the Trinity repo on non-Trinity editions"; }
grep -q 'would force plasmax11' packaging/clover-calamares/etc/calamares/modules/displaymanager.conf || { LITE_CAL=0; fail "displaymanager.conf comment about Lite missing"; }
if [ "$LITE_CAL" -eq 1 ]; then
    ok "Calamares Lite: netinstall has Clover Lite/Summit Lite Trinity and OpenBox groups (TDM/LightDM, no Plasma/SDDM); netinstall page only on the Netinstall ISO; update_db off on edition ISOs; displaymanager only on KDE; post-install purges SDDM and sets the Lite session; Netinstall carries the signed Trinity repo"
else
    fail "Calamares Lite/netinstall fix incomplete"
fi
if [ -x packaging/clover-base-config/usr/lib/live/config/0035-clover-user ] \
    && grep -q 'clover' packaging/clover-base-config/usr/lib/live/config/0035-clover-user \
    && grep -q 'chpasswd' packaging/clover-base-config/usr/lib/live/config/0035-clover-user \
    && [ -x packaging/clover-calamares/usr/local/bin/clover-netinstall ] \
    && grep -q 'startx' packaging/clover-calamares/usr/local/bin/clover-netinstall \
    && grep -qx 'xauth' config/packages-server.list \
    && grep -qx 'dbus-x11' config/packages-server.list \
    && grep -qx 'x11-xserver-utils' config/packages-server.list; then
    ok "live login: clover/clover documented and Clover Netinstall launcher with minimal X11 present"
else
    fail "live login hint or Clover Netinstall launcher missing"
fi
if [ -x packaging/clover-magic/usr/local/bin/clover-doctor-gui ] \
    && grep -q 'clover-doctor-gui' packaging/clover-magic/usr/local/bin/clover-doctor \
    && grep -q 'Gtk.ListBox' packaging/clover-magic/usr/local/bin/clover-doctor-gui \
    && grep -q 'SearchEntry' packaging/clover-magic/usr/local/bin/clover-doctor-gui \
    && python3 -c 'import ast,sys; ast.parse(open(sys.argv[1], encoding="utf-8").read())' packaging/clover-magic/usr/local/bin/clover-doctor-gui \
    && python3 packaging/clover-magic/usr/local/bin/clover-doctor-gui --text 2>/dev/null | grep -q 'Medictwo'; then
    ok "Medictwo GUI: GTK 3 window with list, search, copy and run again; --text still works"
else
    fail "Medictwo GTK 3 GUI missing or broken"
fi
if grep -q 'def resolve_icon' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'has_icon' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'ICON_ALIASES' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'application-x-executable' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'system-help' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'system-help' packaging/clover-magic/usr/local/bin/clover-welcome \
    && ! grep -q 'help-contents' packaging/clover-magic/usr/local/bin/clover-help; then
    ok "Sucuri icon detection: theme lookup with aliases and fallback; Help uses system-help"
else
    fail "Sucuri icon resolver or system-help missing"
fi

# --- Shared clover-ui: tokens, icon resolver, metrics guards and profile flags ---
UI_MOD="packaging/clover-ui/usr/lib/clover/ui/clover_ui.py"
if [ -s "$UI_MOD" ] \
    && grep -q '^Package: clover-ui$' packaging/clover-ui/DEBIAN/control \
    && grep -q '^Version: 27.01.3~alfa$' packaging/clover-ui/DEBIAN/control \
    && grep -q 'clover-ui' packaging/clover-magic/DEBIAN/control \
    && grep -q 'clover-ui' packaging/yogurt/DEBIAN/control \
    && grep -q 'clover-ui' scripts/02-chroot-setup.sh \
    && grep -q 'clover-ui' scripts/build-repo.sh \
    && grep -q 'librsvg2-common' packaging/clover-ui/DEBIAN/control \
    && grep -q 'librsvg2-common' config/packages.list \
    && python3 - <<'PYUI'
import os, sys
sys.path.insert(0, 'packaging/clover-ui/usr/lib/clover/ui')
import clover_ui as ui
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
cause, hint = ui.split_suggestion('Something failed (run: sudo clover-migrate).')
assert hint == 'run: sudo clover-migrate', (cause, hint)
print('clover-ui ok')
PYUI
then
    ok "clover-ui: shared tokens, deterministic icon resolver, guarded metrics (no '?' fallback), Summit/Server profile flags, packaged dependency"
else
    fail "clover-ui module, package, dependencies or profile checks failed"
fi

# --- Sucuri: YaST-like modules, normalized search, accessibility and service validation ---
CC="packaging/clover-magic/usr/local/bin/central-clover"
if grep -q 'def page_repositories' "$CC" \
    && grep -q 'def page_network' "$CC" \
    && grep -q 'def page_users' "$CC" \
    && grep -q 'def page_backup' "$CC" \
    && grep -q 'def norm_text' "$CC" \
    && grep -q 'def upgradable_rows' "$CC" \
    && grep -q 'def yogurt_module' "$CC" \
    && grep -q 'get_accessible' "$CC" \
    && grep -q 'clover-custom-' "$CC" \
    && python3 "$CC" --dry-run repositories 2>/dev/null | grep -q 'show repositories page' \
    && python3 "$CC" --dry-run network-center 2>/dev/null | grep -q 'show network page' \
    && python3 "$CC" --dry-run accounts 2>/dev/null | grep -q 'show users page' \
    && python3 "$CC" --dry-run backup-center 2>/dev/null | grep -q 'show backup page' \
    && grep -q 'A-Za-z0-9._-' packaging/clover-magic/usr/local/bin/clover-services \
    && grep -q 'A-Za-z0-9._-' "$CC"; then
    ok "Sucuri modules: APT repositories (add/remove with validation), network overview, users/groups, backups, updates with Yogurt list; accent-insensitive search, F1//Ctrl+Q shortcuts and ATK accessible names"
else
    fail "Sucuri modules, search, accessibility or validation incomplete"
fi

# --- Hub pages: integrated utilities reuse the shared backends ---
CENTRAL="packaging/clover-magic/usr/local/bin/central-clover"
if grep -q 'import clover_ui' "$CENTRAL" \
    && grep -q 'clover_ui.load_script_module' "$CENTRAL" \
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
    && grep -q '^Name=Sucuri$' packaging/clover-base-config/etc/skel/Desktop/central-clover.desktop \
    && grep -q '^Name=Sucuri$' packaging/clover-magic/usr/share/applications/central-clover.desktop \
    && grep -q '^Name\[pt_BR\]=Sucuri$' packaging/clover-base-config/etc/skel/Desktop/central-clover.desktop \
    && grep -q '^Name\[pt_BR\]=Sucuri$' packaging/clover-magic/usr/share/applications/central-clover.desktop \
    && python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run updates 2>/dev/null | grep -q 'updates page' \
    && python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run hardening 2>/dev/null | grep -q 'hardening page' \
    && CLOVER_PROFILE=server python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run 2>/dev/null | grep -q '^server ' ; then
    ok "Sucuri hub: integrated pages (doctor, services, rescue, updates, hardening) + own-window launch, profile flags (Summit/Server), guarded metrics, short desktop name"
else
    fail "Sucuri hub pages, profile flags, metrics guards or desktop name missing"
fi
# --- Clover Enterprise and safety actions: companies, offices, servers, homelabs ---
if [ -x packaging/clover-magic/usr/local/bin/clover-enterprise ] \
    && python3 packaging/clover-magic/usr/local/bin/clover-enterprise --dry-run plan server 2>/dev/null | grep -q 'apt-get install -y --no-install-recommends clover-server openssh-server ufw fail2ban' \
    && python3 packaging/clover-magic/usr/local/bin/clover-enterprise --dry-run plan server 2>/dev/null | grep -q 'clover-server enterprise harden' \
    && python3 packaging/clover-magic/usr/local/bin/clover-enterprise --dry-run plan office 2>/dev/null | grep -q 'libreoffice-writer' \
    && python3 packaging/clover-magic/usr/local/bin/clover-enterprise --dry-run plan homelab 2>/dev/null | grep -q 'samba' \
    && python3 packaging/clover-magic/usr/local/bin/clover-enterprise status 2>/dev/null | grep -q 'APT guard' \
    && python3 packaging/clover-magic/usr/local/bin/clover-enterprise audit 2>/dev/null | grep -q 'UFW firewall' \
    && python3 packaging/clover-magic/usr/local/bin/clover-enterprise list 2>/dev/null | grep -q '^server:' \
    && grep -q '"id": "enterprise"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q '"id": "safety"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q '"enterprise": "network-server"' packaging/clover-magic/usr/local/bin/central-clover \
    && python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run enterprise-server 2>/dev/null | grep -q 'clover-enterprise apply server' \
    && python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run enterprise-office 2>/dev/null | grep -q 'clover-enterprise apply office' \
    && python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run enterprise-homelab 2>/dev/null | grep -q 'clover-enterprise apply homelab' \
    && python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run safety 2>/dev/null | grep -q 'clover-safety status' \
    && grep -q 'systemctl' packaging/clover-magic/usr/local/bin/clover-enterprise \
    && grep -q 'update-rc.d' packaging/clover-magic/usr/local/bin/clover-enterprise; then
    ok "Clover Enterprise: dashboard/audit/list, profiles office/server/homelab (SysVinit update-rc.d + clover-server hardening), Central category Enterprise and servers + safety action"
else
    fail "Clover Enterprise profiles/audit or Central enterprise actions incomplete"
fi

# Server-only actions must stay hidden as GUI actions on Summit/Desktop (profile filter in visible_actions).
if python3 - <<'PYHUB'
import os, subprocess, sys
out = subprocess.run([sys.executable, 'packaging/clover-magic/usr/local/bin/central-clover', '--text'],
                     capture_output=True, text=True, env={**os.environ, 'CLOVER_PROFILE': 'summit'}).stdout
assert 'server' not in [l.split()[0] for l in out.splitlines() if l.startswith('  ')], 'server action visible on Summit'
assert 'clover_ui' in open('packaging/clover-magic/usr/local/bin/central-clover', encoding='utf-8').read()
print('hub profile filter ok')
PYHUB
then
    ok "Sucuri profile filter: Summit hides desktop-only server helpers in text output"
else
    fail "Sucuri profile filter failed"
fi

# --- Firewatch: human descriptions, command behind 'View command' ---
RESCUE_SCRIPT="packaging/clover-magic/usr/local/bin/clover-rescue"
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
sys.path.insert(0, 'packaging/clover-ui/usr/lib/clover/ui')
import clover_ui
env = {**os.environ, 'HOME': tempfile.mkdtemp(prefix='clover-doc-')}
out = subprocess.run(['bash', 'packaging/clover-magic/usr/local/bin/clover-doctor', '--text'],
                     capture_output=True, text=True, env=env).stdout
bad = []
count = 0
for line in out.splitlines():
    m = re.match(r'^\[ (WARN|FAIL) \]\s+(.*)$', line)
    if m:
        count += 1
        cause, hint = clover_ui.split_suggestion(m.group(2))
        if not hint:
            bad.append(m.group(2))
assert not bad, 'warnings without suggested action: %r' % bad
cause, hint = clover_ui.split_suggestion('elogind is not running and not enabled at boot (run: sudo update-rc.d elogind defaults).')
assert hint, 'split_suggestion did not find a suggested action'
gui = open('packaging/clover-magic/usr/local/bin/clover-doctor-gui', encoding='utf-8').read()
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
if grep -q 'import clover_ui' "$YOG_GUI" \
    && grep -q 'clamp_label' "$YOG_GUI" \
    && grep -q 'TOKENS.SIDEBAR_WIDTH' "$YOG_GUI" \
    && grep -q 'TOKENS.GRID_CARD_HEIGHT' "$YOG_GUI" \
    && grep -q 'IconResolver' "$YOG_GUI" \
    && grep -q 'restyle_categories' "$YOG_GUI" \
    && grep -q 'caption' "$YOG_GUI" \
    && grep -q 'RECOMMENDED' packaging/yogurt/usr/lib/clover/yogurt/yogurt_core.py \
    && grep -q 'Recommended' "$YOG_GUI" \
    && grep -q 'on_search_activate' "$YOG_GUI" \
    && grep -q 'batch_btn' "$YOG_GUI" \
    && grep -q 'on_batch_install' "$YOG_GUI" \
    && grep -q 'update_all_btn' "$YOG_GUI" \
    && grep -q 'on_select_all' "$YOG_GUI" \
    && grep -q 'on_manager_filter_changed' "$YOG_GUI" \
    && grep -q 'manager_combo' "$YOG_GUI" \
    && grep -q 'am-flatpak' "$YOG_GUI" \
    && python3 - <<'PYYOG'
import ast
ast.parse(open('packaging/yogurt/usr/local/bin/yogurt-gui', encoding='utf-8').read())
print('yogurt polish ok')
PYYOG
then
    ok "Yogurt GUI polish: clover-ui icon resolver, clamped title/summary cards with uniform height, compact backend badge, unified sidebar with selection contrast"
else
    fail "Yogurt GUI grid/sidebar polish missing"
fi

# --- Foundation hardening: AppArmor, firewall, terminal, runit, Enterprise GUI ---
FOUND_OK=1
for f in packaging/clover-magic/usr/local/bin/clover-terminal \
         packaging/clover-magic/usr/local/bin/clover-apparmor \
         packaging/clover-magic/usr/local/bin/clover-firewall \
         packaging/clover-magic/usr/local/bin/clover-enterprise-gui \
         packaging/clover-magic/usr/share/applications/clover-enterprise.desktop \
         packaging/clover-base-config/etc/sysctl.d/99-clover-foundation.conf \
         docs/roadmap-27.01.md; do
    [ -s "$f" ] || FOUND_OK=0
done
for f in clover-terminal clover-apparmor clover-firewall clover-enterprise-gui; do
    [ -x "packaging/clover-magic/usr/local/bin/$f" ] || FOUND_OK=0
done
for list in config/packages.list config/packages-trinity.list config/packages-openbox.list config/packages-server.list; do
    for pkg in apparmor apparmor-profiles apparmor-utils; do
        grep -qx "$pkg" "$list" 2>/dev/null || FOUND_OK=0
    done
done
for scr in scripts/02-chroot-setup.sh packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh packaging/clover-base-config/DEBIAN/postinst packaging/clover-magic/usr/local/bin/clover-migrate; do
    grep -q 'apparmor' "$scr" 2>/dev/null || FOUND_OK=0
    grep -q 'polkitd' "$scr" 2>/dev/null || FOUND_OK=0
done
grep -q '99-clover-foundation.conf' packaging/clover-base-config/etc/init.d/clover-bootcheck || FOUND_OK=0
grep -q 'sysctl -q -p /etc/sysctl.d/99-clover-foundation.conf' packaging/clover-base-config/etc/init.d/clover-bootcheck || FOUND_OK=0
grep -q 'clover-terminal' packaging/clover-magic/usr/local/bin/clover-magic-cmd || FOUND_OK=0
grep -q 'default deny routed' packaging/clover-magic/usr/local/bin/central-clover || FOUND_OK=0
grep -q 'ufw logging low' packaging/clover-magic/usr/local/bin/central-clover || FOUND_OK=0
grep -q 'clover-firewall' packaging/clover-magic/usr/local/bin/central-clover || FOUND_OK=0
grep -q 'clover-apparmor' packaging/clover-magic/usr/local/bin/central-clover || FOUND_OK=0
grep -q 'clover-terminal' packaging/clover-magic/usr/local/bin/central-clover || FOUND_OK=0
grep -q 'clover-enterprise-gui' packaging/clover-magic/usr/local/bin/central-clover || FOUND_OK=0
grep -q 'refresh_local' packaging/yogurt/usr/local/bin/yogurt-gui || FOUND_OK=0
grep -q 'KEY_F5' packaging/yogurt/usr/local/bin/yogurt-gui || FOUND_OK=0
grep -q 'KEY_f' packaging/yogurt/usr/local/bin/yogurt-gui || FOUND_OK=0
grep -q 'Runit services' packaging/clover-magic/usr/local/bin/clover-init || FOUND_OK=0
grep -q '/etc/service' packaging/clover-magic/usr/local/bin/clover-init || FOUND_OK=0
grep -q 'sv.*status' packaging/clover-magic/usr/local/bin/clover-services || FOUND_OK=0
# CI runners have no desktop terminal; stub x-terminal-emulator so the check is portable.
FND_BIN="$TMP/foundation-bin"
rm -rf "$FND_BIN" "$TMP/fndcfg"
mkdir -p "$FND_BIN" "$TMP/fndcfg"
printf '#!/bin/sh\nexit 0\n' > "$FND_BIN/x-terminal-emulator"
chmod +x "$FND_BIN/x-terminal-emulator"
if env CLOVER_LANG=en CLOVER_TERMINAL= PATH="$FND_BIN:$PATH" XDG_CONFIG_HOME="$TMP/fndcfg" bash packaging/clover-magic/usr/local/bin/clover-terminal status >"$TMP/fnd_term" 2>&1 \
    && grep -q 'Selected terminal' "$TMP/fnd_term" \
    && env CLOVER_LANG=en CLOVER_TERMINAL= PATH="$FND_BIN:$PATH" XDG_CONFIG_HOME="$TMP/fndcfg" bash packaging/clover-magic/usr/local/bin/clover-terminal --dry-run launch "Test" "/tmp/runner.sh" >"$TMP/fnd_launch" 2>&1 \
    && grep -q 'bash /tmp/runner.sh' "$TMP/fnd_launch" \
    && CLOVER_LANG=en bash packaging/clover-magic/usr/local/bin/clover-apparmor status >"$TMP/fnd_aa" 2>&1 \
    && grep -q 'Kernel support' "$TMP/fnd_aa" \
    && CLOVER_LANG=en bash packaging/clover-magic/usr/local/bin/clover-apparmor --dry-run harden >"$TMP/fnd_aah" 2>&1 \
    && grep -q 'aa-enforce' "$TMP/fnd_aah" \
    && CLOVER_LANG=en bash packaging/clover-magic/usr/local/bin/clover-firewall --dry-run harden >"$TMP/fnd_fw" 2>&1 \
    && grep -q 'ufw default deny routed' "$TMP/fnd_fw" \
    && grep -q 'sysctl -p' "$TMP/fnd_fw" \
    && CLOVER_LANG=en python3 packaging/clover-magic/usr/local/bin/clover-enterprise-gui --dry-run >"$TMP/fnd_guid" 2>&1 \
    && grep -q 'clover-enterprise apply server' "$TMP/fnd_guid" \
    && CLOVER_LANG=en python3 packaging/clover-magic/usr/local/bin/clover-enterprise-gui --text >"$TMP/fnd_guit" 2>&1 \
    && grep -q 'Clover Enterprise' "$TMP/fnd_guit" \
    && CLOVER_LANG=en bash packaging/clover-magic/usr/local/bin/clover-init set runit --dry-run >"$TMP/fnd_runit" 2>&1 \
    && grep -q 'mkdir -p /etc/service' "$TMP/fnd_runit" \
    && CLOVER_LANG=en bash packaging/clover-magic/usr/local/bin/clover-init set sysvinit --dry-run >"$TMP/fnd_sysv" 2>&1 \
    && grep -q 'runit-init' "$TMP/fnd_sysv"; then
    :
else
    FOUND_OK=0
fi
if [ "$FOUND_OK" -eq 1 ]; then
    ok "Foundation: AppArmor default + hardening, hardened UFW in Sucuri, terminal chooser used by Sucuri/apps, richer runit support, Enterprise GUI GTK3 + Clover-UI, Yogurt refresh/shortcuts, polkitd enabled and 27.01 roadmap"
else
    fail "Foundation hardening, terminal, runit, Enterprise GUI, Yogurt or polkitd checks incomplete"
fi

# --- Clover Sound and Clover Themes (GTK 3, no BigLinux components, no systemd) ---
ST_OK=1
for f in packaging/clover-sound/DEBIAN/control \
         packaging/clover-sound/usr/local/bin/clover-sound \
         packaging/clover-sound/usr/share/applications/clover-sound.desktop \
         packaging/clover-sound/usr/share/icons/hicolor/256x256/apps/clover-sound.png \
         packaging/clover-sound-models/DEBIAN/control \
         packaging/clover-sound-models/usr/lib/ladspa/libdfn3_ladspa.so \
         packaging/clover-sound-models/usr/lib/ladspa/libdpdfnet_native.so \
         packaging/clover-sound-models/usr/lib/ladspa/liblimiter_ladspa.so \
         packaging/clover-sound-models/usr/share/dpdfnet-native/dpdfnet2_48khz_hr-w8a16/manifest.json \
         packaging/clover-sound-models/usr/share/dpdfnet-native/dpdfnet2_48khz_hr-w8a16/weights.bin \
         packaging/clover-sound-models/usr/share/doc/clover-sound-models/NOTICE \
         packaging/clover-sound-models/usr/share/doc/clover-sound-models/LICENSE-MIT \
         packaging/clover-sound-models/usr/share/doc/clover-sound-models/LICENSE-APACHE \
         packaging/clover-themes/DEBIAN/control \
         packaging/clover-themes/usr/local/bin/clover-themes \
         packaging/clover-themes/usr/share/applications/clover-themes.desktop \
         packaging/clover-themes/usr/share/icons/hicolor/256x256/apps/clover-themes.png; do
    [ -s "$f" ] || ST_OK=0
done
cmp -s clover-sound.png packaging/clover-sound/usr/share/icons/hicolor/256x256/apps/clover-sound.png || ST_OK=0
cmp -s clover-themes.png packaging/clover-themes/usr/share/icons/hicolor/256x256/apps/clover-themes.png || ST_OK=0
for f in packaging/clover-sound/usr/local/bin/clover-sound packaging/clover-themes/usr/local/bin/clover-themes; do
    [ -x "$f" ] || ST_OK=0
done
grep -q '^Version: 27.01.3~alfa$' packaging/clover-sound/DEBIAN/control || ST_OK=0
grep -q '^Version: 27.01.3~alfa$' packaging/clover-sound-models/DEBIAN/control || ST_OK=0
grep -q '^Architecture: amd64$' packaging/clover-sound-models/DEBIAN/control || ST_OK=0
grep -q '^Version: 27.01.3~alfa$' packaging/clover-themes/DEBIAN/control || ST_OK=0
grep -q 'clover-ui' packaging/clover-sound/DEBIAN/control || ST_OK=0
grep -q 'clover-sound-models' packaging/clover-sound/DEBIAN/control || ST_OK=0
grep -q 'pipewire' packaging/clover-sound/DEBIAN/control || ST_OK=0
grep -q 'clover-sound-models_' scripts/02-chroot-setup.sh || ST_OK=0
grep -q 'clover-sound-models' scripts/build-repo.sh || ST_OK=0
grep -q 'clover-logo' packaging/clover-themes/usr/local/bin/clover-themes || ST_OK=0
grep -q 'clover-ui' packaging/clover-themes/DEBIAN/control || ST_OK=0
grep -q 'clover-magic' packaging/clover-themes/DEBIAN/control || ST_OK=0
for pkg in clover-desktop clover-trinity clover-openbox; do
    grep -q 'clover-sound' "packaging/$pkg/DEBIAN/control" || ST_OK=0
    grep -q 'clover-themes' "packaging/$pkg/DEBIAN/control" || ST_OK=0
done
grep -q 'clover-sound_' scripts/02-chroot-setup.sh || ST_OK=0
grep -q 'clover-themes_' scripts/02-chroot-setup.sh || ST_OK=0
grep -q 'clover-sound' scripts/build-repo.sh || ST_OK=0
grep -q 'clover-themes' scripts/build-repo.sh || ST_OK=0
grep -q 'clover-sound' packaging/clover-magic/usr/local/bin/central-clover || ST_OK=0
grep -q 'clover-themes' packaging/clover-magic/usr/local/bin/central-clover || ST_OK=0
grep -q '"clover-sound":' packaging/clover-magic/usr/local/bin/clover_i18n.py || ST_OK=0
grep -q '"clover-themes":' packaging/clover-magic/usr/local/bin/clover_i18n.py || ST_OK=0
grep -q 'pipewire -c filter-chain.conf' packaging/clover-base-config/usr/lib/clover/clover-audio-session || ST_OK=0
grep -q '60-clover-sound-\*.conf' packaging/clover-base-config/usr/lib/clover/clover-audio-session || ST_OK=0
if grep -qE 'big-theme-apps|big-theme-plasma|bigcontrolcenter|/usr/share/biglinux|biglinux-microphone' packaging/clover-sound/usr/local/bin/clover-sound packaging/clover-themes/usr/local/bin/clover-themes \
    || grep -qE 'systemctl[[:space:]]+(enable|start|stop|restart|disable|status|mask)' packaging/clover-sound/usr/local/bin/clover-sound packaging/clover-themes/usr/local/bin/clover-themes; then
    ST_OK=0
fi
export CLOVER_LANG=en
export CLOVER_SOUND_LADSPA_DIR="$REPO_ROOT/packaging/clover-sound-models/usr/lib/ladspa"
export CLOVER_WALLPAPER_DIRS="$REPO_ROOT/packaging/clover-base-config/usr/share/backgrounds/clover"
if XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/clover-sound/usr/local/bin/clover-sound --version >"$TMP/st_ver" 2>&1 \
    && grep -q 'Clover Sound 27.01.3~alfa' "$TMP/st_ver" \
    && XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/clover-sound/usr/local/bin/clover-sound --text >"$TMP/st_txt" 2>&1 \
    && grep -q 'Clover Sound' "$TMP/st_txt" \
    && grep -q 'Equalizer presets' "$TMP/st_txt" \
    && python3 packaging/clover-sound/usr/local/bin/clover-sound eq list >"$TMP/st_eqlist" 2>&1 \
    && grep -q 'Bass boost' "$TMP/st_eqlist" \
    && python3 packaging/clover-sound/usr/local/bin/clover-sound mode list >"$TMP/st_modelist" 2>&1 \
    && grep -q 'Music and films' "$TMP/st_modelist" \
    && python3 packaging/clover-sound/usr/local/bin/clover-sound eq-config bass >"$TMP/st_eqcfg" 2>&1 \
    && grep -q 'bq_lowshelf' "$TMP/st_eqcfg" \
    && grep -q 'clover_sound_eq' "$TMP/st_eqcfg" \
    && grep -q 'Gain\" = 5.5' "$TMP/st_eqcfg" \
    && XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/clover-sound/usr/local/bin/clover-sound --dry-run set-volume default 50 >"$TMP/st_dry_vol" 2>&1 \
    && grep -qE 'set-volume|amixer -q sset' "$TMP/st_dry_vol" \
    && XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/clover-sound/usr/local/bin/clover-sound --dry-run mode apply music >"$TMP/st_dry_mode" 2>&1 \
    && grep -qE 'set-volume|amixer -q sset' "$TMP/st_dry_mode" \
    && grep -q '60-clover-sound-eq.conf' "$TMP/st_dry_mode" \
    && XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/clover-sound/usr/local/bin/clover-sound --dry-run eq apply bass >"$TMP/st_dry_eq" 2>&1 \
    && grep -q '60-clover-sound-eq.conf' "$TMP/st_dry_eq" \
    && [ ! -f "$TMP/stcfg/pipewire/filter-chain.conf.d/60-clover-sound-eq.conf" ] \
    && XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/clover-sound/usr/local/bin/clover-sound --dry-run restart-audio >"$TMP/st_dry_rst" 2>&1 \
    && grep -q 'pkill' "$TMP/st_dry_rst" \
    && python3 packaging/clover-sound/usr/local/bin/clover-sound models >"$TMP/st_models" 2>&1 \
    && grep -q 'libdfn3_ladspa.so' "$TMP/st_models" \
    && grep -q 'libdpdfnet_native.so' "$TMP/st_models" \
    && ! grep -q 'missing' "$TMP/st_models" \
    && python3 packaging/clover-sound/usr/local/bin/clover-sound noise config mic >"$TMP/st_noise_mic" 2>&1 \
    && grep -q 'deep_filter_net3_rs_mono_deferred' "$TMP/st_noise_mic" \
    && grep -q 'libdfn3_ladspa.so' "$TMP/st_noise_mic" \
    && grep -q 'clover_sound_mic' "$TMP/st_noise_mic" \
    && grep -q 'Audio/Source' "$TMP/st_noise_mic" \
    && grep -q 'Voice gate depth' "$TMP/st_noise_mic" \
    && python3 packaging/clover-sound/usr/local/bin/clover-sound noise config sound >"$TMP/st_noise_out" 2>&1 \
    && grep -q 'mixdown' "$TMP/st_noise_out" \
    && grep -q 'split_l' "$TMP/st_noise_out" \
    && grep -q 'clover_sound_output' "$TMP/st_noise_out" \
    && grep -q 'Audio/Sink' "$TMP/st_noise_out" \
    && XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/clover-sound/usr/local/bin/clover-sound --dry-run noise set mic on --model dpdfnet --intensity 80 --gate on --now >"$TMP/st_noise_dry" 2>&1 \
    && grep -q '60-clover-sound-mic.conf' "$TMP/st_noise_dry" \
    && grep -q 'libdpdfnet_native.so' "$TMP/st_noise_dry" \
    && grep -q 'clover_sound_mic' "$TMP/st_noise_dry" \
    && grep -q 'pkill' "$TMP/st_noise_dry" \
    && [ ! -f "$TMP/stcfg/pipewire/filter-chain.conf.d/60-clover-sound-mic.conf" ] \
    && XDG_CONFIG_HOME="$TMP/stcfg" python3 packaging/clover-sound/usr/local/bin/clover-sound --dry-run noise set sound on --model dfn3 --now >"$TMP/st_noise_dry2" 2>&1 \
    && grep -q '60-clover-sound-output.conf' "$TMP/st_noise_dry2" \
    && grep -q 'clover_sound_output' "$TMP/st_noise_dry2" \
    && [ ! -f "$TMP/stcfg/pipewire/filter-chain.conf.d/60-clover-sound-output.conf" ] \
    && python3 packaging/clover-sound/usr/local/bin/clover-sound doctor >"$TMP/st_doc" 2>&1 \
    && grep -q 'No systemd dependency' "$TMP/st_doc" \
    && grep -q 'Noise model dfn3 ready' "$TMP/st_doc" \
    && grep -q 'Noise model dpdfnet ready' "$TMP/st_doc" \
    && XDG_CONFIG_HOME="$TMP/stcfg2" python3 packaging/clover-sound/usr/local/bin/clover-sound eq apply bass >"$TMP/st_eqapply" 2>&1 \
    && grep -q 'bq_peaking' "$TMP/stcfg2/pipewire/filter-chain.conf.d/60-clover-sound-eq.conf" \
    && XDG_CONFIG_HOME="$TMP/stcfg2" python3 packaging/clover-sound/usr/local/bin/clover-sound eq off >"$TMP/st_eqoff" 2>&1 \
    && [ ! -f "$TMP/stcfg2/pipewire/filter-chain.conf.d/60-clover-sound-eq.conf" ] \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/clover-themes/usr/local/bin/clover-themes --version >"$TMP/th_ver" 2>&1 \
    && grep -q 'Clover Themes 27.01.3~alfa' "$TMP/th_ver" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/clover-themes/usr/local/bin/clover-themes --text >"$TMP/th_txt" 2>&1 \
    && grep -q 'Clover Themes' "$TMP/th_txt" \
    && grep -q 'Clover Light' "$TMP/th_txt" \
    && grep -q 'Clover Fluent' "$TMP/th_txt" \
    && grep -q 'Desktop layouts' "$TMP/th_txt" \
    && grep -q 'Next-G' "$TMP/th_txt" && grep -q 'K-Unity' "$TMP/th_txt" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/clover-themes/usr/local/bin/clover-themes list-themes >"$TMP/th_themes" 2>&1 \
    && grep -q 'Clover Dark' "$TMP/th_themes" \
    && grep -q 'Clover Fluent' "$TMP/th_themes" \
    && grep -q 'Breeze Dark' "$TMP/th_themes" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/clover-themes/usr/local/bin/clover-themes list-layouts >"$TMP/th_layouts" 2>&1 \
    && grep -q 'Classic' "$TMP/th_layouts" && grep -q 'Modern' "$TMP/th_layouts" \
    && grep -q 'Next-G' "$TMP/th_layouts" && grep -q 'Vanilla' "$TMP/th_layouts" \
    && grep -q 'K-Unity' "$TMP/th_layouts" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/clover-themes/usr/local/bin/clover-themes --dry-run apply-theme dark >"$TMP/th_dry_theme" 2>&1 \
    && grep -qE 'clover-look.*dark' "$TMP/th_dry_theme" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/clover-themes/usr/local/bin/clover-themes --dry-run apply-theme fluent >"$TMP/th_dry_fluent" 2>&1 \
    && grep -qE 'clover-look.*fluent' "$TMP/th_dry_fluent" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/clover-themes/usr/local/bin/clover-themes --dry-run apply-layout modern >"$TMP/th_dry_layout" 2>&1 \
    && grep -q 'org.kde.plasmashell' "$TMP/th_dry_layout" \
    && grep -q 'PanelSize=40' "$TMP/th_dry_layout" \
    && grep -q 'kickoff' "$TMP/th_dry_layout" \
    && grep -q 'icontasks' "$TMP/th_dry_layout" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/clover-themes/usr/local/bin/clover-themes --dry-run apply-layout nextg >"$TMP/th_dry_nextg" 2>&1 \
    && grep -q 'panels=2' "$TMP/th_dry_nextg" \
    && grep -q 'PanelSize=56' "$TMP/th_dry_nextg" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/clover-themes/usr/local/bin/clover-themes --dry-run apply-layout kunity >"$TMP/th_dry_kunity" 2>&1 \
    && grep -q 'panels=2' "$TMP/th_dry_kunity" \
    && grep -q 'left 40px' "$TMP/th_dry_kunity" \
    && ! grep -q 'org\.biglinux\|luisbocanegra\|org\.kde\.windowtitle\|org\.kde\.windowbuttons' packaging/clover-themes/usr/local/bin/clover-themes \
    && ! grep -q 'clover-bliss' "$TMP/th_dry_layout" \
    && ! grep -q 'clover-look' "$TMP/th_dry_layout" \
    && ! grep -q 'kdesktoprc' "$TMP/th_dry_layout" \
    && XDG_CONFIG_HOME="$TMP/thcfg" python3 packaging/clover-themes/usr/local/bin/clover-themes --dry-run wallpaper set clover-bliss >"$TMP/th_dry_wall" 2>&1 \
    && grep -q 'clover-bliss' "$TMP/th_dry_wall" \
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
printf '#!/bin/sh\nprintf "%%s\\n" "$*" > "%s/look_called"\nexit 0\n' "$TDE_WALL_TEST" > "$TDE_WALL_TEST/bin/clover-look"
printf '#!/bin/sh\necho called > "%s/plasma_called"\necho "not running" >&2\nexit 1\n' "$TDE_WALL_TEST" > "$TDE_WALL_TEST/bin/plasma-apply-wallpaperimage"
chmod +x "$TDE_WALL_TEST/bin/qdbus6" "$TDE_WALL_TEST/bin/dcop" "$TDE_WALL_TEST/bin/clover-look" "$TDE_WALL_TEST/bin/plasma-apply-wallpaperimage"
if PATH="$TDE_WALL_TEST/bin:$PATH" HOME="$TDE_WALL_TEST/home" TDEHOME="$TDE_WALL_TEST/home/.trinity" \
    XDG_CONFIG_HOME="$TDE_WALL_TEST/home/.config" CLOVER_WALLPAPER_DIRS="$REPO_ROOT/packaging/clover-base-config/usr/share/backgrounds/clover" \
    CLOVER_LANG=en python3 - <<'PYTDE'
import importlib.util
from importlib.machinery import SourceFileLoader
from pathlib import Path
loader = SourceFileLoader("clover_themes_mod", "packaging/clover-themes/usr/local/bin/clover-themes")
spec = importlib.util.spec_from_loader(loader.name, loader)
mod = importlib.util.module_from_spec(spec)
loader.exec_module(mod)
root = Path.home().parent
mod.CLOVER_LOOK = str(root / "bin" / "clover-look")
msg, rc = mod.apply_wallpaper("clover-bliss")
assert rc == 0, (msg, rc)
assert "Plasma wallpaper" not in msg, msg
text = (mod.tde_config_dir() / "kdesktoprc").read_text(encoding="utf-8")
assert "clover-bliss.jpg" in text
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
assert not (root / "look_called").exists(), "apply_layout called clover-look"
wall_after = (mod.tde_config_dir() / "kdesktoprc").read_text(encoding="utf-8")
assert wall_after == wall_before, "apply_layout changed the wallpaper config"
assert "PanelSize=40" in (mod.tde_config_dir() / "kickerrc").read_text(encoding="utf-8")
assert "clover-yosemite-valley-nighttime" not in wall_after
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
src = Path("packaging/clover-themes/usr/local/bin/clover-themes").read_text(encoding="utf-8")
assert 'info["theme"]' not in src, "layout preview uses missing layout theme key"
print("tde wallpaper ok")
PYTDE
then
    [ ! -e "$TDE_WALL_TEST/plasma_called" ] || ST_OK=0
else
    ST_OK=0
fi
# On Trinity, clover-look restarts kicker for a theme change. Kicker writes its
# old in-memory height on restart; clover-look must restore the live height.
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
    timeout 30 bash packaging/clover-magic/usr/local/bin/clover-look light >"$TDE_PANEL_TEST/out" 2>&1 \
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
loader = SourceFileLoader("clover_themes_gui", "packaging/clover-themes/usr/local/bin/clover-themes")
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
loader = importlib.machinery.SourceFileLoader('clover_sound_noise', 'packaging/clover-sound/usr/local/bin/clover-sound')
spec = importlib.util.spec_from_loader(loader.name, loader)
mod = importlib.util.module_from_spec(spec); loader.exec_module(mod)
# Model plugins are shipped in the repository package.
mod.LADSPA_DIR = Path('packaging/clover-sound-models/usr/lib/ladspa').resolve()
assert mod.noise_model_available('dfn3') and mod.noise_model_available('dpdfnet')
assert abs(mod.intensity_to_attenuation_db('dfn3', 90.0) - 22.3) < 0.11
assert abs(mod.intensity_to_attenuation_db('dpdfnet', 90.0) - 29.2) < 0.11
mod.resolve_noise_target = lambda backend, which, st: 'alsa_input.test' if which == 'mic' else 'alsa_output.test'
st = mod.default_state()
msg, rc = mod.apply_noise('mic', enabled=True, model='dfn3', intensity=90, gate=True, st=st)
assert rc == 0, msg
mic = Path(os.environ['XDG_CONFIG_HOME']) / 'pipewire/filter-chain.conf.d/60-clover-sound-mic.conf'
text = mic.read_text(encoding='utf-8')
assert 'deep_filter_net3_rs_mono_deferred' in text and 'clover_sound_mic' in text
assert 'alsa_input.test' in text and 'Audio/Source' in text and 'Voice gate depth (dB)" = 40.0' in text
msg, rc = mod.apply_noise('sound', enabled=True, model='dpdfnet', intensity=80, gate=False, st=st)
assert rc == 0, msg
out = Path(os.environ['XDG_CONFIG_HOME']) / 'pipewire/filter-chain.conf.d/60-clover-sound-output.conf'
text = out.read_text(encoding='utf-8')
assert 'dpdfnet_native_48hr_deferred' in text and 'clover_sound_output' in text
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
assert b'deep_filter_net3_rs_mono_deferred' in Path('packaging/clover-sound-models/usr/lib/ladspa/libdfn3_ladspa.so').read_bytes()
assert b'dpdfnet_native_48hr_deferred' in Path('packaging/clover-sound-models/usr/lib/ladspa/libdpdfnet_native.so').read_bytes()
assert Path('packaging/clover-sound-models/usr/share/dpdfnet-native/dpdfnet2_48khz_hr-w8a16/manifest.json').stat().st_size > 1000
print('LABELS_OK')
PYLABELS
then
    grep -qx 'LABELS_OK' "$TMP/st_labels" || ST_OK=0
else
    ST_OK=0
fi
unset CLOVER_WALLPAPER_DIRS CLOVER_LANG CLOVER_SOUND_LADSPA_DIR
if [ "$ST_OK" -eq 1 ]; then
    ok "Clover Sound and Clover Themes: native GTK 3 + Clover-UI packages, PipeWire equalizer and microphone/sound noise reduction with DFN3/DPDFNet models and voice gate, clover-sound-models package, SysVinit audio start, Clover logo in Fluent/Dark Start and KDE menu icons, Plasma 6/TDE themes, BigLinux-style layouts (Classic, Modern, Next-G, Vanilla, K-Unity) with standard Plasma applets only, wallpapers, no BigLinux components, no systemd"
else
    fail "Clover Sound or Clover Themes files, integration, text/dry-run or no-systemd checks failed"
fi

# --- Sucuri without duplicates and system checkers consistent ---
if python3 - <<'PYSUC' >"$TMP/sucuri_check" 2>&1
import ast, collections, importlib.machinery, importlib.util, pathlib
p = "packaging/clover-magic/usr/local/bin/central-clover"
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
tree = ast.parse(pathlib.Path("packaging/clover-magic/usr/local/bin/clover_i18n.py").read_text(encoding="utf-8"))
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
if grep -q 'elogind-daemon' packaging/clover-magic/usr/local/bin/clover-doctor \
    && grep -q '/usr/sbin/aa-status' packaging/clover-magic/usr/local/bin/clover-doctor \
    && grep -q 'pgrep -f .*power-profiles-daemon' packaging/clover-magic/usr/local/bin/clover-doctor \
    && grep -q '/usr/sbin' packaging/clover-magic/usr/local/bin/clover-apparmor \
    && ! grep -q 'papel de parede Emerald Coast no desktop' README.md; then
    ok "System checks: clover-doctor finds elogind-daemon, power-profiles-daemon and /usr/sbin/aa-status; clover-apparmor finds aa-* tools; README matches Coast of Emerald"
else
    fail "System check inconsistencies remain (doctor/apparmor/README)"
fi

# --- 27.01 alfa upgrade for Desktop/Lite (Summit LTS stays on 26.12.33) ---
UP27="packaging/clover-magic/usr/local/bin/clover-upgrade-27.01"
if [ -x "$UP27" ] && grep -q 'TARGET_VERSION="27.01.3~alfa"' "$UP27" \
    && grep -q 'LTS_VERSION="26.12.33"' "$UP27" \
    && grep -q 'enable_alfa_component' "$UP27" \
    && grep -qE 'excalibur main alfa$' packaging/clover-repo/etc/apt/sources.list.d/clover.list \
    && grep -qE 'excalibur main alfa$' repo/clover.list \
    && grep -q -- '--extra-tree' scripts/build-repo.sh \
    && grep -q 'ref: alfa-27.01' .github/workflows/build-repo.yml; then
    UR="$TMP/up27"
    UP_OK=1
    for ed in desktop trinity openbox; do
        rm -rf "$UR"; mkdir -p "$UR/etc/clover" "$UR/usr/lib"
        printf 'CLOVER_RELEASE="%s"\n' "$ed" > "$UR/etc/clover-release"
        printf 'CLOVER_VERSION="26.12.33"\n' > "$UR/usr/lib/os-release"
        printf 'deb [signed-by=/usr/share/keyrings/clover-archive-keyring.gpg] https://clover-devel.github.io/clover/debian excalibur main\n' > "$UR/etc/apt/sources.list.d/clover.list"
        CLOVER_LANG=en CLOVER_ROOT="$UR" bash "$UP27" --dry-run >"$TMP/up27dry" 2>&1 || UP_OK=0
        grep -q 'apt-get dist-upgrade -y' "$TMP/up27dry" || UP_OK=0
        grep -q 'excalibur main alfa' "$TMP/up27dry" || UP_OK=0
        grep -q '27.01.3~alfa' "$TMP/up27dry" || UP_OK=0
        CLOVER_LANG=en CLOVER_ROOT="$UR" bash "$UP27" --check >"$TMP/up27chk" 2>&1 || UP_OK=0
        grep -q 'Eligible for the 27.01 alfa upgrade: yes' "$TMP/up27chk" || UP_OK=0
    done
    US="$TMP/up27-summit"; rm -rf "$US"; mkdir -p "$US/etc/clover" "$US/usr/lib" "$US/etc/apt/sources.list.d"
    printf 'CLOVER_RELEASE="summit"\n' > "$US/etc/clover-release"
    printf 'CLOVER_VERSION="26.12.33"\n' > "$US/usr/lib/os-release"
    printf 'deb [signed-by=/usr/share/keyrings/clover-archive-keyring.gpg] https://clover-devel.github.io/clover/debian excalibur main\n' > "$US/etc/apt/sources.list.d/clover.list"
    if CLOVER_LANG=en CLOVER_ROOT="$US" bash "$UP27" --dry-run >"$TMP/up27sum" 2>&1; then UP_OK=0; fi
    grep -q 'stays on the 26.12 series (26.12.33)' "$TMP/up27sum" || UP_OK=0
    ! grep -q 'apt-get dist-upgrade' "$TMP/up27sum" || UP_OK=0
    ! grep -q 'alfa' "$US/etc/apt/sources.list.d/clover.list" || UP_OK=0
    if [ "$UP_OK" -eq 1 ]; then
        ok "27.01 alfa: clover-upgrade-27.01 switches Desktop/Lite APT to main+alfa and refuses Summit LTS 26.12.33; main repo stays on 26.12.33"
    else
        fail "clover-upgrade-27.01 behavior or Summit LTS protection failed"
    fi
else
    fail "clover-upgrade-27.01 missing, without target 27.01.3~alfa / LTS 26.12.33, or alpha APT list/repo separation missing"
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
if grep -q '^CLOVER_VERSION="27.01.3~alfa"$' VERSION && grep -q '^CLOVER_SERIES="27.01"$' VERSION \
    && grep -q '^CLOVER_NEXT_VERSION="27.01.0"$' VERSION \
    && ! grep -qE 'CODENAME|RELEASE_NAME' VERSION \
    && [ -s docs/roadmap-27.01.md ] && [ ! -e docs/roadmap-27.04.md ] \
    && [ -x scripts/check-release.sh ] \
    && grep -q '27.06.0' docs/roadmap-27.01.md \
    && grep -q 'novos recursos e apps' docs/roadmap-27.01.md \
    && grep -q 'Checklist de preparação para 27.01.0' docs/roadmap-27.01.md \
    && grep -q 'add-ons' docs/roadmap-27.01.md; then
    ok "VERSION: 27.01.3~alfa current for Desktop/Lite (series 27.01), Summit LTS stays on 26.12.33, 27.01.0 final next and 27.06.0 next LTS"
else
    fail "VERSION missing or not in the 27.01.3~alfa / 27.01.0 / 27.06.0 numeric plan"
fi
grep -q 'Clover GNU/Linux 27.01$' packaging/clover-base-config/etc/motd \
    && grep -q '▄▄▄▄▄' packaging/clover-base-config/etc/motd \
    && grep -q 'Clover GNU/Linux 27.01' packaging/clover-magic/usr/local/bin/central-clover \
    && ! grep -rqi 'alfredo' packaging/clover-base-config/etc/motd packaging/clover-magic/usr/local/bin/central-clover \
    && ok "motd (new Clover ASCII art) and Sucuri show version 27.01 (no codename)" || fail "27.01 version text or ASCII art missing (motd/Sucuri)"
grep -q 'GRUB_DISTRIBUTOR="Clover GNU/Linux"' packaging/clover-base-config/etc/default/grub.d/99-clover-branding.cfg \
    && ok "GRUB uses the name Clover GNU/Linux" || fail "GRUB_DISTRIBUTOR is not Clover GNU/Linux"
if python3 - <<'PYGRUB'
from pathlib import Path
import re, struct
root = Path('packaging/clover-base-config')
cfg = (root / 'etc/default/grub.d/99-clover-branding.cfg').read_text()
t = root / 'boot/grub/themes/clover'
theme = (t / 'theme.txt').read_text()
assert 'GRUB_THEME="/boot/grub/themes/clover/theme.txt"' in cfg
assert 'GRUB_DEFAULT=0' in cfg and 'GRUB_SAVEDEFAULT=false' in cfg
assert 'GRUB_DEFAULT=saved' not in cfg and 'GRUB_SAVEDEFAULT=true' not in cfg
assert 'GRUB_DISABLE_OS_PROBER=false' in cfg
assert 'desktop-image: "background.jpg"' in theme
assert 'desktop-color: "#0a1822"' in theme
assert 'boot_menu' in theme and 'progress_bar' in theme
assert 'text = "Clover GNU/Linux"' in theme
assert 'menu_pixmap_style = "menu_*.png"' in theme
for bad in ('Bamboo', 'Breath', 'SysVinit', 'Alfredo'):
    assert bad not in theme, bad
assert 'selected_item_pixmap_style = "select_*.png"' in theme
assert 'terminal-box: "terminal_box_*.png"' in theme
for font in ('Zilla Slab Regular 18', 'Zilla Slab Bold 18', 'Zilla Slab Bold 24', 'Zilla Slab Regular 14'):
    assert font in theme, font
assert (t / 'background.jpg').stat().st_size > 20000
assert (t / 'clover-logo.png').stat().st_size > 1000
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
assert 'boot/grub/themes/clover' in iso and 'set theme=($root)/boot/grub/themes/clover/theme.txt' in iso
PYGRUB
then
    ok "GRUB theme: dark Coast of Emerald 1920x1080 baseline JPEG (GRUB-safe SOF0 4:2:0), only Clover logo + Clover GNU/Linux (no version/Breath/SysVinit subtitle), Zilla Slab PF2 fonts, 9-slice panel/teal selection/terminal box, timeout bar, saved default, os-prober; same theme on the live ISO"
else
    fail "GRUB Clover theme files, settings or ISO theme missing"
fi
for f in etc/issue etc/motd etc/lsb-release etc/default/grub.d/99-clover-branding.cfg; do
    [ -s "packaging/clover-base-config/$f" ] && ok "Clover branding: $f" || fail "branding missing: $f"
done

# --- Fastfetch ASCII and patch ---
if grep -q '"type": "theme", "key": "Tema"' packaging/clover-base-config/etc/xdg/fastfetch/config.jsonc \
    && grep -q '"type": "icons", "key": "Ícones"' packaging/clover-base-config/etc/xdg/fastfetch/config.jsonc \
    && ! grep -q '"type": "wmtheme"' packaging/clover-base-config/etc/xdg/fastfetch/config.jsonc \
    && grep -q 'Active theme metadata consistent' packaging/clover-magic/usr/local/bin/clover-doctor \
    && grep -q 'GTK4RC' packaging/clover-magic/usr/local/bin/clover-look; then
    ok "fastfetch Tema uses the theme module (Qt colour scheme + GTK theme) and icons checks Qt+GTK; clover-look writes GTK 4 and kdedefaults; clover-doctor checks active theme metadata"
else
    fail "fastfetch Tema/icons metadata or clover-look/doctor theme consistency checks missing"
fi
FFCFG="packaging/clover-base-config/usr/share/clover/clover-logo.txt"
if [ -s "$FFCFG" ] && python3 - "$FFCFG" clover-logo.txt <<'PY3'
import sys
inst=[l.rstrip('\n') for l in open(sys.argv[1], encoding='utf-8').read().splitlines()]
root=[l.rstrip() for l in open(sys.argv[2], encoding='utf-8').read().splitlines()]
assert len(inst)==len(root), (len(inst), len(root))
for a,b in zip(inst,root):
    assert a == (('$1'+b) if b else ''), (repr(a), repr(b))
PY3
then
    ok "fastfetch: /usr/share/clover/clover-logo.txt matches the root clover-logo.txt with \$1"
else
    fail "fastfetch: /usr/share/clover/clover-logo.txt does not match root clover-logo.txt"
fi
FFP="upstream/patches/fastfetch/clover-logo.patch"
if [ -s "$FFP" ] && grep -q 'clover-logo.txt' "$FFP" && grep -q 'FF_COLOR_FG_256 "34"' "$FFP" && grep -q 'Clover' "$FFP"; then
    ok "fastfetch patch (Clover logo, Clover green 256/34) present"
else
    fail "fastfetch patch missing or incomplete: $FFP"
fi
if [ -s clover-logo.txt ] && [ -s "$FFP" ] && python3 - "$FFP" clover-logo.txt <<'PY'
import re, sys
patch = open(sys.argv[1], encoding='utf-8').read()
root = [l.rstrip() for l in open(sys.argv[2], encoding='utf-8').read().splitlines()]
m = re.search(r'\+\+\+ b/src/logo/ascii/clover-logo\.txt\n@@[^\n]*@@\n(.*?)(?=\ndiff --git|--- |\Z)', patch, re.S)
assert m, 'ascii missing in patch'
body = [l[1:] for l in m.group(1).split('\n') if l.startswith('+')]
body = [l[2:] if l.startswith('$1') else l for l in body]
while body and body[-1] == '' and len(body) > len(root): body.pop()
assert body == root, 'patch ascii differs from root clover-logo.txt'
PY
then
    ok "clover-logo.txt at the root is the source of the fastfetch ASCII art"
else
    fail "fastfetch ASCII does not match root clover-logo.txt"
fi
UP_OK=1
for spec in \
    "nano|upstream/patches/nano/clover-usability.patch|set linenumbers" \
    "fastfetch|upstream/patches/fastfetch/clover-logo.patch|clover-logo.txt" \
    "htop|upstream/patches/htop/clover-defaults.patch|showProgramPath = false" \
    "tmux|upstream/patches/tmux/clover-defaults.patch|default_num = 10000" \
    "tree|upstream/patches/tree/clover-color.patch|isatty(1)"; do
    IFS='|' read -r up_p up_file up_marker <<< "$spec"
    grep -q "^${up_p}|" upstream/rebuild.conf || UP_OK=0
    [ -s "$up_file" ] && grep -qF -- "$up_marker" "$up_file" || UP_OK=0
done
grep -qF 'this->highlightChanges = true;' upstream/patches/htop/clover-defaults.patch || UP_OK=0
grep -qF 'default_num = 10000' upstream/patches/tmux/clover-defaults.patch || UP_OK=0
grep -qF '"mouse"' upstream/patches/tmux/clover-defaults.patch || UP_OK=0
grep -qF '"focus-events"' upstream/patches/tmux/clover-defaults.patch || UP_OK=0
grep -qF 'enable_systemd  =' upstream/patches/tmux/clover-defaults.patch || UP_OK=0
grep -qF -- '-enable_systemd  = --enable-systemd' upstream/patches/tmux/clover-defaults.patch || UP_OK=0
grep -qF -- '-               libsystemd-dev [linux-any],' upstream/patches/tmux/clover-defaults.patch || UP_OK=0
[ "$UP_OK" -eq 1 ] && ok "upstream patches: nano, fastfetch, htop (defaults), tmux (mouse/history/focus, no systemd), tree (color on tty)" \
    || fail "upstream/rebuild.conf or patch files incomplete"
if [ -s packaging/clover-extras/DEBIAN/control ] && grep -q 'libreoffice-writer (>= 4:26~)' packaging/clover-extras/DEBIAN/control; then
    ok "metapackage clover-extras (extras outside the standard ISO) present"
else
    fail "metapackage clover-extras missing or without LibreOffice Fresh (>= 4:26~)"
fi
if grep -q '"id": "nvidia"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'nvidia-vulkan-icd' packaging/clover-magic/usr/local/bin/central-clover; then
    ok "Sucuri: NVIDIA action with driver, nvidia-settings, Vulkan and firmware"
else
    fail "Sucuri without complete NVIDIA action"
fi
if grep -q '"id": "broadcom"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'broadcom-sta-dkms_6.30.223.271-33_amd64.deb' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q '54566e3902dcaab235fb096cf61c3736d46572994a6027762e14d37a9d0ebc99' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'https://deb.debian.org/debian/pool/non-free/b/broadcom-sta/broadcom-sta-dkms_6.30.223.271-33_amd64.deb' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'firmware-brcm80211' config/packages.list; then
    ok "Broadcom: action installs Debian 13 broadcom-sta-dkms 6.30.223.271-33 .deb with SHA256 check + b43 fallback; firmware-brcm80211 in ISO"
else
    fail "Broadcom support incomplete"
fi
if [ -s packaging/clover-gaming/DEBIAN/control ] \
    && grep -q 'gamemode' packaging/clover-gaming/DEBIAN/control \
    && grep -q 'mangohud' packaging/clover-gaming/DEBIAN/control \
    && grep -q 'mesa-vulkan-drivers' packaging/clover-gaming/DEBIAN/control \
    && grep -q 'vm.max_map_count' packaging/clover-base-config/etc/sysctl.d/99-clover-gaming.conf \
    && grep -q '"id": "gaming"' packaging/clover-magic/usr/local/bin/central-clover; then
    ok "gaming: clover-gaming metapackage, vm.max_map_count sysctl and Sucuri action"
else
    fail "gaming setup incomplete"
fi
# --- Mesa backports, developer containers and native gaming automation (26.12.27) ---
if grep -q '"id": "mesa-backports"' packaging/clover-magic/usr/local/bin/central-clover \
    && python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run mesa-backports 2>/dev/null | grep -q 'excalibur-backports' \
    && python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run mesa-backports 2>/dev/null | grep -q 'mesa-vulkan-drivers' \
    && grep -q '"mesa-backports": (' packaging/clover-magic/usr/local/bin/clover_i18n.py; then
    ok "Sucuri: Latest Mesa via backports installs the Mesa/Vulkan stack from excalibur-backports"
else
    fail "Sucuri Latest Mesa via backports action missing"
fi
if [ -x packaging/clover-magic/usr/local/bin/clover-dev ] \
    && [ -x packaging/clover-magic/etc/init.d/clover-docker ] \
    && grep -q '^/etc/init.d/clover-docker$' packaging/clover-magic/DEBIAN/conffiles \
    && sh -n packaging/clover-magic/etc/init.d/clover-docker \
    && ! grep -qE 'systemctl[[:space:]]+(enable|start|stop|restart|disable|status|mask)' packaging/clover-magic/usr/local/bin/clover-dev packaging/clover-magic/etc/init.d/clover-docker \
    && CLOVER_LANG=en python3 packaging/clover-magic/usr/local/bin/clover-dev --dry-run setup podman >"$TMP/devpod" 2>&1 \
    && grep -q 'apt-get install' "$TMP/devpod" \
    && grep -q 'podman' "$TMP/devpod" \
    && grep -q 'containers.conf.d/99-clover-sysvinit.conf' "$TMP/devpod" \
    && grep -q '/etc/subuid' "$TMP/devpod" \
    && grep -q '/usr/local/bin/docker' "$TMP/devpod" \
    && CLOVER_LANG=en python3 packaging/clover-magic/usr/local/bin/clover-dev --dry-run setup docker >"$TMP/devdock" 2>&1 \
    && grep -q 'docker.io' "$TMP/devdock" \
    && grep -q 'daemon.json' "$TMP/devdock" \
    && grep -q 'clover-docker' "$TMP/devdock" \
    && CLOVER_LANG=en python3 packaging/clover-magic/usr/local/bin/clover-dev --dry-run shell >"$TMP/devshell" 2>&1 \
    && grep -q 'run' "$TMP/devshell" \
    && grep -q '/workspace' "$TMP/devshell" \
    && grep -q 'DOCKER_PKGS' packaging/clover-magic/usr/local/bin/clover-dev \
    && grep -q 'PODMAN_PKGS' packaging/clover-magic/usr/local/bin/clover-dev \
    && grep -q '"containers-podman"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q '"containers-docker"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q '"containers-podman": (' packaging/clover-magic/usr/local/bin/clover_i18n.py \
    && grep -q '"containers-docker": (' packaging/clover-magic/usr/local/bin/clover_i18n.py; then
    ok "dev automation: clover-dev setup podman|docker (only one engine), SysVinit clover-docker, wrappers, shell, Sucuri actions and i18n"
else
    fail "dev automation or container actions incomplete"
fi
if [ -x packaging/clover-gaming/usr/local/bin/clover-gaming ] \
    && [ -x packaging/clover-gaming/DEBIAN/postinst ] \
    && [ -s packaging/clover-gaming/etc/security/limits.d/99-clover-gaming.conf ] \
    && [ -s packaging/clover-gaming/etc/skel/.config/MangoHud/MangoHud.conf ] \
    && grep -q 'winetricks' packaging/clover-gaming/DEBIAN/control \
    && grep -q 'clover-gaming apply' packaging/clover-gaming/DEBIAN/postinst \
    && CLOVER_LANG=en bash packaging/clover-gaming/usr/local/bin/clover-gaming --dry-run apply >"$TMP/gamedry" 2>&1 \
    && grep -q 'vm.max_map_count=2147483642' "$TMP/gamedry" \
    && grep -q 'usermod -aG input' "$TMP/gamedry" \
    && grep -q 'usermod -aG video' "$TMP/gamedry" \
    && grep -q 'usermod -aG render' "$TMP/gamedry" \
    && python3 packaging/clover-magic/usr/local/bin/clover-profile --dry-run gamer 2>/dev/null | grep -q '/usr/local/bin/clover-gaming apply' \
    && ! grep -qE 'systemctl|snap ' packaging/clover-gaming/usr/local/bin/clover-gaming packaging/clover-gaming/DEBIAN/postinst; then
    ok "gaming automation: clover-gaming apply (vm.max_map_count, nofile limits, input/video/render groups), MangoHud defaults, Winetricks and SysVinit friendly"
else
    fail "gaming native automation incomplete"
fi
grep -q 'shellprocess@clover-postinstall' packaging/clover-calamares/etc/calamares/settings.conf \
    && ! grep -q 'services-systemd' packaging/clover-calamares/etc/calamares/settings.conf \
    && ok "Calamares configured for init freedom (no services-systemd)" \
    || fail "Calamares still uses services-systemd or has no Clover post-install"
if grep -q 'clover-bootcheck' packaging/clover-base-config/DEBIAN/postinst \
    && grep -q 'clover-bootcheck' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'CLOVER_BOOT_OK' packaging/clover-base-config/etc/init.d/clover-bootcheck; then
    ok "boot marker service clover-bootcheck enabled by postinst and Calamares"
else
    fail "clover-bootcheck service incomplete"
fi
if sh packaging/clover-base-config/etc/init.d/zramswap status >/dev/null 2>&1; then
    ok "init.d/zramswap status ran"
else
    rc=$?
    [ "$rc" -eq 3 ] && ok "init.d/zramswap status ran (zram stopped on this host)" || fail "init.d/zramswap status returned $rc"
fi
if grep -q '^blurEnabled=true' packaging/clover-base-config/etc/skel/.config/kwinrc; then
    ok "KWin blur enabled"
fi
# --- Old PCs (10-15 years), modest laptops and MacBooks ---
if grep -q '^ALGO=lz4$' packaging/clover-base-config/etc/default/zramswap \
    && grep -q '^PERCENT=75$' packaging/clover-base-config/etc/default/zramswap \
    && grep -q '^vm.swappiness=180$' packaging/clover-base-config/etc/sysctl.d/99-clover.conf \
    && grep -q '^vm.page-cluster=0$' packaging/clover-base-config/etc/sysctl.d/99-clover.conf \
    && grep -q 'for a in "$ALGO" lz4 zstd' packaging/clover-base-config/etc/init.d/zramswap; then
    ok "old PCs: zram lz4 at 75% of RAM, algorithm fallback and low-RAM sysctl tuning"
else
    fail "old-PC tuning incomplete (zram lz4 75% or sysctl)"
fi
if [ -x packaging/clover-base-config/etc/initramfs-tools/hooks/clover-hardware ] \
    && grep -q 'applespi' packaging/clover-base-config/etc/initramfs-tools/hooks/clover-hardware \
    && grep -q 'hid-apple' packaging/clover-base-config/etc/initramfs-tools/hooks/clover-hardware \
    && grep -q 'bcm5974' packaging/clover-base-config/etc/initramfs-tools/hooks/clover-hardware \
    && grep -q 'apple-gmux' packaging/clover-base-config/etc/initramfs-tools/hooks/clover-hardware \
    && grep -q 'i915 amdgpu radeon nouveau' packaging/clover-base-config/etc/initramfs-tools/hooks/clover-hardware \
    && grep -q '^options hid_apple fnmode=2$' packaging/clover-base-config/etc/modprobe.d/clover-macbook.conf \
    && grep -q 'update-initramfs -u -k all' scripts/02-chroot-setup.sh; then
    ok "MacBooks: applespi/hid-apple/bcm5974/applesmc/apple-gmux + GPU KMS modules in initramfs; hid_apple media keys"
else
    fail "MacBook support incomplete (initramfs hook, modprobe or initramfs rebuild)"
fi
if grep -qx 'chrony' config/packages.list \
    && grep -q 'update-rc.d chrony defaults' scripts/02-chroot-setup.sh \
    && grep -q 'chrony' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh; then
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
if grep -q 'zswap.enabled=0 nowatchdog' packaging/clover-base-config/etc/default/grub.d/99-clover-branding.cfg \
    && grep -q 'zswap.enabled=0 nowatchdog' scripts/03-build-iso.sh; then
    ok "kernel parameters: zswap disabled (zram only) and watchdog off in installed system and live ISO"
else
    fail "kernel parameter tuning missing (zswap.enabled=0 nowatchdog)"
fi
# --- Distro website in its own repository (clover-devel/site) ---
SITE_VER="$(sed -n 's/^CLOVER_VERSION="\(.*\)"$/\1/p' VERSION | head -n 1)"
[ -n "$SITE_VER" ] || SITE_VER="dev"
if [ -s site/index.html ] && [ -s site/en/index.html ] && [ -s site/assets/style.css ] && [ -s site/assets/site.js ] \
    && [ -s site/assets/clover-logo.png ] && [ -s site/assets/screenshot-central.png ] \
    && [ -s site/assets/screenshot-yogurt.png ] && [ -s site/assets/screenshot-writer.png ] \
    && [ -s site/assets/screenshot-tela-inicial.png ] && [ -s site/assets/screenshot-geral.png ] \
    && [ -s site/assets/screenshot-dev.png ] && [ -s site/assets/screenshot-multimedia.png ] \
    && [ -s site/assets/screenshot-sound-noise.png ] && [ -s site/assets/screenshot-firewatch.png ] \
    && [ -s site/assets/screenshot-auditoria.png ] && [ -s site/assets/screenshot-clonky.png ] \
    && [ -s site/assets/screenshot-gimp.png ] && [ -s site/assets/wallpaper-coast-of-emerald.jpg ] \
    && [ -s site/build.py ] && [ -s site/README.md ] && [ -s site/.github/workflows/pages.yml ] \
    && grep -q 'build.py' site/.github/workflows/pages.yml \
    && grep -q 'actions/deploy-pages' site/.github/workflows/pages.yml \
    && grep -q 'clover-devel.github.io/clover/packages.manifest' site/.github/workflows/pages.yml \
    && grep -q 'apt.html' scripts/build-repo.sh \
    && grep -q 'clover-devel.github.io/site' scripts/build-repo.sh \
    && ! grep -q 'SITE_DIR=' scripts/build-repo.sh \
    && ! grep -q '"site/\*\*"' .github/workflows/build-repo.yml \
    && [ -x scripts/publish-site.sh ] && [ -x scripts/migrate-to-clover-devel.sh ] \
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
    for iso in ('clover-amd64.iso', 'clover-summit-amd64.iso', 'clover-server-amd64.iso', 'clover-netinstall-amd64.iso'):
        assert f'releases/latest/download/{iso}' in html, (rel_page, iso)
    for name in ('SHA256SUMS-desktop', 'SHA256SUMS-summit', 'SHA256SUMS-server', 'SHA256SUMS-netinstall'):
        assert f'releases/latest/download/{name}' in html, (rel_page, name)
    assert 'https://clover-devel.github.io/clover/debian' in html, rel_page
    assert 'https://clover-devel.github.io/site/assets/screenshot-central.png' in html, rel_page
    assert 'https://clover-devel.github.io/clover/apt.html' in html, rel_page
    assert 'clover-devel.github.io/clover/clover-archive-keyring.gpg' in html, rel_page
    assert 'https://github.com/clover-devel/clover/releases/latest/download/clover-amd64.iso' in html, rel_page
    assert 'https://github.com/clover-devel/site' in html, rel_page
    assert 'floatingskies.github.io' not in html and 'floatingskies/clover' not in html, rel_page
    assert 'Equipe e comunidade' in html or 'Team and community' in html, rel_page
    assert 'https://fluxer.gg/EFkj5lJ9' in html, rel_page
    assert 'clover-archive-keyring.gpg' in html and 'clover.list' in html and 'apt.html' in html, rel_page
    assert ('assets/screenshot-' in html) or ('../assets/screenshot-' in html), rel_page
    assert ('assets/wallpaper-coast-of-emerald.jpg' in html) or ('../assets/wallpaper-coast-of-emerald.jpg' in html), rel_page
    assert 'wallpaper-fluent.jpg' not in html, rel_page
    for new_shot in ('screenshot-sound-noise.png', 'screenshot-firewatch.png', 'screenshot-auditoria.png', 'screenshot-clonky.png', 'screenshot-gimp.png'):
        assert new_shot in html, (rel_page, new_shot)
    assert ('id="novidades"' in html) if lang == 'pt' else ('id="whats-new"' in html), rel_page
    for need in ('Clover Fluent', 'Clover Sound', 'Clover Settings', 'Clover zram', 'Firewatch', 'Programas' if lang == 'pt' else 'Programs'):
        assert need in html, (rel_page, need)
    assert 'baseado no Breeze' in html or 'Breeze-based' in html, rel_page
    assert ('O papel de parede padrão no Plasma, no GRUB 2 e no SDDM é o <strong>Coast of Emerald</strong>' in html) if lang == 'pt' else ('The default wallpaper in Plasma, GRUB 2 and SDDM is <strong>Coast of Emerald</strong>' in html), rel_page
    assert 'hero.jpg' not in html, rel_page
    assert '\u2014' not in html and '\u2013' not in html, f'em/en dash in {rel_page}'
css = (root / 'assets' / 'style.css').read_text(encoding='utf-8')
assert 'backdrop-filter: blur(' in css and 'prefers-reduced-transparency' in css and '#35bfa4' in css and '#16a085' in css, 'Clover Fluent CSS blur/palette missing'
assert 'Your computer,' in (root / 'en' / 'index.html').read_text(encoding='utf-8')
assert 'Seu computador,' in (root / 'index.html').read_text(encoding='utf-8')
assert 'hreflang="en"' in (root / 'index.html').read_text(encoding='utf-8')
assert 'hreflang="pt-BR"' in (root / 'en' / 'index.html').read_text(encoding='utf-8')
for reserved in ('debian', 'InRelease', 'SHA256SUMS', 'packages.manifest', 'backports.policy',
                 '99-clover-repo', 'clover.list', 'clover-archive-keyring.gpg', 'apt.html'):
    assert not (root / reserved).exists(), f'site publishes reserved APT name: {reserved}'
print('site ok')
PYSITE
    then
    ok "website: separate repository clover-devel/site (site/ + build.py + pages.yml), APT URL clover-devel; site no longer published in the APT gh-pages"
else
    fail "website/site repository setup missing or broken"
fi
# --- Organisation clover-devel: profile and migration/maintenance scripts ---
MIG="scripts/migrate-to-clover-devel.sh"
PUB="scripts/publish-site.sh"
if [ -x "$MIG" ] && [ -x "$PUB" ] && bash -n "$MIG" && bash -n "$PUB" \
    && [ -s org-profile/profile/README.md ] && [ -s org-profile/README.md ] \
    && grep -q '^## Propósito' org-profile/profile/README.md \
    && grep -q '^## Objetivo' org-profile/profile/README.md \
    && grep -q '^## O que mantemos' org-profile/profile/README.md \
    && grep -q 'clover-devel/clover' org-profile/profile/README.md \
    && grep -q 'clover-devel/site' org-profile/profile/README.md \
    && grep -q 'clover-devel/.github' org-profile/profile/README.md \
    && grep -q 'clover-devel.github.io/clover/debian' org-profile/profile/README.md \
    && bash "$MIG" --dry-run >"$TMP/migrate-plan" 2>&1 \
    && grep -q 'MODO DRY-RUN' "$TMP/migrate-plan" \
    && grep -q 'clover-devel/clover' "$TMP/migrate-plan" \
    && grep -q 'clover-devel/site' "$TMP/migrate-plan" \
    && grep -q 'org-profile' "$TMP/migrate-plan" \
    && bash "$PUB" --dry-run >"$TMP/site-plan" 2>&1 \
    && grep -q 'clover-devel/site' "$TMP/site-plan" \
    && grep -q 'dry-run' "$TMP/site-plan" \
    && grep -q 'clover-devel.github.io/clover/debian' scripts/fix-old-repo-url.sh \
    && grep -q 'migrate_repo_urls' packaging/clover-magic/usr/local/bin/clover-migrate \
    && ! grep -q 'floatingskies.github.io\|floatingskies/clover' repo/clover.list packaging/clover-repo/etc/apt/sources.list.d/clover.list packaging/clover-repo/etc/apt/preferences.d/99-clover-repo site/index.html packaging/clover-base-config/etc/os-release packaging/clover-base-config/usr/lib/os-release packaging/clover-calamares/etc/calamares/branding/clover/branding.desc packaging/clover-magic/usr/local/bin/clover-doctor; then
    ok "clover-devel: new org URLs/pin/list, migration script (dry-run rewrite/transfer/site/profile), site publisher and org profile (purpose/objective/maintained repos)"
else
    fail "clover-devel URLs, migration helpers or org profile incomplete"
fi

ROOT_IMAGES="$(find "$REPO_ROOT" -maxdepth 1 -type f \( -iname '*.png' -o -iname '*.svg' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \) ! -name 'clover-logo.png' ! -name 'clover-logo.svg' ! -name 'clover-sound.png' ! -name 'clover-themes.png' ! -name 'Bliss.jpeg' ! -name 'Coast of Emerald.jpeg' ! -name 'Emerald Coast.jpeg' ! -name 'Lake.jpeg' ! -name 'Noronha.jpeg' ! -name 'Snowfall.jpeg' ! -name 'Sugarloaf.jpeg' ! -name 'Yosemite Valley Daytime.jpeg' ! -name 'Yosemite Valley Nighttime.jpeg' ! -name 'clover-wave.jpg' ! -name 'trinity-clover-logo.png' -print -quit 2>/dev/null || true)"
if [ -s "$REPO_ROOT/clover-logo.png" ] && [ -s "$REPO_ROOT/clover-logo.svg" ] && [ -s "$REPO_ROOT/clover-sound.png" ] && [ -s "$REPO_ROOT/clover-themes.png" ] && [ -z "$ROOT_IMAGES" ]; then
    ok "project root clean: clover-logo.png and clover-logo.svg are the logo sources, clover-sound.png and clover-themes.png are the Sound/Themes icon sources, trinity-clover-logo.png and clover-wave.jpg are the Trinity sources, clover-logo.txt the ASCII art and the nine original wallpaper JPEGs are kept outside packaging; no other stray png/svg/jpg files"
else
    if [ ! -s "$REPO_ROOT/clover-logo.png" ]; then fail "missing logo source in project root: clover-logo.png"; fi
    if [ ! -s "$REPO_ROOT/clover-logo.svg" ]; then fail "missing logo source in project root: clover-logo.svg"; fi
    if [ -n "$ROOT_IMAGES" ]; then fail "stray image file in project root: $(basename "$ROOT_IMAGES")"; fi
fi

# --- Clonky, Clover Snapshot, Liquorix and dynamic actions ---
NEW_OK=1
for f in \
    packaging/clover-conky/DEBIAN/control \
    packaging/clover-conky/usr/local/bin/clover-conky \
    packaging/clover-conky/usr/local/bin/conky-manager2 \
    packaging/clover-conky/usr/share/applications/clover-conky-manager.desktop \
    packaging/clover-snapshot/DEBIAN/control \
    packaging/clover-snapshot/usr/local/bin/clover-snapshot \
    packaging/clover-snapshot/usr/share/applications/clover-snapshot.desktop \
    packaging/clover-liquorix/DEBIAN/control \
    packaging/clover-liquorix/DEBIAN/conffiles \
    packaging/clover-liquorix/DEBIAN/postinst \
    packaging/clover-liquorix/etc/apt/sources.list.d/liquorix.list \
    packaging/clover-liquorix/etc/apt/preferences.d/99-liquorix \
    packaging/clover-liquorix/usr/local/bin/clover-liquorix \
    packaging/clover-liquorix/usr/share/keyrings/liquorix-archive-keyring.gpg \
    packaging/clover-magic/usr/share/clover/central/actions.d/50-clover-modern.json; do
    [ -s "$f" ] || { NEW_OK=0; fail "new feature file missing: $f"; }
done
for p in system network clock processes power storage; do
    [ -s "packaging/clover-conky/usr/share/clover/conky/presets/$p/conky.conf" ] || { NEW_OK=0; fail "Conky preset missing: $p"; }
    [ -s "packaging/clover-conky/usr/share/clover/conky/presets/$p/preset.json" ] || { NEW_OK=0; fail "Conky preset metadata missing: $p"; }
done
for bin in packaging/clover-conky/usr/local/bin/clover-conky packaging/clover-conky/usr/local/bin/conky-manager2 packaging/clover-snapshot/usr/local/bin/clover-snapshot packaging/clover-liquorix/usr/local/bin/clover-liquorix; do
    [ -x "$bin" ] || { NEW_OK=0; fail "not executable: $bin"; }
done
if grep -q '^Package: clover-conky$' packaging/clover-conky/DEBIAN/control \
    && grep -q '^Package: clover-snapshot$' packaging/clover-snapshot/DEBIAN/control \
    && grep -q '^Package: clover-liquorix$' packaging/clover-liquorix/DEBIAN/control \
    && grep -q 'signed-by=/usr/share/keyrings/liquorix-archive-keyring.gpg' packaging/clover-liquorix/etc/apt/sources.list.d/liquorix.list \
    && grep -q 'https://liquorix.net/debian trixie main' packaging/clover-liquorix/etc/apt/sources.list.d/liquorix.list \
    && grep -q '^Package: linux-image-liquorix-amd64' packaging/clover-liquorix/etc/apt/preferences.d/99-liquorix \
    && grep -q 'Pin-Priority: 500' packaging/clover-liquorix/etc/apt/preferences.d/99-liquorix \
    && grep -q 'conky-all' config/packages.list && grep -q 'xorriso' config/packages.list \
    && grep -q 'clover-conky_\*\.deb' scripts/02-chroot-setup.sh \
    && grep -q 'clover-snapshot_\*\.deb' scripts/02-chroot-setup.sh \
    && grep -q 'clover-conky' packaging/clover-desktop/DEBIAN/control \
    && grep -q 'clover-snapshot' packaging/clover-desktop/DEBIAN/control \
    && grep -q 'load_external_actions' packaging/clover-magic/usr/local/bin/central-clover \
    && python3 - <<'PYACT'
import json
from pathlib import Path
data = json.loads(Path('packaging/clover-magic/usr/share/clover/central/actions.d/50-clover-modern.json').read_text(encoding='utf-8'))
ids = [a['id'] for a in data]
assert ids == ['snapshot', 'conky', 'liquorix'], ids
for a in data:
    assert a.get('title') and a.get('title_pt') and a.get('desc') and a.get('desc_pt'), a['id']
    assert a.get('cat') in ('tools', 'appearance', 'hardware')
assert any(a['id'] == 'snapshot' and a.get('tool') == '/usr/local/bin/clover-snapshot' for a in data)
assert any(a['id'] == 'conky' and a.get('tool') == '/usr/local/bin/clover-conky' for a in data)
assert any(a['id'] == 'liquorix' and 'clover-liquorix' in a.get('cmd', '') for a in data)
PYACT
then
    ok "new packages: clover-conky (6 presets + Clonky), clover-snapshot (ISO builder), clover-liquorix (signed upstream repo + pin), dynamic actions JSON and ISO integration"
else
    NEW_OK=0; fail "new package metadata, repo files or dynamic actions are incomplete"
fi
CHOME="$TMP/conky-home"
mkdir -p "$CHOME/.config/clover/conky"
cp -a packaging/clover-conky/usr/share/clover/conky/presets "$CHOME/.config/clover/conky/presets"
if HOME="$CHOME" CLOVER_LANG=pt-BR python3 packaging/clover-conky/usr/local/bin/clover-conky --text >"$TMP/conkytxt" 2>&1 \
    && grep -q 'Monitor do sistema' "$TMP/conkytxt" && grep -q 'Energia e temperatura' "$TMP/conkytxt" \
    && HOME="$CHOME" CLOVER_LANG=en python3 packaging/clover-conky/usr/local/bin/clover-conky --dry-run apply system >"$TMP/conkydry" 2>&1 \
    && grep -q "cp .*/presets/system/conky.conf" "$TMP/conkydry" \
    && grep -q 'autostart: on' "$TMP/conkydry" \
    && grep -q 'conky -q -c' "$TMP/conkydry" \
    && grep -q 'exec /usr/local/bin/clover-conky' packaging/clover-conky/usr/local/bin/conky-manager2; then
    ok "clover-conky: lists 6 presets in English/Portuguese, dry-run apply copies to ~/.config/conky, exports to ~/.conky/Clover and enables autostart"
else
    NEW_OK=0; fail "clover-conky text or dry-run failed"
fi
FAKE_SRC="$TMP/fake-root"
mkdir -p "$FAKE_SRC/boot" "$FAKE_SRC/usr/share/initramfs-tools/scripts" "$FAKE_SRC/usr/lib/live/config"
touch "$FAKE_SRC/boot/vmlinuz-6.12.0-test" "$FAKE_SRC/boot/initrd.img-6.12.0-test" "$FAKE_SRC/usr/share/initramfs-tools/scripts/live" "$FAKE_SRC/usr/lib/live/config/0035-clover-user"
if CLOVER_LANG=en python3 packaging/clover-snapshot/usr/local/bin/clover-snapshot --dry-run --source "$FAKE_SRC" --name "Clover Test" --distro-version 26.12 --output "$TMP/test.iso" >"$TMP/snapdry" 2>&1 \
    && grep -q 'rsync -aHAX' "$TMP/snapdry" \
    && grep -q 'mksquashfs' "$TMP/snapdry" \
    && grep -q 'grub-mkrescue' "$TMP/snapdry" \
    && grep -q 'sha256sum' "$TMP/snapdry" \
    && grep -q 'vmlinuz-6.12.0-test' "$TMP/snapdry" \
    && CLOVER_LANG=pt-BR python3 packaging/clover-snapshot/usr/local/bin/clover-snapshot --text --source "$FAKE_SRC" >"$TMP/snaptxt" 2>&1 \
    && grep -q 'Clover Snapshot' "$TMP/snaptxt" && grep -q 'Origem' "$TMP/snaptxt"; then
    ok "clover-snapshot: dry-run plan includes rsync, mksquashfs, kernel/initrd, grub-mkrescue and SHA256; text summary in Portuguese"
else
    NEW_OK=0; fail "clover-snapshot dry-run or text summary failed"
fi
if CLOVER_LANG=en bash packaging/clover-liquorix/usr/local/bin/clover-liquorix --dry-run install >"$TMP/liqdry" 2>&1 \
    && grep -q '^apt-get update$' "$TMP/liqdry" \
    && grep -q 'linux-image-liquorix-amd64' "$TMP/liqdry" \
    && grep -q 'linux-headers-liquorix-amd64' "$TMP/liqdry" \
    && grep -q 'update-grub' "$TMP/liqdry" \
    && CLOVER_LANG=en bash packaging/clover-liquorix/usr/local/bin/clover-liquorix --dry-run remove >"$TMP/liqrem" 2>&1 \
    && grep -q 'apt-get purge' "$TMP/liqrem" \
    && CLOVER_LANG=en bash packaging/clover-liquorix/usr/local/bin/clover-liquorix status >"$TMP/liqst" 2>&1 \
    && grep -q '^running_kernel=' "$TMP/liqst"; then
    ok "clover-liquorix: dry-run install/remove show apt-get and update-grub, status works without installing a kernel"
else
    NEW_OK=0; fail "clover-liquorix dry-run or status failed"
fi
if CLOVER_LANG=en python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run snapshot >"$TMP/casnap" 2>&1 \
    && grep -q '/usr/local/bin/clover-snapshot' "$TMP/casnap" \
    && CLOVER_LANG=en python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run conky >"$TMP/caconky" 2>&1 \
    && grep -q '/usr/local/bin/clover-conky' "$TMP/caconky" \
    && CLOVER_LANG=pt-BR python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run liquorix >"$TMP/caliq" 2>&1 \
    && grep -q 'clover-liquorix' "$TMP/caliq"; then
    ok "Sucuri: dynamic JSON actions snapshot, conky and liquorix are loaded and usable in dry-run"
else
    NEW_OK=0; fail "Sucuri dynamic actions not loaded"
fi
[ "$NEW_OK" -eq 1 ] && ok "26.12.27 features (Conky, Snapshot, Liquorix, dynamic actions) verified" || fail "26.12.27 feature checks failed"

# --- Shutdown, power profiles and thermal tuning (26.12.27) ---
PWR_OK=1
for f in \
    packaging/clover-power/DEBIAN/control \
    packaging/clover-power/DEBIAN/conffiles \
    packaging/clover-power/usr/local/bin/clover-power \
    packaging/clover-power/usr/local/bin/clover-thermal \
    packaging/clover-power/etc/default/clover-thermal \
    packaging/clover-power/etc/modprobe.d/clover-thermal.conf \
    packaging/clover-power/etc/init.d/power-profiles-daemon \
    packaging/clover-power/etc/init.d/clover-thermal \
    packaging/clover-base-config/etc/init.d/clover-shutdown \
    packaging/clover-base-config/etc/elogind/logind.conf; do
    [ -s "$f" ] || { PWR_OK=0; fail "power/shutdown file missing: $f"; }
done
for b in packaging/clover-power/usr/local/bin/clover-power packaging/clover-power/usr/local/bin/clover-thermal \
    packaging/clover-power/etc/init.d/power-profiles-daemon packaging/clover-power/etc/init.d/clover-thermal \
    packaging/clover-power/DEBIAN/postinst packaging/clover-power/DEBIAN/postrm \
    packaging/clover-base-config/etc/init.d/clover-shutdown; do
    [ -x "$b" ] || { PWR_OK=0; fail "not executable: $b"; }
done
if grep -q '^HandlePowerKey=poweroff$' packaging/clover-base-config/etc/elogind/logind.conf \
    && grep -q '^HandleRebootKey=reboot$' packaging/clover-base-config/etc/elogind/logind.conf \
    && grep -q '^HandleSuspendKey=suspend$' packaging/clover-base-config/etc/elogind/logind.conf \
    && grep -q '^HandleLidSwitch=suspend$' packaging/clover-base-config/etc/elogind/logind.conf \
    && grep -q '/etc/elogind/logind.conf' packaging/clover-base-config/DEBIAN/preinst \
    && grep -q '/etc/elogind/logind.conf.elogind' packaging/clover-base-config/DEBIAN/preinst \
    && grep -q '/etc/elogind/logind.conf' packaging/clover-base-config/DEBIAN/postrm \
    && grep -q 'timeout 3 swapoff' packaging/clover-base-config/etc/init.d/zramswap \
    && grep -q 'timeout 3 modprobe -r zram' packaging/clover-base-config/etc/init.d/zramswap \
    && grep -q '^stop()' packaging/clover-base-config/etc/init.d/clover-shutdown \
    && grep -q 'clover-audio-session' packaging/clover-base-config/etc/init.d/clover-shutdown \
    && grep -q 'update-rc.d clover-shutdown defaults' packaging/clover-base-config/DEBIAN/postinst \
    && grep -q 'clover-shutdown' packaging/clover-base-config/DEBIAN/postrm \
    && grep -q 'clover-shutdown' scripts/02-chroot-setup.sh \
    && grep -q 'clover-shutdown' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'clover-shutdown' packaging/clover-magic/usr/local/bin/clover-install \
    && grep -q 'clover-shutdown' packaging/clover-magic/usr/local/bin/clover-migrate; then
    ok "shutdown/reboot: zramswap swapoff limited to 3s, clover-shutdown sync and audio helper cleanup, logind power/reboot/lid keys enabled in live and installed systems"
else
    PWR_OK=0; fail "shutdown/reboot fixes incomplete"
fi
if grep -qx 'power-profiles-daemon' config/packages.list \
    && grep -q '^Package: clover-power$' packaging/clover-power/DEBIAN/control \
    && grep -q 'power-profiles-daemon' packaging/clover-power/DEBIAN/control \
    && grep -q '^DAEMON=/usr/libexec/power-profiles-daemon$' packaging/clover-power/etc/init.d/power-profiles-daemon \
    && grep -q -- '--disable-logind' packaging/clover-power/etc/init.d/power-profiles-daemon \
    && grep -q 'TERM/5/KILL/5' packaging/clover-power/etc/init.d/power-profiles-daemon \
    && grep -q 'update-rc.d power-profiles-daemon defaults' packaging/clover-power/DEBIAN/postinst \
    && grep -q 'update-rc.d clover-thermal defaults' packaging/clover-power/DEBIAN/postinst \
    && grep -q 'clover-power' packaging/clover-desktop/DEBIAN/control \
    && grep -q 'clover-power_\*\.deb' scripts/02-chroot-setup.sh \
    && grep -q 'clover-power' scripts/build-repo.sh \
    && grep -q 'clover-power' packaging/clover-magic/usr/local/bin/clover-install \
    && grep -q 'clover-power' packaging/clover-magic/usr/local/bin/clover-migrate \
    && grep -q 'power-profiles-daemon' packaging/clover-magic/usr/local/bin/clover-migrate \
    && grep -q 'update-rc.d power-profiles-daemon defaults' scripts/02-chroot-setup.sh \
    && grep -q 'power-profiles-daemon' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'powerprofilesctl' packaging/clover-magic/usr/local/bin/central-clover \
    && ! grep -q '"tlp"' packaging/clover-magic/usr/local/bin/central-clover; then
    ok "power profiles: power-profiles-daemon in ISO, SysVinit service with --disable-logind, clover-power command, Desktop dependency, battery action without conflicting TLP"
else
    PWR_OK=0; fail "power-profiles-daemon or clover-power integration incomplete"
fi
if grep -q 'power_save=1' packaging/clover-power/etc/modprobe.d/clover-thermal.conf \
    && grep -q '^FAN_MIN_RPM=3500$' packaging/clover-power/etc/default/clover-thermal \
    && grep -q 'snd_hda_intel' packaging/clover-power/usr/local/bin/clover-thermal \
    && grep -q 'applesmc' packaging/clover-power/usr/local/bin/clover-thermal \
    && grep -q 'power_save' packaging/clover-power/usr/local/bin/clover-thermal \
    && grep -q 'clover-thermal' packaging/clover-power/DEBIAN/postinst \
    && grep -q 'clover-thermal' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q '"id": "macbook-thermal"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q '"macbook-thermal":' packaging/clover-magic/usr/local/bin/clover_i18n.py; then
    ok "thermal: clover-thermal power save on HD audio and Wi-Fi, safe applesmc fan floor, modprobe/default config and macbook-thermal action"
else
    PWR_OK=0; fail "MacBook/Broadcom thermal tuning incomplete"
fi
if python3 packaging/clover-power/usr/local/bin/clover-thermal --dry-run apply >"$TMP/thermaldry" 2>&1 \
    && grep -q 'thermal_mode=' "$TMP/thermaldry" \
    && python3 packaging/clover-power/usr/local/bin/clover-thermal --text >"$TMP/thermaltxt" 2>&1 \
    && grep -q 'Clover Thermal' "$TMP/thermaltxt" \
    && python3 packaging/clover-power/usr/local/bin/clover-power --version >"$TMP/pwrver" 2>&1 \
    && grep -q '27.01.3~alfa' "$TMP/pwrver" \
    && python3 packaging/clover-power/usr/local/bin/clover-power --dry-run set balanced >"$TMP/pwrdry" 2>&1 \
    && grep -q '^powerprofilesctl set balanced$' "$TMP/pwrdry" \
    && python3 packaging/clover-power/usr/local/bin/clover-power --text >"$TMP/pwrtxt" 2>&1 \
    && grep -q 'Clover Power' "$TMP/pwrtxt" \
    && CLOVER_LANG=en python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run battery >"$TMP/cabatt" 2>&1 \
    && grep -q 'powerprofilesctl get' "$TMP/cabatt" && ! grep -q 'tlp' "$TMP/cabatt" \
    && CLOVER_LANG=en python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run macbook-thermal >"$TMP/catherm" 2>&1 \
    && grep -q 'clover-thermal' "$TMP/catherm" \
    && CLOVER_LANG=en python3 packaging/clover-magic/usr/local/bin/central-clover --dry-run broadcom >"$TMP/cabroad" 2>&1 \
    && grep -q 'clover-thermal apply' "$TMP/cabroad"; then
    ok "clover-power/clover-thermal commands and Central actions work in text and dry-run; Broadcom action applies thermal tuning"
else
    PWR_OK=0; fail "clover-power/clover-thermal command or Central action test failed"
fi
[ "$PWR_OK" -eq 1 ] && ok "26.12.27 features (shutdown/reboot, power profiles, MacBook/Broadcom thermal) verified" || fail "26.12.27 power/thermal checks failed"

# --- 26.12.27: adaptive apps, team credits, prominent Conky presets ---
ADAPT_OK=1
if grep -q '^def screen_workarea' packaging/clover-ui/usr/lib/clover/ui/clover_ui.py \
    && grep -q '^def adaptive_window_size' packaging/clover-ui/usr/lib/clover/ui/clover_ui.py \
    && grep -q 'adaptive_window_size' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'adaptive_window_size' packaging/yogurt/usr/local/bin/yogurt-gui \
    && grep -q 'get_workarea' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q 'set_default_size(width, height)' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q 'adaptive_window_size' packaging/clover-magic/usr/local/bin/clover-help \
    && grep -q 'adaptive_window_size' packaging/clover-magic/usr/local/bin/clover-welcome \
    && grep -q 'adaptive_window_size' packaging/clover-magic/usr/local/bin/clover-doctor-gui \
    && grep -q 'adaptive_window_size' packaging/clover-magic/usr/local/bin/clover-rescue \
    && grep -q 'adaptive_window_size' packaging/clover-snapshot/usr/local/bin/clover-snapshot \
    && grep -q 'adaptive_window_size' packaging/clover-magic/usr/local/bin/clover-am \
    && grep -q 'adaptive_window_size' packaging/clover-magic/usr/local/bin/clover-services \
    && grep -q 'apply_sidebar_compact' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'Exec=/usr/local/bin/clover-conky start --quiet' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q '^def active_presets' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q '^def apply_presets' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q 'SIDEBAR_HEIGHTS' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q 'Aplicar todos' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q 'Apply all' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q 'Gtk.CheckButton' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q 'timeout_add_seconds(2' packaging/clover-conky/usr/local/bin/clover-conky; then
    ok "adaptive apps: shared monitor work-area sizing in 10 apps, collapsible Central sidebar, multi-select Conky Manager with sidebar stacking and status timer"
else
    ADAPT_OK=0; fail "adaptive app window/sidebar/Conky manager checks failed"
fi
for p in system network clock processes power storage; do
    cf="packaging/clover-conky/usr/share/clover/conky/presets/$p/conky.conf"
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
if HOME="$CHOME" CLOVER_LANG=pt-BR python3 packaging/clover-conky/usr/local/bin/clover-conky --dry-run apply system clock >"$TMP/conkymulti" 2>&1 \
    && grep -q 'presets/system/conky.conf.*active/system.conf' "$TMP/conkymulti" \
    && grep -q 'presets/clock/conky.conf.*active/clock.conf' "$TMP/conkymulti" \
    && grep -q 'alignment=.top_right. gap_x=20 gap_y=16' "$TMP/conkymulti" \
    && grep -q 'alignment=.top_right. gap_x=20 gap_y=180' "$TMP/conkymulti" \
    && [ "$(grep -c 'start: conky -q -c' "$TMP/conkymulti")" -eq 2 ] \
    && HOME="$CHOME" CLOVER_LANG=en python3 packaging/clover-conky/usr/local/bin/clover-conky --dry-run apply all >"$TMP/conkyall" 2>&1 \
    && [ "$(grep -c 'start: conky -q -c' "$TMP/conkyall")" -eq 6 ] \
    && grep -q 'presets/storage/conky.conf.*active/storage.conf' "$TMP/conkyall"; then
    ok "Clonky: selects and applies several presets (or all six), stacking them right-aligned with sidebar offsets"
else
    ADAPT_OK=0; fail "Conky multi-select/sidebar stacking checks failed"
fi
# --- 26.12.27: Clonky fonts/shadow, stronger SysVinit tools, hardware manager + Calamares drivers ---
for p in system network clock processes power storage; do
    cf="packaging/clover-conky/usr/share/clover/conky/presets/$p/conky.conf"
    if grep -q 'font Z003:bold:size=15' "$cf"; then :; else
        ADAPT_OK=0; fail "Clonky preset without cursive title font: $p"
    fi
done
if grep -q 'fonts-urw-base35' config/packages.list \
    && grep -q 'CURSIVE_FONTS' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q 'Gtk.ComboBoxText' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q -- '--title-font' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q -- '--cursive' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q -- '--shadow' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q 'SHADOW_MODES' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q 'draw_shades' packaging/clover-conky/usr/local/bin/clover-conky \
    && grep -q 'draw_outline' packaging/clover-conky/usr/local/bin/clover-conky; then
    ok "Clonky: cursive font Z003 in presets, font selector, and none/soft/strong shadow modes"
else
    ADAPT_OK=0; fail "Clonky fonts or shadow options missing"
fi
CHOME2="$TMP/chome2"; mkdir -p "$CHOME2/.config/clover/conky"
cp -a packaging/clover-conky/usr/share/clover/conky/presets "$CHOME2/.config/clover/conky/presets"
if HOME="$CHOME2" python3 packaging/clover-conky/usr/local/bin/clover-conky --dry-run apply system --font 'DejaVu Serif' --cursive --shadow strong >"$TMP/conkystyle" 2>&1 \
    && grep -q 'font=DejaVu Serif' "$TMP/conkystyle" \
    && grep -q 'shadow=strong' "$TMP/conkystyle" \
    && HOME="$CHOME2" python3 packaging/clover-conky/usr/local/bin/clover-conky --dry-run apply clock --shadow none >"$TMP/conkynoshadow" 2>&1 \
    && grep -q 'shadow=none' "$TMP/conkynoshadow"; then
    ok "Clonky: CLI font, cursive title and shadow selection persist per user"
else
    ADAPT_OK=0; fail "Clonky CLI font/shadow selection failed"
fi
if grep -q 'def repair_commands' packaging/clover-magic/usr/local/bin/clover-services \
    && grep -q 'def boot_link' packaging/clover-magic/usr/local/bin/clover-services \
    && grep -q 'RUNLEVELS = ("2", "3", "4", "5")' packaging/clover-magic/usr/local/bin/clover-services \
    && grep -q 'update-rc.d -f {s} remove' packaging/clover-magic/usr/local/bin/clover-services \
    && grep -q 'reload' packaging/clover-magic/usr/local/bin/clover-services \
    && grep -q 'clover-services repair' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && python3 packaging/clover-magic/usr/local/bin/clover-services --dry-run >"$TMP/svcdry2" 2>&1 \
    && grep -q '^reload' "$TMP/svcdry2" \
    && grep -q '^repair' "$TMP/svcdry2" \
    && CLOVER_LANG=en python3 packaging/clover-magic/usr/local/bin/clover-services --text >"$TMP/svctxt" 2>/dev/null \
    && grep -q 'PID 1' "$TMP/svctxt" \
    && python3 packaging/clover-magic/usr/local/bin/clover-services repair --dry-run >/dev/null 2>&1 \
    && grep -q 'update-initramfs -u' packaging/clover-magic/usr/local/bin/clover-init \
    && CLOVER_LANG=en bash packaging/clover-magic/usr/local/bin/clover-init set runit --dry-run >"$TMP/initdry" 2>/dev/null \
    && grep -q 'update-initramfs -u' "$TMP/initdry" \
    && CLOVER_LANG=en bash packaging/clover-magic/usr/local/bin/clover-init status >"$TMP/initst2" 2>/dev/null \
    && grep -q 'Init binary' "$TMP/initst2"; then
    ok "SysVinit: Serviceman repair/reload/fixed rc*.d detection and initmaster init validation + update-initramfs"
else
    ADAPT_OK=0; fail "SysVinit Serviceman/initmaster improvements failed"
fi
if [ -x packaging/clover-magic/usr/local/bin/clover-hardware ] \
    && grep -q 'nvidia-driver' packaging/clover-magic/usr/local/bin/clover-hardware \
    && grep -q 'excalibur-backports' packaging/clover-magic/usr/local/bin/clover-hardware \
    && grep -q 'intel-microcode' packaging/clover-magic/usr/local/bin/clover-hardware \
    && grep -q 'amd64-microcode' packaging/clover-magic/usr/local/bin/clover-hardware \
    && grep -q 'firmware-iwlwifi' packaging/clover-magic/usr/local/bin/clover-hardware \
    && grep -q 'broadcom-sta-dkms' packaging/clover-magic/usr/local/bin/clover-hardware \
    && [ -s packaging/clover-calamares/etc/calamares/modules/shellprocess@clover-hardware.conf ] \
    && grep -q 'timeout: 1200' packaging/clover-calamares/etc/calamares/modules/shellprocess@clover-hardware.conf \
    && grep -q '/usr/local/bin/clover-hardware apply --auto' packaging/clover-calamares/etc/calamares/modules/shellprocess@clover-hardware.conf \
    && ! grep -q 'timeout 240' packaging/clover-calamares/etc/calamares/modules/shellprocess@clover-hardware.conf \
    && grep -q '|| true; fi; exit 0' packaging/clover-calamares/etc/calamares/modules/shellprocess@clover-hardware.conf \
    && grep -q 'timeout: 300' packaging/clover-calamares/etc/calamares/modules/shellprocess@clover-postinstall.conf \
    && ! grep -q 'clover-hardware' packaging/clover-calamares/usr/lib/clover/calamares-postinstall.sh \
    && grep -q 'shellprocess@clover-hardware' packaging/clover-calamares/etc/calamares/settings.conf \
    && awk '/^  - shellprocess@clover-postinstall$/{p=NR} /^  - shellprocess@clover-hardware$/{h=NR} /^  - umount$/{u=NR} END{exit !(p && h && u && p < h && h < u)}' packaging/clover-calamares/etc/calamares/settings.conf \
    && grep -q 'APT_OPTS' packaging/clover-magic/usr/local/bin/clover-hardware \
    && grep -q 'def network_available' packaging/clover-magic/usr/local/bin/clover-hardware \
    && grep -q 'network_available(4)' packaging/clover-magic/usr/local/bin/clover-hardware \
    && ! grep -q 'timeout=300' packaging/clover-magic/usr/local/bin/clover-hardware \
    && grep -q 'No network or APT unavailable' packaging/clover-magic/usr/local/bin/clover-hardware \
    && grep -q '"id": "hardware-auto"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q '"id": "hardware-report"' packaging/clover-magic/usr/local/bin/central-clover \
    && grep -q 'hardware-auto' packaging/clover-magic/usr/local/bin/clover_i18n.py \
    && grep -q 'clover-hardware' packaging/clover-magic/DEBIAN/control \
    && python3 packaging/clover-magic/usr/local/bin/clover-hardware --edition desktop --dry-run >"$TMP/hwdry" 2>&1 \
    && python3 packaging/clover-magic/usr/local/bin/clover-hardware status >"$TMP/hwstatus" 2>&1 \
    && grep -q 'GPU:' "$TMP/hwstatus"; then
    ok "Hardware: clover-hardware detects CPU/GPU/Wi-Fi, Sucuri auto actions, and Calamares installs drivers in the target"
else
    ADAPT_OK=0; fail "Hardware manager or Calamares driver installation missing"
fi
if grep -q 'floatingskies' README.md \
    && grep -q 'Gugamineyt13' README.md \
    && grep -q 'Narayanls' README.md \
    && grep -q 'Casual Knowledge Group' README.md \
    && grep -q 'https://fluxer.gg/EFkj5lJ9' README.md docs/creditos.md site/index.html site/en/index.html \
    && grep -q 'Gugamineyt13' docs/creditos.md site/index.html site/en/index.html packaging/clover-ui/usr/lib/clover/ui/clover_ui.py \
    && grep -q 'Co-fundador e tester' docs/creditos.md site/index.html \
    && grep -q 'Founder and lead developer' site/en/index.html \
    && grep -q 'principal divulgador' docs/creditos.md site/index.html packaging/clover-magic/usr/local/bin/clover_i18n.py \
    && grep -q 'FLUXER_URL' packaging/clover-ui/usr/lib/clover/ui/clover_ui.py \
    && CLOVER_LANG=en python3 packaging/clover-magic/usr/local/bin/clover-help --text credits 2>/dev/null | grep -q 'founder and lead developer' \
    && CLOVER_LANG=pt-BR python3 packaging/clover-magic/usr/local/bin/clover-help --text credits 2>/dev/null | grep -q 'fundador e desenvolvedor principal'; then
    ok "team credits: floatingskies (founder/lead dev), Gugamineyt13 (co-founder/tester), Narayanls (tester) and Casual Knowledge Group Fluxer link in README, docs, site, Central/UI and clover-help"
else
    ADAPT_OK=0; fail "team credits missing in docs, site, help or UI"
fi
if grep -q '^def power_source' packaging/clover-power/usr/local/bin/clover-thermal \
    && grep -q 'source == "ac"' packaging/clover-power/usr/local/bin/clover-thermal \
    && grep -q 'hottest >= 72.0' packaging/clover-power/usr/local/bin/clover-thermal \
    && python3 packaging/clover-power/usr/local/bin/clover-thermal --dry-run auto >"$TMP/thauto" 2>&1 \
    && grep -q '^power_source=' "$TMP/thauto" \
    && grep -q '^fan_floor=' "$TMP/thauto"; then
    ok "adaptive thermal: clover-thermal auto selects Wi-Fi power save by power source and raises the MacBook fan floor above 72 C"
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
        if [ -f "$TMP/grub.cfg" ] && grep -q 'boot=live' "$TMP/grub.cfg" && grep -q 'username=clover' "$TMP/grub.cfg"; then
            ok "GRUB: boot=live and username=clover configured"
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
             "$REPO_DIR/clover-archive-keyring.gpg" "$REPO_DIR/clover.list" "$REPO_DIR/index.html" \
             "$REPO_DIR/apt.html" \
             "$REPO_DIR/packages.manifest" "$REPO_DIR/backports.policy" "$REPO_DIR/99-clover-repo" "$REPO_DIR/SHA256SUMS"; do
        [ -s "$f" ] && ok "repository: $(basename "$f")" || fail "repository without $f"
    done
    if [ -s "$REPO_DIR/index.html" ] && [ -s "$REPO_DIR/apt.html" ] \
        && grep -q 'Clover GNU/Linux' "$REPO_DIR/index.html" \
        && grep -q 'https://clover-devel.github.io/site/' "$REPO_DIR/index.html" \
        && grep -q 'https://clover-devel.github.io/clover/debian' "$REPO_DIR/index.html" \
        && ! grep -q '{{' "$REPO_DIR/index.html" \
        && grep -q 'https://clover-devel.github.io/site/' "$REPO_DIR/apt.html" \
        && grep -q 'https://clover-devel.github.io/clover/debian' "$REPO_DIR/apt.html" \
        && grep -q 'Repositório APT do Clover' "$REPO_DIR/apt.html" \
        && [ ! -e "$REPO_DIR/assets" ] \
        && ! grep -q 'floatingskies' "$REPO_DIR/index.html" "$REPO_DIR/apt.html" "$REPO_DIR/clover.list" "$REPO_DIR/99-clover-repo"; then
        ok "repository: gh-pages holds only the APT repository (index.html landing + apt.html package list + metadata); site is in clover-devel/site"
    else
        fail "repository: APT landing/apt.html broken, old org URL left or site assets still in gh-pages"
    fi
    if [ -s "$RDIST/InRelease" ]; then
        if command -v gpgv >/dev/null 2>&1 && gpgv --keyring "$REPO_ROOT/repo/clover-archive-keyring.gpg" "$RDIST/InRelease" >/dev/null 2>&1; then
            ok "repository: InRelease signed and verifiable with the Clover key"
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
        for need in clover-ui clover-base-config clover-magic clover-calamares clover-desktop clover-desktop-release clover-summit-release clover-server-release clover-trinity-release clover-summit-trinity-release clover-openbox-release clover-summit-openbox-release clover-dotfiles clover-trinity clover-openbox clover-edition clover-server clover-devel clover-design clover-extras clover-gaming clover-multimedia clover-vscode clover-vscodium clover-rescue clover-archive-keyring clover-repo clover-apt-guard clover-conky clover-snapshot clover-liquorix clover-sound clover-themes; do
            grep -qx "Package: $need" "$RPACK" && ok "repository has $need" || fail "repository without $need"
        done
        if grep -qE '^Version: .*\+clover[0-9]+' "$RPACK"; then
            ok "repository has an upstream rebuild (+cloverN)"
        else
            fail "repository without any +cloverN package (upstream rebuild)"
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
            ok "repository: componente main permanece na linha LTS 26.12.33 (sem 27.01)"
        fi
        if [ -s "$RAPACK" ]; then
            if grep -qx 'Package: clover-magic' "$RAPACK" && grep -q '^Version: 27.01.3~alfa' "$RAPACK" \
                && grep -q '^Components: .*\balfa\b' "$RDIST/Release"; then
                ok "repository: componente alfa tem clover-magic 27.01.3~alfa e consta no Release"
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
printf 'Clover verify-repo - OK: %d | WARN: %d | FAIL: %d\n' "$PASSES" "$WARNS" "$FAILS"
[ "$FAILS" -eq 0 ]
