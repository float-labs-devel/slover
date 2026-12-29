# Architecture and packages

[Português](../arquitetura.md) | **English**

## Repository layout

```text
.
├── .github/workflows/        # ISO builds, APT repository, verification and releases
├── org-profile/              # float-labs-devel organization profile source
├── site/                     # official website source (published to float-labs-devel/site)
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
├── repo/                     # public archive keyring and slover.list
├── scripts/                  # ISO build, package helpers, verification and repository tools
├── upstream/                 # upstream rebuild list and patches (+sloverN)
├── docs/                     # Portuguese docs; docs/en/ has English translations
├── VERSION                   # SLOVER_VERSION, SLOVER_SERIES, SLOVER_NEXT_VERSION
└── Makefile                  # build, verify, repo, release checks
```

## Local `.deb` packages

- `slover-base-config`: Slover identity (`os-release`, `lsb-release`, issue, motd), sysctl tuning, SysVinit zram service, SDDM live autologin, skeleton files, wallpapers, icons, store catalog and sysctl/security defaults.
- `slover-desktop-release`, `slover-summit-release`, `slover-server-release` (and Lite variants): edition identity packages; they conflict with each other and reapply identity on update.
- `slover-edition`: edition detection and helpers shared by editions.
- `slover-server`: server helpers and `slover-server` CLI (services, SSH, firewall, users, Samba, homelab, enterprise).
- `slover-magic`: Sucuri (`central-slover`), `slover-doctor`, `slover-services`, `slover-help`, `slover-welcome`, `slover-install`, `slover-update`, `slover-migrate`, `slover-look`, `slover-init`, `slover-rescue`, `slover-snapshot`, `slover-backup`, `slover-hardware`, `slover-power`, `slover-thermal`, `slover-liquorix`, `slover-conky`, `slover-themes` integration, `slover-wallpaper-sync`, `slover-typography-sync`, `slover-desktop-sync`, `slover-apparmor`, `slover-firewall`, `slover-profile`, `slover-dev`, `slover-enterprise`, `slover-upgrade-27.01` and helper wrappers.
- `slover-calamares`: Slover branding, Calamares configuration, installer removal after install, post-install script and edition-aware cleanup.
- `slover-ui`: shared Python GTK 3 widgets, Slover palette, icons and adaptive sizing for Slover tools.
- `yogurt`: package manager unifying APT, Flatpak, Homebrew and AM (CLI and GTK 3 GUI).
- `slover-sound`: PipeWire equalizer and audio session helpers without systemd units.
- `slover-themes`: theme, panel layout and wallpaper center (layouts change only the panel; no automatic changes).
- `slover-conky`, `slover-snapshot`, `slover-liquorix`, `slover-power`, `slover-thermal`, `slover-apt-guard`, `slover-repo`, `slover-archive-keyring`: supporting tools and packages.
- Metapackages: `slover-desktop`, `slover-extras`, `slover-gaming`, `float-labs-devel`, `slover-design`, `slover-multimedia`, `slover-rescue`, `slover-vscode`, `slover-vscodium`, `slover-trinity`, `slover-openbox`.
- Release packages: Desktop/Summit/Lite variants and `slover-dotfiles`, `slover-edition`, `slover-base-config`.

## Why there is no `overlay/` copied on top

All Slover changes are `.deb` packages tracked by dpkg. Files owned by base packages use `dpkg-divert` where necessary (`/etc/os-release`, Wayland sessions, default Plasma wallpaper). This keeps `apt`, `dpkg --audit` and updates consistent.

## Rules with the Debian/Devuan base

- Official Devuan Excalibur repositories, updates, security and `non-free-firmware`; Slover repository signed with its own key.
- Backports at priority 100, only installed with explicit `-t excalibur-backports` or Sucuri actions.
- No `testing`/`sid`, no snap, no systemd, no unsigned source, no `curl | sh`.
- Existing package configuration and user preferences are respected; migrations only replace known old defaults and never overwrite user choices.

## Image cleanup

The ISO build removes APT lists, docs, man pages, extra locales, `/tmp`, `/var/tmp`, logs, `machine-id` and `resolv.conf`; message locales are only `pt_BR`, `pt`, `en`, `en_US` and `C`.

## Generated files

| File | Where | Content |
|---|---|---|
| `slover-amd64.iso` | `dist/` | Hybrid BIOS+UEFI ISO with SysVinit (optional runit through `slover-init`) |
| `SHA256SUMS` | `dist/` | ISO, `packages.manifest` and `backports.policy` |
| `packages.manifest` | `dist/` and `/.disk/packages.manifest` in the ISO | Installed packages, versions and architecture |
| `backports.policy` | `dist/` and `/.disk/backports.policy` in the ISO | Sources, pinning 100 and rules |
| APT repository | `gh-pages` branch of `float-labs-devel/slover` | `debian/dists/excalibur`, `debian/pool/main`, `debian/pool/alfa`, key, `slover.list`, `apt.html`, short `index.html` |
| Official site | separate `float-labs-devel/site` repository (Pages) | `https://float-labs-devel.github.io/site/` (`index.html` + `assets/`) |

## Visual identity

- Main brand: `slover-logo` icon (pixmaps and hicolor 256/512) and `distributor-logo.png`.
- Tux with slover: hicolor `slover-tux` icon (welcome). Calamares uses `slover-wordmark.png`.
- Signature: `slover-wordmark.png`.
- Default wallpaper: **Coast of Emerald**, in `/usr/share/backgrounds/slover/slover-coast-of-emerald.jpg` and KDE package `/usr/share/wallpapers/Slover-coast-of-emerald`. `slover-base-config` sets SDDM Breeze background, GRUB background, KDE splash and Plasma default wallpaper (`org.kde.breeze.desktop/contents/defaults` via `dpkg-divert`). `slover-desktop-sync` migrates the old default (Bamboo and Emerald Coast) to Coast of Emerald without touching custom choices; `slover-migrate` syncs SDDM after migration.
- Slover wallpapers: 47 JPG/JPEG files in `/usr/share/backgrounds/slover/` and 47 packages in `/usr/share/wallpapers/Slover*`, with credit in filename and `metadata.json`; SloverBreath themes use `defaultWallpaperTheme=Slover-coast-of-emerald`. Trinity default is `slover-wave` in `/usr/share/backgrounds/slover-breath/` and `/opt/trinity/share/wallpapers/slover-wave.jpg`, also shown by TDM; Foxy is included in the selector and menu. OpenBox `feh` uses the chosen wallpaper (default Coast of Emerald) and LightDM uses Coast of Emerald. Breath wallpapers (Bamboo, Bamboo at Night, North, Foreland) are in `/usr/share/backgrounds/breath/` and `/usr/share/wallpapers/`, with credits in `BREATH-NOTICE`.
- Protections: `slover-apt-guard` installs the APT hook (`/etc/apt/apt.conf.d/99slover-guard` + `/usr/lib/slover/apt-guard`), `/usr/local/bin/rm` wrapper, `slover-safety` and `/etc/profile.d/slover-safety.sh`. `slover-enterprise` (in `slover-magic`) provides panel, audit and office/server/homelab profiles over `slover-server`, `slover-profile` and APT, always with SysVinit.
- SVGs: `slover-logo.svg` and `distributor-logo.svg` embed `slover-logo.png`; `slover-tux.svg` embeds `slover-tux.png`. `*-symbolic.svg` files are dynamic (`currentColor`).
