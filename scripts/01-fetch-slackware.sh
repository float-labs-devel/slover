#!/usr/bin/env bash
# Slover GNU/Linux - 01-fetch-slackware.sh
# Baixa o Slackware Current (slackware64-current) e instala os pacotes .txz
# selecionados por série (config/editions/<edição>.env) na raiz do chroot,
# usando o pkgtools oficial do Slackware (installpkg -root).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=scripts/edition.sh
. "$SCRIPT_DIR/edition.sh"
slover_load_edition "$REPO_ROOT" || exit 1

WORK_DIR="${SLOVER_WORK:-/tmp/slover-build}"
CHROOT_DIR="$WORK_DIR/chroot"
CACHE_DIR="$WORK_DIR/cache"
PKG_CACHE="$CACHE_DIR/pkgs"
PKGTOOLS_DIR="$WORK_DIR/pkgtools"
MIRROR="${SLACKWARE_MIRROR:-$(head -1 "$REPO_ROOT/config/slackware-mirror" | tr -d '[:space:]')}"
MIRROR="${MIRROR%/}"

log() { printf '\033[1;34m[slover-fetch]\033[0m %s\n' "$*"; }
die() { echo "ERRO: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "execute como root (sudo $0)."
for tool in curl tar xz awk python3; do
    command -v "$tool" >/dev/null 2>&1 || die "'$tool' não encontrado no host."
done

mkdir -p "$WORK_DIR" "$CHROOT_DIR" "$CACHE_DIR" "$PKG_CACHE" "$PKGTOOLS_DIR"
mkdir -p "$CHROOT_DIR"/{proc,sys,dev,etc,var/log/packages,var/log/scripts,var/lib/pkgtools}

download() {
    local url="$1" out="$2" tmp="$2.part"
    if [ -s "$out" ]; then return 0; fi
    rm -f "$tmp"
    curl -fsSL --retry 3 --retry-delay 2 --max-time 600 "$url" -o "$tmp" \
        || die "Falha ao baixar $url"
    mv -f "$tmp" "$out"
}

log "Espelho Slackware Current: $MIRROR"
download "$MIRROR/PACKAGES.TXT" "$CACHE_DIR/PACKAGES.TXT"
if [ -f "$CACHE_DIR/PACKAGES.TXT" ] && [ "$(stat -c %s "$CACHE_DIR/PACKAGES.TXT")" -lt 1000 ]; then
    rm -f "$CACHE_DIR/PACKAGES.TXT"
    download "$MIRROR/PACKAGES.TXT" "$CACHE_DIR/PACKAGES.TXT"
fi

log "Selecionando pacotes: séries [$SLOVER_SERIES] (extra: $SLOVER_EXTRA_PKGS)"
python3 - "$CACHE_DIR/PACKAGES.TXT" "$SLOVER_SERIES" "$SLOVER_SKIP" "$SLOVER_EXTRA_PKGS" > "$WORK_DIR/selected.tsv" <<'PY'
import re, sys
pkgtxt, series_s, skip_s, extra_s = sys.argv[1:5]
series = set(series_s.split())
skip = skip_s.split()
extra = extra_s.split()
text = open(pkgtxt, encoding='utf-8', errors='ignore').read()
records = re.findall(r'PACKAGE NAME:  (\S+)\nPACKAGE LOCATION:  \./(\S+)\n', text)

def matches(filename, token):
    return filename == token + '.txz' or filename.startswith(token + '-')

chosen = {}
for filename, location in records:
    ser = location.split('/')[-1]
    if ser in series:
        if any(matches(filename, tok) for tok in skip):
            continue
        chosen[filename] = location
for filename, location in records:
    if any(matches(filename, tok) for tok in extra):
        chosen[filename] = location
# Pacotes essenciais ao boot/live e ao gerenciamento (sempre presentes)
for required in ('pkgtools', 'aaa_base', 'aaa_glibc-solibs', 'bash', 'coreutils', 'tar', 'xz', 'busybox'):
    for filename, location in records:
        if matches(filename, required) and required != 'busybox':
            chosen[filename] = location
for filename in sorted(chosen):
    print(chosen[filename] + '\t' + filename)
PY
[ -s "$WORK_DIR/selected.tsv" ] || die "nenhum pacote selecionado (verifique PACKAGES.TXT e a edição)."
log "Pacotes selecionados: $(wc -l < "$WORK_DIR/selected.tsv")"

# Baixa em paralelo (4 conexões)
export MIRROR PKG_CACHE
log "Baixando pacotes .txz (cache em $PKG_CACHE)..."
while IFS=$'\t' read -r loc file; do
    [ -n "$file" ] || continue
    if [ -s "$PKG_CACHE/$file" ]; then
        printf '%s\n' "$file"
    fi
done < "$WORK_DIR/selected.tsv" > "$WORK_DIR/already.txt"
awk -F'\t' -v c="$PKG_CACHE" 'BEGIN{while((getline l < "'"$WORK_DIR/already.txt"'")>0) have[l]=1} !($2 in have){print $1 "\t" $2}' "$WORK_DIR/selected.tsv" \
    | xargs -r -P 4 -n 1 -d '\n' bash -c '
        loc="${1%%$'"'"'\t'"'"'*}"; file="${1#*$'"'"'\t'"'"'}"
        out="$PKG_CACHE/$file"
        tmp="$out.part"
        curl -fsSL --retry 3 --retry-delay 2 --max-time 900 "$MIRROR/$loc/$file" -o "$tmp" && mv -f "$tmp" "$out" || { rm -f "$tmp"; echo "ERRO: falha em $file" >&2; exit 1; }
      ' _ || die "falha ao baixar pacotes do Slackware."

# pkgtools oficial (installpkg) para instalar no chroot via -root
PKGTOOLS_FILE="$(awk -F'\t' '$2 ~ /^pkgtools-/{print $2; exit}' "$WORK_DIR/selected.tsv")"
[ -n "$PKGTOOLS_FILE" ] || die "pkgtools não encontrado na seleção."
download "$MIRROR/slackware64/a/$PKGTOOLS_FILE" "$PKG_CACHE/$PKGTOOLS_FILE"
rm -rf "$PKGTOOLS_DIR"
mkdir -p "$PKGTOOLS_DIR"
tar -xJf "$PKG_CACHE/$PKGTOOLS_FILE" -C "$PKGTOOLS_DIR"
[ -x "$PKGTOOLS_DIR/sbin/installpkg" ] || die "installpkg não extraído do pkgtools."
mkdir -p "$CHROOT_DIR/var/log/pkgtools" "$CHROOT_DIR/var/lib/pkgtools/douninst"

log "Instalando pacotes no rootfs (installpkg -root)..."
count=0
while IFS=$'\t' read -r loc file; do
    [ -n "$file" ] || continue
    pkg="$PKG_CACHE/$file"
    [ -s "$pkg" ] || die "pacote ausente no cache: $file"
    # doinst.sh roda com cwd=$ROOT; falhas de scripts opcionais não abortam o pacote.
    ROOT="$CHROOT_DIR" "$PKGTOOLS_DIR/sbin/installpkg" -root "$CHROOT_DIR" -terse "$pkg" >/dev/null 2>"$WORK_DIR/installpkg.err" \
        || { echo "ERRO ao instalar $file:" >&2; tail -5 "$WORK_DIR/installpkg.err" >&2; exit 1; }
    count=$((count + 1))
done < "$WORK_DIR/selected.tsv"
log "Pacotes Slackware instalados: $count"

# Lista legível dos pacotes para o manifesto do build
awk -F'\t' '{print $2}' "$WORK_DIR/selected.tsv" | LC_ALL=C sort > "$WORK_DIR/slackware-packages.manifest"
log "Etapa 01 concluída."
