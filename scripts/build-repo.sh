#!/usr/bin/env bash
# Slover GNU/Linux - build-repo.sh
# Constrói o repositório compatible com slapt-get/slackpkg do Slover em uma
# árvore pronta para GitHub Pages:
#
#   <out>/slackware64/PACKAGES.TXT(.gz)
#   <out>/slackware64/MANIFEST.bz2
#   <out>/slackware64/CHECKSUMS.md5(.gz)(.asc)
#   <out>/slackware64/FILELIST.TXT
#   <out>/slackware64/slover/*.txz      (pacotes locais do Slover)
#   <out>/slackware64/slover/ (slapt-get)*.txz
#   <out>/slapt-getrc, <out>/slover.list, <out>/GPG-KEY, <out>/index.html
#
# Uso: scripts/build-repo.sh [--out DIR] [--pool-extra DIR] [--gpg-key KEYID]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

OUT_DIR="$REPO_ROOT/repo-out"
EXTRA_POOL=""
GPG_KEY="${SLOVER_GPG_KEY_ID:-}"
if [ -n "${SLOVER_GNUPGHOME:-}" ]; then
    export GNUPGHOME="$SLOVER_GNUPGHOME"
fi
SUITE="slackware64"
ARCH="x86_64"
BASE_URL="https://float-labs-devel.github.io/slover/slackware64"
SLAPT_URL="$(head -1 "$REPO_ROOT/config/slapt-get-url" | tr -d '[:space:]')"
SLAPT_SRC_URL="$(head -1 "$REPO_ROOT/config/slapt-src-url" | tr -d '[:space:]')"
SBOPKG_URL="$(head -1 "$REPO_ROOT/config/sbopkg-url" | tr -d '[:space:]')"

log()  { printf '\033[1;34m[slover-repo]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[slover-repo]\033[0m %s\n' "$*"; }
die()  { echo "ERRO: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --out)        OUT_DIR="${2:?}"; shift 2 ;;
        --pool-extra) EXTRA_POOL="${2:?}"; shift 2 ;;
        --gpg-key)    GPG_KEY="${2:?}"; shift 2 ;;
        -h|--help)    sed -n '2,18p' "$0"; exit 0 ;;
        *) die "argumento desconhecido: $1" ;;
    esac
done

for t in tar xz gzip md5sum sha256sum python3; do
    command -v "$t" >/dev/null 2>&1 || die "'$t' não encontrado."
done
command -v bzip2 >/dev/null 2>&1 || warn "bzip2 ausente; MANIFEST.bz2 não será gerado."

OUT_DIR="$(mkdir -p "$OUT_DIR" && cd "$OUT_DIR" && pwd)"
REPO="$OUT_DIR/$SUITE"
POOL="$REPO/slover"
TMP="$(mktemp -d /tmp/slover-build-repo-XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

rm -rf "$OUT_DIR/$SUITE"
mkdir -p "$POOL"

