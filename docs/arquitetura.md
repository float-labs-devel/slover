# Arquitetura e pacotes

**Português** | [English](en/arquitetura.md)

## Estrutura do repositório

```text
.
├── .github/workflows/
│   ├── build-iso.yml                   # verify, build da ISO Desktop, smoke em QEMU, release
│   ├── build-iso-summit.yml            # verify, build da ISO Slover Summit, release
│   ├── build-iso-server.yml            # verify, build da ISO Slover Server, release
│   ├── build-iso-trinity.yml           # verify, build da ISO Slover Lite Trinity, release
│   ├── build-iso-summit-trinity.yml    # verify, build da ISO Slover Summit Lite Trinity, release
│   ├── build-iso-openbox.yml           # verify, build da ISO Slover Lite OpenBox, release
│   ├── build-iso-summit-openbox.yml    # verify, build da ISO Slover Summit Lite OpenBox, release
│   ├── build-iso-netinstall.yml        # verify, build da ISO Slover Netinstall, release
│   └── build-repo.yml                  # verify, rebuild upstream, publica APT assinado no Pages (float-labs-devel/slover)
├── org-profile/
│   └── profile/README.md               # perfil da organização float-labs-devel (publicado em float-labs-devel/.github)
├── site/
│   ├── index.html                      # site oficial (fonte do repositório separado float-labs-devel/site)
│   ├── assets/                         # CSS, JS, logo, capturas e wallpapers do site
│   ├── build.py                        # gera public/ com placeholders preenchidos
│   └── .github/workflows/pages.yml     # workflow do site no repositório float-labs-devel/site
├── config/
│   ├── editions/{desktop,summit,server,trinity,summit-trinity,openbox,summit-openbox}.env  # edições: nome, ISO, kernel, lista de pacotes
│   ├── packages.list                   # lista enxuta de pacotes APT do Desktop/Summit (sem systemd, snap ou PIM)
│   ├── packages-trinity.list           # lista do Slover Lite Trinity / Summit Lite Trinity
│   ├── packages-openbox.list           # lista do Slover Lite OpenBox / Summit Lite OpenBox
│   ├── packages-server.list            # lista do Slover Server (sem DE, SSH, firewall, Calamares)
│   ├── sources.list                    # Devuan Excalibur + updates + security + non-free-firmware
│   ├── excalibur-backports.list        # backports (equivalente Devuan do trixie-backports)
│   ├── apt-preferences                 # pinning 100 do backports
│   └── devuan-archive-keyring.gpg      # chave do arquivo Devuan (usada com signed-by nos scripts)
├── packaging/
│   ├── slover-base-config/             # identidade, sysctl, zram SysVinit, skel, wallpapers, logos
│   ├── slover-magic/                   # Sucuri, doctor, services, help, welcome, install
│   ├── yogurt/                   # Yogurt: gerenciador de pacotes APT (CLI + GUI GTK 3)
│   ├── slover-archive-keyring/         # chave pública do repositório APT
│   ├── slover-repo/                    # fonte APT assinada + pin 600
│   ├── slover-apt-guard/               # hook APT que protege a base
│   ├── slover-edition/                 # auxiliar de release (apply-release/apply-edition)
│   ├── slover-desktop-release/         # identidade Slover Desktop + pacotes do desktop
│   ├── slover-summit-release/          # identidade Slover Summit (LTS) + LibreOffice Fresh
│   ├── slover-server-release/          # identidade Slover Server + helpers de servidor
│   └── slover-server/                  # slover-server (sysadmin/homelab/enterprise) e slover-server-install
├── repo/
│   ├── slover-archive-keyring.gpg      # chave pública (privada no secret do GitHub)
│   └── slover.list                     # linha APT para usuários
├── upstream/
│   ├── rebuild.conf                    # pacote|patches|descrição
│   └── patches/{nano,fastfetch,htop,tmux,tree}/  # patches +slover1
├── scripts/
│   ├── 01-debootstrap.sh               # baixa debootstrap Devuan, minbase, fontes APT
│   ├── 02-chroot-setup.sh              # pacotes APT, .deb locais via dpkg, locales, update-rc.d, limpeza
│   ├── 03-build-iso.sh                 # limpeza final, SquashFS zstd, manifest, policy, ISO híbrida, SHA256SUMS
│   ├── make-local-pkgs.sh              # constrói os .deb locais a partir de packaging/
│   ├── edition.sh                      # carrega config/editions/<edição>.env
│   ├── build.sh                        # orquestrador (root, trap de umount seguro; SLOVER_EDITION=desktop|summit|server)
│   ├── verify-repo.sh                  # lint, empacotamento, políticas, dry-run, ISO e repo APT
│   ├── publish-site.sh                 # exporta site/ para float-labs-devel/site
│   ├── migrate-to-float-labs-devel.sh      # migração floatingskies -> float-labs-devel (dry-run/--apply)
│   ├── fix-old-repo-url.sh             # migra slover.list/pin antigos para float-labs-devel.github.io
│   ├── smoke-iso.sh                    # boot da ISO em QEMU até o marcador (SysVinit)
│   ├── build-repo.sh                   # monta e assina o repositório APT
│   └── rebuild-upstream.sh             # recompila upstream com patches (+sloverN)
├── docs/                               # esta documentação
├── Makefile
└── README.md
```

