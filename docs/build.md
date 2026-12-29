# Build da ISO (Slackware Current)

A ISO é gerada em três etapas pelo `scripts/build.sh`, sempre a partir do **Slackware Current** (`slackware64-current`).

## Requisitos

- Linux x86_64 com root (o build usa `chroot`, `mount` e `installpkg -root`).
- Ferramentas no host: `curl`, `tar`, `xz`, `python3`, `mksquashfs`, `xorriso`, `grub-mkrescue`, `cpio`, `busybox` (estático ou dinâmico), `grub-pc-bin`/`grub-efi-amd64-bin`.
- Cerca de 10 GB livres em `/tmp` e acesso ao espelho do Slackware Current.
- Para as edições Desktop/Lite: cmake, gcc, make, Qt6, KF6 e KPMcore do próprio Slackware Current (usados para compilar o Slover installer no chroot).

## Variáveis

| Variável | Padrão | Descrição |
|---|---|---|
| `SLOVER_EDITION` | `desktop` | `desktop`, `lite`, `server` ou `netinstall` |
| `SLOVER_WORK` | `/tmp/slover-build` | Diretório de trabalho (cache, chroot, logs) |
| `SLOVER_DIST` | `dist` | Diretório de saída da ISO |
| `SLOVER_ISO_NAME` | conforme edição | Nome do arquivo ISO |
| `SLOVER_SQUASH_COMP` | `zstd` | Compressão do SquashFS (`zstd` ou `xz`) |
| `SLOVER_ZSTD_LEVEL` | `19` | Nível zstd |
| `SLOVER_MAX_ISO_MB` | conforme edição | Limite de tamanho da ISO |
| `SLACKWARE_MIRROR` | `config/slackware-mirror` | Espelho do Slackware Current |
| `SLOVER_INSTALLER` | `1` em Desktop/Lite | Compila e instala o Slover installer no chroot |

## Etapas

### 01-fetch-slackware.sh

1. Baixa `PACKAGES.TXT` do espelho.
2. Seleciona os pacotes pelas séries definidas em `config/editions/<edição>.env` (`SLOVER_SERIES`), removendo `SLOVER_SKIP` e incluindo `SLOVER_EXTRA_PKGS`.
3. Baixa os `.txz` em paralelo para o cache (`$SLOVER_WORK/cache/pkgs`).
4. Extrai o `pkgtools` e instala os pacotes na raiz do chroot com `installpkg -root`.

### 02-slackware-setup.sh

1. Constrói e instala os pacotes locais do Slover (`scripts/make-slover-pkgs.sh`), com `install/slack-required` a partir de `config/package-requires`.
2. Instala `slapt-get`, `slapt-src` e `sbopkg`.
3. Compila e instala o Slover installer (`scripts/make-slover-pkgs.sh`) nas edições Desktop/Lite.
4. Configura `/etc/slapt-get/slapt-getrc`, `/etc/slackpkg/mirrors`, identidade do Slover, `/etc/slover/slover.conf`.
5. Cria o usuário live `slover`, autologin no tty1, sessão gráfica, serviços `/etc/rc.d` e `rc.local`.
6. Gera locale, `depmod` e limpa caches.

### 03-build-iso.sh

1. Gera `rootfs.squashfs` e copia os pacotes Slover `.txz` para `/slover/pkgs` na ISO (o Slover installer usa `installpkg` no destino).
2. Gera o initrd com busybox e os módulos do kernel; o init monta a ISO, o SquashFS com overlay e move a mídia para `/run/slover-media` antes do `switch_root`.
3. Cria o `grub.cfg` e empacota a ISO híbrida BIOS+UEFI com `grub-mkrescue` (volume `SLOVER`).
4. Grava `packages.manifest` e `SHA256SUMS` e confere o limite de tamanho.

## Uso

```bash
sudo bash scripts/build.sh
sudo env SLOVER_EDITION=lite bash scripts/build.sh
make build
make verify
```

## Testes

- `scripts/verify-repo.sh --no-iso`: verifica pacotes, políticas, documentação, CLI e repositório.
- `scripts/verify-repo.sh --iso dist/slover-amd64.iso`: verifica a estrutura da ISO.
- `scripts/smoke-iso.sh` e `scripts/smoke-iso.sh --uefi`: boot em QEMU (BIOS/UEFI) e marcador `SLOVER_BOOT_OK init=init` na serial.
