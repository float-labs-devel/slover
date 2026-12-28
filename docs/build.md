# Build da ISO e testes

**Português** | [English](en/build.md)

## Requisitos

- Debian, Ubuntu ou derivado em `amd64`, com acesso root.
- Pacotes no host:

```bash
sudo apt-get install -y ca-certificates curl wget xz-utils gpgv dpkg-dev \
    xorriso squashfs-tools zstd mtools dosfstools \
    grub-pc-bin grub-efi-amd64-bin grub-common fdisk parted
# Smoke test em QEMU (opcional): qemu-system-x86
```

- Cerca de 10 GB livres em `/tmp` e internet para `deb.devuan.org`.

A etapa 01 baixa e extrai o `debootstrap` do Devuan e o `devuan-keyring` em `/tmp/floatix-build/`. A chave do Devuan é copiada por um tempo para `/usr/share/keyrings` e removida no fim da etapa.

## Comandos

```bash
sudo make build              # verify + ISO Desktop (floatix-amd64.iso) + check-size
sudo make build-summit       # verify + ISO Floatix Summit (floatix-summit-amd64.iso)
sudo make build-trinity        # verify + ISO Floatix Lite Trinity (floatix-lite-trinity-amd64.iso)
sudo make build-summit-trinity # verify + ISO Floatix Summit Lite Trinity (floatix-summit-lite-trinity-amd64.iso)
sudo make build-openbox        # verify + ISO Floatix Lite OpenBox (floatix-lite-openbox-amd64.iso)
sudo make build-summit-openbox # verify + ISO Floatix Summit Lite OpenBox (floatix-summit-lite-openbox-amd64.iso)
sudo make build-server       # verify + ISO Floatix Server (floatix-server-amd64.iso)
sudo make build-all          # todas as ISOs em sequência
sudo bash scripts/build.sh   # equivalente a make build (edição desktop)
sudo CLOVER_EDITION=server bash scripts/build.sh   # escolhe a edição direto
make verify              # verify-repo.sh (lint, .deb, políticas, dry-run, ISO se existir)
make check-size ISO_NAME=floatix-server-amd64.iso MAX_ISO_MB=1200
make smoke-iso ISO_NAME=floatix-summit-amd64.iso
make clean               # desmonta os chroots e apaga temporários e artefatos
```

As edições ficam em `config/editions/{desktop,summit,server,trinity,summit-trinity,openbox,summit-openbox}.env` (`CLOVER_EDITION_NAME`, `CLOVER_ISO_NAME`, `CLOVER_PACKAGES_LIST`, `CLOVER_KERNEL=backports|lts`, `CLOVER_DESKTOP`, `CLOVER_SERVER`, `CLOVER_LTS`, `CLOVER_DESKTOP_ENV`, `CLOVER_MAX_ISO_MB`). O Desktop recebe o kernel atual do backports + LTS; Summit e Server ficam só no kernel LTS do Devuan estável. O Server não instala KDE, Central GTK nem Yogurt; recebe `floatix-server-release`, `floatix-server`, `floatix-edition` e o Calamares com X11 mínimo (openbox). Desktop e Summit recebem `floatix-desktop-release` ou `floatix-summit-release`.

O Floatix GNU/Linux com KDE Plasma 6 e o Floatix Summit são as edições **flagship**. As edições **Floatix Lite** usam a mesma base SysVinit e o mesmo tema Floatix Breath, com menos peso:

| Edição | Nome | ISO | Desktop | Kernel |
| --- | --- | --- | --- | --- |
| `trinity` | Floatix Lite Trinity | `floatix-lite-trinity-amd64.iso` | Trinity Desktop (TDE R14.1.x) com tema Floatix Breath, trinity-floatix-logo, floatix-wave, Picom e Conky | backports + LTS |
| `summit-trinity` | Floatix Summit Lite Trinity | `floatix-summit-lite-trinity-amd64.iso` | Trinity, Picom e Conky, LibreOffice Fresh | LTS |
| `openbox` | Floatix Lite OpenBox | `floatix-lite-openbox-amd64.iso` | OpenBox puro com tema Floatix Breath, Polybar, Rofi, Dunst, Picom e Conky | backports + LTS |
| `summit-openbox` | Floatix Summit Lite OpenBox | `floatix-summit-lite-openbox-amd64.iso` | OpenBox + Polybar, Picom e Conky, LibreOffice Fresh | LTS |

