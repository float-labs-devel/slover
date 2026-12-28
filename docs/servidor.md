# Floatix Server

**Português** | [English](en/servidor.md)

O **Floatix Server** é a edição para servidores, homelabs e ambientes corporativos. A base é o **Devuan Excalibur estável** (Debian 13 sem `systemd`), com SysVinit, kernel LTS e **sem ambiente gráfico**.

ISO: `floatix-server-amd64.iso` (híbrida BIOS + UEFI, live e instalador).

## O que vem pronto

- SSH (`openssh-server`), `ufw`, `fail2ban`, `cron`, `rsyslog`, `unattended-upgrades`, `borgbackup`.
- Rede por `network-manager` em modo texto (`nmcli`/`nmtui`), com `nftables`/`ufw`.
- Ferramentas: `tmux`, `screen`, `htop`, `ncdu`, `sysstat`, `lm-sensors`, `smartmontools`, `rsync`, `jq`, `git`, `gnupg`, `nfs-common`, `cifs-utils`, `sshfs`, `testdisk`, `gddrescue`.
- Firmware e microcódigo de CPU, kernel LTS, `zram` e `floatix-bootcheck` (SysVinit).
- Repositório APT do Floatix assinado, com chave e pin 600.

## Instalação

No live, o login é `floatix` e a senha é `floatix` (aparece também no `/etc/issue` do console). Rode:

```bash
sudo floatix-server-install     # abre o Calamares num X11 mínimo (openbox), sem DE
```

O Calamares cria partições (BIOS/UEFI), instala o sistema, configura usuário, teclado, rede e GRUB. Ao final, o instalador e o X11 mínimo usado por ele são removidos do sistema instalado. O sistema inicia em console de texto com SSH ativo.

## COMANDOS (`floatix-server`)

Todo comando mostra o comando exato antes de rodar. Use `--dry-run` para só ver os comandos.

```text
floatix-server status                        visão geral (host, kernel, init, memória, SSH, firewall)
floatix-server doctor                        checagem de saúde somente leitura
floatix-server service list                  serviços /etc/init.d e estado no boot
floatix-server service start|stop|restart|enable|disable NOME
floatix-server ssh status|enable|disable     SSH no boot
floatix-server ssh port 2222                 muda a porta (drop-in em /etc/ssh/sshd_config.d)
floatix-server ssh root-login off            bloqueia login direto como root
floatix-server firewall status|enable|disable
floatix-server firewall allow|deny|delete SPEC
floatix-server user list|add NOME [--sudo]|del NOME|passwd NOME
floatix-server share list|add CAMINHO NOME|remove NOME   (Samba)
floatix-server homelab list|install APP|remove APP
floatix-server enterprise check|harden
floatix-server install                       abre o instalador (modo live)
```

### Homelab

`floatix-server homelab list` mostra os apps prontos: `files` (Samba), `web` (nginx), `dns` (BIND), `dhcp` (ISC DHCP), `vpn` (WireGuard), `backup` (Borg), `media` (Transmission), `monitor` (Glances) e `print` (CUPS). O `install` instala pelo APT, habilita com `update-rc.d` e mostra o próximo passo.

### Enterprise

- `floatix-server enterprise check` lista o que falta para um servidor mais seguro.
- `floatix-server enterprise harden` aplica:
  - SSH sem login de root, `MaxAuthTries 4`, sem X11 forwarding;
  - `sysctl` de rede e kernel (rp_filter, syncookies, redirects, dmesg_restrict);
  - `unattended-upgrades` ligado (via cron, sem systemd);
  - `ufw` com entrada negada por padrão e SSH liberado.

Teste um login SSH novo antes de fechar a sessão atual.

## Por que não é só um Debian Server

- Sem `systemd`: SysVinit, `update-rc.d` e `/etc/init.d` em todo lugar.
- Tema, GRUB, MOTD, repositório e identidade Floatix prontos.
- Helpers de sysadmin, homelab e enterprise em um comando só, todos com `--dry-run`.
- Kernel LTS e atualizações conservadoras (sem backports por padrão).
- Um `floatix-doctor` e um instalador com a marca Floatix.

## Build

```bash
make build-server
bash scripts/verify-repo.sh --iso dist/floatix-server-amd64.iso
```
