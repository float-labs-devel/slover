# Floatix For Everyone

[Português](../floatix-for-everyone.md) | **English**

Floatix has an edition and a set of packages for each type of use. The idea is simple: instead of installing everything and deleting later, choose your profile and Floatix installs the right set.

## Profiles

On Desktop and Summit (LTS), open **Sucuri > Floatix For Everyone** or run `floatix-profile`:

| Profile | For whom | What it installs |
|---|---|---|
| `student` | Student | LibreOffice, Zotero, Anki, typography fonts, PDF/OCR, Git, Python and programming tools |
| `developer` | Developer | `floatix-devel`, rootless Podman, buildah, skopeo, compose and `docker`/`docker-compose` wrappers configured for SysVinit without systemd; use `floatix-dev shell` in any project and `floatix-dev setup docker` if you prefer Docker |
| `office` | Office | LibreOffice with Word-compatible fonts, HomeBank, KeePassXC, PDF Arranger, OCRmyPDF, Tesseract and Simple Scan |
| `musician` | Music producer | Ardour, Audacity, Hydrogen, QjackCtl, JACK, PipeWire JACK, LV2 plugins (LSP and Calf) and real-time permissions |
| `gamer` | Gamer | `floatix-gaming`, Wine, Winetricks, GameMode, Mesa Vulkan/OpenGL, Vulkan tools, controller support, MangoHud defaults and native SysVinit tuning (`vm.max_map_count`, file descriptor limits and input/video/render groups) |
| `infra` | Infrastructure and networks | nmap, tcpdump, Wireshark, sshfs, net-tools, dnsutils, ethtool, tmux and Floatix Server helpers |

```bash
floatix-profile --list            # list profiles
floatix-profile --dry-run gamer   # show the exact command without installing
sudo floatix-profile apply gamer  # install the profile
```

The profile filters packages that do not exist in the current repository and warns. Nothing installs without showing the command first. After installing, log out and back in so new groups (`audio`, `input`, `video`, `render`, `docker`) apply. The `developer` profile sets up rootless Podman and `docker`/`docker-compose` wrappers; to switch to Docker run `sudo floatix-dev setup docker` (it removes Podman so only one engine remains).

## One edition for each use

| Edition | ISO | For whom |
|---|---|---|
| **Floatix GNU/Linux** (Desktop) | `floatix-amd64.iso` | Daily use on KDE Plasma 6: office, study, games, multimedia and development |
| **Floatix Summit** | `floatix-summit-amd64.iso` | Work machines, schools and companies that want only the LTS kernel and conservative updates |
| **Floatix Lite Trinity** | `floatix-lite-trinity-amd64.iso` | Old and current PCs: Trinity Desktop with Floatix Breath, trinity-floatix-logo, floatix-wave, Picom and Conky |
| **Floatix Summit Lite Trinity** | `floatix-summit-lite-trinity-amd64.iso` | Light Trinity with LTS kernel and LibreOffice Fresh |
| **Floatix Lite OpenBox** | `floatix-lite-openbox-amd64.iso` | Pure OpenBox with Floatix Breath, Polybar, Rofi, Dunst, Picom and Conky |
| **Floatix Summit Lite OpenBox** | `floatix-summit-lite-openbox-amd64.iso` | Light OpenBox + Polybar with LTS kernel and LibreOffice Fresh |
| **Floatix Server** | `floatix-server-amd64.iso` | Homelabs, production servers, infrastructure/networks: no graphical environment, SSH, firewall and admin helpers |

## What all editions share

- **Stable Devuan** base (Excalibur, Debian 13 without `systemd`) with **SysVinit** (optional runit on Desktop through `floatix-init`).
- Signed Floatix APT repository with pin 600, and opt-in backports (priority 100) only on Desktop.
- Calamares installer (BIOS and UEFI). After installation, Calamares and `floatix-install` remove themselves from the installed system.
- Floatix Fluent theme (default) and Floatix Breath (based on Manjaro Breath) available; FloatixFluent and colour Breeze icons on Desktop.
- No telemetry, no snap and no preinstalled Flatpak.
