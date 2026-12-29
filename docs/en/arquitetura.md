# Architecture

Slover is a fork of Clover rebuilt on **Slackware Current**. The filesystem layout is Slackware's (`/etc/rc.d`, `/var/log/packages`, `/etc/slapt-get`, `/etc/slackpkg`) with Slover packages and tools on top.

## Repository layout

```
config/                 mirror, slapt-get/slapt-src/sbopkg URLs, slapt-getrc, editions and package-requires
packaging/              25+ Slover packages (control = metadata; payload becomes .txz)
scripts/                01-fetch-slackware.sh, 02-slackware-setup.sh, 03-build-iso.sh,
                        build.sh, make-slover-pkgs.sh, build-repo.sh, verify-repo.sh,
                        build-slover-install.sh, smoke-iso.sh
.github/workflows/      build-iso.yml (4-edition matrix + QEMU smoke) and build-repo.yml
docs/                   pt-BR and en documentation
site/                   static site pt-BR and en
```

## Build flow

1. `01-fetch-slackware.sh`: downloads `PACKAGES.TXT` and `.txz` files from Slackware Current and installs them into the chroot with `installpkg -root`.
2. `02-slackware-setup.sh`: builds/installs Slover packages, `slapt-get`, `slapt-src`, `sbopkg`; on Desktop/Lite it builds Slover installer with Qt6/KF6/KPMcore from Slackware; configures the live user, `/etc/slapt-get/slapt-getrc`, `/etc/slackpkg/mirrors`, `/etc/slover/slover.conf` and `/etc/rc.d` services.
3. `03-build-iso.sh`: creates `rootfs.squashfs`, adds Slover `.txz` packages under `/slover/pkgs`, builds the busybox + modules initrd, writes `grub.cfg` and builds the hybrid BIOS+UEFI ISO with `grub-mkrescue`.

## Editions

| Edition | ISO | Slackware series | Desktop | Slover installer |
|---|---|---|---|---|
| Desktop | `slover-amd64.iso` | `a ap d l n x xap kde` | KDE Plasma 6 | yes |
| Lite | `slover-lite-amd64.iso` | `a ap d l n x xap xfce` | Xfce | yes |
| Server | `slover-server-amd64.iso` | `a ap d l n` | none | no |
| Netinstall | `slover-netinstall-amd64.iso` | `a` | none | no |

## Slover packages

Packages live in `packaging/<name>/`. The `control` file is metadata only (name, version, description); `make-slover-pkgs.sh` produces a Slackware `.txz` package with `install/slack-desc`, optional `install/doinst.sh` and `install/slack-required` (dependencies from `config/package-requires`).

Main packages: `slover-base-config` (identity, `/etc/slover/slover.conf`, `/usr/bin/slover`, man pages), `slover-repo` (`slapt-getrc`, slackpkg mirrors), `slover-magic` (Sucuri and GTK 3 tools), `slover-ui`, `slover-desktop`, `slover-edition`, `slover-conky`, `slover-snapshot`, `slover-power`, `slover-sound`, `slover-themes`, `slover-server`, `slover-slover-install`, `yogurt`.

## slapt-get repository

`build-repo.sh` generates under `slackware64/`:

- `PACKAGES.TXT` and `PACKAGES.TXT.gz` with `PACKAGE REQUIRED` filled (the field slapt-get reads);
- `slover/*.txz` (pacotes Slover, `slapt-get`, `slapt-src` e `sbopkg` no mesmo diretório, pois o `slapt-get` normaliza caminhos `./extra/`);
- `MANIFEST.bz2`, `FILELIST.TXT`, `CHECKSUMS.md5` and `.gz`, optional `CHECKSUMS.md5.asc` signature;
- `slapt-getrc`, `slover.list`, `GPG-KEY` and `index.html` at the root.

## Configuration and services

- `/etc/slover/slover.conf`: central plain-text configuration (`KEY=value`), editable by scripts and the GUI.
- `/usr/bin/slover`: POSIX sh helper with exit codes 0 (ok), 1 (failure), 2 (usage), stdin support and pipe-friendly output.
- Services: `/etc/rc.d/rc.NAME`; enabling means `chmod +x` (`slover service enable NAME`).
- Offline man pages: `man slover` and `man slover.conf`.

## Slover installer installer

The `slover-slover-install` package ships `settings.conf`, teal `#35bfa4` branding, modules (`partition`, `users`, `unpackfs`, `fstab`, `machineid`, `shellprocess`) and `/usr/lib/slover/slover-install-*.sh` scripts:

- `slover-install-install.sh`: `installpkg -root /target` for the ISO packages, hostname, locale, keyboard, live cleanup and `/etc/slover/installed` marker;
- `slover-install-boot.sh`: `mkinitrd` (fallback `dracut`), UEFI/BIOS GRUB and `grub.cfg`;
- `slover-install-postremove.sh`: removes Slover installer and the old `slover-install` from the installed system and schedules removal on the live system.

The Slover installer binary is built in the chroot by `scripts/build-slover-install.sh` (Slover installer 3.3.14 + yaml-cpp 0.8.0).
