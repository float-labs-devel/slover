# Floatix GNU/Linux


**Português** | [English](README.en.md)

[Documentação em português](docs/README.md) | [English documentation](docs/en/README.md) | [Como contribuir](docs/contribuindo.md) | [Contributing](docs/en/contributing.md)
Floatix é um sistema feito para quem quer usar o computador no dia a dia sem brigar com o sistema. A base é o **Devuan Excalibur estável** (Debian 13 sem `systemd`), com **KDE Plasma 6** no Desktop e **SysVinit** em todas as edições, mantendo o `apt`, os repositórios do Devuan e as ferramentas do Debian a funcionar como esperado.

## Edições

- **Floatix GNU/Linux (Desktop)** e **Floatix Summit (LTS)**: edições **flagship** com KDE Plasma 6, tema Floatix Breath e o layout completo do Floatix.
- **Floatix Lite Trinity** e **Floatix Summit Lite Trinity**: Trinity Desktop (TDE R14.1.x) com tema Floatix Breath, login pelo TDM (Trinity Display Manager), logo `trinity-floatix-logo` no menu Iniciar e no Sobre do Trinity, wallpaper `floatix-wave`, Picom, Conky e dotfiles prontos. Sem KDE Plasma e sem SDDM.
- **Floatix Lite OpenBox** e **Floatix Summit Lite OpenBox**: OpenBox puro com tema Floatix Breath, login pelo LightDM pré-configurado, Polybar configurada, Rofi, Dunst, Picom, Conky e atalhos de qualidade de vida. Sem KDE Plasma e sem SDDM.
- **Servermaster**: servidor sem ambiente gráfico.
 (Floatix For Everyone)

| Edição | ISO | Para quem |
|---|---|---|
| **Floatix GNU/Linux** (Desktop) | `floatix-amd64.iso` | Dia a dia no KDE Plasma 6: escritório, estudo, jogos, multimédia e desenvolvimento |
| **Floatix Summit** | `floatix-summit-amd64.iso` | Máquinas de trabalho, escolas e empresas: só kernel LTS e atualizações conservadoras |
| **Floatix Lite Trinity** | `floatix-lite-trinity-amd64.iso` | Trinity Desktop (TDE R14.1.x) com TDM, tema Floatix Breath, logo trinity-floatix-logo, floatix-wave, Picom e Conky |
| **Floatix Summit Lite Trinity** | `floatix-summit-lite-trinity-amd64.iso` | Trinity com TDM, kernel LTS e LibreOffice Fresh |
| **Floatix Lite OpenBox** | `floatix-lite-openbox-amd64.iso` | OpenBox puro com LightDM pré-configurado, tema Floatix Breath, Polybar, Rofi, Dunst, Picom e Conky |
| **Floatix Summit Lite OpenBox** | `floatix-summit-lite-openbox-amd64.iso` | OpenBox + Polybar com LightDM, kernel LTS e LibreOffice Fresh |
| **Floatix Server** | `floatix-server-amd64.iso` | Homelabs e servidores em produção: sem ambiente gráfico, SSH, firewall e helpers de sysadmin, homelab e enterprise |

Cada edição tem o seu build (`make build`, `make build-summit`, `make build-trinity`, `make build-summit-trinity`, `make build-openbox`, `make build-summit-openbox`, `make build-server`) e o seu workflow de CI. Veja [Floatix For Everyone](docs/floatix-for-everyone.md), [Floatix Server](docs/servidor.md), [Floatix Summit](docs/lts.md) e [Build da ISO](docs/build.md).

A ideia aqui não é inventar modas nem reescrever o Linux do zero: é entregar uma base limpa, previsível e auditável, com as ferramentas práticas que costumam faltar na primeira hora. O Floatix é uma distro profissional e divertida, feita para a comunidade de hardware livre e software livre: roda bem em PCs antigos e atuais, usa padrões abertos e mantém o controle nas suas mãos.

## O que importa no uso diário

