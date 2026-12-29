#!/usr/bin/env bash
# Slover GNU/Linux - build-calamares.sh
# Compila o Calamares 3.3.x (Qt6/KF6) e o yaml-cpp dentro do chroot Slackware
# Current, gera o pacote calamares-<ver>-x86_64-1.txz e o deixa em $CACHE_DIR.
# O pacote contém apenas binários/bibliotecas/QML/módulos; a configuração do
# Slover vem do pacote slover-calamares (packaging/slover-calamares).
#
# Requer no chroot (edição Desktop/Lite): d (cmake, gcc, make), l (qt6,
# polkit-qt-1), kde (extra-cmake-modules, kcoreaddons, kcrash, kpmcore).
set -euo pipefail

CHROOT_DIR="${CHROOT_DIR:-${SLOVER_WORK:-/tmp/slover-build}/chroot}"
CACHE_DIR="${CACHE_DIR:-${SLOVER_WORK:-/tmp/slover-build}/cache}"
CAL_VERSION="${CALAMARES_VERSION:-3.3.14}"
YAML_VERSION="${YAML_CPP_VERSION:-0.9.0}"
CAL_DIR="calamares-${CAL_VERSION}"
YAML_DIR="yaml-cpp-yaml-cpp-${YAML_VERSION}"
CAL_URL="https://github.com/calamares/calamares/releases/download/v${CAL_VERSION}/calamares-${CAL_VERSION}.tar.gz"
YAML_URL="https://github.com/jbeder/yaml-cpp/archive/refs/tags/yaml-cpp-${YAML_VERSION}.tar.gz"
# CMake 4 removeu compatibilidade com projetos que pedem versão < 3.5.
CMAKE_COMPAT="-DCMAKE_POLICY_VERSION_MINIMUM=3.5"
BUILD_DIR="$CHROOT_DIR/root/calamares-src"
OUT_TXZ="$CACHE_DIR/calamares-${CAL_VERSION}-x86_64-1.txz"

log() { printf '\033[1;34m[calamares]\033[0m %s\n' "$*"; }
die() { echo "ERRO: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "execute como root."
[ -d "$CHROOT_DIR" ] || die "chroot ausente: $CHROOT_DIR"
mkdir -p "$CACHE_DIR"

fetch() {
    local url="$1" out="$2"
    [ -s "$out" ] && return 0
    log "Baixando $(basename "$out")..."
    curl -fsSL --retry 3 --retry-delay 2 --max-time 600 "$url" -o "$out.part" \
        || die "falha ao baixar $url"
    mv -f "$out.part" "$out"
}
fetch "$CAL_URL" "$CACHE_DIR/calamares-${CAL_VERSION}.tar.gz"
fetch "$YAML_URL" "$CACHE_DIR/yaml-cpp-${YAML_VERSION}.tar.gz"

in_chroot() {
    chroot "$CHROOT_DIR" env HOME=/root LC_ALL=C PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin "$@"
}

# CMake sem CXX explícito escolhe /usr/bin/bcc (interpretador de C de 1990s)
# porque procura "c++" em ordem alfabética. Fixa o compilador do Slackware.
CXX_BIN=""
for cand in g++ c++; do
    if in_chroot /bin/sh -c "command -v $cand >/dev/null 2>&1"; then CXX_BIN="$cand"; break; fi
done
[ -n "$CXX_BIN" ] || die "g++ não encontrado no chroot (gcc-g++)."
log "Compilador C++: $CXX_BIN"

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
cp "$CACHE_DIR/calamares-${CAL_VERSION}.tar.gz" "$CACHE_DIR/yaml-cpp-${YAML_VERSION}.tar.gz" "$BUILD_DIR/"

log "Compilando yaml-cpp ${YAML_VERSION}..."
in_chroot /bin/bash -c "
set -e
cd /root/calamares-src
tar -xzf yaml-cpp-${YAML_VERSION}.tar.gz
cmake -S ${YAML_DIR} -B build-yaml ${CMAKE_COMPAT} \
  -DCMAKE_CXX_COMPILER=${CXX_BIN} \
  -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_BUILD_TYPE=Release \
  -DYAML_CPP_BUILD_TESTS=OFF -DYAML_CPP_BUILD_TOOLS=OFF -DBUILD_SHARED_LIBS=ON
cmake --build build-yaml -j\"\$(nproc)\"
cmake --install build-yaml
ldconfig
" || die "falha ao compilar yaml-cpp."

log "Compilando Calamares ${CAL_VERSION} (Qt6/KF6)..."
in_chroot /bin/bash -c "
set -e
cd /root/calamares-src
tar -xzf calamares-${CAL_VERSION}.tar.gz
cmake -S ${CAL_DIR} -B build-cal ${CMAKE_COMPAT} \
  -DCMAKE_CXX_COMPILER=${CXX_BIN} \
  -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_BUILD_TYPE=Release \
  -DWITH_QT6=ON -DINSTALL_POLKIT=OFF -DBUILD_TESTING=OFF
cmake --build build-cal -j\"\$(nproc)\"
DESTDIR=/root/calamares-src/pkg cmake --install build-cal
# Configuração e branding vêm do pacote slover-calamares.
rm -rf /root/calamares-src/pkg/etc/calamares /root/calamares-src/pkg/usr/share/calamares/branding
mkdir -p /root/calamares-src/pkg/install
cat > /root/calamares-src/pkg/install/slack-desc <<'DESC'
calamares:  Calamares installer for Slover GNU/Linux
calamares:  Graphical installer adapted to Slackware Current: partitions,
calamares:  installpkg on target, mkinitrd/dracut, GRUB BIOS/UEFI and
calamares:  post-install removal. Configuration is in slover-calamares.
calamares:
calamares:
calamares:
calamares:
calamares:
calamares:
calamares:  Homepage: https://calamares.io
DESC
cd /root/calamares-src/pkg
find . -mindepth 1 -printf '%P\n' | LC_ALL=C sort \
  | tar --owner=0 --group=0 --numeric-owner --sort=name \
        -cJf /root/calamares-src/calamares-${CAL_VERSION}-x86_64-1.txz -T -
" || die "falha ao compilar/empacotar Calamares."

cp -f "$BUILD_DIR/calamares-${CAL_VERSION}-x86_64-1.txz" "$OUT_TXZ"
rm -rf "$BUILD_DIR"
log "Pacote Calamares pronto: $OUT_TXZ ($(du -h "$OUT_TXZ" | cut -f1))"