Alvos do Makefile: `make build-trinity`, `make build-summit-trinity`, `make build-openbox` e `make build-summit-openbox` (ou `make build-all`).

### Variáveis

| Variável | Padrão | Para que serve |
|---|---|---|
| `CLOVER_WORK` | `/tmp/floatix-build` | Diretório de trabalho (chroot, logs, `pkgs/`) |
| `CLOVER_DIST` | `./dist` | Diretório de saída dos arquivos |
| `CLOVER_MAX_ISO_MB` | `2050` | Limite de tamanho da ISO em MB decimais. A ISO padrão fica em torno de 1,0 a 1,1 GB. Os extras pesados (LibreOffice Fresh, GIMP, ferramentas de desenvolvimento) ficam no metapacote `floatix-extras` |
| `CLOVER_SQUASH_COMP` | `zstd` | `zstd` ou `xz` (com BCJ x86) |
| `CLOVER_ZSTD_LEVEL` | `19` | Nível de compressão do zstd |
| `CLOVER_SQUASH_BLOCK` | `1M` | Bloco do SquashFS |
| `CLOVER_ISO_NAME` | por edição | Nome da ISO (`floatix-amd64.iso`, `floatix-summit-amd64.iso`, `floatix-lite-trinity-amd64.iso`, `floatix-summit-lite-trinity-amd64.iso`, `floatix-lite-openbox-amd64.iso`, `floatix-summit-lite-openbox-amd64.iso`, `floatix-server-amd64.iso`) |
| `CLOVER_EDITION` | `desktop` | `desktop`, `summit` (LTS), `trinity`, `summit-trinity`, `openbox`, `summit-openbox`, `server` ou `netinstall` |
| `DEVUAN_MIRROR` | `http://deb.devuan.org/merged` | Espelho Devuan |
| `DEVUAN_SUITE` | `excalibur` | Suíte Devuan |

## Etapas

### `scripts/01-debootstrap.sh`

1. Procura e baixa `debootstrap` e `devuan-keyring` no índice do Excalibur e extrai em `$CLOVER_WORK`.
2. Roda `debootstrap --variant=minbase --arch=amd64 --components=main excalibur` (o script do Devuan já inclui `devuan-keyring` e `sysvinit-core`).
3. Instala `config/sources.list`, `config/excalibur-backports.list` e `config/apt-preferences`.

### `scripts/02-chroot-setup.sh`

1. Monta `/proc`, `/sys`, `/dev`, `/dev/pts` e `/run` com um *trap* que desmonta na ordem inversa (`/dev/pts` antes de `/dev`), usando `umount` e `umount -l`.
2. Instala os pacotes de `config/packages.list` com `--no-install-recommends` (Plasma 6, Calamares, recuperação, `fastfetch`, kernel LTS). LibreOffice Fresh, GIMP, Inkscape e as ferramentas de desenvolvimento não entram na ISO padrão: ficam no metapacote `floatix-extras`.
3. Sobe o **kernel atual** pelos backports (`-t excalibur-backports`) e mantém o **kernel LTS** da base (confere que há pelo menos 2 kernels em `/boot`).
4. Constrói os `.deb` locais (`make-local-pkgs.sh`) e instala `floatix-base-config`, `floatix-magic` e `floatix-calamares` com `dpkg -i`. Confere `dpkg --audit` e os pacotes `floatix-*`.
5. Confere o init: para se o `systemd` existir ou faltar `sysvinit-core` ou `live-config-sysvinit`.
6. Locales só `pt_BR.UTF-8` e `en_US.UTF-8`; teclado `br`.
7. Serviços: `update-rc.d` para `network-manager`, `sddm`, `zramswap`, `floatix-bootcheck`, `live-config`, `cron`, `cups`, `elogind` e `dbus`; remove `networking`. Grava `/etc/floatix-init.conf` (`INIT=sysvinit`); o `floatix-init` permite escolher runit depois.
8. Limpeza (APT, docs, man, locales extras, `machine-id`).

### `scripts/03-build-iso.sh`

1. Recusa rodar se houver mount ativo no chroot. Faz a limpeza final.
2. Gera `packages.manifest` e `backports.policy` (em `dist/` e em `/.disk/` da ISO).
3. SquashFS com `-comp zstd -Xcompression-level 19`.
4. Kernel e initrd em `/live`; `grub.cfg` com a entrada live normal (SysVinit, sem `init=`), `nomodeset` e diagnóstico serial (`console=ttyS0`).
5. ISO híbrida com `grub-mkrescue` e `xorriso` (`-volid CLOVER`; não passe `-rock`, ele já vai junto).
6. Gera `SHA256SUMS` (todas as ISOs, manifest e policy em `dist/`) e confere `CLOVER_MAX_ISO_MB`.

