# Floatix GNU/Linux

**English** | [Português](README.md)

Floatix is a system for people who want to use their computer every day without fighting the system. The base is **stable Devuan Excalibur** (Debian 13 without `systemd`), with **KDE Plasma 6** on Desktop and **SysVinit** on every edition, keeping `apt`, Devuan repositories and Debian tools working as expected.

## Editions

- **Floatix GNU/Linux (Desktop)** and **Floatix Summit (LTS)**: flagship editions with KDE Plasma 6.
- **Floatix Lite Trinity** and **Floatix Summit Lite Trinity**: Trinity Desktop (TDE R14.1.x), TDM, Picom, Conky, without KDE Plasma or SDDM.
- **Floatix Lite OpenBox** and **Floatix Summit Lite OpenBox**: pure OpenBox with LightDM, Polybar, Rofi, Dunst, Picom and Conky.
- **Floatix Server**: server edition without a graphical environment.

See [Floatix For Everyone](docs/en/floatix-for-everyone.md), [Floatix Server](docs/en/servidor.md), [Floatix Summit](docs/en/lts.md) and [ISO build](docs/en/build.md).

## What matters in daily use

- **Base and init under your control:** Devuan Excalibur without systemd, SysVinit default, optional runit with `floatix-init set runit`, LTS kernel on Summit, opt-in backports (priority 100), zram with lz4 at 75% of RAM, `zswap.enabled=0 nowatchdog`, AppArmor and hardened UFW firewall.
- **Ready KDE Plasma 6 on X11:** Dolphin, Konsole, Kate, Spectacle, Gwenview, Okular, Ark, KCalc, printing and scanning, Bluetooth, SMART, Thunderbolt, firewall, cron, tablet, display colour and network settings, without PIM, snap or telemetry.
- **Floatix Fluent theme by default:** Desktop and Summit use **Floatix Fluent** (Fluent KDE, Kvantum, Aurorae, Fluent icons and GTK 3/4 recoloured with the Floatix Breath teal `#35bfa4`), with the **Coast of Emerald** wallpaper in Plasma. **Floatix Light/Dark** (Floatix Breath base) and **Breeze/Breeze Dark** stay available through `floatix-look` and Floatix Themes, which also brings the BigLinux layouts. GRUB 2, SDDM and Plasma use Coast of Emerald as default wallpaper. `floatix-look` switches Floatix Fluent/Fluent Dark (default), Floatix Light/Dark and Breeze/Breeze Dark live across Plasma, Trinity, OpenBox, GTK 2/3/4 and login screens.
- **Yogurt package manager:** APT, Flatpak, Homebrew and AM in one GTK 3 window and CLI, with profiles for student, office, developer, musician, gamer and infrastructure (`floatix-profile`).
- **Sucuri with transparency:** diagnostics, services, recovery, updates, drivers, kernel, zram, TRIM, power and cleanup. Every action shows the command before running and logs to `/var/log/floatix/`. Medictwo explains problems; Firewatch brings GParted, TestDisk, ddrescue and Timeshift.
- **Snapshot, backup and migration:** `floatix-snapshot` builds a bootable BIOS/UEFI live ISO of the current system; `floatix-backup` saves your home; `floatix-migrate` updates without reinstalling or deleting files.
- **Hardware, laptops and MacBooks:** `floatix-hardware` detects CPU, GPU, Wi-Fi and Bluetooth and installs drivers/firmware; `floatix-power` and `floatix-thermal` handle power profiles, fans and Wi-Fi on battery; `floatix-liquorix` optionally installs the Liquorix kernel.
- **Offline work and documents:** Sucuri installs LibreOffice, Word-compatible fonts, HomeBank, KeePassXC, PDF Arranger, OCR, scanner and Poppler. Firefox ESR includes the *Work & Study* bookmarks folder. ONLYOFFICE and Zoom are optional from Flathub.
- **Development and multimedia via APT:** `floatix-devel`, `floatix-multimedia`, `floatix-design`, `floatix-gaming`, `floatix-vscode` and `floatix-vscodium` from the signed Floatix repository.
- **Init and services:** `floatix-services` shows real status, reloads services and repairs permissions and `rc*.d` links for runlevels 2 to 5.
- **Recovery and safety:** `floatix-doctor` read-only checks, `floatix-apt-guard`, `floatix-safety`, `floatix-rescue`, `floatix-conky`/Clonky, `floatix-sound` and `floatix-themes` (layouts change only the panel and never overwrite user settings).
- **Server and enterprise:** `floatix-server` CLI for services, SSH, firewall, users, Samba, homelab apps and enterprise hardening, always with SysVinit.
- **Visible command before every change** and logs in `/var/log/floatix/`.

## Team and credits

- **floatingskies:** founder and lead developer
- **Gugamineyt13:** co-founder and tester
- **Narayanls:** tester
- **Casual Knowledge Group (Fluxer):** main promoter, community at https://fluxer.gg/EFkj5lJ9

See [Team and credits](docs/en/creditos.md).

**Current version:** `26.12.34` (Summit LTS, branch `main`, APT component `main`). Desktop/Lite alpha: `27.01.3~alfa` (tag `27.01.3-alfa`, branch `alfa-27.01`, APT component `alfa`). Project: `https://github.com/floatix-devel/floatix` · site: `https://floatix-devel.github.io/site/` · signed APT repository: `https://floatix-devel.github.io/floatix/debian`.

## Documentation

- [English documentation](docs/en/README.md)
- [Documentação em português](docs/README.md)
- [Contributing guide](docs/en/contributing.md)

## Download and write to USB

| File | Description |
|---|---|
| `floatix-amd64.iso` | Desktop: hybrid BIOS/UEFI live and installer ISO, SysVinit (optional runit) |
| `floatix-summit-amd64.iso` | Floatix Summit: Desktop with LTS kernel and conservative updates |
| `floatix-lite-trinity-amd64.iso` | Floatix Lite Trinity: TDE with TDM, Picom and Conky |
| `floatix-summit-lite-trinity-amd64.iso` | Floatix Summit Lite Trinity: TDE with LTS kernel and LibreOffice Fresh |
| `floatix-lite-openbox-amd64.iso` | Floatix Lite OpenBox: OpenBox with LightDM, Polybar, Rofi and Conky |
| `floatix-summit-lite-openbox-amd64.iso` | Floatix Summit Lite OpenBox: OpenBox + Polybar with LTS kernel and LibreOffice Fresh |
| `floatix-server-amd64.iso` | Floatix Server: no graphical environment, SSH, sysadmin/homelab/enterprise helpers |

```bash
sudo dd if=floatix-amd64.iso of=/dev/sdX bs=4M status=progress oflag=sync
```