## Pacotes `.deb` locais

Construídos por `scripts/make-local-pkgs.sh` com `dpkg-deb --root-owner-group`, permissões padrão e `Installed-Size` calculado. São instalados no chroot com `dpkg -i` e publicados no repositório APT.

### `slover-base-config`

- `DEBIAN/control`, `conffiles`, `preinst`, `postinst`, `postrm`.
- `/etc/os-release`, `/usr/lib/os-release`, `/etc/issue`, `/etc/issue.net`, `/etc/motd` e `/etc/lsb-release`: único conflito com `base-files`. O `preinst` usa `dpkg-divert --package slover-base-config --divert <arquivo>.debian --rename`; o `postrm` remove o divert e devolve os originais.
- `/etc/default/grub.d/99-slover-branding.cfg`: `GRUB_DISTRIBUTOR="Slover"`, `GRUB_THEME="/boot/grub/themes/slover/theme.txt"`, `GRUB_DEFAULT=0` com `GRUB_SAVEDEFAULT=false` (sempre inicia a primeira entrada e evita o erro `sparse file not allowed` do `grubenv` em btrfs, ZFS ou LVM), `GRUB_DISABLE_OS_PROBER=false` (outros sistemas no menu) e parâmetros `zswap.enabled=0 nowatchdog` (o `postinst` roda `update-grub`). O tema fica em `/boot/grub/themes/slover/` (`theme.txt` só com logo e nome Slover GNU/Linux, `background.jpg` do Bamboo bem mais escuro, 1920x1080 em baseline SOF0 seguro para o GRUB, fontes Zilla Slab `.pf2`, painel translúcido e seleção teal do Breath, barra de timeout); a ISO live usa o mesmo tema.
- `/etc/default/zramswap`, `/etc/init.d/zramswap`, `/etc/init.d/slover-bootcheck`: zram (lz4, 75% da RAM, fallback lz4 ou zstd) e marcador de boot; o `postinst` habilita com `update-rc.d`.
- `/etc/sysctl.d/99-slover.conf`, `/etc/sudoers.d/slover-live` (0440), `/etc/live/config.conf.d/10-slover.conf`, `/etc/sddm.conf.d/10-slover.conf`, `/etc/xdg/baloofilerc`, `/etc/flatpak/remotes.d/flathub.flatpakrepo`.
- `/etc/initramfs-tools/hooks/slover-hardware` e `/etc/modprobe.d/slover-macbook.conf`: módulos de MacBook (teclado SPI, touchpad, SMC, gmux) e GPUs Intel, AMD e NVIDIA no initramfs; `hid_apple fnmode=2`. A etapa 02 regenera os initrds depois dos pacotes locais.
- `/etc/xdg/kdeglobals` e `/etc/xdg/ksplashrc`: o Quick Settings usa Slover Breath / Slover Breath Light / Slover Breath Dark e o splash padrão do KDE é o Slover Breath (`Theme=org.slover.breath.desktop`).
- `/etc/skel/`: `.config/kdeglobals` com `ColorScheme=SloverBreath`, `[Icons] Theme=breeze` e keys de tipografia em `[General]` (Noto Sans 10, 96 DPI, `hintslight`, RGB), `.config/kwinrc` com `library=org.kde.breeze`, `.config/gtk-3.0/settings.ini`, `.config/gtk-4.0/settings.ini`, `.config/gtk-2.0/gtkrc` e `.gtkrc-2.0` com tema `Breath`, `gtk-application-prefer-dark-theme=false` e ícones Breeze, `.config/konsolerc` (`DefaultProfile=Slover.profile`), o autostart das boas-vindas e ícones da área de trabalho (`central-slover`, `slover-store` para o KDE Discover, `slover-help`, `slover-rescue` e `slover-install`). KDE e SDDM usam o tema Breeze como base, com os assets Slover Breath (Manjaro Breath adaptado) e o logo do Slover; não há `appletsrc` nem layout de painel próprio.
- `/etc/fonts/conf.d/99-slover-hinting.conf`, `/etc/gtk-3.0/settings.ini` e `/etc/gtk-4.0/settings.ini`: hinting leve e RGB subpixel iguais em KDE, GTK 3/4, Konsole e Firefox. `/etc/sysctl.d/99-slover-foundation.conf` aplica hardening conservador do kernel cedo no boot (`slover-bootcheck`), e os serviços `polkitd` e `apparmor` são habilitados no boot.
- `/usr/share/konsole/Slover.profile` e `SloverLowContrast.colorscheme`: perfil do Konsole com contraste baixo.
- `/usr/share/plasma/desktoptheme/breeze-{light,dark}/plasmarc`: contraste discreto e transparência adaptativa no papel de parede (instalados com `dpkg-divert`; o `postrm` remove o divert), com `defaultWallpaperTheme=Slover-coast-of-emerald`.
- `/usr/share/wayland-sessions/*.desktop`: o `preinst` desvia todas as sessões Wayland com `dpkg-divert --rename` para `*.slover-disabled`, então o SDDM oferece só o Plasma X11 (`plasmax11.desktop`, com `kwin-x11`). O `postrm` devolve os arquivos.
- Gerenciadores de login por edição: KDE/Summit usam SDDM (`plasmax11.desktop`); Slover Lite Trinity usa TDM (`tdm-trinity`, `/etc/trinity/tdm/tdmrc` com autologin live desligado na instalação e `/etc/skel/.dmrc` com `Session=slover-trinity`); Slover Lite OpenBox usa LightDM pré-configurado (`/etc/lightdm/lightdm.conf.d/10-slover.conf`, sessão `slover-openbox`, e `/etc/lightdm/lightdm-gtk-greeter.conf.d/10-slover.conf` com Slover Breath). O `02-chroot-setup.sh` habilita `sddm`, `tdm` ou `lightdm` conforme a edição; o `calamares-postinstall.sh` e o instalador simples removem o autologin live do gerenciador correto e mantêm o SDDM intacto nas edições KDE.
- `/usr/lib/firefox-esr/distribution/policies.json`: pasta de favoritos **Work & Study** no Firefox ESR (Google, Gmail, Drive, Maps, Wikipedia, GitHub, Stack Overflow e YouTube), para qualquer país.
- `/usr/share/themes/{Breath,Breath-Dark}` (GTK 3/2; os temas Slover, Slover-Dark, Raspberry, Raspberry-Dark, Pop e Pop-Dark foram removidos), `/usr/share/color-schemes/` (SloverBreath e SloverBreathDark com as cores originais de BreathLight/BreathDark, além de BreathLight, BreathDark e extras), `/usr/share/plasma/desktoptheme/` (breath*, SloverBreath*), `/usr/share/plasma/look-and-feel/` (org.manjaro.breath*, org.slover.breath*), `/usr/share/pixmaps/`, `/usr/share/icons/` (hicolor e os ícones do Slover dentro do breeze e do breeze-dark, via `dpkg-divert` no preinst; todos os `start-here*` (normais, `-symbolic` e tamanhos 16 a 96, inclusive 48) são links para `slover-logo.png`/`slover-logo.svg`). O tema de ícones Breeze colorido vem do pacote `breeze-icon-theme` (`kf6-breeze-icon-theme`) na lista de pacotes; o `postinst` atualiza o cache de ícones.

