#!/usr/bin/env bash
# Slover GNU/Linux - check-release.sh (somente leitura)
# Confere VERSION, Version nos controls, APP_VERSION, os-release/issue/motd
# e a ausência de arquivos __pycache__.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

case "${1:-}" in
    -h|--help) sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    "") ;;
    *) echo "Argumento desconhecido: $1" >&2; exit 2 ;;
esac

OK=0; FAIL=0
ok()   { OK=$((OK + 1)); printf '  [ OK ]    %s\n' "$*"; }
fail() { FAIL=$((FAIL + 1)); printf '  [ FAIL ]  %s\n' "$*"; }

CUR="$(sed -n 's/^SLOVER_VERSION="\(.*\)"$/\1/p' VERSION | head -1)"
SERIES="$(sed -n 's/^SLOVER_SERIES="\(.*\)"$/\1/p' VERSION | head -1)"
NEXT="$(sed -n 's/^SLOVER_NEXT_VERSION="\(.*\)"$/\1/p' VERSION | head -1)"
[ -n "$CUR" ] && ok "VERSION current: $CUR" || fail "VERSION current ausente"
[[ "$CUR" =~ ^[0-9]{2}\.[0-9]{2}\.[0-9]+$ ]] && ok "VERSION formato AA.MM.x" || fail "VERSION formato inválido: $CUR"
[ "$SERIES" = "${CUR%.*}" ] && ok "VERSION series: $SERIES" || fail "SLOVER_SERIES não corresponde a $CUR"
[ -n "$NEXT" ] && ok "VERSION next: $NEXT" || fail "SLOVER_NEXT_VERSION ausente"

bad=0
for ctl in packaging/*/DEBIAN/control; do
    grep -q "^Version: $CUR$" "$ctl" || { fail "$ctl: Version não é $CUR"; bad=1; }
done
[ "$bad" -eq 0 ] && ok "todos os packaging/*/DEBIAN/control usam Version: $CUR"

bad=0
while IFS= read -r line; do
    f="${line%%:*}"; v="${line##*APP_VERSION*=}"; v="$(printf '%s' "$v" | tr -d ' \"')"
    case "$v" in ""|core.*) continue ;; esac
    [ "$v" = "$CUR" ] || { fail "$f: APP_VERSION é $v"; bad=1; }
done < <(grep -rn 'APP_VERSION *= *"' packaging --include='*' 2>/dev/null | grep -v '__pycache__')
[ "$bad" -eq 0 ] && ok "todos os APP_VERSION são $CUR"

for f in packaging/slover-base-config/etc/os-release packaging/slover-base-config/usr/lib/os-release; do
    grep -qx "SLOVER_VERSION=\"$CUR\"" "$f" && grep -qx "SLOVER_NEXT_VERSION=\"$NEXT\"" "$f" \
        && ok "$f: versão atual e próxima" || fail "$f: versão divergente"
done
cmp -s packaging/slover-base-config/etc/os-release packaging/slover-base-config/usr/lib/os-release \
    && ok "os-release idênticos" || fail "etc/os-release e usr/lib/os-release diferem"
grep -q '^ID=slover$' packaging/slover-base-config/etc/os-release && grep -q '^ID_LIKE="slackware"$' packaging/slover-base-config/etc/os-release \
    && ok "os-release: ID=slover, ID_LIKE=slackware" || fail "os-release sem ID=slover/ID_LIKE=slackware"
grep -q "Slover GNU/Linux $SERIES" packaging/slover-base-config/etc/motd && ok "motd mostra Slover GNU/Linux $SERIES" || fail "motd sem versão"
grep -q "Slover GNU/Linux $SERIES" packaging/slover-base-config/etc/issue && ok "issue mostra Slover GNU/Linux $SERIES" || fail "issue sem versão"

if find packaging -type d -name '__pycache__' | grep -q . || find packaging -type f -name '*.pyc' | grep -q .; then
    fail "packaging tem __pycache__ ou *.pyc (remova antes do release)"
else
    ok "packaging sem __pycache__ ou *.pyc"
fi

echo
echo "Slover check-release - OK: $OK | FAIL: $FAIL"
[ "$FAIL" -eq 0 ]
