# Clover GNU/Linux

**Português** | [English](README.en.md)

Clover GNU/Linux is a Linux distribution based on **Devuan Excalibur** (Debian 13 without `systemd`), with **SysVinit** by default and optional `runit`. It ships KDE Plasma 6 on X11, Trinity Desktop, OpenBox and a Server edition, and keeps `apt`, Devuan repositories and Debian tools working as expected.

Clover adds a signed APT repository with its own packages, rebuilt upstream packages (`+cloverN`) and practical system tools for installation, diagnosis, recovery, snapshots, migration, backup, power and thermal management.

## Editions

- **Clover GNU/Linux (Desktop):** KDE Plasma 6 for daily use.
- **Clover Summit (LTS):** same desktop with an LTS kernel and conservative updates.
- **Clover Lite Trinity / Summit Lite Trinity:** Trinity Desktop for older or lighter machines.
- **Clover Lite OpenBox / Summit Lite OpenBox:** OpenBox-based desktops.
- **Clover Server:** headless server edition.

Build targets and CI workflows exist for each edition. See the documentation for details.

## Key features

- Base without systemd; SysVinit on every edition; optional runit via `clover-init`.
- Signed APT repository with Clover packages and upstream rebuilds.
- Unified package manager: Yogurt (APT, Flatpak, Homebrew, AM) in CLI and GTK 3 GUI.
- System tools: Sucuri, Firewatch, Medictwo, `clover-doctor`, `clover-services`, `clover-hardware`, `clover-snapshot`, `clover-migrate`, `clover-backup`.
- Offline work: LibreOffice, Word-compatible fonts, HomeBank, KeePassXC, OCR and scanning.
- Recovery, diagnostics, power profiles, thermal tuning and Conky presets.
- Calamares installer removes itself after installation; `clover-hardware` installs drivers post-install.
- ISO builds and CI workflows for every edition.

## Download

ISO images and checksums are published on the [releases page](https://github.com/clover-devel/clover/releases/latest).

## Documentation

- [Portuguese documentation](docs/README.md)
- [English documentation](docs/en/README.md)
- [Contributing](docs/contribuindo.md) / [Contributing (en)](docs/en/contributing.md)

## Team

- **floatingskies:** founder and lead developer
- **Gugamineyt13:** co-founder and tester
- **Narayanls:** tester
- **Casual Knowledge Group (Fluxer):** main promoter

## Version

Current line: `27.01.4~alfa` (Desktop/Lite, branch `alfa-27.01`). Summit LTS: `26.12.33` (branch `main`). Project: https://github.com/clover-devel/clover
