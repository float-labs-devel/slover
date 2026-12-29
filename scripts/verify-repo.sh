#!/usr/bin/env bash
# Slover GNU/Linux - verify-repo.sh
# Validação automática do fork Slover (Slackware Current + slapt-get):
#   1. Lint estático: bash -n, sh -n, python compile, shellcheck (se instalado), YAML
#   2. Empacotamento Slackware (.txz): build via make-slover-pkgs.sh e metadados
#   3. Políticas: base Slackware Current, slapt-get configurado, sem Devuan/APT
#      como base, sem systemctl, sem curl|sh, marca Slover no os-release
#   4. Repositório Slackware/slapt-get: build-repo.sh + PACKAGES.TXT/CHECKSUMS
#   5. ISO (opcional): estrutura /live, volume SLOVER
# Uso: scripts/verify-repo.sh [--iso ISO] [--no-iso] [--repo DIR]
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"
export PYTHONDONTWRITEBYTECODE=1
export SLOVER_LANG=en

ISO_PATH=""
CHECK_ISO=1
REPO_DIR=""
while [ $# -gt 0 ]; do
    case "$1" in
        --iso) ISO_PATH="${2:?}"; shift 2 ;;
        --no-iso) CHECK_ISO=0; shift ;;
        --repo) REPO_DIR="${2:?}"; shift 2 ;;
        -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
        *) echo "Argumento desconhecido: $1" >&2; exit 2 ;;
    esac
done
[ -z "$ISO_PATH" ] && ISO_PATH="$REPO_ROOT/dist/slover-amd64.iso"

FAILS=0; WARNS=0; PASSES=0
ok()   { PASSES=$((PASSES + 1)); printf '  [ OK ]    %s\n' "$*"; }
warn() { WARNS=$((WARNS + 1));  printf '  [ WARN ]  %s\n' "$*"; }
fail() { FAILS=$((FAILS + 1));  printf '  [ FAIL ]  %s\n' "$*"; }
sec()  { printf '\n== %s ==\n' "$*"; }

TMP="$(mktemp -d /tmp/slover-verify-XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

# ===========================================================================
sec "1. Lint estático"
while IFS= read -r f; do
    head -1 "$f" | grep -q python && continue
    if bash -n "$f" 2>"$TMP/err"; then ok "bash -n: $f"; else fail "bash -n: $f ($(head -1 "$TMP/err"))"; fi
done < <(find scripts packaging -type f \( -path '*/usr/local/bin/*' -o -name '*.sh' \) ! -path '*/__pycache__/*' ! -name '*.pyc' | sort)

while IFS= read -r f; do
    if head -1 "$f" | grep -q python; then
        if python3 -c 'import sys; compile(open(sys.argv[1], encoding="utf-8").read(), sys.argv[1], "exec")' "$f" 2>"$TMP/err"; then
            ok "python: $f"
        else
            fail "python: $f ($(head -1 "$TMP/err"))"
        fi
    fi
done < <(find scripts packaging -type f \( -path '*/usr/local/bin/*' -o -name '*.py' \) ! -path '*/__pycache__/*' ! -name '*.pyc' | sort)

while IFS= read -r f; do
    if sh -n "$f" 2>"$TMP/err"; then ok "sh -n: $f"; else fail "sh -n: $f ($(head -1 "$TMP/err"))"; fi
done < <(find packaging -type f \( -path '*/etc/init.d/*' -o -path '*/install/doinst.sh' -o -path '*/usr/bin/slover' -o -path '*/usr/lib/slover/*.sh' -o -path '*/DEBIAN/postinst' \) ! -path '*/__pycache__/*' | sort)

if command -v shellcheck >/dev/null 2>&1; then
    SC_FILES=$(find scripts packaging -type f \( -path '*/usr/local/bin/*' -o -name '*.sh' \) ! -name 'verify-repo.sh' ! -path '*/__pycache__/*' | sort | while IFS= read -r f; do head -1 "$f" | grep -q python || printf '%s\n' "$f"; done)
    # shellcheck disable=SC2086
    if shellcheck -S error --shell=bash $SC_FILES >"$TMP/sc" 2>&1; then
        ok "shellcheck: sem erros"
    else
        fail "shellcheck encontrou erros: $(grep -c 'SC[0-9]' "$TMP/sc") ocorrência(s)"
        grep -E 'SC[0-9]' "$TMP/sc" | head -10
    fi