### `slover-desktop-release`, `slover-summit-release`, `slover-server-release`

Cada pacote de release identifica uma edição e conflita com os outros dois
(apenas um por sistema). O pacote puxa os pacotes que a edição precisa,
define `os-release`, `lsb-release`, `issue`, `motd`, GRUB, `/etc/slover-release`
e `/etc/slover/edition` via `/usr/lib/slover/apply-release` e pode ser trocado
com `slover-convert desktop|summit|server`. O `slover-server-release` permite
migrar um servidor para desktop com `slover-convert desktop`.

### `slover-edition`

- Gerado por `make-local-pkgs.sh` com a identidade da edição (`EDITION`, `EDITION_NAME`, `EDITION_KIND`) em `/usr/lib/slover/edition`. O `postinst` ajusta `NAME`, `PRETTY_NAME` e `SLOVER_EDITION` em `/etc/os-release` e `/usr/lib/os-release`, `DISTRIB_DESCRIPTION`/`DISTRIB_ID` em `/etc/lsb-release` e grava `/etc/slover/edition`. No Server, remove `displaymanager` da sequência do Calamares (não há DM).

### `slover-server`

- `/usr/local/bin/slover-server` (Python 3): `status`, `doctor`, `service`, `ssh`, `firewall`, `user`, `share`, `homelab`, `enterprise check|harden` e `install`; tudo com `--dry-run` e sem `systemctl`. `/usr/local/bin/slover-server-install` inicia o Calamares no console (X11 mínimo com openbox). `/etc/profile.d/slover-server.sh` mostra a dica de login. O `postinst` habilita `ssh`, `cron` e `fail2ban` com `update-rc.d`.

