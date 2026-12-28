# Architecture and packages

[Português](../arquitetura.md) | **English**

## Repository layout

```text
.
├── .github/workflows/        # ISO builds, APT repository, verification and releases
├── org-profile/              # floatix-devel organization profile source
├── site/                     # official website source (published to floatix-devel/site)
├── config/
│   ├── editions/             # desktop, summit, server, trinity, summit-trinity, openbox, summit-openbox
│   ├── packages.list         # lean Desktop/Summit package list (no systemd, snap or PIM)
│   ├── packages-trinity.list # Lite Trinity / Summit Lite Trinity
│   ├── packages-openbox.list # Lite OpenBox / Summit Lite OpenBox
│   ├── packages-server.list  # Server (no desktop, SSH, firewall, Calamares)
│   ├── sources.list          # Devuan Excalibur + updates + security + non-free-firmware
│   ├── excalibur-backports.list
│   ├── apt-preferences       # backports pin 100
│   └── devuan-archive-keyring.gpg
├── packaging/                # local .deb sources (one directory per package)
├── repo/                     # public archive keyring and floatix.list
├── scripts/                  # ISO build, package helpers, verification and repository tools
├── upstream/                 # upstream rebuild list and patches (+floatixN)
├── docs/                     # Portuguese docs; docs/en/ has English translations
├── VERSION                   # CLOVER_VERSION, CLOVER_SERIES, CLOVER_NEXT_VERSION
└── Makefile                  # build, verify, repo, release checks
```

## Local `.deb` packages

- `floatix-base-config`: Floatix identity (`os-release`, `lsb-release`, issue, motd), sysctl tuning, SysVinit zram service, SDDM live autologin, skeleton files, wallpapers, icons, store catalog and sysctl/security defaults.
- `floatix-desktop-release`, `floatix-summit-release`, `floatix-server-release` (and Lite variants): edition identity packages; they conflict with each other and reapply identity on update.
- `floatix-edition`: edition detection and helpers shared by editions.
- `floatix-server`: server helpers and `floatix-server` CLI (services, SSH, firewall, users, Samba, homelab, enterprise).
- `floatix-magic`: Sucuri (`central-floatix`), `floatix-doctor`, `floatix-services`, `floatix-help`, `floatix-welcome`, `floatix-install`, `floatix-update`, `floatix-migrate`, `floatix-look`, `floatix-init`, `floatix-rescue`, `floatix-snapshot`, `floatix-backup`, `floatix-hardware`, `floatix-power`, `floatix-thermal`, `floatix-liquorix`, `floatix-conky`, `floatix-themes` integration, `floatix-wallpaper-sync`, `floatix-typography-sync`, `floatix-desktop-sync`, `floatix-apparmor`, `floatix-firewall`, `floatix-profile`, `floatix-dev`, `floatix-enterprise`, `floatix-upgrade-27.01` and helper wrappers.
- `floatix-calamares`: Floatix branding, Calamares configuration, installer removal after install, post-install script and edition-aware cleanup.
- `floatix-ui`: shared Python GTK 3 widgets, Floatix palette, icons and adaptive sizing for Floatix tools.
- `yogurt`: package manager unifying APT, Flatpak, Homebrew and AM (CLI and GTK 3 GUI).
- `floatix-sound`: PipeWire equalizer and audio session helpers without systemd units.
- `floatix-themes`: theme, panel layout and wallpaper center (layouts change only the panel; no automatic changes).
- `floatix-conky`, `floatix-snapshot`, `floatix-liquorix`, `floatix-power`, `floatix-thermal`, `floatix-apt-guard`, `floatix-repo`, `floatix-archive-keyring`: supporting tools and packages.
- Metapackages: `floatix-desktop`, `floatix-extras`, `floatix-gaming`, `floatix-devel`, `floatix-design`, `floatix-multimedia`, `floatix-rescue`, `floatix-vscode`, `floatix-vscodium`, `floatix-trinity`, `floatix-openbox`.
- Release packages: Desktop/Summit/Lite variants and `floatix-dotfiles`, `floatix-edition`, `floatix-base-config`.

## Why there is no `overlay/` copied on top

