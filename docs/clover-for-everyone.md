# Clover For Everyone

**Português** | [English](en/clover-for-everyone.md)

Clover tem uma edição e um conjunto de pacotes para cada tipo de uso. A ideia é simples: em vez de instalar tudo e apagar depois, você escolhe o seu perfil e o Clover instala o conjunto certo.

## Perfis

No Desktop e no Summit (LTS), abra **Sucuri > Clover For Everyone** ou rode `clover-profile`:

| Perfil | Para quem | O que instala |
|---|---|---|
| `student` | Estudante | LibreOffice, Zotero, Anki, fontes de tipografia, PDF/OCR, Git, Python e ferramentas de programação |
| `developer` | Desenvolvedor | `clover-devel`, Podman rootless, buildah, skopeo, compose e wrappers `docker`/`docker-compose` configurados para SysVinit sem systemd; use `clover-dev shell` em qualquer projeto e `clover-dev setup docker` se preferir Docker |
| `office` | Escritório | LibreOffice com fontes compatíveis com Word, HomeBank, KeePassXC, PDF Arranger, OCRmyPDF, Tesseract e Simple Scan |
| `musician` | Produtor musical | Ardour, Audacity, Hydrogen, QjackCtl, JACK, PipeWire JACK, plugins LV2 (LSP e Calf) e permissões de tempo real |
| `gamer` | Jogador | `clover-gaming`, Wine, Winetricks, GameMode, Mesa Vulkan/OpenGL, ferramentas Vulkan, suporte a controles, MangoHud padrão e ajustes nativos SysVinit (`vm.max_map_count`, limites de descritores e grupos input/video/render) |
| `infra` | Infraestrutura e redes | nmap, tcpdump, Wireshark, sshfs, net-tools, dnsutils, ethtool, tmux e os helpers do Clover Server |

```bash
clover-profile --list            # lista os perfis
clover-profile --dry-run gamer   # mostra o comando exato, sem instalar
sudo clover-profile apply gamer  # instala o perfil
```

O perfil filtra os pacotes que não existem no repositório atual e avisa. Nada é instalado sem mostrar o comando antes. Depois de instalar, saia e entre de novo na sessão para os grupos novos (`audio`, `input`, `video`, `render`, `docker`) valerem. O perfil `developer` já deixa o Podman rootless e os wrappers `docker`/`docker-compose` prontos; para trocar para Docker, rode `sudo clover-dev setup docker` (ele remove o Podman para manter apenas um motor).

## Uma edição para cada uso

| Edição | ISO | Para quem |
|---|---|---|
| **Clover GNU/Linux** (Desktop) | `clover-amd64.iso` | Dia a dia no KDE Plasma 6: escritório, estudo, jogos, multimédia e desenvolvimento |
| **Clover Summit** | `clover-summit-amd64.iso` | Máquinas de trabalho, escolas e ambientes corporativos que querem só o kernel LTS e atualizações conservadoras |
| **Clover Lite Trinity** | `clover-lite-trinity-amd64.iso` | PCs antigos e atuais: Trinity Desktop com tema Clover Breath, trinity-clover-logo, clover-wave, Picom e Conky |
| **Clover Summit Lite Trinity** | `clover-summit-lite-trinity-amd64.iso` | Trinity leve com kernel LTS e LibreOffice Fresh |
| **Clover Lite OpenBox** | `clover-lite-openbox-amd64.iso` | OpenBox puro com tema Clover Breath, Polybar, Rofi, Dunst, Picom e Conky |
| **Clover Summit Lite OpenBox** | `clover-summit-lite-openbox-amd64.iso` | OpenBox + Polybar leve com kernel LTS e LibreOffice Fresh |
| **Clover Server** | `clover-server-amd64.iso` | Homelabs, servidores em produção, infra/redes: sem ambiente gráfico, com SSH, firewall e helpers de administração |

## O que todas as edições têm em comum

- Base **Devuan estável** (Excalibur, Debian 13 sem `systemd`) com **SysVinit** (runit opcional no Desktop pelo `clover-init`).
- Repositório APT do Clover assinado, com pin 600, e backports opt-in (prioridade 100) só no Desktop.
- Instalador Calamares (BIOS e UEFI). Ao terminar a instalação, o Calamares e o `clover-install` são removidos do sistema instalado.
- Tema Clover Fluent (padrão) e Clover Breath (base Manjaro Breath) disponíveis; ícones CloverFluent e Breeze coloridos no Desktop.
- Sem telemetria, sem snap e sem Flatpak pré-instalado.