### `slover-magic`

- `/opt/am/`: núcleo do AM (ivan-hc/AM, GPL-3.0-or-later, commit fixado em `UPSTREAM`): `APP-MANAGER` e os módulos `database.am`, `install.am`, `management.am` e `template.am`. O wrapper `/usr/local/bin/am` exporta `AMSYNC=1` (o núcleo do AM atualiza com o pacote `slover-magic`; os apps AppImage continuam atualizando com `am -u --apps`) e executa `/opt/am/APP-MANAGER`. O `slover-am` (Python 3 + GTK 3, tema nativo) é a ação **Apps AppImage (AM + AM-GUI)** da Central: instala/atualiza e abre o AM-GUI, atualiza todos os apps AppImage, abre o AM no terminal e remove o AM-GUI.
- `/usr/local/bin/`: `central-slover` (inclui as ações App store (Discover) e Work and documents), `slover-welcome`, `slover-help`, `slover-services`, `slover-rescue` (Python 3 + GTK 3, tema nativo), `slover-init` (SysVinit padrão; runit opcional com `/etc/service`, `sv` e retorno seguro), `slover-terminal` (escolhe o terminal usado por Sucuri/apps), `slover-apparmor` (AppArmor status/hardening), `slover-firewall` (UFW + hardening de rede), `slover-enterprise-gui` (GTK 3 + Slover-UI), `slover-sound` (centro de áudio GTK 3: saídas, microfones, programas, modos, perfis e equalizador PipeWire de 6 bandas, inspirado no BigSound), `slover-themes` (GTK 3: temas, layouts e papéis de parede para Plasma 6 e TDE, inspirado no BigLinux Themes GUI), `slover-look` (Slover Light/Dark e Breeze/Breeze Dark ao vivo em Plasma, Trinity, OpenBox, GTK 2/3/4 com modo escuro e telas de login; motor em `/usr/lib/slover/slover_theme.py`), `slover-magic-cmd`, `slover-doctor`, `slover-install`, `slover-update`, `slover-desktop-sync`, `slover-migrate` (atualiza, faz backup de `/etc` e sincroniza sem reinstalar; `--rollback` restaura), `slover-migrate-lite` (nas edições Lite, desativa/desinstala o SDDM e instala/configura o TDM ou o LightDM; `--check`/`--dry-run`), `slover-typography-sync`, `slover-wallpaper-sync`, `slover-update-check` (aviso diário de atualizações no login), `slover-backup` (backup da pasta pessoal em tar.gz), `slover-language` (escolha en/pt-BR), `slover_i18n.py` e, no pacote `yogurt`, `yogurt` (CLI unificado APT/Flatpak/Homebrew/AM + build GitHub/GitLab) e `yogurt-gui` (GUI GTK 3) (catálogo pt-BR e leitura de `~/.config/slover/language`; padrão neutro `en`).
- `/usr/share/applications/slover-wallpaper-sync.desktop`: atalho "Usar wallpaper do Plasma no SDDM".
- A loja é o KDE Discover (`plasma-discover`, do APT via PackageKit), com o atalho `slover-store.desktop` na área de trabalho. O backend Flatpak entra pela ação Flatpak + Flathub.
- `/usr/share/applications/*.desktop` e `/etc/xdg/autostart/slover-update-check.desktop` (aviso diário de atualizações).
- Dependências: `zenity`, `bash`, `python3`, `python3-gi`, `gir1.2-gtk-3.0`, `coreutils`, `apt`. Recomenda: `polkitd`, `kdialog`, `konsole` (o `slover-magic-cmd` usa Konsole, terminal TDE, `x-terminal-emulator` ou `lxterminal` quando disponível).