- **KDE Plasma 6 pronto a usar:** Dolphin (com lixeira, rede, MTP/SFTP e miniaturas), Konsole, Kate, Spectacle, Gwenview, Okular, Ark, KCalc, monitor do sistema, impressoras e scanners (CUPS, Print Manager, Simple Scan, SANE e Avahi). As Configurações do Sistema cobrem monitores, energia, Bluetooth, discos SMART, Thunderbolt, firewall (UFW), tarefas agendadas (cron), tablet, atualizações, cor de monitor, Flatpak e menu. BlueZ e firmware Bluetooth, firmware de áudio SOF e GPU AMD, emoji Noto, touchpads Synaptics, NTFS e portal XDG completam a base enxuta.
- **Tema Floatix Fluent por padrão:** o Desktop e o Summit usam o visual **Floatix Fluent** (Fluent KDE, Kvantum, Aurorae, ícones Fluent e GTK 3/4 recolhidos com a paleta verde-água do Floatix Breath `#35bfa4`), com papel de parede **Coast of Emerald** no Plasma. O **Floatix Light/Dark** (base Floatix Breath: cores originais do Manjaro Breath, ícones Breeze, decoração Breeze e GTK Breath) e o **Breeze/Breeze Dark** continuam disponíveis pelo `floatix-look` e pelo Floatix Themes, que também traz os layouts BigLinux. No Plasma, no GRUB 2 e no SDDM o papel de parede padrão é o Coast of Emerald (só com o logo e o nome Floatix GNU/Linux). Os ícones Breeze coloridos (`breeze-icon-theme`) vêm na base, com o logo do Floatix em todos os `start-here*` (menus Iniciar, Kickoff, Kicker e Dashboard). O `floatix-look` alterna entre Floatix Fluent/Fluent Dark (padrão), Floatix Light/Dark e Breeze/Breeze Dark, ao vivo em Plasma, Trinity, OpenBox, GTK 2/3/4 e telas de login. A base é o Devuan Excalibur estável, com backports opcionais (prioridade 100).
- **Loja de aplicações funcional:** o KDE Discover usa o catálogo AppStream do Debian Trixie ajustado para o Devuan (`floatix-store-catalog`) e suporta Flatpak/Flathub quando ativado.
- **Sessão X11 (`kwin-x11`):** o SDDM expõe apenas a sessão `plasmax11`; sessões Wayland são removidas com `dpkg-divert`.
- **Trabalho e documentos offline:** a ação *Work and documents* da Sucuri instala LibreOffice (com inglês e pacote de português), fontes compatíveis com Word (Carlito, Caladea e Liberation), HomeBank, KeePassXC, PDF Arranger, `qpdf`, `ocrmypdf` com Tesseract, Simple Scan e utilitários Poppler. O Firefox ESR inclui a pasta inicial *Work & Study*, e extras como ONLYOFFICE e Zoom entram por Flatpak.
- **Desenvolvimento e multimédia no APT:** repositórios assinados e metapacotes cobrem `floatix-devel` (GCC/G++, Clang/LLD, `make`, `cmake`, `ninja`, GDB, Rust, Python 3, Node.js/npm, `git`, `jq`, `shellcheck`), `floatix-multimedia` (VLC, MPV, Audacity, FFmpeg, HandBrake, `yt-dlp`, GStreamer), `floatix-vscode` e `floatix-vscodium` (sem telemetria), tudo atualizável via `apt upgrade`.
- **Init sob controlo:** ISO única (`floatix-amd64.iso`) com **SysVinit** por defeito e `runit` opcional via `floatix-init set runit` (valida o binário, regenera o initramfs e cria entrada no GRUB mantendo o arranque SysVinit intacto). O **Serviceman** (`floatix-services`) mostra o estado real, recarrega serviços, corrige permissões e links `rc*.d` e trabalha com os runlevels 2 a 5.
- **Tipografia e ecrã de início coerentes:** alinhamento de fontes entre KDE, GTK 3/4, Konsole e Firefox, perfil de baixo contraste no Konsole e sincronização do papel de parede do Plasma com o SDDM (`floatix-wallpaper-sync`).
- **Sucuri com transparência:** `central-floatix` tem barra lateral à esquerda com categorias e contadores, e uma grade de cartões de componentes para drivers (NVIDIA, Wi-Fi Broadcom, firmware), kernel, `zram` (`lz4`), TRIM, energia, software e configurações. Sem logo gigante; cada ação apresenta o comando antes de executar e regista *logs* em `/var/log/floatix/`. O Welcome usa uma grade de ícones com atalhos para a Sucuri, Loja, Yogurt, Ajuda, Firewatch, Configurações, arquivos, navegador e terminal.
- **Longevidade em hardware antigo:** ajustes de memória, `watchdog` e Baloo desligados, entrada com `nomodeset` e kernel LTS no GRUB para máquinas de 10 a 15 anos. Em MacBooks, teclado, *touchpad*, brilho e vídeo funcionam de início, com teclas F1 a F12 diretas.
- **Instalação direta:** o instalador Calamares instala e depois se remove do sistema instalado (junto com o `floatix-install`). No pós-instalação ele repara os links SysVinit, aplica os padrões US, UTC e `en_US.UTF-8` e grava os marcadores do sistema instalado. Depois, num módulo próprio com timeout separado (`shellprocess@floatix-hardware`), o `floatix-hardware` detecta CPU, GPU, Wi-Fi e Bluetooth e instala os drivers, firmware e microcódigo certos no sistema novo. O `floatix-hardware` só testa a rede por alguns segundos antes de começar e não mata o `apt-get` no meio; o limite total fica no módulo do Calamares. Falha de rede não aborta a instalação.
- **Floatix For Everyone:** perfis prontos com `floatix-profile`: estudante, escritório, músico, gamer e infraestrutura/redes.
- **Desligar, energia e temperatura:** `zramswap` com `swapoff` limitado, serviço `floatix-shutdown` e `logind.conf` do elogind para desligar/reiniciar sem travar; `power-profiles-daemon` sob SysVinit com `floatix-power` (`status`, `set`, `thermal`); `floatix-thermal` reduz calor em MacBooks e Wi-Fi Broadcom (power save de áudio/Wi-Fi, piso seguro de ventoinha via `applesmc`).
- **Conky do Floatix:** 6 presets prontos (sistema, rede, relógio, processos, energia e armazenamento) em cartões transparentes, sem caixa, alinhados à direita e empilhados como uma sidebar, com título na fonte cursiva **Z003** (`fonts-urw-base35`). O **Clonky** (`floatix-conky` / `conky-manager2`) permite marcar vários presets, escolher a fonte do texto e do título (incluindo cursivas) e a sombra (**sem sombra/só contorno**, **sombra leve** ou **com sombra**), com início automático e exportação para `~/.conky/Floatix/`.
- **Yogurt com lote e recomendados:** o Yogurt tem uma seção **Recomendados (Início)** com apps populares, busca imediata ao apertar Enter, filtro de gerenciador (Todos, APT, AM + Flatpak, AM, Flatpak, Homebrew), seleção múltipla na lista e na grade e um botão para instalar ou atualizar todos os pacotes selecionados; a aba **Atualizações** também tem **Atualizar todos**. O backend AM foi corrigido para ler o formato real do AM e instalar `bsdextrautils` (comando `column`) sem travar em perguntas.
- **Apps adaptativos:** as janelas dos apps Floatix (Sucuri, Yogurt, Clonky, Ajuda, Welcome, Medictwo, Snapshot e Firewatch) se ajustam à área útil do monitor; a barra lateral da Sucuri recolhe para ícones em janelas estreitas e o Clonky atualiza o estado a cada dois segundos. O `floatix-thermal` no modo `auto` adapta o power save do Wi-Fi à fonte de energia (bateria ou tomada) e aumenta o piso de ventoinha em MacBooks quando a temperatura passa de 72 C.
- **Floatix Snapshot:** `floatix-snapshot` (janela GTK 3 e CLI) cria uma ISO live inicializável BIOS/UEFI do sistema atual, como o MX Snapshot, com nome, versão, saída, `/home` opcional, exclusões e compressão zstd/xz. O Floatix vira uma base sólida para distros derivadas.
- **Kernel Liquorix opcional:** `floatix-liquorix` adiciona o repositório upstream assinado `liquorix.net`, um pin e o comando `floatix-liquorix status|install|remove`; a Sucuri traz a ação **Kernel Liquorix (baixa latência)** e o kernel padrão continua no GRUB.
- **Sucuri com ações dinâmicas:** ações novas podem ser adicionadas por arquivos JSON em `/usr/share/floatix/central/actions.d/`, `/etc/floatix/central-actions.d/` e `~/.config/floatix/central-actions.d/`, sem editar o `central-floatix`.

