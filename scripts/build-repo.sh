#!/usr/bin/env bash
# Floatix (floatix) - build-repo.sh
# ---------------------------------------------------------------------------
# Constrói o repositório APT do Floatix (mini-PPA) em uma árvore de diretório
# pronta para o GitHub Pages:
#
#   <out>/debian/dists/excalibur/{Release,InRelease,Release.gpg}
#   <out>/debian/dists/excalibur/main/binary-amd64/{Packages,Packages.gz,Packages.bz2}
#   <out>/debian/dists/excalibur/alfa/binary-amd64/{Packages,Packages.gz,Packages.bz2}
#   <out>/debian/pool/main/*.deb (LTS 26.12.34)
#   <out>/debian/pool/alfa/*.deb (Desktop/Lite 27.01 alfa, com --extra-tree)
#   <out>/floatix-archive-keyring.gpg, <out>/floatix.list, <out>/index.html
#
# Inclui:
#   - todos os pacotes locais de packaging/ (floatix-* e yogurt)
#   - .deb extras de --pool-extra (rebuilds upstream com +floatixN)
#
# Assinatura: use --gpg-key <KEYID> (chave secreta já importada no chaveiro)
# ou a variável CLOVER_GPG_KEY_ID. Sem chave, gera Release não assinado e
# avisa (não publique sem assinatura em produção).
#
# Uso:
#   scripts/build-repo.sh [--out DIR] [--pool-extra DIR] [--gpg-key KEYID]
#                         [--extra-tree DIR_ALFA] [--extra-component alfa]
# ---------------------------------------------------------------------------
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

OUT_DIR="$REPO_ROOT/repo-out"
EXTRA_POOL=""
EXTRA_TREE=""
GPG_KEY="${CLOVER_GPG_KEY_ID:-}"
# Chaveiro isolado opcional (CI usa um GNUPGHOME temporario e descartavel).
if [ -n "${CLOVER_GNUPGHOME:-}" ]; then
    export GNUPGHOME="$CLOVER_GNUPGHOME"
fi
SUITE="excalibur"
COMP="main"
EXTRA_COMP="alfa"
ARCH="amd64"
BASE_URL="https://floatix-devel.github.io/floatix"

log()  { printf '\033[1;34m[floatix-repo]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[floatix-repo]\033[0m %s\n' "$*"; }
die()  { echo "ERRO: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --out)        OUT_DIR="${2:?}"; shift 2 ;;
        --pool-extra) EXTRA_POOL="${2:?}"; shift 2 ;;
        --extra-tree) EXTRA_TREE="${2:?}"; shift 2 ;;
        --extra-component) EXTRA_COMP="${2:?}"; shift 2 ;;
        --gpg-key)    GPG_KEY="${2:?}"; shift 2 ;;
        -h|--help)    sed -n '2,24p' "$0"; exit 0 ;;
        *) die "argumento desconhecido: $1" ;;
    esac
done

for t in apt-ftparchive dpkg-deb gzip sha256sum python3; do
    command -v "$t" >/dev/null 2>&1 || die "'$t' não encontrado."
done
command -v bzip2 >/dev/null 2>&1 || warn "bzip2 ausente; Packages.bz2 não será gerado."

OUT_DIR="$(mkdir -p "$OUT_DIR" && cd "$OUT_DIR" && pwd)"
DIST="$OUT_DIR/debian/dists/$SUITE"
POOL="$OUT_DIR/debian/pool/$COMP"
COMP_LIST="$COMP"
TMP="$(mktemp -d /tmp/floatix-build-repo-XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

# Conteúdo gerado é reconstruído do zero (idempotente).
rm -rf "$OUT_DIR/debian"
mkdir -p "$POOL"