### `slover-calamares`

- Depende de `calamares`, `bash`, `rsync`. Conflita e substitui `calamares-settings-debian`.
- `/etc/calamares/settings.conf` e os módulos (`welcome`, `partition`, `unpackfs`, `mount`, `machineid`, `fstab`, `displaymanager`, `bootloader`, `users`, `packages`, `finished`, `shellprocess@slover-postinstall`), mais a identidade em `/etc/calamares/branding/slover/`
- Por edição, o `02-chroot-setup.sh` ajusta o Calamares da ISO: o seletor `netinstall` (e o `update_db` do módulo `packages`) só fica na ISO Slover Netinstall, e nas edições Lite o módulo `displaymanager` (que só conhece SDDM) sai da sequência, pois o TDM/LightDM é configurado pelo pós-instalação. O `netinstall.conf` traz os grupos Slover Lite/Summit Lite Trinity e OpenBox (sem Plasma/SDDM) e o repositório Trinity assinado é incluído na ISO Netinstall para esses grupos. (logo `slover-logo.png`, wordmark `slover-wordmark.png`, `show.qml` com 6 telas de apresentação usando `slover-wordmark.png`, a fonte Zilla Slab com licença OFL em `fonts/`, recursos, Yogurt unificado e dicas úteis, cores teal originais do Breath; telas verificadas visualmente em render Qt Quick offscreen).
- `/usr/local/bin/slover-store-catalog` (em `slover-magic`): baixa os dados AppStream do Debian trixie para `/var/lib/swcatalog`, troca o componente do sistema por `org.devuan.devuan`, baixa os ícones e roda `appstreamcli refresh-cache --force`. Chamado no build da ISO (etapa 02), no `slover-migrate` e na ação "Atualizar catálogo da Loja" da Central.
- `/usr/lib/slover/calamares-postinstall.sh`: limpeza pós-instalação (remove sobras do live, autologin, sudoers do live, reativa os serviços com `update-rc.d`, regenera o GRUB).

### Papéis de parede

- Os 47 papéis de parede do Slover vêm em `slover-base-config`, em `/usr/share/backgrounds/slover/`. Todos têm entrada no seletor comum do KDE em `/usr/share/wallpapers/Slover*` (incluindo Coast of Emerald, Emerald Coast, Bliss, Lake, Foxy, Yosemite Valley Daytime/Nighttime, Noronha, Snowfall e Sugarloaf); os temas `SloverBreath`, `SloverBreathDark` e `SloverBreathLight` não duplicam os pacotes e usam `defaultWallpaperTheme=Slover-coast-of-emerald`. No Trinity, o papel de parede padrão é o `slover-wave` (em `/usr/share/backgrounds/slover-breath/slover-wave.jpg` e ligado em `/opt/trinity/share/wallpapers/slover-wave.jpg`), e o Foxy também aparece em `/opt/trinity/share/wallpapers/slover-foxy.jpg` e no Slover Themes; no OpenBox, o `feh` usa o papel escolhido (padrão `slover-coast-of-emerald.jpg`) e o menu permite trocar entre os wallpapers do Slover, inclusive Foxy. Os wallpapers do Manjaro Breath (Bamboo, Bamboo at Night, North e Foreland, com variantes escuras) ficam em `/usr/share/backgrounds/breath/` e em `/usr/share/wallpapers/{Bamboo,Bamboo_at_Night,North,Foreland}`; o **Coast of Emerald** é o padrão da distro, do GRUB 2, do SDDM, do Plasma e da splash. O `metadata.json` traz `Id` igual ao nome da pasta, `Name`, `License` e `Authors` (Unsplash License para as fotos do Unsplash, MIUI Stock para as imagens MIUI 12.5 Stock e Slover Project para as imagens do projeto). As imagens antigas em PNG viraram JPG em `slover-*.jpg`; os nove wallpapers da raiz do projeto (Bliss, Coast of Emerald, Emerald Coast, Lake, Noronha, Snowfall, Sugarloaf e Yosemite Valley Daytime/Nighttime) têm 5376x3024. Não existe pacote extra de wallpapers.

