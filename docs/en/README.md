# Clover GNU/Linux documentation

[Português](../README.md) | **English**

Clover GNU/Linux is a Linux distribution based on **Devuan Excalibur** (Debian 13 without systemd) with **SysVinit** (optional runit), KDE Plasma 6 on X11, Trinity Desktop, OpenBox and a Server edition. It keeps `apt`, the Devuan repositories and the Debian tools working as expected. Clover adds a signed APT repository with its own packages, practical system tools and a small set of rebuilt upstream packages (`+cloverN`).

Current release line: **27.01.6~alfa** (Desktop/Lite alpha, branch `alfa-27.01`, APT component `alfa`; tag `27.01.3-alfa`). Summit LTS: **26.12.33** (branch `main`, APT component `main`). Version scheme: `YY.MM.x`.

## Guides

- [Purpose and philosophy](proposito.md)
- [Features](features.md)
- [Clover For Everyone (profiles and editions)](clover-for-everyone.md)
- [Clover Summit LTS](lts.md)
- [Clover Server](servidor.md)
- [Versions and release history](versoes.md)
- [27.01 roadmap and 26.12 LTS plan](roadmap-27.01.md)
- [Architecture and packages](arquitetura.md)
- [ISO build and tests](build.md)
- [APT repository and upstream rebuilds](repositorio-apt.md)
- [CI/CD (GitHub Actions)](ci-cd.md)
- [Troubleshooting](solucao-de-problemas.md)
- [Clover Fluent flagship design](design-clover-fluent.md)
- [Team and credits](creditos.md)
- [Contributing guide](contributing.md)
- [Organization profile clover-devel](../../org-profile/profile/README.md)
- Official site (separate repository): https://clover-devel.github.io/site/

## Quick commands

```bash
central-clover                 # Sucuri (Python + GTK 3)
clover-look light|dark|fluent|fluent-dark|breeze|breeze-dark
clover-init status|list|set sysvinit|runit
clover-wallpaper-sync          # Plasma wallpaper to SDDM
clover-migrate --check         # current version and repository state
clover-doctor --text
scripts/check-release.sh       # release consistency check
clover-services
clover-rescue
clover-help
clover-conky list              # Conky/Clonky presets (wrapper: conky-manager2)
clover-snapshot --text         # Clover Snapshot summary
clover-snapshot --dry-run      # custom live ISO plan
clover-liquorix status         # Liquorix repository/kernel state
clover-power status            # power profiles (power-profiles-daemon)
clover-power set power-saver   # balanced | power-saver | performance
clover-thermal status          # temperature, fans and Wi-Fi (MacBook/Broadcom)
sudo clover-thermal apply      # apply thermal tuning
clover-install
clover-update
yogurt search app              # Yogurt: APT + Flatpak + Homebrew + AM
yogurt install gh:owner/repo   # GitHub/GitLab release -> .deb -> APT
yogurt-gui                     # Yogurt GUI (GTK 3)
```