# --- 1. Pacotes locais (packaging/) ---
log "Construindo pacotes locais do Floatix (componente $COMP, LTS 26.12.34)..."
bash "$SCRIPT_DIR/make-local-pkgs.sh" "$TMP/pkgs-main"
cp "$TMP"/pkgs-main/*.deb "$POOL/"

if [ -n "$EXTRA_TREE" ]; then
    EXTRA_TREE="$(cd "$EXTRA_TREE" && pwd)" || die "--extra-tree nao existe: $EXTRA_TREE"
    [ -f "$EXTRA_TREE/scripts/make-local-pkgs.sh" ] || die "--extra-tree sem scripts/make-local-pkgs.sh: $EXTRA_TREE"
    [ "$EXTRA_COMP" != "$COMP" ] || die "--extra-component nao pode ser igual a $COMP"
    log "Construindo pacotes da componente $EXTRA_COMP a partir de $EXTRA_TREE..."
    bash "$EXTRA_TREE/scripts/make-local-pkgs.sh" "$TMP/pkgs-$EXTRA_COMP"
    mkdir -p "$OUT_DIR/debian/pool/$EXTRA_COMP"
    cp "$TMP"/pkgs-$EXTRA_COMP/*.deb "$OUT_DIR/debian/pool/$EXTRA_COMP/"
    COMP_LIST="$COMP $EXTRA_COMP"
fi

# --- 2. Rebuilds upstream (--pool-extra) ---
if [ -n "$EXTRA_POOL" ]; then
    if [ -d "$EXTRA_POOL" ] && find "$EXTRA_POOL" -maxdepth 2 -name '*.deb' | grep -q .; then
        find "$EXTRA_POOL" -maxdepth 2 -name '*.deb' -exec cp -t "$POOL/" {} +
        log "Rebuilds upstream incluídos: $(find "$EXTRA_POOL" -maxdepth 2 -name '*.deb' | wc -l) .deb"
    else
        warn "--pool-extra sem .deb ($EXTRA_POOL); seguindo só com pacotes locais."
    fi
fi

# --- 2b. Editores (code/codium): somente repositorio oficial da Microsoft/VSCodium ---
# O repositorio do Floatix nao hospeda os .deb grandes do VS Code/VSCodium:
# floatix-vscode e floatix-vscodium so adicionam chave + fonte APT assinada da
# Microsoft/VSCodium, e o APT baixa o editor direto da origem. Assim o gh-pages
# fica abaixo do limite de 100 MB por arquivo do GitHub.
while IFS= read -r bad; do
    [ -n "$bad" ] || continue
    die "editor .deb nao pode entrar no repositorio do Floatix: $(basename "$bad"); use floatix-vscode/floatix-vscodium + repositorio oficial Microsoft/VSCodium"
done < <(find "$OUT_DIR/debian/pool" -maxdepth 2 -type f \( -name 'code_*.deb' -o -name 'codium_*.deb' -o -name 'code-*.deb' -o -name 'codium-*.deb' \) -print)
while IFS= read -r big; do
    [ -n "$big" ] || continue
    die "arquivo .deb maior que 90 MB nao pode ir para o gh-pages: $(basename "$big")"
done < <(find "$OUT_DIR/debian/pool" -maxdepth 2 -type f -name '*.deb' -size +90M -print)

# --- 3. Índice Packages por componente ---
build_component_index() {
    local comp="$1"
    local dir="$DIST/$comp/binary-$ARCH"
    local byhash file src h
    mkdir -p "$dir"
    log "Gerando Packages ($comp/binary-$ARCH)..."
    ( cd "$OUT_DIR/debian" && apt-ftparchive packages "pool/$comp" ) > "$dir/Packages"
    gzip -9 -nc "$dir/Packages" > "$dir/Packages.gz"
    if command -v bzip2 >/dev/null 2>&1; then
        bzip2 -9 -c "$dir/Packages" > "$dir/Packages.bz2"
    fi
    # --- 3b. by-hash (Acquire-By-Hash): evita download quebrado durante atualizações ---
    byhash="$dir/by-hash/SHA256"
    mkdir -p "$byhash"
    for file in Packages Packages.gz Packages.bz2; do
        src="$dir/$file"
        [ -s "$src" ] || continue
        h="$(sha256sum "$src" | awk '{print $1}')"
        cp "$src" "$byhash/$h"
    done
}
build_component_index "$COMP"
for extra_comp in $COMP_LIST; do
    [ "$extra_comp" = "$COMP" ] && continue
    build_component_index "$extra_comp"
done

# --- 4. Release ---
log "Gerando Release..."
apt-ftparchive \
    -o "APT::FTPArchive::Release::Origin=Floatix" \
    -o "APT::FTPArchive::Release::Label=Floatix" \
    -o "APT::FTPArchive::Release::Suite=$SUITE" \
    -o "APT::FTPArchive::Release::Codename=$SUITE" \
    -o "APT::FTPArchive::Release::Architectures=$ARCH" \
    -o "APT::FTPArchive::Release::Components=$COMP_LIST" \
    -o "APT::FTPArchive::Release::Description=Repositorio APT oficial do Floatix (Devuan Excalibur + SysVinit)" \
    release "$DIST" > "$DIST/Release"
# Recua o Date em 2 horas: se o relógio do cliente estiver alguns minutos
# atrasado, o APT não recusa o repositório com "not valid yet (invalid for
# another N min)". O Release continua assinado e sem Valid-Until.
REPO_DATE="$(date -u -d '2 hours ago' -R)"
sed -i -E "s/^Date: .*/Date: ${REPO_DATE}/" "$DIST/Release"
# Índices imutáveis por hash (o apt busca pelo SHA256, sem race em updates).
sed -i '/^Description:/a Acquire-By-Hash: yes' "$DIST/Release"