else
    warn "shellcheck não instalado; usando bash -n/sh -n."
fi

for WF in .github/workflows/*.yml; do
    [ -f "$WF" ] || continue
    if python3 -c "import yaml" >/dev/null 2>&1; then
        if python3 - "$WF" <<'PY' >/dev/null 2>"$TMP/yerr"
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
assert isinstance(d, dict) and "jobs" in d and d["jobs"]
assert ("on" in d) or (True in d)
PY
        then ok "YAML válido: $WF"; else fail "YAML inválido: $WF ($(head -1 "$TMP/yerr"))"; fi
    else
        if grep -q '^jobs:' "$WF" && grep -qE '^on:|^  workflow_dispatch:' "$WF"; then
            warn "Sem parser YAML; checagem estrutural básica passou: $WF"
        else
            fail "Workflow sem 'on:' ou 'jobs:': $WF"
        fi
    fi
done

# ===========================================================================
sec "2. Empacotamento Slackware (.txz)"
for pkgdir in packaging/*/; do
    [ -d "$pkgdir" ] || continue
    pkg="$(basename "$pkgdir")"
    ctl="$pkgdir/DEBIAN/control"
    if [ -f "$ctl" ]; then
        missing=""
        for field in Package Version Architecture Maintainer Description; do
            grep -qE "^${field}:" "$ctl" || missing="$missing $field"
        done
        [ -z "$missing" ] && ok "$pkg: control com campos obrigatórios" || fail "$pkg: campos ausentes no control:$missing"
        pname="$(sed -n 's/^Package:[[:space:]]*//p' "$ctl" | head -1)"
        [ "$pname" = "$pkg" ] && ok "$pkg: Package igual ao diretório" || fail "$pkg: Package '$pname' difere do diretório"
        CUR="$(sed -n 's/^SLOVER_VERSION="\(.*\)"$/\1/p' VERSION | head -1)"
        grep -q "^Version: $CUR$" "$ctl" && ok "$pkg: Version $CUR" || fail "$pkg: Version não é $CUR"
    else
        fail "$pkg: DEBIAN/control ausente"
    fi
    if find "$pkgdir" -type f -perm -0002 | grep -q .; then
        fail "$pkg: arquivo gravável por qualquer usuário: $(find "$pkgdir" -type f -perm -0002 | head -1)"
    else
        ok "$pkg: sem arquivo world-writable"
    fi
done

