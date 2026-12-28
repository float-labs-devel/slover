# Release plan: 27.01 (January 2027)

[Português](../roadmap-27.01.md) | **English**

The **27.01 alfa** line lives on branch `alfa-27.01` (tag `27.01.3-alfa`) and APT component `alfa`; branch `main` and component `main` stay on Summit LTS **26.12.34**. `floatix-upgrade-27.01` switches the Desktop/Lite source to `excalibur main alfa`. To promote 27.01.0, merge the alpha branch into `main` and the alpha component is no longer needed.

## Checklist for 27.01.0

The ground is prepared: Sucuri has no duplicate actions or translations, `floatix-doctor` recognises `elogind-daemon`, `power-profiles-daemon` and `/usr/sbin/aa-status`, `floatix-apparmor` finds `aa-status`/`aa-enforce` in the user PATH, and `verify-repo.sh` ignores `__pycache__`/`*.pyc`.

Before releasing **27.01.0**:

1. Run `bash scripts/check-release.sh` and `bash scripts/verify-repo.sh --no-iso` with no FAIL.
2. Write 27.01.0 release notes and add a `## 27.01.0` section to `docs/versoes.md`, keeping 26.12 history.
3. Bump the current version to `27.01.0` in packages (`DEBIAN/control`), `APP_VERSION`, `VERSION` (`CLOVER_VERSION`, `CLOVER_SERIES`, `CLOVER_NEXT_VERSION`), `os-release`, `lsb-release`, issue, motd, Calamares, site, README and docs.
4. Run `check-release.sh` and `verify-repo.sh` again and confirm OK for packages, branding and site.
5. Build ISOs and run the smoke test (`CLOVER_BOOT_OK`) on SysVinit and runit.
6. Create the release commit, annotated tag `v27.01.0`, and publish `main` and the tag.
7. Keep the 26.12 series active with hotpatches, security and add-ons, and Summit 26.12 as LTS until 27.06.

## Base and foundation

- Keep the 26.12 series active: fixes, new features and apps, security updates and add-ons continue after 27.01.
- Summit 26.12 is the current LTS until 27.06 (next LTS 27.06.0).
- Devuan Excalibur stable base, no systemd; SysVinit default, optional runit, OpenRC removed.
- AppArmor profiles in enforce mode with a complain option; UFW firewall denying incoming/routed traffic with kernel network hardening (`/etc/sysctl.d/99-floatix-firewall.conf`).
- Conservative early boot hardening (`99-floatix-foundation.conf`) and `polkitd`/`dbus`/`elogind` always active.
- Signed APT repository, reproducible updates, ISO size checks in CI and no systemd/snap leftovers.

## Desktop and integration

- Floatix Light/Dark and Breeze/Breeze Dark live on Plasma, Trinity, OpenBox, GTK 2/3/4, Polybar, Rofi, Dunst, Clonky/Conky and login screens.
- Sucuri uses the terminal chosen by the user (`floatix-terminal`) or the system default.
- Floatix Enterprise with CLI (`floatix-enterprise`) and GTK 3 + Floatix-UI GUI, read-only audit and office/server/homelab profiles over SysVinit.
- Yogurt with async loading, shortcuts (Ctrl+F, F5/Ctrl+R, Esc, Ctrl+Q), reload without closing the window and integration with the chosen terminal.
- Floatix Sound and Floatix Themes in GTK 3, no BigLinux components, no systemd, PipeWire audio and themes/layouts/wallpapers for Plasma 6, Trinity and OpenBox. Layouts change only the panel and never overwrite the user's theme or wallpaper.
- Desktop shortcuts (Sucuri, Yogurt, Floatix Help and Firewatch) can be deleted by the user and are not recreated at login.

## Comparison goals (openSUSE Leap, Ubuntu and Devuan)

Floatix aims to be a lighter, more predictable and more controllable base, without generic superiority claims.

| Criterion | Floatix 27.01 goal |
|---|---|
| Init | SysVinit default; optional runit; systemd never forced |
| Size | Lean Desktop ISO (~1 GB) and Lite editions smaller than Leap/Ubuntu |
| Security | AppArmor + hardened UFW + sysctl hardening + APT guard + shell guard |
| Updates | Signed APT repository, monthly hotpatches, active 26.12 series, Summit LTS until 27.06 |
| Privacy | No telemetry, no snap, no dependency on remote services |
| Administration | Local Sucuri (native GTK 3) + CLI helpers with `--dry-run` and exact logs |
| Enterprise | office/server/homelab profiles, SSH/UFW/fail2ban, backup and audit |
| Devuan base | Debian/Devuan Excalibur package compatibility without systemd |

## Exit criteria

- `bash scripts/verify-repo.sh` without FAIL on all editions and workflows.
- Desktop, Summit, Lite Trinity, Summit Lite Trinity, Lite OpenBox, Summit Lite OpenBox, Server and Netinstall ISOs built by CI and verified.
- QEMU boot test with `CLOVER_BOOT_OK` on SysVinit and optional runit.
- Live theme/panel changes validated on Plasma, Trinity, OpenBox and GTK 3/4 apps.
- SDDM/Discover theme installation without PolicyKit/DBus helper errors.
- 26.12 series still receiving hotpatches, security fixes, new apps and add-ons, with Summit 26.12 LTS until 27.06 and LTS 27.06.0 planned.