Ferramentas incluídas (com `--text` ou `--dry-run` quando aplicável): `central-floatix`, `floatix-welcome`, `floatix-help`, `floatix-services`, `floatix-init`, `floatix-look`, `floatix-doctor`, `floatix-rescue`, `floatix-install`, `floatix-update`, `floatix-desktop-sync`, `floatix-migrate`, `floatix-migrate-lite`, `floatix-typography-sync`, `floatix-wallpaper-sync`, `floatix-conky`, `conky-manager2`, `floatix-hardware`, `floatix-snapshot`, `floatix-liquorix`, `floatix-power`, `floatix-thermal`, `yogurt` e `yogurt-gui` (além de `powerprofilesctl`).

## Equipe e créditos

- **floatingskies:** fundador e desenvolvedor principal
- **Gugamineyt13:** co-fundador e tester
- **Narayanls:** tester
- **Casual Knowledge Group (Fluxer):** principal divulgador, comunidade em https://fluxer.gg/EFkj5lJ9

Veja também [Equipe e créditos](docs/creditos.md) e a seção de equipe no site.

**Versão atual:** `26.12.34` (esquema `AA.MM.x`: ano/mês + hotpatch, sem codinome; a série 26.12 é ativa e adaptável: recebe correções, novos recursos e apps e atualizações de segurança e add-ons; próxima série regular: `27.01.0`; próximo LTS: `27.06.0`; Summit 26.12 com suporte LTS até 27.06). Projeto: `https://github.com/floatix-devel/floatix` · site (repositório separado): `https://floatix-devel.github.io/site/` (`https://github.com/floatix-devel/site`) · repositório APT assinado: `https://floatix-devel.github.io/floatix/debian` (componente `main` = Summit LTS `26.12.34`; componente `alfa` = Desktop/Lite `27.01.3~alfa`, branch `alfa-27.01`, ativado por `floatix-upgrade-27.01`).

