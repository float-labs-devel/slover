# Floatix GNU/Linux documentation

[Português](../README.md) | **English**

Floatix GNU/Linux is a Linux distribution based on **Devuan Excalibur** (Debian 13 without systemd) with **SysVinit** (optional runit), KDE Plasma 6 on X11, Trinity Desktop, OpenBox and a Server edition. It keeps `apt`, the Devuan repositories and the Debian tools working as expected. Floatix adds a signed APT repository with its own packages, practical system tools and a small set of rebuilt upstream packages (`+floatixN`).

Current release line: **26.12.34** (Summit LTS, branch `main`, APT component `main`). Desktop/Lite alfa: **27.01.3~alfa** (tag `27.01.3-alfa`, branch `alfa-27.01`, APT component `alfa`). Version scheme: `YY.MM.x`.

## Guides

- [Purpose and philosophy](proposito.md)
- [Features](features.md)
- [Floatix For Everyone (profiles and editions)](floatix-for-everyone.md)
- [Floatix Summit LTS](lts.md)
- [Floatix Server](servidor.md)
- [Versions and release history](versoes.md)
- [27.01 roadmap and 26.12 LTS plan](roadmap-27.01.md)
- [Architecture and packages](arquitetura.md)
- [ISO build and tests](build.md)
- [APT repository and upstream rebuilds](repositorio-apt.md)
- [CI/CD (GitHub Actions)](ci-cd.md)
- [Troubleshooting](solucao-de-problemas.md)
- [Floatix Fluent flagship design](design-floatix-fluent.md)
- [Team and credits](creditos.md)
- [Contributing guide](contributing.md)
- [Organization profile floatix-devel](../../org-profile/profile/README.md)
- Official site (separate repository): https://floatix-devel.github.io/site/

## Quick commands

```bash
central-floatix                 # Sucuri (Python + GTK 3)
floatix-look light|dark|fluent|fluent-dark|breeze|breeze-dark
floatix-init status|list|set sysvinit|runit
floatix-wallpaper-sync          # Plasma wallpaper to SDDM
floatix-migrate --check         # current version and repository state
floatix-doctor --text
scripts/check-release.sh       # release consistency check
floatix-services
floatix-rescue
floatix-help
floatix-conky list              # Conky/Clonky presets (wrapper: conky-manager2)
floatix-snapshot --text         # Floatix Snapshot summary
floatix-snapshot --dry-run      # custom live ISO plan
floatix-liquorix status         # Liquorix repository/kernel state
floatix-power status            # power profiles (power-profiles-daemon)
floatix-power set power-saver   # balanced | power-saver | performance
floatix-thermal status          # temperature, fans and Wi-Fi (MacBook/Broadcom)
sudo floatix-thermal apply      # apply thermal tuning
floatix-install
floatix-update
yogurt search app              # Yogurt: APT + Flatpak + Homebrew + AM
yogurt install gh:owner/repo   # GitHub/GitLab release -> .deb -> APT
yogurt-gui                     # Yogurt GUI (GTK 3)
```
