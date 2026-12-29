# LTS line

The current Slover line is **26.12.36**, based on **Slackware Current** (`slackware64-current`). The version scheme is `YY.MM.x`.

- Base: Slackware Current (rolling), updated with `slapt-get`/`slackpkg`.
- Init: SysVinit (`/etc/rc.d`), no systemd.
- Repository: https://float-labs-devel.github.io/slover/slackware64/ (Slackware/slapt-get format, with `PACKAGE REQUIRED`).
- Editions: Desktop, Lite, Server and Netinstall, all built by the same pipeline (`scripts/build.sh`) and checked in CI.

Tags `v26.12.*` publish ISOs and the repository on the `gh-pages` branch. The `27.01` line plans usability improvements; see `roadmap-27.01.md`.
