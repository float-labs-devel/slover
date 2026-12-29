# Slover GNU/Linux documentation

**English** | [Português](../README.md)

Current version: **26.12.36**. Base: **Slackware Current** (`slackware64-current`), SysVinit, `.txz` packages (`pkgtools`), `slapt-get`, `slackpkg`, `slapt-src` and `sbopkg`. No systemd.

## Guides

| Topic | English | Português |
|---|---|---|
| Purpose and philosophy | [proposito.md](proposito.md) | [../proposito.md](../proposito.md) |
| Features | [features.md](features.md) | [../features.md](../features.md) |
| Editions | [slover-for-everyone.md](slover-for-everyone.md) | [../slover-for-everyone.md](../slover-for-everyone.md) |
| LTS line | [lts.md](lts.md) | [../lts.md](../lts.md) |
| Slover Server | [servidor.md](servidor.md) | [../servidor.md](../servidor.md) |
| Versions | [versoes.md](versoes.md) | [../versoes.md](../versoes.md) |
| 27.01 roadmap | [roadmap-27.01.md](roadmap-27.01.md) | [../roadmap-27.01.md](../roadmap-27.01.md) |
| Architecture and packages | [arquitetura.md](arquitetura.md) | [../arquitetura.md](../arquitetura.md) |
| ISO build | [build.md](build.md) | [../build.md](../build.md) |
| slapt-get repository | [repositorio-apt.md](repositorio-apt.md) | [../repositorio-apt.md](../repositorio-apt.md) |
| CI/CD (GitHub Actions) | [ci-cd.md](ci-cd.md) | [../ci-cd.md](../ci-cd.md) |
| Troubleshooting | [solucao-de-problemas.md](solucao-de-problemas.md) | [../solucao-de-problemas.md](../solucao-de-problemas.md) |
| Team and credits | [creditos.md](creditos.md) | [../creditos.md](../creditos.md) |
| Slover Fluent design | [design-slover-fluent.md](design-slover-fluent.md) | [../design-slover-fluent.md](../design-slover-fluent.md) |
| Contributing | [contributing.md](contributing.md) | [../contribuindo.md](../contribuindo.md) |

## Links

- Source code: https://github.com/float-labs-devel/slover
- Slackware/slapt-get repository: https://float-labs-devel.github.io/slover/slackware64/
- Website: https://float-labs-devel.github.io/site/

## Quick commands

```bash
sudo slapt-get --update && sudo slapt-get --upgrade
slover install firefox          # POSIX sh helper (+ slover get)
slover service enable NetworkManager
man slover
man slover.conf
slover-install                       # installer on the live ISO
central-slover                 # Sucuri (Python + GTK 3)
slover-doctor --text
slover-services
slover-update
yogurt search app
```
