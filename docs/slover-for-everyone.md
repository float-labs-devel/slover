# Slover For Everyone

**Português** | [English](en/slover-for-everyone.md)

Slover tem uma edição e um conjunto de pacotes para cada tipo de uso. A ideia é simples: em vez de instalar tudo e apagar depois, você escolhe o seu perfil e o Slover instala o conjunto certo.

## Perfis

No Desktop e no Summit (LTS), abra **Sucuri > Slover For Everyone** ou rode `slover-profile`:

| Perfil | Para quem | O que instala |
|---|---|---|
| `student` | Estudante | LibreOffice, Zotero, Anki, fontes de tipografia, PDF/OCR, Git, Python e ferramentas de programação |
| `developer` | Desenvolvedor | `float-labs-devel`, Podman rootless, buildah, skopeo, compose e wrappers `docker`/`docker-compose` configurados para SysVinit sem systemd; use `slover-dev shell` em qualquer projeto e `slover-dev setup docker` se preferir Docker |
| `office` | Escritório | LibreOffice com fontes compatíveis com Word, HomeBank, KeePassXC, PDF Arranger, OCRmyPDF, Tesseract e Simple Scan |
| `musician` | Produtor musical | Ardour, Audacity, Hydrogen, QjackCtl, JACK, PipeWire JACK, plugins LV2 (LSP e Calf) e permissões de tempo real |
| `gamer` | Jogador | `slover-gaming`, Wine, Winetricks, GameMode, Mesa Vulkan/OpenGL, ferramentas Vulkan, suporte a controles, MangoHud padrão e ajustes nativos SysVinit (`vm.max_map_count`, limites de descritores e grupos input/video/render) |
| `infra` | Infraestrutura e redes | nmap, tcpdump, Wireshark, sshfs, net-tools, dnsutils, ethtool, tmux e os helpers do Slover Server |

```bash
slover-profile --list            # lista os perfis
slover-profile --dry-run gamer   # mostra o comando exato, sem instalar
sudo slover-profile apply gamer  # instala o perfil
```

O perfil filtra os pacotes que não existem no repositório atual e avisa. Nada é instalado sem mostrar o comando antes. Depois de instalar, saia e entre de novo na sessão para os grupos novos (`audio`, `input`, `video`, `render`, `docker`) valerem. O perfil `developer` já deixa o Podman rootless e os wrappers `docker`/`docker-compose` prontos; para trocar para Docker, rode `sudo slover-dev setup docker` (ele remove o Podman para manter apenas um motor).

## Uma edição para cada uso

| Edição | ISO | Para quem |
|---|---|---|
| **Slover GNU/Linux** (Desktop) | `slover-amd64.iso` | Dia a dia no KDE Plasma 6: escritório, estudo, jogos, multimédia e desenvolvimento |
| **Slover Summit** | `slover-summit-amd64.iso` | Máquinas de trabalho, escolas e ambientes corporativos que querem só o kernel LTS e atualizações conservadoras |
| **Slover Lite Trinity** | `slover-lite-trinity-amd64.iso` | PCs antigos e atuais: Trinity Desktop com tema Slover Breath, trinity-slover-logo, slover-wave, Picom e Conky |
| **Slover Summit Lite Trinity** | `slover-summit-lite-trinity-amd64.iso` | Trinity leve com kernel LTS e LibreOffice Fresh |
| **Slover Lite OpenBox** | `slover-lite-openbox-amd64.iso` | OpenBox puro com tema Slover Breath, Polybar, Rofi, Dunst, Picom e Conky |
| **Slover Summit Lite OpenBox** | `slover-summit-lite-openbox-amd64.iso` | OpenBox + Polybar leve com kernel LTS e LibreOffice Fresh |
| **Slover Server** | `slover-server-amd64.iso` | Homelabs, servidores em produção, infra/redes: sem ambiente gráfico, com SSH, firewall e helpers de administração |

## O que todas as edições têm em comum

- Base **Devuan estável** (Excalibur, Debian 13 sem `systemd`) com **SysVinit** (runit opcional no Desktop pelo `slover-init`).
- Repositório APT do Slover assinado, com pin 600, e backports opt-in (prioridade 100) só no Desktop.
- Instalador Calamares (BIOS e UEFI). Ao terminar a instalação, o Calamares e o `slover-install` são removidos do sistema instalado.
- Tema Slover Fluent (padrão) e Slover Breath (base Manjaro Breath) disponíveis; ícones SloverFluent e Breeze coloridos no Desktop.
- Sem telemetria, sem snap e sem Flatpak pré-instalado.
