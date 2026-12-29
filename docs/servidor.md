# Slover Server

A edição **Server** (`slover-server-amd64.iso`) usa o Slackware Current sem ambiente gráfico (séries `a ap d l n`), com SysVinit, `slapt-get`, `slackpkg`, `slapt-src` e `sbopkg`.

## Serviços

Serviços do Slackware ficam em `/etc/rc.d/rc.NOME`. Para habilitar no boot:

```bash
slover service list
slover service enable sshd       # chmod +x /etc/rc.d/rc.sshd
slover service start sshd
```

O `slover-server-install` inicia o Slover installer em um X11 mínimo quando a edição tem o instalador; a instalação também pode ser feita com os comandos do Slackware (`setup`, `installpkg`).

## Comandos úteis

```bash
slover update && slover upgrade
slapt-get --search servidor
slover-doctor --text
slover-server              # status e ferramentas do servidor
```

O pacote `slover-server` depende de `slover-base-config`, `bash`, `python3`, `openssh`, `dcron` e `sudo`.
