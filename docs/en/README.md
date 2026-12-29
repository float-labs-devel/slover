# Slover GNU/Linux documentation

[Português](../README.md) | **English**

Slover GNU/Linux is a Linux distribution based on **Devuan Excalibur** (Debian 13 without systemd) with **SysVinit** (optional runit), KDE Plasma 6 on X11, Trinity Desktop, OpenBox and a Server edition. It keeps `apt`, the Devuan repositories and the Debian tools working as expected. Slover adds a signed APT repository with its own packages, practical system tools and a small set of rebuilt upstream packages (`+sloverN`).

Current release line: **26.12.36** (Summit LTS, branch `main`, APT component `main`). Desktop/Lite alfa: **27.01.6~alfa** (tag `27.01.6-alfa`, branch `alfa-27.01`, APT component `alfa`). Version scheme: `YY.MM.x`.

## Guides

- [Purpose and philosophy](proposito.md)
- [Features](features.md)
- [Slover For Everyone (profiles and editions)](slover-for-everyone.md)
- [Slover Summit LTS](lts.md)
- [Slover Server](servidor.md)
- [Versions and release history](versoes.md)
- [27.01 roadmap and 26.12 LTS plan](roadmap-27.01.md)
- [Architecture and packages](arquitetura.md)
- [ISO build and tests](build.md)
- [APT repository and upstream rebuilds](repositorio-apt.md)
- [CI/CD (GitHub Actions)](ci-cd.md)
- [Troubleshooting](solucao-de-problemas.md)
- [Slover Fluent flagship design](design-slover-fluent.md)
- [Team and credits](creditos.md)
- [Contributing guide](contributing.md)
- [Organization profile float-labs-devel](../../org-profile/profile/README.md)
- Official site (separate repository): https://float-labs-devel.github.io/site/

## Quick commands

```bash
central-slover                 # Sucuri (Python + GTK 3)
slover-look light|dark|fluent|fluent-dark|breeze|breeze-dark
slover-init status|list|set sysvinit|runit
slover-wallpaper-sync          # Plasma wallpaper to SDDM
slover-migrate --check         # current version and repository state
slover-doctor --text
scripts/check-release.sh       # release consistency check
slover-services
slover-rescue
slover-help
slover-conky list              # Conky/Clonky presets (wrapper: conky-manager2)
slover-snapshot --text         # Slover Snapshot summary
slover-snapshot --dry-run      # custom live ISO plan
slover-liquorix status         # Liquorix repository/kernel state
slover-power status            # power profiles (power-profiles-daemon)
slover-power set power-saver   # balanced | power-saver | performance
slover-thermal status          # temperature, fans and Wi-Fi (MacBook/Broadcom)
sudo slover-thermal apply      # apply thermal tuning
slover-install
slover-update
yogurt search app              # Yogurt: APT + Flatpak + Homebrew + AM
yogurt install gh:owner/repo   # GitHub/GitLab release -> .deb -> APT
yogurt-gui                     # Yogurt GUI (GTK 3)
```
