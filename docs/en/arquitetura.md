# Architecture and packages

[Português](../arquitetura.md) | **English**

## Repository layout

```text
.
├── .github/workflows/        # ISO builds, APT repository, verification and releases
├── org-profile/              # clover-devel organization profile source
├── site/                     # official website source (published to clover-devel/site)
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
├── repo/                     # public archive keyring and clover.list
├── scripts/                  # ISO build, package helpers, verification and repository tools
├── upstream/                 # upstream rebuild list and patches (+cloverN)
├── docs/                     # Portuguese docs; docs/en/ has English translations
├── VERSION                   # CLOVER_VERSION, CLOVER_SERIES, CLOVER_NEXT_VERSION
└── Makefile                  # build, verify, repo, release checks
```

## Local `.deb` packages

- `clover-base-config`: Clover identity (`os-release`, `lsb-release`, issue, motd), sysctl tuning, SysVinit zram service, SDDM live autologin, skeleton files, wallpapers, icons, store catalog and sysctl/security defaults.
- `clover-desktop-release`, `clover-summit-release`, `clover-server-release` (and Lite variants): edition identity packages; they conflict with each other and reapply identity on update.
- `clover-edition`: edition detection and helpers shared by editions.
- `clover-server`: server helpers and `clover-server` CLI (services, SSH, firewall, users, Samba, homelab, enterprise).
- `clover-magic`: Sucuri (`central-clover`), `clover-doctor`, `clover-services`, `clover-help`, `clover-welcome`, `clover-install`, `clover-update`, `clover-migrate`, `clover-look`, `clover-init`, `clover-rescue`, `clover-snapshot`, `clover-backup`, `clover-hardware`, `clover-power`, `clover-thermal`, `clover-liquorix`, `clover-conky`, `clover-themes` integration, `clover-wallpaper-sync`, `clover-typography-sync`, `clover-desktop-sync`, `clover-apparmor`, `clover-firewall`, `clover-profile`, `clover-dev`, `clover-enterprise`, `clover-upgrade-27.01` and helper wrappers.
- `clover-calamares`: Clover branding, Calamares configuration, installer removal after install, post-install script and edition-aware cleanup.
- `clover-ui`: shared Python GTK 3 widgets, Clover palette, icons and adaptive sizing for Clover tools.
- `yogurt`: package manager unifying APT, Flatpak, Homebrew and AM (CLI and GTK 3 GUI).
- `clover-sound`: PipeWire equalizer and audio session helpers without systemd units.
- `clover-themes`: theme, panel layout and wallpaper center (layouts change only the panel; no automatic changes).
- `clover-conky`, `clover-snapshot`, `clover-liquorix`, `clover-power`, `clover-thermal`, `clover-apt-guard`, `clover-repo`, `clover-archive-keyring`: supporting tools and packages.
- Metapackages: `clover-desktop`, `clover-extras`, `clover-gaming`, `clover-devel`, `clover-design`, `clover-multimedia`, `clover-rescue`, `clover-vscode`, `clover-vscodium`, `clover-trinity`, `clover-openbox`.
- Release packages: Desktop/Summit/Lite variants and `clover-dotfiles`, `clover-edition`, `clover-base-config`.

## Why there is no `overlay/` copied on top

All Clover changes are `.deb` packages tracked by dpkg. Files owned by base packages use `dpkg-divert` where necessary (`/etc/os-release`, Wayland sessions, default Plasma wallpaper). This keeps `apt`, `dpkg --audit` and updates consistent.

## Rules with the Debian/Devuan base

- Official Devuan Excalibur repositories, updates, security and `non-free-firmware`; Clover repository signed with its own key.
- Backports at priority 100, only installed with explicit `-t excalibur-backports` or Sucuri actions.
- No `testing`/`sid`, no snap, no systemd, no unsigned source, no `curl | sh`.
- Existing package configuration and user preferences are respected; migrations only replace known old defaults and never overwrite user choices.

## Image cleanup

The ISO build removes APT lists, docs, man pages, extra locales, `/tmp`, `/var/tmp`, logs, `machine-id` and `resolv.conf`; message locales are only `pt_BR`, `pt`, `en`, `en_US` and `C`.

## Generated files

| File | Where | Content |
|---|---|---|
| `clover-amd64.iso` | `dist/` | Hybrid BIOS+UEFI ISO with SysVinit (optional runit through `clover-init`) |
| `SHA256SUMS` | `dist/` | ISO, `packages.manifest` and `backports.policy` |
| `packages.manifest` | `dist/` and `/.disk/packages.manifest` in the ISO | Installed packages, versions and architecture |
| `backports.policy` | `dist/` and `/.disk/backports.policy` in the ISO | Sources, pinning 100 and rules |
| APT repository | `gh-pages` branch of `clover-devel/clover` | `debian/dists/excalibur`, `debian/pool/main`, `debian/pool/alfa`, key, `clover.list`, `apt.html`, short `index.html` |
| Official site | separate `clover-devel/site` repository (Pages) | `https://clover-devel.github.io/site/` (`index.html` + `assets/`) |

## Visual identity

- Main brand: `clover-logo` icon (pixmaps and hicolor 256/512) and `distributor-logo.png`.
- Tux with clover: hicolor `clover-tux` icon (welcome). Calamares uses `clover-wordmark.png`.
- Signature: `clover-wordmark.png`.
- Default wallpaper: depends on version and edition. On 26.12 (Cioccolato) the default is **Coast of Emerald** (`clover-coast-of-emerald.jpg`); on 27.01 (Stracciatella) the default becomes **Candyland** (`clover-candyland.jpg`), and on the **Summit** edition the default is **Summit** (`clover-summit.jpg`). `clover-base-config` sets the SDDM Breeze background, GRUB background, KDE splash and Plasma default wallpaper (`org.kde.breeze.desktop/contents/defaults` via `dpkg-divert`). `clover-desktop-sync` migrates the old default to the version/edition default without touching custom choices; `clover-migrate` syncs SDDM after migration.
- Clover wallpapers: 47 JPG/JPEG files in `/usr/share/backgrounds/clover/` and 47 packages in `/usr/share/wallpapers/Clover*`, with credit in filename and `metadata.json`; CloverBreath themes use `defaultWallpaperTheme=Clover-coast-of-emerald`. Trinity default is `clover-wave` in `/usr/share/backgrounds/clover-breath/` and `/opt/trinity/share/wallpapers/clover-wave.jpg`, also shown by TDM; Foxy is included in the selector and menu. OpenBox `feh` uses the chosen wallpaper (default Coast of Emerald) and LightDM uses Coast of Emerald. Breath wallpapers (Bamboo, Bamboo at Night, North, Foreland) are in `/usr/share/backgrounds/breath/` and `/usr/share/wallpapers/`, with credits in `BREATH-NOTICE`.
- Protections: `clover-apt-guard` installs the APT hook (`/etc/apt/apt.conf.d/99clover-guard` + `/usr/lib/clover/apt-guard`), `/usr/local/bin/rm` wrapper, `clover-safety` and `/etc/profile.d/clover-safety.sh`. `clover-enterprise` (in `clover-magic`) provides panel, audit and office/server/homelab profiles over `clover-server`, `clover-profile` and APT, always with SysVinit.
- SVGs: `clover-logo.svg` and `distributor-logo.svg` embed `clover-logo.png`; `clover-tux.svg` embeds `clover-tux.png`. `*-symbolic.svg` files are dynamic (`currentColor`).