for f in packaging/slover-magic/usr/local/bin/* packaging/yogurt/usr/local/bin/* packaging/slover-server/usr/local/bin/* packaging/slover-base-config/etc/init.d/*; do
    [ -f "$f" ] || continue
    [ -x "$f" ] && ok "executável: $f" || fail "sem permissão +x: $f"
done
for f in packaging/slover-base-config/etc/skel/Desktop/*.desktop; do
    [ -f "$f" ] || continue
    [ -x "$f" ] && ok "ícone de desktop confiável: $f" || fail "ícone de desktop sem +x: $f"
done

if bash scripts/make-slover-pkgs.sh "$TMP/pkgs" >"$TMP/pkg.log" 2>&1; then
    ok "make-slover-pkgs.sh construiu os pacotes .txz"
else
    fail "make-slover-pkgs.sh falhou: $(tail -3 "$TMP/pkg.log" | tr '\n' ' ')"
fi
txz_count=0
for txz in "$TMP"/pkgs/*.txz; do
    [ -f "$txz" ] || continue
    txz_count=$((txz_count + 1))
    b="$(basename "$txz")"
    tar -tJf "$txz" > "$TMP/txz-list" 2>/dev/null || true
    if grep -qxE '(\./)?install/slack-desc' "$TMP/txz-list"; then
        ok "$b: contém install/slack-desc"
    else
        fail "$b: sem install/slack-desc"
    fi
    if grep -q 'DEBIAN' "$TMP/txz-list"; then
        fail "$b: contém DEBIAN (não é pacote Slackware)"
    else
        ok "$b: sem resíduo DEBIAN"
    fi
    if tar -tvJf "$txz" 2>/dev/null | awk 'substr($1,1,1)=="-" && substr($1,9,1)=="w" {found=1} END{exit !found}'; then
        fail "$b: contém arquivo world-writable"
    else
        ok "$b: permissões sem world-writable"
    fi
done
[ "$txz_count" -gt 0 ] && ok "total de pacotes .txz locais: $txz_count" || fail "nenhum .txz gerado"

# ===========================================================================
sec "3. Políticas Slackware / slapt-get / marca Slover"
MIRROR="$(head -1 config/slackware-mirror 2>/dev/null | tr -d '[:space:]')"
if printf '%s' "$MIRROR" | grep -qE '^https://.*slackware64-current$'; then
    ok "config/slackware-mirror aponta para Slackware Current: $MIRROR"
else
    fail "config/slackware-mirror sem URL https do slackware64-current"
fi
if grep -q '^SOURCE=.*slackware64-current/' config/slapt-getrc && grep -q '^SOURCE=.*float-labs-devel.github.io/slover/slackware64/' config/slapt-getrc; then
    ok "config/slapt-getrc com Slackware Current + repositório Slover"
else
    fail "config/slapt-getrc sem as duas fontes (Slackware Current e Slover)"
fi
if [ -f config/slapt-get-url ] && grep -q 'slapt-get-.*x86_64.*\.txz$' config/slapt-get-url; then
    ok "config/slapt-get-url definido ($(head -1 config/slapt-get-url))"
else
    fail "config/slapt-get-url ausente ou inválido"
fi
if [ -f config/slapt-src-url ] && grep -q 'slapt-src-.*\.txz$' config/slapt-src-url; then
    ok "config/slapt-src-url definido ($(head -1 config/slapt-src-url))"
else
    fail "config/slapt-src-url ausente ou inválido"
fi
if [ -f config/sbopkg-url ] && grep -q 'sbopkg-.*\.tgz$' config/sbopkg-url; then
    ok "config/sbopkg-url definido ($(head -1 config/sbopkg-url))"
else
    fail "config/sbopkg-url ausente ou inválido"
fi
if [ -e config/sources.list ] || [ -e config/apt-preferences ] || [ -e config/devuan-archive-keyring.gpg ]; then
    fail "resíduo de configuração Devuan/APT em config/"
else
    ok "sem resíduos de fontes APT/Devuan em config/"
fi
# --- Documentação e site sem resíduos Devuan/Debian ---
if grep -rIil -E 'devuan|debian' docs site README.md README.en.md 2>/dev/null | grep -q .; then
    fail "docs/site ainda citam Devuan/Debian: $(grep -rIil -E 'devuan|debian' docs site README.md README.en.md 2>/dev/null | head -1)"
else
    ok "docs e site sem referências a Devuan/Debian"
fi
if grep -q 'Slackware Current' site/index.html site/en/index.html 2>/dev/null && grep -q 'slapt-get' site/index.html site/en/index.html 2>/dev/null; then
    ok "site atualizado para Slackware Current + slapt-get"
else
    fail "site sem Slackware Current ou slapt-get"
fi
# --- Calamares adaptado ao Slackware ---
CALDIR=packaging/slover-calamares
if [ -f "$CALDIR/etc/calamares/settings.conf" ] && [ -f "$CALDIR/usr/lib/slover/calamares-install.sh" ] \
    && [ -f "$CALDIR/usr/lib/slover/calamares-boot.sh" ] && [ -f "$CALDIR/usr/lib/slover/calamares-postremove.sh" ] \
    && [ -f "$CALDIR/DEBIAN/control" ]; then
    ok "slover-calamares: settings.conf, scripts Slackware e control presentes"
else
    fail "slover-calamares incompleto"
fi
for mod in partition users unpackfs fstab machineid welcome locale keyboard summary done; do
    if [ -f "$CALDIR/etc/calamares/modules/$mod.conf" ]; then ok "calamares: módulo $mod"; else fail "calamares: módulo $mod ausente"; fi
done
for inst in slover-install slover-boot slover-postremove; do
    if grep -q "shellprocess@$inst" "$CALDIR/etc/calamares/settings.conf" \
        && [ -f "$CALDIR/etc/calamares/modules/shellprocess-$inst.conf" ]; then
        ok "calamares: shellprocess@$inst configurado"
    else
        fail "calamares: shellprocess@$inst ausente"
    fi
done
if grep -q 'installpkg' "$CALDIR/usr/lib/slover/calamares-install.sh" \
    && grep -q 'mkinitrd' "$CALDIR/usr/lib/slover/calamares-boot.sh" \
    && grep -q 'grub-install' "$CALDIR/usr/lib/slover/calamares-boot.sh" \
    && grep -q 'removepkg' "$CALDIR/usr/lib/slover/calamares-postremove.sh"; then
    ok "calamares: installpkg no destino, mkinitrd/GRUB e remoção pós-instalação"
else
    fail "calamares: falta installpkg, mkinitrd/GRUB ou remoção pós-instalação"
fi
if [ ! -e packaging/slover-magic/usr/local/bin/slover-install ] \
    && grep -q '^Exec=/usr/bin/calamares$' packaging/slover-base-config/etc/skel/Desktop/slover-install.desktop \
    && grep -q '^Exec=/usr/bin/calamares$' packaging/slover-magic/usr/share/applications/slover-install.desktop; then
    ok "slover-install antigo removido; atalhos executam /usr/bin/calamares"
else
    fail "slover-install antigo ainda presente ou atalhos sem /usr/bin/calamares"
fi
for ed in desktop lite; do
    if grep -q '^SLOVER_CALAMARES=.*1' "config/editions/$ed.env"; then ok "edição $ed inclui Calamares"; else fail "edição $ed sem SLOVER_CALAMARES=1"; fi
done
if [ -f scripts/build-calamares.sh ] && grep -q 'calamares' scripts/02-slackware-setup.sh && grep -q 'build-calamares' scripts/02-slackware-setup.sh; then
    ok "build-calamares.sh integrado à etapa 02"
else
    fail "build-calamares.sh não integrado à etapa 02"
fi
BAD_REPO="$(grep -RnE 'trusted=yes|allow-unauthenticated' config packaging scripts Makefile .github 2>/dev/null | grep -v 'scripts/verify-repo.sh' | grep -v 'packaging/slover-magic/usr/local/bin/slover-doctor' || true)"
[ -n "$BAD_REPO" ] && fail "repositório inseguro detectado: $(printf '%s' "$BAD_REPO" | head -1)" || ok "sem repositório inseguro (trusted=yes)"
if grep -rnE '(curl|wget)[^|#]*\|[[:space:]]*(sudo[[:space:]]+)?(ba)?sh' scripts packaging Makefile .github 2>/dev/null | grep -v 'scripts/verify-repo.sh' | grep -v 'scripts/smoke-iso.sh' | grep -q .; then
    fail "padrão curl|sh encontrado"
else
    ok "sem curl|sh"
fi
if grep -rnE '\bsystemctl[[:space:]]+(enable|start|stop|restart|mask|set-default)' scripts packaging Makefile .github 2>/dev/null | grep -v 'scripts/verify-repo.sh' | grep -v 'packaging/slover-magic/usr/local/bin/slover-doctor' | grep -q .; then
    fail "scripts usam systemctl; Slover usa SysVinit (/etc/rc.d)"
else
    ok "sem chamadas de escrita via systemctl"
fi
if grep -rnE '(^|[^a-z-])apt-get (install|update|upgrade|remove|purge)' packaging --include='*' 2>/dev/null | grep -v '\.pyc' | grep -q .; then
    fail "ainda há comandos apt-get em packaging/: $(grep -rnE '(^|[^a-z-])apt-get (install|update|upgrade)' packaging --include='*' | head -1)"
else
    ok "apps sem comandos apt-get (adaptados para slapt-get/slackpkg)"
fi
if grep -rn 'update-rc.d' packaging --include='*' 2>/dev/null | grep -v '\.pyc' | grep -v 'DEBIAN/' | grep -q .; then
    fail "ainda há update-rc.d em scripts de apps: $(grep -rn 'update-rc.d' packaging --include='*' | grep -v DEBIAN | head -1)"
else
    ok "apps sem update-rc.d (serviços via /etc/rc.d)"
fi
OSR="packaging/slover-base-config/etc/os-release"
if grep -q '^ID=slover$' "$OSR" && grep -q '^ID_LIKE="slackware"$' "$OSR" \
    && grep -q '^INIT=sysvinit$' "$OSR" && grep -q '^SLOVER_BASE="Slackware Current"$' "$OSR" \
    && grep -q '^LOGO=slover-logo$' "$OSR"; then
    ok "os-release: ID=slover, ID_LIKE=slackware, INIT=sysvinit, base Slackware Current"
else
    fail "os-release sem ID=slover/ID_LIKE=slackware/INIT=sysvinit/SLOVER_BASE"
fi
if cmp -s packaging/slover-base-config/etc/os-release packaging/slover-base-config/usr/lib/os-release; then
    ok "os-release: /etc e /usr/lib idênticos"
else
    fail "os-release: /etc/os-release e /usr/lib/os-release diferem"
fi
if grep -qi 'devuan\|debian' packaging/slover-base-config/etc/os-release packaging/slover-base-config/etc/motd; then
    fail "marca antiga Devuan/Debian ainda aparece em os-release/motd"
else
    ok "sem marca antiga Devuan/Debian em os-release/motd"
fi
for tool in packaging/slover-magic/usr/local/bin/slover-update packaging/slover-magic/usr/local/bin/slover-doctor; do
    if grep -q 'slapt-get' "$tool"; then ok "$(basename "$tool"): usa slapt-get"; else fail "$(basename "$tool"): não referencia slapt-get"; fi
done
if grep -q 'slapt-get' packaging/yogurt/usr/lib/slover/yogurt/yogurt_core.py; then
    ok "yogurt_core.py: backend adaptado para slapt-get"
else
    fail "yogurt_core.py: backend ainda não usa slapt-get"
fi
if [ -s packaging/slover-base-config/etc/slover-release ]; then
    ok "slover-release presente"
else
    warn "packaging/slover-base-config/etc/slover-release ausente (o 02 gera no build)"
fi
# --- UNIX-like: config de texto puro, utilitario POSIX sh e man pages ---
if [ -s packaging/slover-base-config/etc/slover/slover.conf ] \
    && grep -q '^SLOVER_EDITION=' packaging/slover-base-config/etc/slover/slover.conf \
    && grep -q '^SLAPT_GET_BIN=' packaging/slover-base-config/etc/slover/slover.conf \
    && grep -q '^SLOVER_ACCENT=' packaging/slover-base-config/etc/slover/slover.conf; then
    ok "/etc/slover/slover.conf: configuracao central em texto puro (key=value)"
else
    fail "/etc/slover/slover.conf ausente ou sem chaves obrigatorias"
fi
SLV=packaging/slover-base-config/usr/bin/slover
if [ -x "$SLV" ] && head -1 "$SLV" | grep -q '^#!/bin/sh$' && sh -n "$SLV"; then
    ok "slover: utilitario POSIX sh em /usr/bin/slover"
else
    fail "slover: /usr/bin/slover ausente, sem shebang POSIX ou com erro de sintaxe"
fi
if [ -x "$SLV" ]; then
    HELP="$("$SLV" help 2>&1 || true)"
    if printf '%s' "$HELP" | grep -q 'install \[PACOTE' \
        && printf '%s' "$HELP" | grep -q 'service enable' \
        && [ "$($SLV help >/dev/null 2>&1; echo $?)" = "0" ] \
        && [ "$($SLV naoexiste >/dev/null 2>&1; echo $?)" = "2" ]; then
        ok "slover: ajuda, comando service e codigos de saida (0 ok, 2 uso) conferem"
    else
        fail "slover: ajuda, service ou codigos de saida incorretos"
    fi
fi
for mp in usr/share/man/man8/slover.8 usr/share/man/man5/slover.conf.5; do
    if [ -s "packaging/slover-base-config/$mp" ] && grep -q '^\.SH NAME' "packaging/slover-base-config/$mp" \
        && grep -q '^\.SH SINOPSE\|^\.SH DESCRICAO' "packaging/slover-base-config/$mp"; then
        ok "man page: $mp"
    else
        fail "man page ausente ou invalida: $mp"
    fi
done
if grep -q '^\.TH SLOVER 8' packaging/slover-base-config/usr/share/man/man8/slover.8 \
    && grep -q '^\.TH SLOVER\.CONF 5' packaging/slover-base-config/usr/share/man/man5/slover.conf.5 \
    && grep -q 'scripts/slover\|slover service' packaging/slover-base-config/usr/share/man/man8/slover.8; then
    ok "man pages: slover(8) e slover.conf(5) documentam config e servicos sem systemd"
else
    fail "man pages sem secao/TH corretos"
fi

# ===========================================================================
sec "4. Repositório Slackware (slapt-get)"
if [ -n "$REPO_DIR" ]; then
    R="$REPO_DIR"
    if [ -s "$R/slackware64/PACKAGES.TXT" ] && grep -q '^PACKAGE NAME:' "$R/slackware64/PACKAGES.TXT"; then
        ok "repositório: PACKAGES.TXT com pacotes"
    else
        fail "repositório: PACKAGES.TXT ausente/vazio em $R/slackware64"
    fi
    [ -s "$R/slackware64/CHECKSUMS.md5" ] && ( cd "$R/slackware64" && md5sum -c CHECKSUMS.md5 >/dev/null 2>&1 ) \
        && ok "repositório: CHECKSUMS.md5 confere" || fail "repositório: CHECKSUMS.md5 inválido"
    for need in index.html slapt-getrc slover.list; do
        [ -s "$R/$need" ] && ok "repositório: $need" || fail "repositório: $need ausente"
    done
else
    if bash scripts/build-repo.sh --out "$TMP/repo" >"$TMP/repo.log" 2>&1; then
        ok "build-repo.sh gerou o repositório Slackware"
        R="$TMP/repo"
        if grep -q '^PACKAGE NAME:  slover-base-config-' "$R/slackware64/PACKAGES.TXT" \
            && grep -q '^PACKAGE NAME:  slapt-get-' "$R/slackware64/PACKAGES.TXT" \
            && grep -q '^PACKAGE NAME:  slapt-src-' "$R/slackware64/PACKAGES.TXT" \
            && grep -q '^PACKAGE NAME:  sbopkg-' "$R/slackware64/PACKAGES.TXT"; then
            ok "PACKAGES.TXT inclui slover-base-config, slapt-get, slapt-src e sbopkg"
        else
            fail "PACKAGES.TXT sem slover-base-config, slapt-get, slapt-src ou sbopkg"
        fi
        if awk '/^PACKAGE NAME:  slover-magic-/{f=1} f && /^PACKAGE REQUIRED:  slover-ui,/{ok=1} f && /^$/{f=0} END{exit !ok}' "$R/slackware64/PACKAGES.TXT" \
            && awk '/^PACKAGE NAME:  slover-base-config-/{f=1} f && /^PACKAGE REQUIRED:  aaa_base,/{ok=1} f && /^$/{f=0} END{exit !ok}' "$R/slackware64/PACKAGES.TXT" \
            && grep -q '^PACKAGE REQUIRED:  slapt-get$' "$R/slackware64/PACKAGES.TXT"; then
            ok "PACKAGES.TXT tem PACKAGE REQUIRED preenchido (slover-magic, slover-base-config, slapt-src)"
        else
            fail "PACKAGE REQUIRED ausente/incorreto no PACKAGES.TXT"
        fi
        if grep -q '^PACKAGE LOCATION:  ./slover$' "$R/slackware64/PACKAGES.TXT" && ! grep -q '^PACKAGE LOCATION:  ./extra/' "$R/slackware64/PACKAGES.TXT"; then
            ok "PACKAGES.TXT usa localização ./slover (compatível com slapt-get)"
        else
            fail "PACKAGES.TXT com localização inválida para slapt-get (./extra/ é normalizado)"
        fi
        ( cd "$R/slackware64" && md5sum -c CHECKSUMS.md5 >/dev/null 2>&1 ) \
            && ok "CHECKSUMS.md5 do repositório confere" || fail "CHECKSUMS.md5 do repositório não confere"
    else
        fail "build-repo.sh falhou: $(tail -3 "$TMP/repo.log" | tr '\n' ' ')"
    fi
fi

# ===========================================================================
if [ "$CHECK_ISO" -eq 1 ] && [ -f "$ISO_PATH" ]; then
    sec "5. Estrutura da ISO"
    for f in /live/vmlinuz /live/initrd.img /live/rootfs.squashfs /boot/grub/grub.cfg; do
        if xorriso -indev "$ISO_PATH" -find "$f" 2>/dev/null | grep -q "$f"; then
            ok "ISO contém $f"
        else
            fail "ISO sem $f"
        fi
    done
fi

echo
echo "Slover verify-repo - OK: $PASSES | WARN: $WARNS | FAIL: $FAILS"
[ "$FAILS" -eq 0 ]
