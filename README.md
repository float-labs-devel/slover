# Clover GNU/Linux

Clover é um sistema feito para quem quer usar o computador no dia a dia sem brigar com o sistema. A base é o **Devuan Excalibur estável** (Debian 13 sem `systemd`), com **KDE Plasma 6** no Desktop e **SysVinit** em todas as edições, mantendo o `apt`, os repositórios do Devuan e as ferramentas do Debian a funcionar como esperado.

## Edições (Clover For Everyone)

| Edição | ISO | Para quem |
|---|---|---|
| **Clover GNU/Linux** (Desktop) | `clover-amd64.iso` | Dia a dia no KDE Plasma 6: escritório, estudo, jogos, multimédia e desenvolvimento |
| **Clover Summit** | `clover-summit-amd64.iso` | Máquinas de trabalho, escolas e empresas: só kernel LTS e atualizações conservadoras |
| **Clover Server** | `clover-server-amd64.iso` | Homelabs e servidores em produção: sem ambiente gráfico, SSH, firewall e helpers de sysadmin, homelab e enterprise |

Cada edição tem o seu build (`make build`, `make build-summit`, `make build-server`) e o seu workflow de CI. Veja [Clover For Everyone](docs/clover-for-everyone.md), [Clover Server](docs/servidor.md) e [Clover Summit](docs/lts.md).

A ideia aqui não é inventar modas nem reescrever o Linux do zero: é entregar uma base limpa, previsível e auditável, com as ferramentas práticas que costumam faltar na primeira hora. O Clover é uma distro profissional e divertida, feita para a comunidade de hardware livre e software livre: roda bem em PCs antigos e atuais, usa padrões abertos e mantém o controle nas suas mãos.

## O que importa no uso diário

- **KDE Plasma 6 pronto a usar:** Dolphin (com lixeira, rede, MTP/SFTP e miniaturas), Konsole, Kate, Spectacle, Gwenview, Okular, Ark, KCalc, monitor do sistema, impressoras e scanners (CUPS, Print Manager, Simple Scan, SANE e Avahi). As Configurações do Sistema cobrem monitores, energia, Bluetooth, discos SMART, Thunderbolt, firewall (UFW), tarefas agendadas (cron), tablet, atualizações, cor de monitor, Flatpak e menu. BlueZ e firmware Bluetooth, firmware de áudio SOF e GPU AMD, emoji Noto, touchpads Synaptics, NTFS e portal XDG completam a base enxuta.
- **Tema Clover Breath por padrão:** cores originais do Manjaro Breath, ícones Breeze com o logo do Clover nos menus Iniciar, decoração Breeze, tema GTK Breath, splash padrão do KDE Clover Breath e papel de parede Emerald Coast no desktop e no SDDM. O GRUB 2 usa o Bamboo bem mais escuro, só com o logo e o nome Clover GNU/Linux. Os ícones Breeze coloridos (`breeze-icon-theme`) vêm na base, com o logo do Clover em todos os `start-here*` (menus Iniciar, Kickoff, Kicker e Dashboard). O `clover-look` alterna entre Clover Breath (claro/escuro, padrão) e Breeze (claro/escuro). A base é o Devuan Excalibur estável, com backports opcionais (prioridade 100).
- **Loja de aplicações funcional:** o KDE Discover usa o catálogo AppStream do Debian Trixie ajustado para o Devuan (`clover-store-catalog`) e suporta Flatpak/Flathub quando ativado.
- **Sessão X11 (`kwin-x11`):** o SDDM expõe apenas a sessão `plasmax11`; sessões Wayland são removidas com `dpkg-divert`.
- **Trabalho e documentos offline:** a ação *Work and documents* da Central Clover instala LibreOffice (com inglês e pacote de português), fontes compatíveis com Word (Carlito, Caladea e Liberation), HomeBank, KeePassXC, PDF Arranger, `qpdf`, `ocrmypdf` com Tesseract, Simple Scan e utilitários Poppler. O Firefox ESR inclui a pasta inicial *Work & Study*, e extras como ONLYOFFICE e Zoom entram por Flatpak.
- **Desenvolvimento e multimédia no APT:** repositórios assinados e metapacotes cobrem `clover-devel` (GCC/G++, Clang/LLD, `make`, `cmake`, `ninja`, GDB, Rust, Python 3, Node.js/npm, `git`, `jq`, `shellcheck`), `clover-multimedia` (VLC, MPV, Audacity, FFmpeg, HandBrake, `yt-dlp`, GStreamer), `clover-vscode` e `clover-vscodium` (sem telemetria), tudo atualizável via `apt upgrade`.
- **Init sob controlo:** ISO única (`clover-amd64.iso`) com **SysVinit** por defeito e `runit` opcional via `clover-init set runit` (cria entrada no GRUB mantendo o arranque SysVinit intacto).
- **Tipografia e ecrã de início coerentes:** alinhamento de fontes entre KDE, GTK 3/4, Konsole e Firefox, perfil de baixo contraste no Konsole e sincronização do papel de parede do Plasma com o SDDM (`clover-wallpaper-sync`).
- **Central Clover com transparência:** `central-clover` tem barra lateral à esquerda com categorias e contadores, e uma grade de cartões de componentes para drivers (NVIDIA, Wi-Fi Broadcom, firmware), kernel, `zram` (`lz4`), TRIM, energia, software e configurações. Sem logo gigante; cada ação apresenta o comando antes de executar e regista *logs* em `/var/log/clover/`. As Boas-vindas usam uma grade de ícones com atalhos para a Central, Loja, Yogurt, Ajuda, Recuperação, Configurações, arquivos, navegador e terminal.
- **Longevidade em hardware antigo:** ajustes de memória, `watchdog` e Baloo desligados, entrada com `nomodeset` e kernel LTS no GRUB para máquinas de 10 a 15 anos. Em MacBooks, teclado, *touchpad*, brilho e vídeo funcionam de início, com teclas F1 a F12 diretas.
- **Instalação direta:** o instalador Calamares instala e depois se remove do sistema instalado (junto com o `clover-install`). Padrões iniciais em US, UTC e `en_US.UTF-8` (ajustáveis no instalador ou depois), sem regras artificiais de palavra-passe.
- **Clover For Everyone:** perfis prontos com `clover-profile`: estudante, escritório, músico, gamer e infraestrutura/redes.
- **Desligar, energia e temperatura:** `zramswap` com `swapoff` limitado, serviço `clover-shutdown` e `logind.conf` do elogind para desligar/reiniciar sem travar; `power-profiles-daemon` sob SysVinit com `clover-power` (`status`, `set`, `thermal`); `clover-thermal` reduz calor em MacBooks e Wi-Fi Broadcom (power save de áudio/Wi-Fi, piso seguro de ventoinha via `applesmc`).
- **Conky do Clover:** 6 presets prontos (sistema, rede, relógio, processos, energia e armazenamento) em cartões transparentes, sem caixa, alinhados à direita e empilhados como uma sidebar. O **Conky Manager 2** (`clover-conky` / `conky-manager2`) permite marcar vários presets na janela, aplicar os selecionados ou aplicar todos de uma vez, com início automático dos presets ativos e exportação para `~/.conky/Clover/`.
- **Apps adaptativos:** as janelas dos apps Clover (Central, Yogurt, Conky Manager 2, Ajuda, Boas-vindas, Doctor, Snapshot e Recuperação) se ajustam à área útil do monitor; a barra lateral da Central recolhe para ícones em janelas estreitas e o Conky Manager 2 atualiza o estado a cada dois segundos. O `clover-thermal` no modo `auto` adapta o power save do Wi-Fi à fonte de energia (bateria ou tomada) e aumenta o piso de ventoinha em MacBooks quando a temperatura passa de 72 C.
- **Clover Snapshot:** `clover-snapshot` (janela GTK 3 e CLI) cria uma ISO live inicializável BIOS/UEFI do sistema atual, como o MX Snapshot, com nome, versão, saída, `/home` opcional, exclusões e compressão zstd/xz. O Clover vira uma base sólida para distros derivadas.
- **Kernel Liquorix opcional:** `clover-liquorix` adiciona o repositório upstream assinado `liquorix.net`, um pin e o comando `clover-liquorix status|install|remove`; a Central Clover traz a ação **Kernel Liquorix (baixa latência)** e o kernel padrão continua no GRUB.
- **Central com ações dinâmicas:** ações novas podem ser adicionadas por arquivos JSON em `/usr/share/clover/central/actions.d/`, `/etc/clover/central-actions.d/` e `~/.config/clover/central-actions.d/`, sem editar o `central-clover`.

