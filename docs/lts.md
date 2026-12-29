# Linha LTS / LTS line

A linha atual do Slover é **26.12.36**, baseada no **Slackware Current** (`slackware64-current`). O esquema de versão é `AA.MM.x`.

- Base: Slackware Current (rolling), com atualizações via `slapt-get`/`slackpkg`.
- Inicialização: SysVinit (`/etc/rc.d`), sem systemd.
- Repositório: https://float-labs-devel.github.io/slover/slackware64/ (formato Slackware/slapt-get, com `PACKAGE REQUIRED`).
- Edições: Desktop, Lite, Server e Netinstall, todas construídas pelo mesmo pipeline (`scripts/build.sh`) e verificadas no CI.

As tags `v26.12.*` publicam ISOs e o repositório na branch `gh-pages`. A linha `27.01` planeja melhorias de usabilidade; veja `roadmap-27.01.md`.
