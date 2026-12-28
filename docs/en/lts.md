# Clover Summit

[Português](../lts.md) | **English**

**Clover Summit** is Clover's long-term edition for work machines, schools, labs and corporate environments.

ISO: `clover-summit-amd64.iso` (hybrid BIOS + UEFI, live and installer).

## Differences from Clover GNU/Linux (Desktop)

- **LTS kernel only:** uses the stable Devuan LTS kernel (6.12 on Excalibur). It does not install the current backports kernel.
- **Conservative updates:** backports stay at priority 100 (opt-in). Nothing from backports enters on its own.
- **Same Clover desktop:** KDE Plasma 6 (X11), Clover Fluent theme, colour CloverFluent/breeze icons, Discover store, Sucuri, Yogurt and Clover For Everyone.
- **LibreOffice Fresh preinstalled:** Writer, Calc, Impress, Draw, GTK 3, pt-BR language and Word-compatible fonts (Carlito, Caladea and Liberation).
- **Own identity:** the `clover-summit-release` package identifies the system as `Clover Summit 26.12.33` in `os-release`, `lsb-release`, `issue`, `motd`, GRUB and `/etc/clover-release`. `/etc/clover/edition` contains `summit`; the identity is reapplied on every package update and conflicts with Desktop and Server releases.

Everything that applies to Desktop (Calamares installer that removes itself at the end, SysVinit, signed repository, no telemetry) applies to Summit.

## LTS support window

- **Summit 26.12** is the current LTS, supported until **27.06**, when the next LTS arrives (**27.06.0**, June 2027).
- **26.12** is the active LTS: Summit receives hotpatch **26.12.33** (tag `v26.12.33`, branch `main`, APT component `main`) and continues receiving fixes and security updates until 27.06.
- The regular **27.01** line is at **27.01.3~alfa** (tag `27.01.3-alfa`) on branch `alfa-27.01` and APT component `alfa`, only for Desktop and Lite. `clover-upgrade-27.01` switches the Desktop/Lite APT source to `excalibur main alfa` and does not touch Summit LTS; the plan is in [`roadmap-27.01.md`](roadmap-27.01.md).
- Summit keeps the LTS kernel, priority-100 backports (opt-in), AppArmor enabled, hardened UFW firewall and enterprise helpers with SysVinit (optional runit).

## Build

```bash
make build-summit
bash scripts/verify-repo.sh --iso dist/clover-summit-amd64.iso
```
