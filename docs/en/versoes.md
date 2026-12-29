# Slover GNU/Linux versions

[Português](../versoes.md) | **English**

Version scheme: `YY.MM.x` (year/month plus hotpatch, no codename). The 26.12 series is active and adaptable; Summit 26.12 is the LTS line supported until 27.06. Next regular series: 27.01 (`27.01.6~alfa` for Desktop/Lite on branch `alfa-27.01`). Next LTS: 27.06.0 (June 2027).

| Version | Status | Summary |
|---|---|---|
| **27.01.6~alfa** | Current Desktop/Lite alpha | Tag `27.01.6-alfa`; `slover-upgrade-27.01` for Desktop/Lite; APT component `alfa`; Summit LTS stays on 26.12.36 |
| **26.12.36** | Summit LTS current | Slover Fluent as default (Plasma, Kvantum, Aurorae, Fluent icons and GTK 3/4) with Coast of Emerald wallpaper and BigLinux-style layouts; Slover Sound noise reduction with native DFN3/DPDFNet models (`slover-sound-models`); page-based Welcome wizard with reopen and "do not open again" autostart; Slover Settings GTK 3 panel; Slover zram manager; Sucuri Programs library of installed apps |
| 26.12.32 | Previous | Sucuri without duplicates (single `store` action, unique i18n keys), `slover-doctor`/`slover-apparmor` fixes, `check-release.sh`, Coast of Emerald default, APT component separation `main`/`alfa`, wallpapers including Foxy, Slover Themes layouts only change panel and never overwrite manual settings |
| 26.12.31 | Previous | Slover Themes panel opacity fix for Plasma 6.3.x, Calamares and Yogurt fixes |
| 26.12.30 | Previous | Sucuri improvements, Conky/Clonky, snapshot and Liquorix actions |
| 26.12.28 | Previous | Clonky cursive font and shadows, SysVinit service repair, hardware detection in Calamares, Yogurt recommendations and multi-select |
| 26.12.27 | Previous | Responsive apps, adaptive thermal, transparent Conky sidebar, team credits |
| 26.12.26 | Previous | Slover For Everyone profiles (`student`, `developer`, `office`, `musician`, `gamer`, `infra`) |
| 26.12.24 | Previous | Dynamic Sucuri actions, hardware helpers, Yogurt updates, documentation/site |
| 26.12.23 | Previous | Responsive UI (`screen_workarea`, adaptive sizing), Slover thermal auto mode, Conky preset tuning |
| 26.12.22 | Previous | Slover Sound, Slover Themes, PipeWire equalizer and native GTK 3 tools |
| 26.12.21 | Previous | Enterprise helpers, homelab/server profiles and audit |
| 26.12.16 | Previous | 45+ wallpapers, Coast of Emerald default, safety guards, Slover Enterprise |
| 26.12.0 to 26.12.15 | Previous | Initial release line, Calamares installer, KDE Plasma 6, SysVinit/runit choice, signed APT repository, Yogurt, Sucuri, snapshot, recovery, Lite editions and Server edition |

## Preparing the next release (hotpatch or new month)

1. Update `VERSION` (`SLOVER_VERSION`, `SLOVER_SERIES`, `SLOVER_NEXT_VERSION`), all package `DEBIAN/control`, `APP_VERSION`, `os-release`/`lsb-release`, issue/motd, Calamares branding, site pages and docs.
2. Add the release section to `docs/versoes.md` and update the version in `docs/README.md`, README and site pages.
3. Run `bash scripts/check-release.sh` and `bash scripts/verify-repo.sh --no-iso`.
4. Build the affected packages (`bash scripts/make-local-pkgs.sh /tmp/slover-pkgs`) and install/test on a system.
5. Commit with `Slover GNU/Linux <slover@localhost>` (no co-authorship trailer), create the version tag on the correct line (`v26.12.x` on `main`; `27.01.6-alfa` on `alfa-27.01`) and publish the branch/tag that the release belongs to.
