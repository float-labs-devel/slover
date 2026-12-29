# Features

## Slackware Current base

- **SysVinit** with scripts in `/etc/rc.d/`; no systemd.
- `.txz` packages managed by `pkgtools` (`installpkg`, `removepkg`, `upgradepkg`).
- **slapt-get** configured for Slackware Current and the Slover repository (`/etc/slapt-get/slapt-getrc`).
- **slackpkg** with `/etc/slackpkg/mirrors` pointing to the Slackware Current mirror.
- **slapt-src** and **sbopkg** to build SlackBuilds.org packages (`.txz`).

## Slover repository

- Indexed in Slackware format: `PACKAGES.TXT`, `PACKAGES.TXT.gz`, `MANIFEST.bz2`, `FILELIST.TXT`, `CHECKSUMS.md5`.
- **PACKAGE REQUIRED** filled for every Slover package (from `config/package-requires`/`install/slack-required`), so `slapt-get` can resolve and install dependencies.
- Includes `slapt-get`, `slapt-src` and `sbopkg` under `slover/`.
- Optional GPG signature (`CHECKSUMS.md5.asc` + `GPG-KEY`) in CI.

## `slover` helper and configuration

- `/usr/bin/slover` in POSIX shell: `install`/`get`, `remove`, `update`, `upgrade`, `search`, `info`, `list`, `service` (`list/status/start/stop/restart/enable/disable`), `version`, `conf`.
- Pipe-friendly output, exit codes 0/1/2 and package names from stdin.
- Central configuration in `/etc/slover/slover.conf` (`KEY=value`): edition, desktop environment, language, keymap, accent `#35bfa4`, `slapt-get` path and `/etc/rc.d` directory.
- Offline man pages: `man slover`, `man slover.conf`.

## Slover installer installer adapted to Slackware

- Partitioning with KPMcore (ext4, xfs, btrfs, fat32, swap) and erase-disk option.
- Unpacks `/live/rootfs.squashfs` to the target with `unpackfs`.
- Runs `installpkg -root /target` on the Slover `.txz` packages on the ISO (`/slover/pkgs`).
- Creates initrd with `mkinitrd` (fallback `dracut`), installs GRUB for UEFI or BIOS and writes `grub.cfg`.
- Removes Slover installer and the old `slover-install` after installation.

## Applications and tools

- **Sucuri (`central-slover`)**: Python + GTK 3 control center.
- **Yogurt (CLI and GUI)**: native `slapt-get` + `/var/log/packages` backend; builds `.txz` packages.
- **Slover Sound**: GTK 3 audio center with PipeWire/WirePlumber and noise reduction.
- **Slover Themes / Slover Look / Slover Fluent**: light/dark themes and `#35bfa4` teal palette.
- **slover-update**: uses `slapt-get --update`, `--upgrade` and `--clean`.
- **slover-services**: manages `/etc/rc.d` services.
- **slover-doctor**, **slover-rescue**, **slover-snapshot**, **slover-power**, **slover-backup**: diagnostics, recovery, snapshots, power and backup.
- **yogurt**: also supports Flatpak, Homebrew, AM and GitHub/GitLab releases.

## Editions

Desktop (KDE Plasma 6), Lite (Xfce, Salix/SLAX style), Server (no desktop) and Netinstall (minimal with `slapt-get`).