# --- 5. Assinatura (InRelease + Release.gpg) ---
SIGNED=0
if [ -n "$GPG_KEY" ]; then
    log "Assinando Release com a chave $GPG_KEY..."
    gpg --batch --yes --pinentry-mode loopback --local-user "$GPG_KEY" \
        --digest-algo SHA256 --clearsign -o "$DIST/InRelease" "$DIST/Release"
    gpg --batch --yes --pinentry-mode loopback --local-user "$GPG_KEY" \
        --digest-algo SHA256 -abs -o "$DIST/Release.gpg" "$DIST/Release"
    # Autoverificação com a chave pública versionada no repositório.
    gpgv --keyring "$REPO_ROOT/repo/floatix-archive-keyring.gpg" \
        "$DIST/InRelease" >/dev/null 2>&1 \
        || gpg --no-default-keyring --keyring "$REPO_ROOT/repo/floatix-archive-keyring.gpg" \
               --verify "$DIST/InRelease" >/dev/null 2>&1 \
        || die "A assinatura gerada não confere com repo/floatix-archive-keyring.gpg! Use a chave correta."
    SIGNED=1
else
    warn "Sem --gpg-key: Release NÃO assinado (ok para teste local; não publique assim)."
fi

# --- 6. Arquivos auxiliares para o GitHub Pages ---
cp "$REPO_ROOT/repo/floatix-archive-keyring.gpg" "$OUT_DIR/floatix-archive-keyring.gpg"
cp "$REPO_ROOT/repo/floatix.list" "$OUT_DIR/floatix.list"
cp "$REPO_ROOT/packaging/floatix-repo/etc/apt/preferences.d/99-floatix-repo" "$OUT_DIR/99-floatix-repo"
if [ "$SIGNED" -eq 1 ]; then
    cp "$DIST/InRelease" "$OUT_DIR/InRelease"
fi

# --- 6a. O site NAO e mais publicado junto com o APT -------------------------
# O site oficial vive no repositorio separado floatix-devel/site
# (https://floatix-devel.github.io/site/), com workflow proprio em
# site/.github/workflows/pages.yml. Aqui o gh-pages guarda so o repositorio
# APT: debian/, floatix.list, chave, InRelease, packages.manifest, apt.html e
# uma pagina index.html curta que aponta para o site e para a lista de pacotes.

# --- 6b. Metadados consistentes do repositorio ---
# packages.manifest: lista estavel (Pacote, Versao, Arquitetura) para auditoria.
log "Gerando packages.manifest, backports.policy e SHA256SUMS..."
awk 'BEGIN { RS=""; FS="\n" }
{
    p = v = a = ""
    for (i = 1; i <= NF; i++) {
        if ($i ~ /^Package: /) { p = $i; sub(/^Package: /, "", p) }
        else if ($i ~ /^Version: /) { v = $i; sub(/^Version: /, "", v) }
        else if ($i ~ /^Architecture: /) { a = $i; sub(/^Architecture: /, "", a) }
    }
    if (p != "" && v != "" && a != "") printf "%s\t%s\t%s\n", p, v, a
}' $(for comp in $COMP_LIST; do printf '%s ' "$DIST/$comp/binary-$ARCH/Packages"; done) | LC_ALL=C sort -u > "$OUT_DIR/packages.manifest"
{
    echo "# Floatix (floatix) - Politica de repositorios, pinning e backports"
    echo "# Gerado em: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "# Suite: $SUITE | Componente: $COMP | Arquitetura: $ARCH"
    echo
    echo "## Repositorio oficial do Floatix (prioridade 600)"
    cat "$REPO_ROOT/packaging/floatix-repo/etc/apt/preferences.d/99-floatix-repo"
    echo
    echo "## Backports do Excalibur (prioridade 100, opt-in)"
    cat "$REPO_ROOT/config/apt-preferences"
    echo
    echo "## Regras"
    echo "- Repositorio Floatix sempre assinado (InRelease/Release.gpg) e verificado com signed-by."
    echo "- Backports so por pedido explicito: apt -t excalibur-backports install <pacote>"
    echo "- Proibido: testing/sid, fontes sem verificacao de assinatura e executar scripts baixados direto na shell."
    echo "- Indices imutaveis por hash: Acquire-By-Hash: yes."
} > "$OUT_DIR/backports.policy"
( cd "$OUT_DIR" && find . -type f ! -name SHA256SUMS -print0 \
    | LC_ALL=C sort -z | xargs -0 sha256sum > SHA256SUMS )
