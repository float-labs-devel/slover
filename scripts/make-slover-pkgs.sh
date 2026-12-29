#!/usr/bin/env bash
# Slover GNU/Linux - make-slover-pkgs.sh
# Constrói os pacotes Slackware (.txz) locais do Slover a partir de packaging/.
# Usa o DEBIAN/control apenas como metadado (nome, versão, descrição); o
# conteúdo vira um pacote Slackware com install/slack-desc e, quando existir,
# install/doinst.sh do próprio pacote (scripts Debian não são usados).
# Uso: scripts/make-slover-pkgs.sh [diretório de saída]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
WORK_DIR="${SLOVER_WORK:-/tmp/slover-build}"
OUT_DIR="${1:-$WORK_DIR/pkgs}"
STAGE_ROOT="$WORK_DIR/pkg-stage-slackware"

log() { printf '\033[1;34m[slover-pkg]\033[0m %s\n' "$*"; }
die() { echo "ERRO: $*" >&2; exit 1; }

command -v tar >/dev/null 2>&1 || die "tar não encontrado."
command -v xz >/dev/null 2>&1 || die "xz não encontrado."

rm -rf "$STAGE_ROOT"
mkdir -p "$STAGE_ROOT" "$OUT_DIR"

built=0
for pkgdir in "$REPO_ROOT"/packaging/*/; do
    [ -d "$pkgdir/DEBIAN" ] || continue
    pkg="$(basename "$pkgdir")"
    control_src="$pkgdir/DEBIAN/control"
    [ -f "$control_src" ] || die "$pkg: DEBIAN/control ausente."

    version="$(sed -n 's/^Version:[[:space:]]*//p' "$control_src" | head -1)"
    arch="$(sed -n 's/^Architecture:[[:space:]]*//p' "$control_src" | head -1)"
    [ -n "$version" ] || die "$pkg: Version vazia no control."
    case "$arch" in
        all|""|amd64) arch="noarch" ;;
        arm64|aarch64) arch="aarch64" ;;
    esac
    version="${version//[~:]/_}"
    description="$(sed -n 's/^Description:[[:space:]]*//p' "$control_src" | head -1)"
    [ -n "$description" ] || description="$pkg package"

    stage="$STAGE_ROOT/$pkg"
    mkdir -p "$stage"
    # Copia o conteúdo do pacote (sem DEBIAN e sem install/ antigo)
    ( cd "$pkgdir" && tar --exclude='./DEBIAN' --exclude='./install' -cf - . ) | ( cd "$stage" && tar -xf - )
    rm -rf "$stage/DEBIAN"

    # Permissões canônicas
    find "$stage" -type d -exec chmod 0755 {} +
    find "$stage" -type f -exec chmod 0644 {} +
    for d in usr/bin usr/local/bin usr/sbin sbin bin etc/rc.d etc/init.d usr/lib/slover opt/am; do
        [ -d "$stage/$d" ] && find "$stage/$d" -type f -exec chmod 0755 {} + || true
    done
    [ -d "$stage/etc/skel/Desktop" ] && find "$stage/etc/skel/Desktop" -name '*.desktop' -exec chmod 0755 {} +
    [ -f "$stage/etc/sudoers.d/slover-live" ] && chmod 0440 "$stage/etc/sudoers.d/slover-live"

    # Metadados Slackware: install/slack-desc + install/doinst.sh opcional
    mkdir -p "$stage/install"
    {
        printf '%-12s %s\n' "$pkg:" "$description"
        # completa até 11 linhas (padrão Slackware slack-desc)
        desc_rest="$(sed -n 's/^ //p' "$control_src" | head -8)"
        printf '%s\n' "$desc_rest" | while IFS= read -r line; do
            [ -n "$line" ] && printf '%-12s %s\n' "$pkg:" "$line" || printf '%-12s\n' "$pkg:"
        done
        printf '%-12s %s\n' "$pkg:" "Homepage: https://github.com/float-labs-devel/slover"
        printf '%-12s %s\n' "$pkg:" "Built from packaging/$pkg (.txz Slackware package)"
    } | head -n 11 > "$stage/install/slack-desc"
    # Garante exatamente 11 linhas
    while [ "$(wc -l < "$stage/install/slack-desc")" -lt 11 ]; do
        printf '%-12s\n' "$pkg:" >> "$stage/install/slack-desc"
    done
    # Dependências Slackware (PACKAGE REQUIRED do slapt-get): install/slack-required
    req_file="$REPO_ROOT/config/package-requires"
    if [ -f "$req_file" ]; then
        req="$(awk -F'\t' -v p="$pkg" '$1 == p { print $2; exit }' "$req_file")"
        if [ -n "$req" ]; then
            printf '%s\n' "$req" > "$stage/install/slack-required"
        fi
    fi
    if [ -f "$pkgdir/install/doinst.sh" ]; then
        cp "$pkgdir/install/doinst.sh" "$stage/install/doinst.sh"
        chmod 0755 "$stage/install/doinst.sh"
    fi
    if [ -f "$pkgdir/install/slack-desc" ]; then
        cp "$pkgdir/install/slack-desc" "$stage/install/slack-desc"
    fi

    out="$OUT_DIR/${pkg}-${version}-${arch}-1.txz"
    ( cd "$stage" && find . -mindepth 1 -maxdepth 1 -printf '%P\n' | LC_ALL=C sort \
        | tar --owner=0 --group=0 --numeric-owner --sort=name -cJf "$out" -T - )
    log "Pacote Slackware: $out"
    built=$((built + 1))
done

[ "$built" -gt 0 ] || die "Nenhum pacote encontrado em packaging/."
log "Total: $built pacote(s) local(is) em $OUT_DIR"