All Floatix changes are `.deb` packages tracked by dpkg. Files owned by base packages use `dpkg-divert` where necessary (`/etc/os-release`, Wayland sessions, default Plasma wallpaper). This keeps `apt`, `dpkg --audit` and updates consistent.

## Rules with the Debian/Devuan base

- Official Devuan Excalibur repositories, updates, security and `non-free-firmware`; Floatix repository signed with its own key.
- Backports at priority 100, only installed with explicit `-t excalibur-backports` or Sucuri actions.
- No `testing`/`sid`, no snap, no systemd, no unsigned source, no `curl | sh`.
- Existing package configuration and user preferences are respected; migrations only replace known old defaults and never overwrite user choices.

## Image cleanup

The ISO build removes APT lists, docs, man pages, extra locales, `/tmp`, `/var/tmp`, logs, `machine-id` and `resolv.conf`; message locales are only `pt_BR`, `pt`, `en`, `en_US` and `C`.

## Generated files

| File | Where | Content |
|---|---|---|
| `floatix-amd64.iso` | `dist/` | Hybrid BIOS+UEFI ISO with SysVinit (optional runit through `floatix-init`) |
| `SHA256SUMS` | `dist/` | ISO, `packages.manifest` and `backports.policy` |
| `packages.manifest` | `dist/` and `/.disk/packages.manifest` in the ISO | Installed packages, versions and architecture |
| `backports.policy` | `dist/` and `/.disk/backports.policy` in the ISO | Sources, pinning 100 and rules |
| APT repository | `gh-pages` branch of `floatix-devel/floatix` | `debian/dists/excalibur`, `debian/pool/main`, `debian/pool/alfa`, key, `floatix.list`, `apt.html`, short `index.html` |
| Official site | separate `floatix-devel/site` repository (Pages) | `https://floatix-devel.github.io/site/` (`index.html` + `assets/`) |

## Visual identity

- Main brand: `floatix-logo` icon (pixmaps and hicolor 256/512) and `distributor-logo.png`.
- Tux with floatix: hicolor `floatix-tux` icon (welcome). Calamares uses `floatix-wordmark.png`.
- Signature: `floatix-wordmark.png`.
- Default wallpaper: **Coast of Emerald**, in `/usr/share/backgrounds/floatix/floatix-coast-of-emerald.jpg` and KDE package `/usr/share/wallpapers/Floatix-coast-of-emerald`. `floatix-base-config` sets SDDM Breeze background, GRUB background, KDE splash and Plasma default wallpaper (`org.kde.breeze.desktop/contents/defaults` via `dpkg-divert`). `floatix-desktop-sync` migrates the old default (Bamboo and Emerald Coast) to Coast of Emerald without touching custom choices; `floatix-migrate` syncs SDDM after migration.
- Floatix wallpapers: 47 JPG/JPEG files in `/usr/share/backgrounds/floatix/` and 47 packages in `/usr/share/wallpapers/Floatix*`, with credit in filename and `metadata.json`; FloatixBreath themes use `defaultWallpaperTheme=Floatix-coast-of-emerald`. Trinity default is `floatix-wave` in `/usr/share/backgrounds/floatix-breath/` and `/opt/trinity/share/wallpapers/floatix-wave.jpg`, also shown by TDM; Foxy is included in the selector and menu. OpenBox `feh` uses the chosen wallpaper (default Coast of Emerald) and LightDM uses Coast of Emerald. Breath wallpapers (Bamboo, Bamboo at Night, North, Foreland) are in `/usr/share/backgrounds/breath/` and `/usr/share/wallpapers/`, with credits in `BREATH-NOTICE`.
- Protections: `floatix-apt-guard` installs the APT hook (`/etc/apt/apt.conf.d/99floatix-guard` + `/usr/lib/floatix/apt-guard`), `/usr/local/bin/rm` wrapper, `floatix-safety` and `/etc/profile.d/floatix-safety.sh`. `floatix-enterprise` (in `floatix-magic`) provides panel, audit and office/server/homelab profiles over `floatix-server`, `floatix-profile` and APT, always with SysVinit.
- SVGs: `floatix-logo.svg` and `distributor-logo.svg` embed `floatix-logo.png`; `floatix-tux.svg` embeds `floatix-tux.png`. `*-symbolic.svg` files are dynamic (`currentColor`).