log "Artefatos: packages.manifest ($(wc -l < "$OUT_DIR/packages.manifest") pacotes), backports.policy, SHA256SUMS"

COUNT=0
PKG_ROWS=""
for comp in $COMP_LIST; do
    pfile="$DIST/$comp/binary-$ARCH/Packages"
    COUNT=$(( COUNT + $(grep -c '^Package: ' "$pfile" || true) ))
    PKG_ROWS="${PKG_ROWS}$(awk -v c="$comp" '/^Package: /{p=$2} /^Version: /{print "<tr><td><code>" p "</code></td><td>" $2 "</td><td><code>" c "</code></td></tr>"}' "$pfile")"$'\n'
done
COMP_LINKS=""
for comp in $COMP_LIST; do
    COMP_LINKS="${COMP_LINKS}<li><code>$comp</code>: <a href=\"debian/dists/$SUITE/$comp/binary-$ARCH/Packages\">Packages</a>"
done
cat > "$OUT_DIR/apt.html" <<EOF
<!doctype html>
<html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Floatix APT Repository</title>
<style>body{font-family:sans-serif;max-width:56rem;margin:2rem auto;padding:0 1rem;line-height:1.55;color:#1b2a38}h1,h2{color:#14324a}code,pre{background:#eef3f8;padding:.15rem .35rem;border-radius:4px}pre{padding:.8rem;overflow:auto}a{color:#1f5f8b}table{border-collapse:collapse;width:100%;margin:.5rem 0}td,th{border-bottom:1px solid #d9e2ea;padding:.35rem .5rem;text-align:left}.badge{display:inline-block;background:#1f6f9e;color:#fff;border-radius:4px;padding:.1rem .5rem;font-size:.8rem}</style></head>
<body>
<p><a href="https://floatix-devel.github.io/site/">&larr; Site do Floatix GNU/Linux</a></p>
<h1>Repositório APT do Floatix (floatix)</h1>
<p><strong>Floatix</strong>: distribuição Linux para uso geral, leve e amigável, baseada no Devuan Excalibur (Debian 13 Trixie sem systemd, SysVinit, KDE Plasma 6), para qualquer país e idioma. Trabalha junto com o upstream: pacotes próprios + rebuilds de pacotes upstream com patches (<code>+floatixN</code>).</p>
<p><span class="badge">$([ "$SIGNED" -eq 1 ] && echo "Assinado (InRelease/Release.gpg)" || echo "NÃO assinado")</span> Suíte <code>$SUITE</code> &middot; Componentes <code>$COMP_LIST</code> &middot; Arquitetura <code>$ARCH</code> &middot; <code>Acquire-By-Hash: yes</code></p>
<p>O componente <code>main</code> é a linha LTS <strong>26.12.34</strong> (Summit). O componente <code>alfa</code> é a linha Desktop/Lite <strong>27.01.3~alfa</strong>: use só <code>main</code> no Summit; no Desktop/Lite opte pela alfa com <code>floatix-upgrade-27.01</code> (fonte <code>excalibur main alfa</code>).</p>
<h2>Como usar</h2>
<pre>sudo install -m 0644 floatix-archive-keyring.gpg /usr/share/keyrings/
echo "deb [signed-by=/usr/share/keyrings/floatix-archive-keyring.gpg] $BASE_URL/debian $SUITE $COMP" \\
  | sudo tee /etc/apt/sources.list.d/floatix.list
sudo apt update</pre>
<p>No <strong>Summit LTS</strong>, use só <code>main</code> (fica no 26.12.34). No <strong>Desktop/Lite</strong>, <code>sudo floatix-upgrade-27.01</code> ativa <code>alfa</code> (<code>excalibur main alfa</code>) e atualiza para 27.01.3~alfa.</p>
<p>Ou instale <code>floatix-archive-keyring</code>, <code>floatix-repo</code> e <code>floatix-apt-guard</code> (proteção contra systemd/snap e remoção da base; pin de origem 600).</p>
<p><strong>Editores:</strong> o repositório do Floatix não hospeda os .deb do VS Code/VSCodium. Instale <code>floatix-vscode</code> ou <code>floatix-vscodium</code>: eles adicionam a chave e a fonte APT assinada, e o APT baixa <code>code</code>/<code>codium</code> direto do repositório oficial da Microsoft/VSCodium.</p>
<h2>Metapacotes Floatix</h2>
<ul>
<li><code>floatix-desktop</code>: identidade, Sucuri, Calamares, Yogurt (CLI + GUI), repositório e guarda.</li>
<li><code>yogurt</code>: gerenciador de pacotes APT simples: <code>yogurt</code> (CLI) e <code>yogurt-gui</code> (GTK 3).</li>
<li><code>floatix-devel</code>: desenvolvimento: GCC/G++ e Clang/LLD, make, cmake, ninja, gdb, Rust (rustc e cargo), Python 3, Node.js/npm, git, jq, shellcheck.</li>
<li><code>floatix-multimedia</code>: multimidia: VLC, MPV, Audacity, FFmpeg, HandBrake, yt-dlp e plugins do GStreamer.</li>
<li><code>floatix-vscode</code>: repositorio oficial assinado da Microsoft para instalar o VS Code (<code>code</code>) pelo APT.</li>
<li><code>floatix-vscodium</code>: repositorio oficial assinado do VSCodium para instalar o editor livre (<code>codium</code>) pelo APT.</li>
<li><code>floatix-design</code>: design e criação: GIMP, Inkscape, Krita, Blender, Kdenlive, OBS Studio.</li>
<li><code>floatix-extras</code>: extras sob demanda (fora do ISO padrão): LibreOffice Fresh 26.x, design e desenvolvimento.</li>
<li><code>floatix-gaming</code>: otimização para jogos: GameMode, MangoHud, GOverlay, vkBasalt, Vulkan/Mesa, Wine e sysctl de jogos (estilo MX Linux).</li>
<!-- Os 13 wallpapers do Floatix vêm no pacote base (floatix-base-config). -->
<li><strong>Work and documents</strong>: ação na Sucuri: LibreOffice, fontes compatíveis com Word, HomeBank, KeePassXC, PDF, OCR e scanner, para qualquer país e idioma.</li>
<li><code>floatix-rescue</code>: recuperação: GParted, TestDisk, smartmontools, ddrescue, partclone, fsarchiver, memtest86+, Timeshift.</li>
</ul>
<h2>Pacotes neste repositório ($COUNT pacotes)</h2>
<table><thead><tr><th>Pacote</th><th>Versão</th><th>Componente</th></tr></thead><tbody>
$PKG_ROWS
</tbody></table>
<h2>Arquivos</h2>
<ul>
<li><a href="floatix.list">floatix.list</a> &middot; <a href="floatix-archive-keyring.gpg">floatix-archive-keyring.gpg</a> &middot; <a href="99-floatix-repo">99-floatix-repo</a> (pinning 600)</li>
<li><a href="packages.manifest">packages.manifest</a> &middot; <a href="backports.policy">backports.policy</a> &middot; <a href="SHA256SUMS">SHA256SUMS</a></li>
<li><a href="debian/dists/$SUITE/InRelease">debian/dists/$SUITE/InRelease</a> &middot; <a href="debian/dists/$SUITE/Release">Release</a> &middot; <a href="debian/dists/$SUITE/Release.gpg">Release.gpg</a></li>
$COMP_LINKS
<li><a href="debian/dists/$SUITE/InRelease">Índices assinados</a> &middot; <code>Acquire-By-Hash: yes</code></li>
</ul>
<p>Repositório: <a href="https://github.com/floatix-devel/floatix">github.com/floatix-devel/floatix</a> &middot; Site (repositório separado): <a href="https://floatix-devel.github.io/site/">floatix-devel.github.io/site</a></p>
</body></html>
EOF

# --- 6c. Pagina inicial curta do repositorio APT (o site fica em floatix-devel/site) ---
CLOVER_VERSION="$(sed -n 's/^CLOVER_VERSION="\(.*\)"$/\1/p' "$REPO_ROOT/VERSION" | head -n 1)"
[ -n "$CLOVER_VERSION" ] || die "VERSION sem CLOVER_VERSION"
log "Gerando index.html do repositorio APT (versao $CLOVER_VERSION, $COUNT pacotes)..."
cat > "$OUT_DIR/index.html" <<EOF
<!doctype html>
<html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Floatix GNU/Linux - Repositorio APT</title>
<style>body{font-family:sans-serif;max-width:52rem;margin:2rem auto;padding:0 1rem;line-height:1.55;color:#1b2a38}h1,h2{color:#14324a}code,pre{background:#eef3f8;padding:.15rem .35rem;border-radius:4px}a{color:#1f5f8b}</style></head>
<body>
<h1>Floatix GNU/Linux</h1>
<p>Reposit&oacute;rio APT oficial do Floatix <strong>floatix-devel/floatix</strong> &mdash; vers&atilde;o atual <code>$CLOVER_VERSION</code>, <strong>$COUNT pacotes</strong>.</p>
<ul>
<li><a href="https://floatix-devel.github.io/site/">Site oficial do Floatix GNU/Linux</a> (reposit&oacute;rio separado: <code>floatix-devel/site</code>)</li>
<li><a href="apt.html">Lista de pacotes e instru&ccedil;&otilde;es do reposit&oacute;rio APT</a></li>
<li><a href="$BASE_URL/debian">Endere&ccedil;o APT: $BASE_URL/debian</a> (su&iacute;te <code>$SUITE</code>, componentes <code>$COMP_LIST</code>)</li>
<li><a href="https://github.com/floatix-devel/floatix">C&oacute;digo-fonte e releases</a></li>
</ul>
<p>Arquivos do reposit&oacute;rio: <a href="floatix.list">floatix.list</a> &middot; <a href="floatix-archive-keyring.gpg">floatix-archive-keyring.gpg</a> &middot; <a href="packages.manifest">packages.manifest</a> &middot; <a href="SHA256SUMS">SHA256SUMS</a></p>
</body></html>
EOF

# --- 7. Resumo / checagem mínima ---
log "Pacotes no repositório: $COUNT"
grep '^Package: ' "$DIST/$COMP/binary-$ARCH/Packages" | sed 's/^Package: /  - /'
[ "$COUNT" -gt 0 ] || die "nenhum pacote indexado."
for need in floatix-ui floatix-base-config floatix-magic floatix-calamares yogurt floatix-desktop floatix-devel floatix-design floatix-extras floatix-gaming floatix-multimedia floatix-vscode floatix-vscodium floatix-rescue floatix-archive-keyring floatix-repo floatix-apt-guard floatix-conky floatix-snapshot floatix-liquorix floatix-power floatix-sound floatix-sound-models floatix-themes; do
    grep -qx "Package: $need" "$DIST/$COMP/binary-$ARCH/Packages" \
        || die "pacote obrigatório ausente no repositório: $need"
done
for need in packages.manifest backports.policy SHA256SUMS 99-floatix-repo; do
    [ -s "$OUT_DIR/$need" ] || die "artefato ausente no repositório: $need"
done
for need in index.html apt.html; do
    [ -s "$OUT_DIR/$need" ] || die "página ausente no repositório publicado: $need"
done
grep -q 'Floatix GNU/Linux' "$OUT_DIR/index.html" || die "index.html do repositório não menciona Floatix GNU/Linux"
grep -q 'https://floatix-devel.github.io/site/' "$OUT_DIR/index.html" || die "index.html sem link para o site (floatix-devel/site)"
grep -q 'https://floatix-devel.github.io/floatix/debian' "$OUT_DIR/apt.html" || die "apt.html sem o endereço APT oficial"
if grep -q '{{' "$OUT_DIR/index.html" "$OUT_DIR/apt.html"; then die "página do repositório ficou com placeholder não substituído"; fi
if [ -e "$OUT_DIR/assets" ]; then die "o site (assets/) não deve mais ser publicado no repositório APT"; fi
( cd "$OUT_DIR" && sha256sum -c SHA256SUMS >/dev/null ) || die "SHA256SUMS do repositório não confere."
grep -q '^Acquire-By-Hash: yes$' "$DIST/Release" || die "Release sem Acquire-By-Hash: yes"
if [ "$SIGNED" -eq 1 ]; then
    [ -s "$DIST/InRelease" ] && [ -s "$DIST/Release.gpg" ] || die "assinatura do Release incompleta."
fi
log "Repositório gerado em: $OUT_DIR ($([ "$SIGNED" -eq 1 ] && echo assinado || echo 'NÃO assinado'))"
