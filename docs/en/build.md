# ISO build and tests

[Português](../build.md) | **English**

## Requirements

- Debian, Ubuntu or derivative on `amd64`, with root access.
- Host packages:

```bash
sudo apt-get install -y ca-certificates curl wget xz-utils gpgv dpkg-dev \
    xorriso squashfs-tools zstd mtools dosfstools \
    grub-pc-bin grub-efi-amd64-bin grub-common fdisk parted
# Optional QEMU smoke test: qemu-system-x86
```

- About 10 GB free in `/tmp` and internet access to `deb.devuan.org`.

Step 01 downloads and extracts `debootstrap` and `devuan-keyring` into `/tmp/slover-build/`. The Devuan key is copied temporarily to `/usr/share/keyrings` and removed at the end of the step.

## Commands

```bash
sudo make build                # verify + Desktop ISO (slover-amd64.iso) + check-size
sudo make build-summit         # verify + Slover Summit ISO
sudo make build-trinity        # verify + Slover Lite Trinity ISO
sudo make build-summit-trinity # verify + Slover Summit Lite Trinity ISO
sudo make build-openbox        # verify + Slover Lite OpenBox ISO
sudo make build-summit-openbox # verify + Slover Summit Lite OpenBox ISO
sudo make build-server         # verify + Slover Server ISO
sudo make build-all            # all ISOs in sequence
sudo bash scripts/build.sh     # same as make build (desktop edition)
sudo SLOVER_EDITION=server bash scripts/build.sh
make verify                    # verify-repo.sh (lint, .deb, policies, dry-run, ISO if present)
make check-size ISO_NAME=slover-server-amd64.iso MAX_ISO_MB=1200
make smoke-iso ISO_NAME=slover-summit-amd64.iso
make clean                     # unmount chroots and remove temporary files
```

Editions live in `config/editions/{desktop,summit,server,trinity,summit-trinity,openbox,summit-openbox}.env` (`SLOVER_EDITION_NAME`, `SLOVER_ISO_NAME`, `SLOVER_PACKAGES_LIST`, `SLOVER_KERNEL=backports|lts`, `SLOVER_DESKTOP`, `SLOVER_SERVER`, `SLOVER_LTS`, `SLOVER_DESKTOP_ENV`, `SLOVER_MAX_ISO_MB`). Desktop gets the current backports kernel plus LTS; Summit and Server stay on the stable Devuan LTS kernel. Server installs no KDE, no GTK Central and no Yogurt; it gets `slover-server-release`, `slover-server`, `slover-edition` and Calamares with minimal X11 (openbox). Desktop and Summit get `slover-desktop-release` or `slover-summit-release`.

| Edition | Name | ISO | Desktop | Kernel |
|---|---|---|---|---|
| `trinity` | Slover Lite Trinity | `slover-lite-trinity-amd64.iso` | Trinity Desktop (TDE R14.1.x) with Slover Breath, trinity-slover-logo, slover-wave, Picom and Conky | backports + LTS |
| `summit-trinity` | Slover Summit Lite Trinity | `slover-summit-lite-trinity-amd64.iso` | Trinity, Picom and Conky, LibreOffice Fresh | LTS |
| `openbox` | Slover Lite OpenBox | `slover-lite-openbox-amd64.iso` | Pure OpenBox with Slover Breath, Polybar, Rofi, Dunst, Picom and Conky | backports + LTS |
| `summit-openbox` | Slover Summit Lite OpenBox | `slover-summit-lite-openbox-amd64.iso` | OpenBox + Polybar, Picom and Conky, LibreOffice Fresh | LTS |

### Variables

