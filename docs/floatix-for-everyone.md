# Floatix For Everyone

**Português** | [English](en/floatix-for-everyone.md)

Floatix tem uma edição e um conjunto de pacotes para cada tipo de uso. A ideia é simples: em vez de instalar tudo e apagar depois, você escolhe o seu perfil e o Floatix instala o conjunto certo.

## Perfis

No Desktop e no Summit (LTS), abra **Sucuri > Floatix For Everyone** ou rode `floatix-profile`:

| Perfil | Para quem | O que instala |
|---|---|---|
| `student` | Estudante | LibreOffice, Zotero, Anki, fontes de tipografia, PDF/OCR, Git, Python e ferramentas de programação |
| `developer` | Desenvolvedor | `floatix-devel`, Podman rootless, buildah, skopeo, compose e wrappers `docker`/`docker-compose` configurados para SysVinit sem systemd; use `floatix-dev shell` em qualquer projeto e `floatix-dev setup docker` se preferir Docker |
| `office` | Escritório | LibreOffice com fontes compatíveis com Word, HomeBank, KeePassXC, PDF Arranger, OCRmyPDF, Tesseract e Simple Scan |
| `musician` | Produtor musical | Ardour, Audacity, Hydrogen, QjackCtl, JACK, PipeWire JACK, plugins LV2 (LSP e Calf) e permissões de tempo real |
| `gamer` | Jogador | `floatix-gaming`, Wine, Winetricks, GameMode, Mesa Vulkan/OpenGL, ferramentas Vulkan, suporte a controles, MangoHud padrão e ajustes nativos SysVinit (`vm.max_map_count`, limites de descritores e grupos input/video/render) |
| `infra` | Infraestrutura e redes | nmap, tcpdump, Wireshark, sshfs, net-tools, dnsutils, ethtool, tmux e os helpers do Floatix Server |

```bash
floatix-profile --list            # lista os perfis
floatix-profile --dry-run gamer   # mostra o comando exato, sem instalar
sudo floatix-profile apply gamer  # instala o perfil
```

O perfil filtra os pacotes que não existem no repositório atual e avisa. Nada é instalado sem mostrar o comando antes. Depois de instalar, saia e entre de novo na sessão para os grupos novos (`audio`, `input`, `video`, `render`, `docker`) valerem. O perfil `developer` já deixa o Podman rootless e os wrappers `docker`/`docker-compose` prontos; para trocar para Docker, rode `sudo floatix-dev setup docker` (ele remove o Podman para manter apenas um motor).

## Uma edição para cada uso

| Edição | ISO | Para quem |
|---|---|---|
| **Floatix GNU/Linux** (Desktop) | `floatix-amd64.iso` | Dia a dia no KDE Plasma 6: escritório, estudo, jogos, multimédia e desenvolvimento |
| **Floatix Summit** | `floatix-summit-amd64.iso` | Máquinas de trabalho, escolas e ambientes corporativos que querem só o kernel LTS e atualizações conservadoras |
| **Floatix Lite Trinity** | `floatix-lite-trinity-amd64.iso` | PCs antigos e atuais: Trinity Desktop com tema Floatix Breath, trinity-floatix-logo, floatix-wave, Picom e Conky |
| **Floatix Summit Lite Trinity** | `floatix-summit-lite-trinity-amd64.iso` | Trinity leve com kernel LTS e LibreOffice Fresh |
| **Floatix Lite OpenBox** | `floatix-lite-openbox-amd64.iso` | OpenBox puro com tema Floatix Breath, Polybar, Rofi, Dunst, Picom e Conky |
| **Floatix Summit Lite OpenBox** | `floatix-summit-lite-openbox-amd64.iso` | OpenBox + Polybar leve com kernel LTS e LibreOffice Fresh |
| **Floatix Server** | `floatix-server-amd64.iso` | Homelabs, servidores em produção, infra/redes: sem ambiente gráfico, com SSH, firewall e helpers de administração |

## O que todas as edições têm em comum

- Base **Devuan estável** (Excalibur, Debian 13 sem `systemd`) com **SysVinit** (runit opcional no Desktop pelo `floatix-init`).
- Repositório APT do Floatix assinado, com pin 600, e backports opt-in (prioridade 100) só no Desktop.
- Instalador Calamares (BIOS e UEFI). Ao terminar a instalação, o Calamares e o `floatix-install` são removidos do sistema instalado.
- Tema Floatix Fluent (padrão) e Floatix Breath (base Manjaro Breath) disponíveis; ícones FloatixFluent e Breeze coloridos no Desktop.
- Sem telemetria, sem snap e sem Flatpak pré-instalado.
