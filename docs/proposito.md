# Propósito

O Slover GNU/Linux é um fork do Clover baseado no **Slackware Current**. Ele mantém a filosofia UNIX do Slackware: SysVinit, serviços em `/etc/rc.d/`, configuração em texto puro e pacotes `.txz` gerenciados pelo `pkgtools`. Por cima, oferece facilidades de uso diário:

- `slapt-get` e `slackpkg` configurados para o Slackware Current e para o repositório Slover;
- repositório Slackware/slapt-get com `PACKAGE REQUIRED` para resolução real de dependências, além de `slapt-src` e `sbopkg`;
- utilitário POSIX sh `slover` e configuração central em `/etc/slover/slover.conf`, com páginas de manual offline (`man slover`, `man slover.conf`);
- instalador Slover installer adaptado ao Slackware (particionamento, `installpkg` no destino, `mkinitrd`/`dracut`, GRUB BIOS/UEFI);
- ferramentas próprias em Python + GTK 3 (Sucuri, Yogurt, Slover Sound, Slover Themes, Slover Power) como camada gráfica opcional sobre os mesmos arquivos e comandos.

Não há systemd. O objetivo é ser uma distro Slackware fácil para quem vem de outras distros, sem esconder como o sistema funciona.
