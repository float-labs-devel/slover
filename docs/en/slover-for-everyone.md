# Slover For Everyone

[Português](../slover-for-everyone.md) | **English**

Slover has an edition and a set of packages for each type of use. The idea is simple: instead of installing everything and deleting later, choose your profile and Slover installs the right set.

## Profiles

On Desktop and Summit (LTS), open **Sucuri > Slover For Everyone** or run `slover-profile`:

| Profile | For whom | What it installs |
|---|---|---|
| `student` | Student | LibreOffice, Zotero, Anki, typography fonts, PDF/OCR, Git, Python and programming tools |
| `developer` | Developer | `float-labs-devel`, rootless Podman, buildah, skopeo, compose and `docker`/`docker-compose` wrappers configured for SysVinit without systemd; use `slover-dev shell` in any project and `slover-dev setup docker` if you prefer Docker |
| `office` | Office | LibreOffice with Word-compatible fonts, HomeBank, KeePassXC, PDF Arranger, OCRmyPDF, Tesseract and Simple Scan |
| `musician` | Music producer | Ardour, Audacity, Hydrogen, QjackCtl, JACK, PipeWire JACK, LV2 plugins (LSP and Calf) and real-time permissions |
| `gamer` | Gamer | `slover-gaming`, Wine, Winetricks, GameMode, Mesa Vulkan/OpenGL, Vulkan tools, controller support, MangoHud defaults and native SysVinit tuning (`vm.max_map_count`, file descriptor limits and input/video/render groups) |
| `infra` | Infrastructure and networks | nmap, tcpdump, Wireshark, sshfs, net-tools, dnsutils, ethtool, tmux and Slover Server helpers |

```bash
slover-profile --list            # list profiles
slover-profile --dry-run gamer   # show the exact command without installing
sudo slover-profile apply gamer  # install the profile
```

The profile filters packages that do not exist in the current repository and warns. Nothing installs without showing the command first. After installing, log out and back in so new groups (`audio`, `input`, `video`, `render`, `docker`) apply. The `developer` profile sets up rootless Podman and `docker`/`docker-compose` wrappers; to switch to Docker run `sudo slover-dev setup docker` (it removes Podman so only one engine remains).

## One edition for each use

| Edition | ISO | For whom |
|---|---|---|
| **Slover GNU/Linux** (Desktop) | `slover-amd64.iso` | Daily use on KDE Plasma 6: office, study, games, multimedia and development |
| **Slover Summit** | `slover-summit-amd64.iso` | Work machines, schools and companies that want only the LTS kernel and conservative updates |
| **Slover Lite Trinity** | `slover-lite-trinity-amd64.iso` | Old and current PCs: Trinity Desktop with Slover Breath, trinity-slover-logo, slover-wave, Picom and Conky |
| **Slover Summit Lite Trinity** | `slover-summit-lite-trinity-amd64.iso` | Light Trinity with LTS kernel and LibreOffice Fresh |
| **Slover Lite OpenBox** | `slover-lite-openbox-amd64.iso` | Pure OpenBox with Slover Breath, Polybar, Rofi, Dunst, Picom and Conky |
| **Slover Summit Lite OpenBox** | `slover-summit-lite-openbox-amd64.iso` | Light OpenBox + Polybar with LTS kernel and LibreOffice Fresh |
| **Slover Server** | `slover-server-amd64.iso` | Homelabs, production servers, infrastructure/networks: no graphical environment, SSH, firewall and admin helpers |

## What all editions share

- **Stable Devuan** base (Excalibur, Debian 13 without `systemd`) with **SysVinit** (optional runit on Desktop through `slover-init`).
- Signed Slover APT repository with pin 600, and opt-in backports (priority 100) only on Desktop.
- Calamares installer (BIOS and UEFI). After installation, Calamares and `slover-install` remove themselves from the installed system.
- Slover Fluent theme (default) and Slover Breath (based on Manjaro Breath) available; SloverFluent and colour Breeze icons on Desktop.
- No telemetry, no snap and no preinstalled Flatpak.