## Baixar e gravar

| Ficheiro | Descrição |
|---|---|
| `floatix-amd64.iso` | Desktop: ISO híbrida (BIOS e UEFI), *live* e instalador, SysVinit (`runit` opcional) |
| `floatix-summit-amd64.iso` | Floatix Summit: Desktop com kernel LTS e atualizações conservadoras |
| `floatix-lite-trinity-amd64.iso` | Floatix Lite Trinity: TDE com TDM, tema Floatix Breath, trinity-floatix-logo, floatix-wave, Picom e Conky |
| `floatix-summit-lite-trinity-amd64.iso` | Floatix Summit Lite Trinity: TDE com TDM, kernel LTS e LibreOffice Fresh |
| `floatix-lite-openbox-amd64.iso` | Floatix Lite OpenBox: OpenBox puro com LightDM, tema Floatix Breath, Polybar, Rofi, Dunst, Picom e Conky |
| `floatix-summit-lite-openbox-amd64.iso` | Floatix Summit Lite OpenBox: OpenBox + Polybar com LightDM, kernel LTS e LibreOffice Fresh |
| `floatix-server-amd64.iso` | Floatix Server: sem ambiente gráfico, SSH, helpers de sysadmin/homelab/enterprise |

```bash
sudo dd if=floatix-amd64.iso of=/dev/sdX bs=4M status=progress oflag=sync