### Metapacotes

- `slover-desktop`, `float-labs-devel`, `slover-design`, `slover-extras`, `slover-gaming`, `slover-multimedia`, `slover-rescue`: só declaram `Depends` e ficam publicados no repositório APT. `yogurt` traz o núcleo `/usr/lib/slover/yogurt/yogurt_core.py` (parser unificado de APT, Flatpak, Homebrew e AM + geração de `.deb` de releases GitHub/GitLab), o CLI `yogurt` e o GUI `yogurt-gui` (Python 3 + GTK 3, tema nativo, estilo Pamac/Shelly), com ação na Sucuri > Software e atalho `yogurt-gui.desktop`.
- `slover-vscode` e `slover-vscodium`: trazem `/etc/apt/sources.list.d/vscode.sources` (ou `vscodium.sources`) e a chave em `/usr/share/keyrings/` (conffiles), com `postinst`/`postrm` rodando `apt-get update`. Os editores em si (`code` e `codium`) vêm dos repositórios oficiais assinados e são instalados por `apt` (ou pela ação da Central). O `slover-extras` não depende de pacotes específicos de um país.

### `slover-archive-keyring`

- Instala `/usr/share/keyrings/slover-archive-keyring.gpg` (a chave pública do repositório).

### `slover-repo`

- `/etc/apt/sources.list.d/slover.list` com `signed-by=/usr/share/keyrings/slover-archive-keyring.gpg`.
- `/etc/apt/preferences.d/99-slover-repo`: `Pin: origin float-labs-devel.github.io`, `Pin-Priority: 600`.

### `slover-apt-guard`

- `/etc/apt/apt.conf.d/99slover-guard` (`DPkg::Pre-Install-Pkgs`).
- `/usr/lib/slover/apt-guard`: bloqueia instalar ou atualizar `systemd`, `systemd-sysv`, `systemd-resolved`, `libpam-systemd`, `snapd` e `kde-full`; bloqueia remover ou purgar `sysvinit-core`, `initscripts`, `sysv-rc`, `eudev`, `elogind`, `libpam-elogind`, `live-config-sysvinit`, `slover-base-config`, `slover-magic` e `slover-archive-keyring`. Para permitir de propósito, use `SLOVER_ALLOW_BREAK=1`.

## Por que não existe `overlay/` copiado por cima

Antes, um diretório `overlay/` era copiado direto para o chroot. Isso sobrescreve arquivos de pacotes sem avisar o dpkg, e esse é um erro comum em derivadas. Hoje:

- toda mudança pertence a um pacote;
- o build só copia fontes APT na etapa 01 e instala `.deb` na etapa 02;
- o `verify-repo.sh` falha se algum script voltar a copiar `overlay/` para o chroot.

## Regras com a base Debian/Devuan

- Fontes: só `http://deb.devuan.org/merged` (`excalibur`, `excalibur-updates`, `excalibur-security`, `excalibur-backports`). Nada de `testing`, `sid`, `unstable` ou mistura com Debian puro.
- Backports: `Pin: release n=excalibur-backports`, `Pin-Priority: 100`.
- `deb-src` só em lista temporária nos scripts de rebuild upstream, com `signed-by` da chave Devuan versionada em `config/`.
- Sem `curl | sh`, sem `apt-mark hold`, sem `trusted=yes` ou `AllowInsecure`.
- O `verify-repo.sh` confere tudo isso no CI.

## Limpeza da imagem

Antes do `mksquashfs` (etapas 02 e 03):

