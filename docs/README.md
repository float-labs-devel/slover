# Documentação do Slover GNU/Linux / Slover GNU/Linux documentation

**Português** | [English](en/README.md)

Versão atual: **26.12.36** (Summit LTS, branch `main`, componente APT `main`). Linha alfa Desktop/Lite: **27.01.6~alfa** (tag `27.01.6-alfa`, branch `alfa-27.01`, componente APT `alfa`). Esquema `AA.MM.x`.

Current release line: **26.12.36** (Summit LTS, branch `main`, APT component `main`). Desktop/Lite alpha: **27.01.6~alfa** (tag `27.01.6-alfa`, branch `alfa-27.01`, APT component `alfa`). Version scheme: `YY.MM.x`.

## Guias / Guides

| Assunto / Topic | Português | English |
|---|---|---|
| Propósito e filosofia / Purpose and philosophy | [proposito.md](proposito.md) | [en/proposito.md](en/proposito.md) |
| Recursos / Features | [features.md](features.md) | [en/features.md](en/features.md) |
| Perfis e edições / Profiles and editions | [slover-for-everyone.md](slover-for-everyone.md) | [en/slover-for-everyone.md](en/slover-for-everyone.md) |
| Summit LTS | [lts.md](lts.md) | [en/lts.md](en/lts.md) |
| Slover Server | [servidor.md](servidor.md) | [en/servidor.md](en/servidor.md) |
| Versões / Versions | [versoes.md](versoes.md) | [en/versoes.md](en/versoes.md) |
| Plano 27.01 / 27.01 roadmap | [roadmap-27.01.md](roadmap-27.01.md) | [en/roadmap-27.01.md](en/roadmap-27.01.md) |
| Arquitetura e pacotes / Architecture and packages | [arquitetura.md](arquitetura.md) | [en/arquitetura.md](en/arquitetura.md) |
| Build da ISO e testes / ISO build and tests | [build.md](build.md) | [en/build.md](en/build.md) |
| Repositório APT / APT repository | [repositorio-apt.md](repositorio-apt.md) | [en/repositorio-apt.md](en/repositorio-apt.md) |
| CI/CD (GitHub Actions) | [ci-cd.md](ci-cd.md) | [en/ci-cd.md](en/ci-cd.md) |
| Solução de problemas / Troubleshooting | [solucao-de-problemas.md](solucao-de-problemas.md) | [en/solucao-de-problemas.md](en/solucao-de-problemas.md) |
| Equipe e créditos / Team and credits | [creditos.md](creditos.md) | [en/creditos.md](en/creditos.md) |
| Design do flagship: Slover Fluent / Flagship design: Slover Fluent | [design-slover-fluent.md](design-slover-fluent.md) | [en/design-slover-fluent.md](en/design-slover-fluent.md) |
| Como contribuir / Contributing | [contribuindo.md](contribuindo.md) | [en/contributing.md](en/contributing.md) |

Outros recursos / Other resources:

- [Perfil da organização float-labs-devel / float-labs-devel organization profile](../org-profile/profile/README.md)
- [Guia rápido de contribuição / Quick contributing guide](../CONTRIBUTING.md)
- Site oficial / Official site: https://float-labs-devel.github.io/site/
- Repositório APT / APT repository: https://float-labs-devel.github.io/slover/debian

## Comandos rápidos / Quick commands

```bash
central-slover                 # Sucuri (Python + GTK 3)
slover-look light|dark|fluent|fluent-dark|breeze|breeze-dark
slover-init status|list|set sysvinit|runit
slover-wallpaper-sync          # papel de parede do Plasma no SDDM
slover-migrate --check         # versão atual e estado do repositório
slover-doctor --text
scripts/check-release.sh       # confere a versao antes de lancar
slover-services
slover-rescue
slover-help
slover-conky list             # presets Conky e Clonky (wrapper: conky-manager2)
slover-snapshot --text        # resumo do Slover Snapshot
slover-snapshot --dry-run     # plano da ISO personalizada
slover-liquorix status        # estado do repositorio/kernel Liquorix
slover-power status           # perfis de energia (power-profiles-daemon)
slover-power set power-saver  # balanced | power-saver | performance
slover-thermal status         # temperatura, ventoinhas e Wi-Fi (MacBook/Broadcom)
sudo slover-thermal apply     # aplica o ajuste termico
slover-install
slover-update
yogurt search app              # Yogurt: APT + Flatpak + Homebrew + AM
yogurt install gh:owner/repo   # release GitHub/GitLab -> .deb -> APT
yogurt-gui                     # Yogurt GUI (GTK 3, Pamac/Shelly style)
```