Ferramentas incluídas (com `--text` ou `--dry-run` quando aplicável): `central-clover`, `clover-welcome`, `clover-help`, `clover-services`, `clover-init`, `clover-look`, `clover-doctor`, `clover-rescue`, `clover-install`, `clover-update`, `clover-desktop-sync`, `clover-migrate`, `clover-typography-sync`, `clover-wallpaper-sync`, `clover-conky`, `conky-manager2`, `clover-snapshot`, `clover-liquorix`, `clover-power`, `clover-thermal`, `yogurt` e `yogurt-gui` (além de `powerprofilesctl`).

## Equipe e créditos

- **floatingskies:** fundador e desenvolvedor principal
- **Gugamineyt13:** co-fundador e tester
- **Narayanls:** tester
- **Casual Knowledge Group (Fluxer):** principal divulgador, comunidade em https://fluxer.gg/EFkj5lJ9

Veja também [Equipe e créditos](docs/creditos.md) e a seção de equipe no site.

**Versão atual:** `26.12.23` (esquema `AA.MM.x`: ano/mês + hotpatch, sem codinome; próximo hotpatch: `26.12.24`). Projeto: `https://github.com/clover-devel/clover` · site (repositório separado): `https://clover-devel.github.io/site/` (`https://github.com/clover-devel/site`) · repositório APT assinado: `https://clover-devel.github.io/clover/debian` (`excalibur main`).

## Baixar e gravar

| Ficheiro | Descrição |
|---|---|
| `clover-amd64.iso` | Desktop: ISO híbrida (BIOS e UEFI), *live* e instalador, SysVinit (`runit` opcional) |
| `clover-summit-amd64.iso` | Clover Summit: Desktop com kernel LTS e atualizações conservadoras |
| `clover-server-amd64.iso` | Clover Server: sem ambiente gráfico, SSH, helpers de sysadmin/homelab/enterprise |

```bash
sudo dd if=clover-amd64.iso of=/dev/sdX bs=4M status=progress oflag=sync