# --- 1. Pacotes locais Slover ---
log "Construindo pacotes locais Slover (.txz)..."
bash "$SCRIPT_DIR/make-slover-pkgs.sh" "$TMP/pkgs" >/dev/null
cp "$TMP"/pkgs/*.txz "$POOL/"

# --- 2. slapt-get (pacote upstream oficial, incluído no repositório) ---
SLAPT_FILE="$(basename "$SLAPT_URL")"
SLAPT_CACHE="$TMP/$SLAPT_FILE"
if curl -fsSL --retry 3 --retry-delay 2 --max-time 180 "$SLAPT_URL" -o "$SLAPT_CACHE"; then
    cp "$SLAPT_CACHE" "$POOL/"
    log "slapt-get incluído: $SLAPT_FILE"
else
    warn "não foi possível baixar slapt-get de $SLAPT_URL; seguindo sem o pacote extra."
fi

# --- 2b. slapt-src (SlackBuilds.org via slapt-get) ---
SLAPT_SRC_FILE="$(basename "$SLAPT_SRC_URL")"
if curl -fsSL --retry 3 --retry-delay 2 --max-time 180 "$SLAPT_SRC_URL" -o "$TMP/$SLAPT_SRC_FILE"; then
    cp "$TMP/$SLAPT_SRC_FILE" "$POOL/"
    log "slapt-src incluído: $SLAPT_SRC_FILE"
else
    warn "não foi possível baixar slapt-src de $SLAPT_SRC_URL; seguindo sem o pacote extra."
fi

# --- 2c. sbopkg (pacote Slackware .tgz oficial, reempacotado em .txz) ---
SBOPKG_RAW="$(basename "$SBOPKG_URL")"
SBOPKG_VER="${SBOPKG_RAW#sbopkg-}"; SBOPKG_VER="${SBOPKG_VER%%-*}"
SBOPKG_TXZ="sbopkg-${SBOPKG_VER}-noarch-1.txz"
if curl -fsSL --retry 3 --retry-delay 2 --max-time 180 "$SBOPKG_URL" -o "$TMP/$SBOPKG_RAW"; then
    rm -rf "$TMP/sbopkg-stage" && mkdir -p "$TMP/sbopkg-stage"
    tar -xzf "$TMP/$SBOPKG_RAW" -C "$TMP/sbopkg-stage"
    ( cd "$TMP/sbopkg-stage" && find . -mindepth 1 -printf '%P\n' | LC_ALL=C sort \
        | tar --owner=0 --group=0 --numeric-owner --sort=name -cJf "$POOL/$SBOPKG_TXZ" -T - )
    log "sbopkg incluído: $SBOPKG_TXZ"
else
    warn "não foi possível baixar sbopkg de $SBOPKG_URL; seguindo sem o pacote extra."
fi

# --- 3. Rebuilds upstream (--pool-extra) ---
if [ -n "$EXTRA_POOL" ]; then
    if [ -d "$EXTRA_POOL" ] && find "$EXTRA_POOL" -maxdepth 2 -name '*.txz' | grep -q .; then
        find "$EXTRA_POOL" -maxdepth 2 -name '*.txz' -exec cp -t "$POOL/" {} +
    elif [ -d "$EXTRA_POOL" ] && find "$EXTRA_POOL" -maxdepth 2 -name '*.deb' | grep -q .; then
        warn "--pool-extra contém .deb (Debian); ignorado neste repositório Slackware."
    fi
fi

# Limite de arquivo do GitHub Pages (100 MB)
while IFS= read -r big; do
    [ -n "$big" ] || continue
    die "arquivo .txz maior que 90 MB não pode ir para o gh-pages: $(basename "$big")"
done < <(find "$REPO" -type f -name '*.txz' -size +90M -print)

# --- 4. Índice PACKAGES.TXT (formato Slackware/slapt-get) ---
index_pkg() {
    local file="$1" location="$2"
    local name desc comp uncomp
    name="$(basename "$file")"
    comp="$(( ( $(stat -c %s "$file") + 1023 ) / 1024 ))"
    # Tamanho descompactado aproximado: soma dos arquivos do tar.
    uncomp="$(tar -tvJf "$file" 2>/dev/null | awk '$1 ~ /^-/ {s += $3} END {printf "%d", s/1024 + 1}')"
    [ -n "$uncomp" ] || uncomp=1
    desc="$(tar -xJOf "$file" install/slack-desc 2>/dev/null || true)"
    if [ -z "$desc" ]; then
        desc="$(printf '%-12s %s\n' "${name%%-*}" "Slackware package $name")"
    fi
    # Dependências: install/slack-required dentro do pacote (convenção Salix) ou
    # config/package-requires do Slover. Vira "PACKAGE REQUIRED:  a,b,c" no
    # PACKAGES.TXT, que é o campo lido pelo slapt-get para resolver dependências.
    pkgbase="${name%-x86_64-*}"; pkgbase="${pkgbase%-noarch-*}"; pkgbase="${pkgbase%-i586-*}"
    req="$(tar -xJOf "$file" install/slack-required 2>/dev/null \
        | sed -e 's/#.*//' -e 's/[[:space:]]//g' | grep -v '^$' | paste -sd, - || true)"
    if [ -z "$req" ] && [ -f "$REPO_ROOT/config/package-requires" ]; then
        req="$(awk -F'\t' -v p="$pkgbase" '$1 == p { print $2; exit }' "$REPO_ROOT/config/package-requires")"
    fi
    {
        printf 'PACKAGE NAME:  %s\n' "$name"
        printf 'PACKAGE LOCATION:  %s\n' "$location"
        printf 'PACKAGE SIZE (compressed):  %s K\n' "$comp"
        printf 'PACKAGE SIZE (uncompressed):  %s K\n' "$uncomp"
        printf 'PACKAGE REQUIRED:  %s\n' "$req"
        printf 'PACKAGE CONFLICTS:  \n'
        printf 'PACKAGE SUGGESTS:  \n'
        printf 'PACKAGE DESCRIPTION:\n'
        printf '%s\n' "$desc" | head -n 11
    }
}

