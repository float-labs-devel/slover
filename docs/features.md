# Recursos

## Base Slackware Current

- **SysVinit** com scripts em `/etc/rc.d/`; sem systemd.
- Pacotes `.txz` gerenciados pelo `pkgtools` (`installpkg`, `removepkg`, `upgradepkg`).
- **slapt-get** configurado para o Slackware Current e para o repositório Slover (`/etc/slapt-get/slapt-getrc`).
- **slackpkg** com `/etc/slackpkg/mirrors` apontando para o espelho do Slackware Current.
- **slapt-src** e **sbopkg** para compilar pacotes do SlackBuilds.org (`.txz`).

## Repositório Slover

- Indexado no formato Slackware: `PACKAGES.TXT`, `PACKAGES.TXT.gz`, `MANIFEST.bz2`, `FILELIST.TXT`, `CHECKSUMS.md5`.
- **PACKAGE REQUIRED** preenchido para cada pacote Slover (a partir de `config/package-requires`/`install/slack-required`), permitindo ao `slapt-get` resolver e instalar dependências.
- Inclui `slapt-get`, `slapt-src` e `sbopkg` em `slover/`.
- Assinatura GPG opcional (`CHECKSUMS.md5.asc` + `GPG-KEY`) no CI.

## Utilitário `slover` e configuração

- `/usr/bin/slover` em shell POSIX: `install`/`get`, `remove`, `update`, `upgrade`, `search`, `info`, `list`, `service` (`list/status/start/stop/restart/enable/disable`), `version`, `conf`.
- Saída limpa para pipes, códigos de saída 0/1/2 e leitura de pacotes pelo stdin.
- Configuração central em `/etc/slover/slover.conf` (`CHAVE=valor`): edição, ambiente gráfico, idioma, teclado, cor `#35bfa4`, caminho do `slapt-get` e diretório `/etc/rc.d`.
- Páginas de manual offline: `man slover`, `man slover.conf`.

## Instalador Slover installer adaptado ao Slackware

- Particionamento com KPMcore (ext4, xfs, btrfs, fat32, swap) e opção de apagar o disco.
- Descompacta `/live/rootfs.squashfs` no destino com `unpackfs`.
- Roda `installpkg -root /target` nos pacotes Slover `.txz` da ISO (`/slover/pkgs`).
- Gera initrd com `mkinitrd` (fallback `dracut`), instala GRUB em UEFI ou BIOS e grava `grub.cfg`.
- Remove o Slover installer e o antigo `slover-install` após a instalação.

## Aplicativos e ferramentas

- **Sucuri (`central-slover`)**: central de controle em Python + GTK 3.
- **Yogurt (CLI e GUI)**: backend nativo `slapt-get` + `/var/log/packages`, gera pacotes `.txz`.
- **Slover Sound**: centro de áudio GTK 3 com PipeWire/WirePlumber e redução de ruído.
- **Slover Themes / Slover Look / Slover Fluent**: temas claro/escuro e paleta teal `#35bfa4`.
- **slover-update**: usa `slapt-get --update`, `--upgrade` e `--clean`.
- **slover-services**: gerencia serviços em `/etc/rc.d`.
- **slover-doctor**, **slover-rescue**, **slover-snapshot**, **slover-power**, **slover-backup**: diagnóstico, recuperação, snapshot, energia e backup.
- **yogurt**: também suporta Flatpak, Homebrew, AM e releases GitHub/GitLab.

## Edições

Desktop (KDE Plasma 6), Lite (Xfce, estilo Salix/SLAX), Server (sem ambiente gráfico) e Netinstall (mínimo com `slapt-get`).