### `scripts/build.sh`

Usa `set -Eeuo pipefail`, com traps em `EXIT`, `INT`, `TERM` e `ERR`. A desmontagem segura tenta até 3 vezes e usa `umount -l`. Cada etapa grava log em `$CLOVER_WORK/logs/`.

## Verificação (`scripts/verify-repo.sh`)

```bash
bash scripts/verify-repo.sh                 # tudo (inclui smoke da ISO se existir)
bash scripts/verify-repo.sh --no-iso
bash scripts/verify-repo.sh --iso dist/floatix-amd64.iso
bash scripts/verify-repo.sh --no-iso --repo public
```

O que ele confere:

1. **Lint:** `bash -n`, `sh -n` (init scripts e scripts de pacote), `shellcheck` (falha em erros) e o YAML dos workflows.
2. **Empacotamento:** `DEBIAN/control` (campos e nome), `conffiles` que existem, permissões (executáveis, ícones da área de trabalho, scripts de pacote), builds reais com `dpkg-deb` e inspeção (arquivos abertos para todos, caminhos permitidos, executáveis, metadados).
3. **Políticas:** sem `testing`/`sid` nem Debian puro, fontes Excalibur corretas, backports com pin 100, sem `trusted=yes` ou insecure, sem `curl | sh`, sem `apt-mark hold`, sem `systemctl`, pacotes proibidos fora (`systemd*`, `snapd`, `flatpak`, PIM), `os-release` com `ID=floatix` e `INIT=sysvinit`, `dpkg-divert` presente, sem cópia de `overlay/`, arquivos visuais presentes (papéis de parede e logos).
4. **Dry-run local:** `central-floatix --dry-run` (todas as ações, sem `systemctl`), `floatix-magic-cmd --dry-run` (não executa), `floatix-doctor --text` e `init.d/zramswap status`.
5. **ISO:** tamanho até 2050 MB, ISO híbrida BIOS+UEFI (`xorriso -report_el_torito`), kernel, initrd, squashfs, grub.cfg, manifest e policy, `boot=live` com `username=floatix`, `grub.cfg` sem `init=` (SysVinit) e `sha256sum -c SHA256SUMS`.
6. **Repositório APT (`--repo`):** `Release`, `InRelease`, `Release.gpg`, assinatura verificável com `repo/floatix-archive-keyring.gpg`, `Packages(.gz)`, pacotes obrigatórios (inclui `floatix-extras` e rebuild `+floatixN`, como `fastfetch`) e caminhos dos `.deb`.

## Smoke de boot em QEMU (`scripts/smoke-iso.sh`)

O script extrai o kernel e o initrd da ISO, inicia com `boot=live components username=floatix console=ttyS0,115200n8 nosplash` e espera o serviço `floatix-bootcheck` gravar `CLOVER_BOOT_OK init=init ...` (SysVinit) na serial. Falha se aparecer `Kernel panic`, `CLOVER_FAIL` ou se passar do tempo. Usa KVM quando `/dev/kvm` existe.

```bash
bash scripts/smoke-iso.sh dist/floatix-amd64.iso 300         # BIOS (kernel/initrd)
bash scripts/smoke-iso.sh --uefi dist/floatix-amd64.iso 300  # UEFI (OVMF, CD-ROM)
```

O workflow `build-iso.yml` roda os dois modos em QEMU no CI; os workflows `build-iso-summit.yml`, `build-iso-trinity.yml`, `build-iso-summit-trinity.yml`, `build-iso-openbox.yml`, `build-iso-summit-openbox.yml` e `build-iso-server.yml` constroem e verificam as ISOs das outras edições; não é preciso buildar a ISO na sua máquina.

## Verificação manual

```bash
sha256sum -c dist/SHA256SUMS
qemu-system-x86_64 -m 2048 -enable-kvm -cdrom dist/floatix-amd64.iso -boot d
# no sistema live:
ps -p 1 -o comm=          # "init" (SysVinit)
floatix-doctor --text
```

Gravar em pendrive:

```bash
sudo dd if=dist/floatix-amd64.iso of=/dev/sdX bs=4M status=progress oflag=sync
```
