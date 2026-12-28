# Clover GNU/Linux

**English** | [Português](README.md)

Clover is a system for people who want to use their computer every day without fighting the system. The base is **stable Devuan Excalibur** (Debian 13 without `systemd`), with **KDE Plasma 6** on Desktop and **SysVinit** on every edition, keeping `apt`, Devuan repositories and Debian tools working as expected.

## Editions

- **Clover GNU/Linux (Desktop)** and **Clover Summit (LTS)**: flagship editions with KDE Plasma 6.
- **Clover Lite Trinity** and **Clover Summit Lite Trinity**: Trinity Desktop (TDE R14.1.x), TDM, Picom, Conky, without KDE Plasma or SDDM.
- **Clover Lite OpenBox** and **Clover Summit Lite OpenBox**: pure OpenBox with LightDM, Polybar, Rofi, Dunst, Picom and Conky.
- **Clover Server**: server edition without a graphical environment.

See [Clover For Everyone](docs/en/clover-for-everyone.md), [Clover Server](docs/en/servidor.md), [Clover Summit](docs/en/lts.md) and [ISO build](docs/en/build.md).

## What matters in daily use

- **Base and init under your control:** Devuan Excalibur without systemd, SysVinit default, optional runit with `clover-init set runit`, LTS kernel on Summit, opt-in backports (priority 100), zram with lz4 at 75% of RAM, `zswap.enabled=0 nowatchdog`, AppArmor and hardened UFW firewall.
- **Ready KDE Plasma 6 on X11:** Dolphin, Konsole, Kate, Spectacle, Gwenview, Okular, Ark, KCalc, printing and scanning, Bluetooth, SMART, Thunderbolt, firewall, cron, tablet, display colour and network settings, without PIM, snap or telemetry.
- **Clover Fluent theme by default:** Desktop and Summit use **Clover Fluent** (Fluent KDE, Kvantum, Aurorae, Fluent icons and GTK 3/4 recoloured with the Clover Breath teal `#35bfa4`), with the **Coast of Emerald** wallpaper in Plasma. **Clover Light/Dark** (Clover Breath base) and **Breeze/Breeze Dark** stay available through `clover-look` and Clover Themes, which also brings the BigLinux layouts. GRUB 2, SDDM and Plasma use Coast of Emerald as default wallpaper. `clover-look` switches Clover Fluent/Fluent Dark (default), Clover Light/Dark and Breeze/Breeze Dark live across Plasma, Trinity, OpenBox, GTK 2/3/4 and login screens.
- **Yogurt package manager:** APT, Flatpak, Homebrew and AM in one GTK 3 window and CLI, with profiles for student, office, developer, musician, gamer and infrastructure (`clover-profile`).
- **Sucuri with transparency:** diagnostics, services, recovery, updates, drivers, kernel, zram, TRIM, power and cleanup. Every action shows the command before running and logs to `/var/log/clover/`. Medictwo explains problems; Firewatch brings GParted, TestDisk, ddrescue and Timeshift.
- **Snapshot, backup and migration:** `clover-snapshot` builds a bootable BIOS/UEFI live ISO of the current system; `clover-backup` saves your home; `clover-migrate` updates without reinstalling or deleting files.
- **Hardware, laptops and MacBooks:** `clover-hardware` detects CPU, GPU, Wi-Fi and Bluetooth and installs drivers/firmware; `clover-power` and `clover-thermal` handle power profiles, fans and Wi-Fi on battery; `clover-liquorix` optionally installs the Liquorix kernel.
- **Offline work and documents:** Sucuri installs LibreOffice, Word-compatible fonts, HomeBank, KeePassXC, PDF Arranger, OCR, scanner and Poppler. Firefox ESR includes the *Work & Study* bookmarks folder. ONLYOFFICE and Zoom are optional from Flathub.
- **Development and multimedia via APT:** `clover-devel`, `clover-multimedia`, `clover-design`, `clover-gaming`, `clover-vscode` and `clover-vscodium` from the signed Clover repository.
- **Init and services:** `clover-services` shows real status, reloads services and repairs permissions and `rc*.d` links for runlevels 2 to 5.
- **Recovery and safety:** `clover-doctor` read-only checks, `clover-apt-guard`, `clover-safety`, `clover-rescue`, `clover-conky`/Clonky, `clover-sound` and `clover-themes` (layouts change only the panel and never overwrite user settings).
- **Server and enterprise:** `clover-server` CLI for services, SSH, firewall, users, Samba, homelab apps and enterprise hardening, always with SysVinit.
- **Visible command before every change** and logs in `/var/log/clover/`.

## Team and credits

- **floatingskies:** founder and lead developer
- **Gugamineyt13:** co-founder and tester
- **Narayanls:** tester
- **Casual Knowledge Group (Fluxer):** main promoter, community at https://fluxer.gg/EFkj5lJ9

See [Team and credits](docs/en/creditos.md).

**Current version:** `27.01.3~alfa` for Desktop and Lite (tag `27.01.3-alfa`; script `clover-upgrade-27.01`; version scheme `YY.MM.x`: year/month + hotpatch, no codename). **Summit LTS** stays on the 26.12 series with hotpatch **`26.12.33`** (tag `v26.12.33`), supported until 27.06. Next final version: `27.01.0`; next LTS: `27.06.0`. Project: `https://github.com/clover-devel/clover` · site (separate repository): `https://clover-devel.github.io/site/` (`https://github.com/clover-devel/site`) · signed APT repository: `https://clover-devel.github.io/clover/debian` (component `main` = Summit LTS `26.12.33`; component `alfa` = Desktop/Lite `27.01.3~alfa`, branch `alfa-27.01`, enabled by `clover-upgrade-27.01`).

## Documentation

- [English documentation](docs/en/README.md)
- [Documentação em português](docs/README.md)
- [Contributing guide](docs/en/contributing.md)

## Download and write to USB

| File | Description |
|---|---|
| `clover-amd64.iso` | Desktop: hybrid BIOS/UEFI live and installer ISO, SysVinit (optional runit) |
| `clover-summit-amd64.iso` | Clover Summit: Desktop with LTS kernel and conservative updates |
| `clover-lite-trinity-amd64.iso` | Clover Lite Trinity: TDE with TDM, Picom and Conky |
| `clover-summit-lite-trinity-amd64.iso` | Clover Summit Lite Trinity: TDE with LTS kernel and LibreOffice Fresh |
| `clover-lite-openbox-amd64.iso` | Clover Lite OpenBox: OpenBox with LightDM, Polybar, Rofi and Conky |
| `clover-summit-lite-openbox-amd64.iso` | Clover Summit Lite OpenBox: OpenBox + Polybar with LTS kernel and LibreOffice Fresh |
| `clover-server-amd64.iso` | Clover Server: no graphical environment, SSH, sysadmin/homelab/enterprise helpers |

```bash
sudo dd if=clover-amd64.iso of=/dev/sdX bs=4M status=progress oflag=sync
```