log "Gerando PACKAGES.TXT..."
TOTAL_C=0
TOTAL_U=0
PKG_BODY="$TMP/PACKAGES.body"
: > "$PKG_BODY"
for file in $(find "$POOL" -maxdepth 1 -type f -name '*.txz' | LC_ALL=C sort); do
    rel="./${file#"$REPO"/}"
    loc="$(dirname "$rel")"
    index_pkg "$file" "$loc" >> "$PKG_BODY"
    printf '\n' >> "$PKG_BODY"
    c="$(( ( $(stat -c %s "$file") + 1023 ) / 1024 ))"
    u="$(tar -tvJf "$file" 2>/dev/null | awk '$1 ~ /^-/ {s += $3} END {printf "%d", s/1024 + 1}')"
    TOTAL_C=$((TOTAL_C + c)); TOTAL_U=$((TOTAL_U + ${u:-1}))
done
{
    printf '\nPACKAGES.TXT;  %s\n\n' "$(date -u)"
    printf 'This file provides details on the Slover packages found\n'
    printf 'in the ./slover/ directory (slover-*, slapt-get, slapt-src, sbopkg).\n\n'
    printf 'Total size of all packages (compressed):  %s MB\n' "$((TOTAL_C / 1024))"
    printf 'Total size of all packages (uncompressed):  %s MB\n\n\n' "$((TOTAL_U / 1024))"
    cat "$PKG_BODY"
} > "$REPO/PACKAGES.TXT"
gzip -9 -nc "$REPO/PACKAGES.TXT" > "$REPO/PACKAGES.TXT.gz"

# --- 5. MANIFEST.bz2, FILELIST.TXT e CHECKSUMS.md5 ---
log "Gerando MANIFEST.bz2, FILELIST.TXT e CHECKSUMS.md5..."
{
    printf '+++ Slover repository +++\n'
    find "$REPO" -maxdepth 2 -type f -name '*.txz' -printf '%P\n' | LC_ALL=C sort
} > "$REPO/MANIFEST"
if command -v bzip2 >/dev/null 2>&1; then
    bzip2 -9 -c "$REPO/MANIFEST" > "$REPO/MANIFEST.bz2"
    rm -f "$REPO/MANIFEST"
fi
{
    printf 'FILELIST.TXT;  %s\n' "$(date -u)"
    printf '%s\n' "PACKAGES.TXT" "PACKAGES.TXT.gz" "MANIFEST.bz2" "CHECKSUMS.md5"
    find "$REPO" -maxdepth 2 -type f -name '*.txz' -printf '%P\n' | LC_ALL=C sort
} > "$REPO/FILELIST.TXT"
( cd "$REPO" && find . -type f ! -name 'CHECKSUMS.md5*' ! -name 'slapt-getrc' -printf '%P\n' \
    | LC_ALL=C sort | xargs -r md5sum > CHECKSUMS.md5 )
gzip -9 -nc "$REPO/CHECKSUMS.md5" > "$REPO/CHECKSUMS.md5.gz"

# --- 6. Assinatura (CHECKSUMS.md5.asc) ---
SIGNED=0
if [ -n "$GPG_KEY" ]; then
    log "Assinando CHECKSUMS.md5 com a chave $GPG_KEY..."
    gpg --batch --yes --pinentry-mode loopback --local-user "$GPG_KEY" \
        --digest-algo SHA256 --detach-sign -a "$REPO/CHECKSUMS.md5" \
        || die "falha ao assinar CHECKSUMS.md5."
    gpg --batch --yes --export "$GPG_KEY" > "$OUT_DIR/GPG-KEY" 2>/dev/null || true
    SIGNED=1
else
    warn "Sem --gpg-key: repositório NÃO assinado (ok para teste; configure SLOVER_GPG_PRIVATE_KEY no CI)."
fi

# --- 7. Arquivos auxiliares ---
cp "$REPO_ROOT/config/slapt-getrc" "$OUT_DIR/slapt-getrc"
cat > "$OUT_DIR/slover.list" <<EOF
# Slover GNU/Linux - repositório Slackware (slapt-get)
# 1) Instale /etc/slapt-get/slapt-getrc (pacote slover-repo) ou copie este arquivo.
# 2) Sources configurados:
#    SOURCE=https://mirror.us.leaseweb.net/slackware/slackware64-current/
#    SOURCE=$BASE_URL/
# 3) Atualize com: slapt-get --update
EOF

