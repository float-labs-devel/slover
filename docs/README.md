# Documentação do Slover GNU/Linux / Slover GNU/Linux documentation

**Português** | [English](en/README.md)

Versão atual: **26.12.36**. Base: **Slackware Current** (`slackware64-current`), SysVinit, pacotes `.txz` (`pkgtools`), `slapt-get`, `slackpkg`, `slapt-src` e `sbopkg`. Sem systemd.

## Guias / Guides

| Assunto / Topic | Português | English |
|---|---|---|
| Propósito e filosofia / Purpose and philosophy | [proposito.md](proposito.md) | [en/proposito.md](en/proposito.md) |
| Recursos / Features | [features.md](features.md) | [en/features.md](en/features.md) |
| Edições / Editions | [slover-for-everyone.md](slover-for-everyone.md) | [en/slover-for-everyone.md](en/slover-for-everyone.md) |
| Linha LTS / LTS line | [lts.md](lts.md) | [en/lts.md](en/lts.md) |
| Slover Server | [servidor.md](servidor.md) | [en/servidor.md](en/servidor.md) |
| Versões / Versions | [versoes.md](versoes.md) | [en/versoes.md](en/versoes.md) |
| Plano 27.01 / 27.01 roadmap | [roadmap-27.01.md](roadmap-27.01.md) | [en/roadmap-27.01.md](en/roadmap-27.01.md) |
| Arquitetura e pacotes / Architecture and packages | [arquitetura.md](arquitetura.md) | [en/arquitetura.md](en/arquitetura.md) |
| Build da ISO / ISO build | [build.md](build.md) | [en/build.md](en/build.md) |
| Repositório slapt-get / slapt-get repository | [repositorio-apt.md](repositorio-apt.md) | [en/repositorio-apt.md](en/repositorio-apt.md) |
| CI/CD (GitHub Actions) | [ci-cd.md](ci-cd.md) | [en/ci-cd.md](en/ci-cd.md) |
| Solução de problemas / Troubleshooting | [solucao-de-problemas.md](solucao-de-problemas.md) | [en/solucao-de-problemas.md](en/solucao-de-problemas.md) |
| Equipe e créditos / Team and credits | [creditos.md](creditos.md) | [en/creditos.md](en/creditos.md) |
| Design Slover Fluent | [design-slover-fluent.md](design-slover-fluent.md) | [en/design-slover-fluent.md](en/design-slover-fluent.md) |
| Como contribuir / Contributing | [contribuindo.md](contribuindo.md) | [en/contributing.md](en/contributing.md) |

## Links

- Código-fonte: https://github.com/float-labs-devel/slover
- Repositório Slackware/slapt-get: https://float-labs-devel.github.io/slover/slackware64/
- Site: https://float-labs-devel.github.io/site/

## Comandos rápidos / Quick commands

```bash
sudo slapt-get --update && sudo slapt-get --upgrade
slover install firefox          # utilitário POSIX sh (+ slover get)
slover service enable NetworkManager
man slover
man slover.conf
slover-install                       # instalador na ISO live
central-slover                 # Sucuri (Python + GTK 3)
slover-doctor --text
slover-services
slover-update
yogurt search app
```