- `apt autoremove --purge`, `apt clean`, listas e caches do APT;
- `/usr/share/doc`: mantém só `copyright`;
- remove `man`, `info`, `groff`, `lintian` e completions;
- locales de mensagens: só `pt_BR`, `pt`, `en`, `en_US` e `C`;
- limpa `/tmp`, `/var/tmp`, logs, `machine-id` e `resolv.conf`.

## Arquivos gerados

| Arquivo | Onde | Conteúdo |
|---|---|---|
| `slover-amd64.iso` | `dist/` | ISO híbrida BIOS+UEFI com SysVinit (runit opcional pelo `slover-init`) |
| `SHA256SUMS` | `dist/` | a ISO, `packages.manifest` e `backports.policy` |
| `packages.manifest` | `dist/` e `/.disk/packages.manifest` na ISO | pacotes instalados, versões e arquitetura |
| `backports.policy` | `dist/` e `/.disk/backports.policy` na ISO | fontes, pinning 100 e regras |
| repositório APT | branch `gh-pages` de `float-labs-devel/slover` | `debian/dists/excalibur`, `debian/pool/main`, chave, `slover.list`, `apt.html`, `index.html` curto |
| site oficial | repositório separado `float-labs-devel/site` (Pages) | `https://float-labs-devel.github.io/site/` (`index.html` + `assets/`) |

## Identidade visual

- Marca principal: ícone `slover-logo` (pixmaps e hicolor 256/512) e `distributor-logo.png`.
- Tux com trevo: ícone `slover-tux` do hicolor (boas-vindas). O Calamares usa o wordmark `slover-wordmark.png`.
- Assinatura Slover: `slover-wordmark.png`.
- Papel de parede padrão: **Coast of Emerald**, em `/usr/share/backgrounds/slover/slover-coast-of-emerald.jpg` e no pacote KDE comum `/usr/share/wallpapers/Slover-coast-of-emerald`. O `slover-base-config` define o fundo do tema Breeze do SDDM (`theme.conf.user`, `/usr/share/sddm/themes/breeze/Coast-of-Emerald.jpg`), o fundo do GRUB 2, a splash do KDE e o papel de parede padrão do Plasma (`org.kde.breeze.desktop/contents/defaults`, com `dpkg-divert`). O `slover-desktop-sync` migra o padrão antigo (Bamboo e Emerald Coast) para o Coast of Emerald em instalações existentes, sem tocar em escolhas personalizadas; o `slover-migrate` sincroniza o SDDM depois dessa migração.
- Wallpapers do Slover: os 45 arquivos JPG/JPEG de `/usr/share/backgrounds/slover/` ficam em 45 pacotes comuns em `/usr/share/wallpapers/Slover*`, com o crédito no nome do arquivo e no `metadata.json`; os temas SloverBreath usam `defaultWallpaperTheme=Slover-coast-of-emerald`. No Trinity, o padrão é o `slover-wave` em `/usr/share/backgrounds/slover-breath/` e `/opt/trinity/share/wallpapers/slover-wave.jpg`, também exibido pelo TDM; no OpenBox, o `feh` usa o Coast of Emerald em `/usr/share/backgrounds/slover/`, que é o fundo do LightDM pré-configurado. Os wallpapers Breath (Bamboo, Bamboo at Night, North, Foreland) estão em `/usr/share/backgrounds/breath/` e `/usr/share/wallpapers/`, com créditos em `BREATH-NOTICE`.
- Proteções: `slover-apt-guard` instala o hook APT (`/etc/apt/apt.conf.d/99slover-guard` + `/usr/lib/slover/apt-guard`), o wrapper `/usr/local/bin/rm`, o `slover-safety` e as funções interativas `/etc/profile.d/slover-safety.sh`. O `slover-enterprise` (em `slover-magic`) reúne painel, auditoria e perfis office/server/homelab sobre `slover-server`, `slover-profile` e o APT, sempre com SysVinit.
- SVGs: `slover-logo.svg` e `distributor-logo.svg` contêm `slover-logo.png`; `slover-tux.svg` (hicolor) contém `slover-tux.png`. O PNG fica em base64 dentro de `<image>`. Os arquivos `*-symbolic.svg` são dinâmicos (`currentColor`).