VERSION_STR="$(sed -n 's/^SLOVER_VERSION="\(.*\)"$/\1/p' "$REPO_ROOT/VERSION" | head -1)"
COUNT="$(find "$POOL" -maxdepth 1 -type f -name '*.txz' | wc -l)"
PKG_ROWS="$(awk '/^PACKAGE NAME:/{n=$2} /^PACKAGE LOCATION:/{l=$2} /^PACKAGE SIZE \(compressed\):/{print "<tr><td><code>" n "</code></td><td>" l "</td><td>" $4 " K</td></tr>"}' "$REPO/PACKAGES.TXT")"
cat > "$OUT_DIR/index.html" <<EOF
<!doctype html>
<html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Slover GNU/Linux - Repositório Slackware</title>
<style>body{font-family:sans-serif;max-width:56rem;margin:2rem auto;padding:0 1rem;line-height:1.55;color:#1b2a38}h1,h2{color:#14324a}code,pre{background:#eef3f8;padding:.15rem .35rem;border-radius:4px}pre{padding:.8rem;overflow:auto}a{color:#1f5f8b}table{border-collapse:collapse;width:100%}td,th{border-bottom:1px solid #d9e2ea;padding:.35rem .5rem;text-align:left}</style></head>
<body>
<h1>Slover GNU/Linux &mdash; Repositório Slackware</h1>
<p>Reposit&oacute;rio oficial do <strong>Slover</strong> (fork do Clover, base <strong>Slackware Current</strong>, SysVinit, slapt-get/slackpkg). Vers&atilde;o atual <code>$VERSION_STR</code> &mdash; <strong>$COUNT pacotes</strong>.</p>
<p>Status: <strong>$([ "$SIGNED" -eq 1 ] && echo "CHECKSUMS.md5 assinado (GPG)" || echo "não assinado")</strong></p>
<h2>Como usar</h2>
<pre>sudo cp slapt-getrc /etc/slapt-get/slapt-getrc
sudo slapt-get --update
sudo slapt-get --upgrade
slapt-get --search slover</pre>
<p>Pacotes do Slover em <code>$BASE_URL/</code>; Slackware Current em <code>https://mirror.us.leaseweb.net/slackware/slackware64-current/</code>.</p>
<h2>Pacotes ($COUNT)</h2>
<table><thead><tr><th>Pacote</th><th>Local</th><th>Compactado</th></tr></thead><tbody>
$PKG_ROWS
</tbody></table>
<h2>Arquivos</h2>
<ul>
<li><a href="slackware64/PACKAGES.TXT">PACKAGES.TXT</a> &middot; <a href="slackware64/CHECKSUMS.md5">CHECKSUMS.md5</a> &middot; <a href="slackware64/PACKAGES.TXT.gz">PACKAGES.TXT.gz</a></li>
<li><a href="slapt-getrc">slapt-getrc</a> &middot; <a href="slover.list">slover.list</a> &middot; <a href="GPG-KEY">GPG-KEY</a></li>
<li><a href="https://github.com/float-labs-devel/slover">Código-fonte</a></li>
</ul>
</body></html>
EOF

# --- 8. Resumo e verificações ---
log "Pacotes no repositório: $COUNT"
[ "$COUNT" -gt 0 ] || die "nenhum pacote indexado."
for need in slover-base-config slover-magic slover-desktop slover-repo slover-edition slover-ui slover-power slover-sound slover-themes yogurt slapt-get slapt-src sbopkg; do
    grep -q "^PACKAGE NAME:  ${need}-" "$REPO/PACKAGES.TXT" || die "pacote obrigatório ausente no repositório: $need"
done
# Todo pacote Slover precisa ter metadados de dependência (PACKAGE REQUIRED).
REQ_COUNT="$(grep -c '^PACKAGE REQUIRED:  ..*' "$REPO/PACKAGES.TXT" || true)"
[ "$REQ_COUNT" -gt 0 ] || die "PACKAGES.TXT sem PACKAGE REQUIRED preenchido."
log "Pacotes com PACKAGE REQUIRED preenchido: $REQ_COUNT"
for need in PACKAGES.TXT PACKAGES.TXT.gz CHECKSUMS.md5 MANIFEST.bz2 FILELIST.TXT; do
    [ -s "$REPO/$need" ] || die "artefato ausente: $need"
done
[ -s "$OUT_DIR/index.html" ] && [ -s "$OUT_DIR/slapt-getrc" ] || die "páginas/arquivos auxiliares ausentes."
( cd "$REPO" && md5sum -c CHECKSUMS.md5 >/dev/null ) || die "CHECKSUMS.md5 não confere."
grep -q '^SOURCE=.*slover' "$OUT_DIR/slapt-getrc" || die "slapt-getrc sem a fonte do Slover."
log "Repositório gerado em: $OUT_DIR ($([ "$SIGNED" -eq 1 ] && echo assinado || echo 'NÃO assinado'))"
