# ISO build (Slackware Current)

The ISO is built in three steps by `scripts/build.sh`, always from **Slackware Current** (`slackware64-current`).

## Requirements

- Linux x86_64 with root (the build uses `chroot`, `mount` and `installpkg -root`).
- Host tools: `curl`, `tar`, `xz`, `python3`, `mksquashfs`, `xorriso`, `grub-mkrescue`, `cpio`, `busybox` (static or dynamic), `grub-pc-bin`/`grub-efi-amd64-bin`.
- About 10 GB free in `/tmp` and internet access to the Slackware Current mirror.
- For Desktop/Lite editions: cmake, gcc, make, Qt6, KF6 and KPMcore from Slackware Current itself (used to build Slover installer in the chroot).

## Variables

| Variable | Default | Description |
|---|---|---|
| `SLOVER_EDITION` | `desktop` | `desktop`, `lite`, `server` or `netinstall` |
| `SLOVER_WORK` | `/tmp/slover-build` | Work directory (cache, chroot, logs) |
| `SLOVER_DIST` | `dist` | ISO output directory |
| `SLOVER_ISO_NAME` | per edition | ISO file name |
| `SLOVER_SQUASH_COMP` | `zstd` | SquashFS compression (`zstd` or `xz`) |
| `SLOVER_ZSTD_LEVEL` | `19` | zstd level |
| `SLOVER_MAX_ISO_MB` | per edition | ISO size limit |
| `SLACKWARE_MIRROR` | `config/slackware-mirror` | Slackware Current mirror |
| `SLOVER_INSTALLER` | `1` on Desktop/Lite | Build and install Slover installer in the chroot |

## Steps

### 01-fetch-slackware.sh

1. Downloads `PACKAGES.TXT` from the mirror.
2. Selects packages by the series in `config/editions/<edition>.env` (`SLOVER_SERIES`), removing `SLOVER_SKIP` and adding `SLOVER_EXTRA_PKGS`.
3. Downloads `.txz` files in parallel to the cache (`$SLOVER_WORK/cache/pkgs`).
4. Extracts `pkgtools` and installs the packages into the chroot root with `installpkg -root`.

### 02-slackware-setup.sh

1. Builds and installs the local Slover packages (`scripts/make-slover-pkgs.sh`), with `install/slack-required` from `config/package-requires`.
2. Installs `slapt-get`, `slapt-src` and `sbopkg`.
3. Builds and installs Slover installer (`scripts/make-slover-pkgs.sh`) on Desktop/Lite editions.
4. Writes `/etc/slapt-get/slapt-getrc`, `/etc/slackpkg/mirrors`, Slover identity and `/etc/slover/slover.conf`.
5. Creates the live `slover` user, tty1 autologin, graphical session, `/etc/rc.d` services and `rc.local`.
6. Generates locale, runs `depmod` and cleans caches.

### 03-build-iso.sh

1. Creates `rootfs.squashfs` and copies the Slover `.txz` packages to `/slover/pkgs` on the ISO (Slover installer uses `installpkg` on the target).
2. Builds the initrd with busybox and kernel modules; init mounts the ISO, mounts SquashFS with an overlay and moves the medium to `/run/slover-media` before `switch_root`.
3. Writes `grub.cfg` and builds the hybrid BIOS+UEFI ISO with `grub-mkrescue` (volume `SLOVER`).
4. Writes `packages.manifest` and `SHA256SUMS` and checks the size limit.

## Usage

```bash
sudo bash scripts/build.sh
sudo env SLOVER_EDITION=lite bash scripts/build.sh
make build
make verify
```

## Tests

- `scripts/verify-repo.sh --no-iso`: checks packages, policies, documentation, CLI and repository.
- `scripts/verify-repo.sh --iso dist/slover-amd64.iso`: checks the ISO layout.
- `scripts/smoke-iso.sh` and `scripts/smoke-iso.sh --uefi`: QEMU boot (BIOS/UEFI) and the `SLOVER_BOOT_OK init=init` serial marker.
