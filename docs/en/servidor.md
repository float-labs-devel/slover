# Slover Server

The **Server** edition (`slover-server-amd64.iso`) uses Slackware Current without a graphical environment (series `a ap d l n`), with SysVinit, `slapt-get`, `slackpkg`, `slapt-src` and `sbopkg`.

## Services

Slackware services live in `/etc/rc.d/rc.NAME`. To enable one at boot:

```bash
slover service list
slover service enable sshd       # chmod +x /etc/rc.d/rc.sshd
slover service start sshd
```

`slover-server-install` starts Slover installer on a minimal X11 session when the edition includes the installer; installation can also be done with Slackware commands (`setup`, `installpkg`).

## Useful commands

```bash
slover update && slover upgrade
slapt-get --search server
slover-doctor --text
slover-server              # server status and tools
```

The `slover-server` package requires `slover-base-config`, `bash`, `python3`, `openssh`, `dcron` and `sudo`.
