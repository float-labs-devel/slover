#!/usr/bin/env bash
# Clover GNU/Linux - check.sh
# Static validation: shell syntax, Python compile, shellcheck (if present) and
# JSON validity for dynamic Sucuri actions and other JSON files.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

FAILS=0
ok()   { printf '  [ OK ]    %s\n' "$*"; }
fail() { FAILS=$((FAILS + 1)); printf '  [ FAIL ]  %s\n' "$*"; }

# --- bash -n ---
while IFS= read -r f; do
    if head -1 "$f" | grep -q 'python'; then continue; fi
    if bash -n "$f" 2>/dev/null; then ok "bash -n: $f"; else fail "bash -n: $f"; fi
done < <(find scripts packaging -type f \( -path '*/usr/local/bin/*' -o -name '*.sh' \) ! -path '*/__pycache__/*' ! -name '*.pyc' | sort)

# --- sh -n (init/maintainer scripts) ---
while IFS= read -r f; do
    if sh -n "$f" 2>/dev/null; then ok "sh -n: $f"; else fail "sh -n: $f"; fi
done < <(find packaging -type f \( -path '*/etc/init.d/*' -o -path '*/DEBIAN/preinst' -o -path '*/DEBIAN/postinst' -o -path '*/DEBIAN/postrm' -o -path '*/DEBIAN/prerm' \) ! -path '*/__pycache__/*' ! -name '*.pyc' | sort)

# --- Python compile ---
while IFS= read -r f; do
    if head -1 "$f" | grep -q 'python'; then
        if python3 -c 'import sys; compile(open(sys.argv[1], encoding="utf-8").read(), sys.argv[1], "exec")' "$f" 2>/dev/null; then
            ok "python: $f"
        else
            fail "python: $f"
        fi
    fi
done < <(find scripts packaging -type f \( -path '*/usr/local/bin/*' -o -name '*.py' \) ! -path '*/__pycache__/*' ! -name '*.pyc' | sort)

# --- shellcheck (if available) ---
if command -v shellcheck >/dev/null 2>&1; then
    SC_FILES=$(find scripts packaging -type f \( -path '*/usr/local/bin/*' -o -name '*.sh' -o -path '*/etc/init.d/*' \) ! -name 'verify-repo.sh' ! -path '*/__pycache__/*' ! -name '*.pyc' | sort | while IFS= read -r f; do head -1 "$f" | grep -q 'python' || printf '%s\n' "$f"; done)
    # shellcheck disable=SC2086
    if shellcheck -S error --shell=bash $SC_FILES >/dev/null 2>&1; then
        ok "shellcheck: no errors"
    else
        fail "shellcheck: errors found"
    fi
else
    echo "  [ WARN ]  shellcheck not installed"
fi

# --- JSON validity ---
while IFS= read -r f; do
    if python3 -c 'import json,sys; json.load(open(sys.argv[1],encoding="utf-8"))' "$f" 2>/dev/null; then
        ok "json: $f"
    else
        fail "json: $f"
    fi
done < <(find packaging scripts config -type f -name '*.json' 2>/dev/null | sort)

echo
printf 'Clover check - FAIL: %d\n' "$FAILS"
[ "$FAILS" -eq 0 ]