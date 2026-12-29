# Slover GNU/Linux

**English** | [Português](README.md)

Slover is a fork of [Clover GNU/Linux](https://github.com/clover-devel/clover) based on **Slackware Current**. It keeps the UNIX style of Slackware: SysVinit, scripts in `/etc/rc.d/`, plain-text configuration and `.txz` packages managed by `pkgtools`. On top, it brings Clover's ease of use and modern package management with **slapt-get** and **slackpkg**.

- Repository: https://github.com/float-labs-devel/slover
- Slackware/slapt-get repository (GitHub Pages): https://float-labs-devel.github.io/slover/slackware64/

## Editions

| Edition | ISO | Profile |
|---|---|---|
| **Desktop** | `slover-amd64.iso` | KDE Plasma 6 on Slackware Current |
| **Lite** | `slover-lite-amd64.iso` | Light Xfce, Salix/SLAX style |
| **Server** | `slover-server-amd64.iso` | No graphical environment |
| **Netinstall** | `slover-netinstall-amd64.iso` | Minimal image with `slapt-get` |

All editions use SysVinit and `/etc/rc.d/`. There is no systemd. Desktop and Lite include the **Slover installer** installer adapted to Slackware (partitioning, `installpkg` on the target, `mkinitrd`/`dracut`, GRUB BIOS/UEFI and installer self-removal after install).

## Package management

- **slapt-get** ships in the ISO with `/etc/slapt-get/slapt-getrc` pointing to Slackware Current and the Slover repository.
- **slackpkg** is also available and configured in `/etc/slackpkg/mirrors`.
- The Slover repository is indexed in Slackware format: `PACKAGES.TXT`, `PACKAGES.TXT.gz`, `MANIFEST.bz2`, `FILELIST.TXT`, `CHECKSUMS.md5` and optional GPG signature `CHECKSUMS.md5.asc`.
- **PACKAGE REQUIRED**: `build-repo.sh` writes dependency metadata to `PACKAGES.TXT` from `install/slack-required` and `config/package-requires`, so `slapt-get` resolves dependencies.
- **slapt-src** and **sbopkg** ship in the repository and ISO to build SlackBuilds.org packages (`.txz`).
- **yogurt** (CLI and GTK 3) uses `slapt-get` and `pkgtools` (`/var/log/packages`) as its native backend.

```bash
sudo slapt-get --update
sudo slapt-get --upgrade
sudo slapt-get --install firefox
sudo slapt-get --install slapt-src   # SlackBuilds.org via slapt-src
sudo slapt-get --install sbopkg      # SlackBuilds.org via sbopkg
sudo slapt-src --update && sudo slapt-src --install firefox
```

## Slover installer installer (Slackware)

The live ISO starts Slover installer from the **Install Slover** shortcut (`/usr/bin/slover-install`). The `slover-slover-install` package ships the configuration and Slackware scripts:

- partitioning with `partition` (KPMcore) and erase-disk option;
- `unpackfs` unpacks `/live/rootfs.squashfs` to the target (`/target`);
- `installpkg -root /target` installs the Slover `.txz` packages shipped on the ISO in `/slover/pkgs`;
- Slackware `mkinitrd` (fallback `dracut`) creates the initrd and GRUB is installed for UEFI or BIOS;
- post-install removes Slover installer and the old `slover-install` from the installed system.

## `slover` utility (POSIX sh) and `/etc/slover/`

`/usr/bin/slover` is one small POSIX shell tool with clean output, standard exit codes, stdin support and plain-text configuration:

```bash
slover install firefox          # alias: slover get
printf 'nano\nhtop\n' | slover install
slover remove firefox
slover update && slover upgrade
slover search browser
slover info firefox
slover list | grep nano
slover service list
slover service enable NetworkManager   # chmod +x /etc/rc.d/rc.NetworkManager
slover service restart NetworkManager
slover conf                     # prints /etc/slover/slover.conf
```

The central configuration is `/etc/slover/slover.conf` (`KEY=value`): edition, desktop environment, language, keymap, `slapt-get` path, `/etc/rc.d` directory, accent colour `#35bfa4` and automatic updates. The graphical interface is only an optional layer over the same text files.

Offline documentation:

```bash
man slover
man slover.conf
```

## Services (SysVinit/BSD)

Services live in `/etc/rc.d/rc.NAME`. To enable one at boot, give it execute permission:

```bash
slover service enable NetworkManager
# same as: chmod +x /etc/rc.d/rc.NetworkManager
```

`slover-services` is also adapted to Slackware `/etc/rc.d`.

## Documentation

Portuguese and English guides in [`docs/README.md`](docs/README.md): purpose, editions, ISO build, CI/CD, architecture, slapt-get repository, server and troubleshooting. Site: https://float-labs-devel.github.io/site/.

## Adapted Clover apps

- `slover-update`: uses `slapt-get --update`, `--upgrade` and `--clean`.
- `yogurt` and `yogurt-gui`: native `slapt-get` + `/var/log/packages` backend; builds Slackware `.txz` packages.
- `slover-doctor`, `slover-magic`, `central-slover` (Sucuri): commands adapted to `slapt-get` and `/etc/rc.d` services.
- Slover branding across packages and files (`slover-*`, teal `#35bfa4` theme, `os-release` with `ID=slover`, `ID_LIKE=slackware`, `INIT=sysvinit`).

## Build and CI

- `.github/workflows/build-iso.yml`: validates the tree, downloads Slackware Current, builds the rootfs with `pkgtools`, installs Slover packages and `slapt-get`, builds `rootfs.squashfs`, busybox `initrd.img` and a hybrid BIOS/UEFI ISO with `grub-mkrescue` (volume `SLOVER`), runs QEMU smoke tests and publishes releases on `v*` tags.
- `.github/workflows/build-repo.yml`: builds the Slackware/slapt-get repository from `packaging/` (`.txz`), includes the `slapt-get` package, signs `CHECKSUMS.md5` when secret `SLOVER_GPG_PRIVATE_KEY` is set and publishes to `gh-pages`.

Local build:

```bash
make verify
make repo
make build
make build-lite
make build-server
make build-netinstall
```

## Credits

- Fork maintained by **Float Labs** (`float-labs-devel`).
- Original base: **Clover GNU/Linux**.
- Package base: **Slackware Current**, by Patrick Volkerding and the community.

**Current version:** `26.12.36`.