| Variable | Default | Purpose |
|---|---|---|
| `SLOVER_WORK` | `/tmp/slover-build` | Work directory (chroot, logs, `pkgs/`) |
| `SLOVER_DIST` | `./dist` | Output directory |
| `SLOVER_MAX_ISO_MB` | `2050` | ISO size limit in decimal MB. The default ISO is around 1.0 to 1.1 GB; heavy extras stay in `slover-extras` |
| `SLOVER_SQUASH_COMP` | `zstd` | `zstd` or `xz` (with x86 BCJ) |
| `SLOVER_ZSTD_LEVEL` | `19` | zstd compression level |
| `SLOVER_SQUASH_BLOCK` | `1M` | SquashFS block size |
| `SLOVER_ISO_NAME` | per edition | ISO file name |
| `SLOVER_EDITION` | `desktop` | `desktop`, `summit`, `trinity`, `summit-trinity`, `openbox`, `summit-openbox`, `server` or `netinstall` |
| `DEVUAN_MIRROR` | `http://deb.devuan.org/merged` | Devuan mirror |
| `DEVUAN_SUITE` | `excalibur` | Devuan suite |

## Steps

### `scripts/01-debootstrap.sh`

1. Finds and downloads `debootstrap` and `devuan-keyring` from the Excalibur index and extracts them into `$SLOVER_WORK`.
2. Runs `debootstrap --variant=minbase --arch=amd64 --components=main excalibur` (the Devuan script already includes `devuan-keyring` and `sysvinit-core`).
3. Installs `config/sources.list`, `config/excalibur-backports.list` and `config/apt-preferences`.

### `scripts/02-chroot-setup.sh`

1. Mounts `/proc`, `/sys`, `/dev`, `/dev/pts` and `/run` with a trap that unmounts in reverse order, using `umount` and `umount -l`.
2. Installs packages from `config/packages.list` with `--no-install-recommends` (Plasma 6, Calamares, recovery, `fastfetch`, LTS kernel). LibreOffice Fresh, GIMP, Inkscape and development tools stay in `slover-extras`.
3. Installs the current backports kernel (`-t excalibur-backports`) and keeps the LTS kernel, checking at least 2 kernels in `/boot`.
4. Builds local `.deb` packages (`make-local-pkgs.sh`) and installs `slover-base-config`, `slover-magic` and `slover-calamares` with `dpkg -i`; checks `dpkg --audit` and `slover-*` packages.
5. Checks the init: aborts if `systemd` exists or `sysvinit-core`/`live-config-sysvinit` is missing.
6. Locales only `pt_BR.UTF-8` and `en_US.UTF-8`; keyboard `br`.
7. Services: `update-rc.d` for `network-manager`, `sddm`, `zramswap`, `slover-bootcheck`, `live-config`, `cron`, `cups`, `elogind` and `dbus`; removes `networking`. Writes `/etc/slover-init.conf` (`INIT=sysvinit`); `slover-init` can choose runit later.
8. Cleanup (APT, docs, man, extra locales, `machine-id`).

### `scripts/03-build-iso.sh`

1. Refuses to run with active mounts inside the chroot; cleans temporary files, logs and caches.
2. Removes installer-only packages, creates live user, sets autologin, installs GRUB BIOS+UEFI, generates SquashFS and ISO with `grub-mkrescue`.
3. Writes `SHA256SUMS`, `packages.manifest` and `backports.policy` into `dist/` and `/.disk/`.

### `scripts/build.sh`

Runs steps 01, 02 and 03 in order with logs in `$SLOVER_WORK/logs/`.

## Verification (`scripts/verify-repo.sh`)

`make verify` or `bash scripts/verify-repo.sh --no-iso` runs static lint, shell syntax, packaging, edition, identity, policy, tool behavior and site checks. With `--iso dist/<iso>` it also checks BIOS/UEFI files, kernel, initrd and SquashFS. With `--repo repo-out` it validates the generated APT repository (signature, indexes, versions, package list).

## QEMU boot smoke test (`scripts/smoke-iso.sh`)

```bash
make smoke-iso ISO_NAME=slover-summit-amd64.iso
```

Boots the ISO in QEMU with OVMF (BIOS and UEFI) and waits for `SLOVER_BOOT_OK`.

## Manual verification

```bash
# on the live system:
slover-doctor --text
slover-services
ps -p 1 -o comm=
```
