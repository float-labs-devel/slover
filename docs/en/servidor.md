# Floatix Server

[Português](../servidor.md) | **English**

**Floatix Server** is the edition for servers, homelabs and corporate environments. The base is **stable Devuan Excalibur** (Debian 13 without `systemd`), with SysVinit, LTS kernel and **no graphical environment**.

ISO: `floatix-server-amd64.iso` (hybrid BIOS + UEFI, live and installer).

## Included out of the box

- SSH (`openssh-server`), `ufw`, `fail2ban`, `cron`, `rsyslog`, `unattended-upgrades`, `borgbackup`.
- Text-mode networking through `network-manager` (`nmcli`/`nmtui`), with `nftables`/`ufw`.
- Tools: `tmux`, `screen`, `htop`, `ncdu`, `sysstat`, `lm-sensors`, `smartmontools`, `rsync`, `jq`, `git`, `gnupg`, `nfs-common`, `cifs-utils`, `sshfs`, `testdisk`, `gddrescue`.
- Firmware and CPU microcode, LTS kernel, `zram` and `floatix-bootcheck` (SysVinit).
- Signed Floatix APT repository with key and pin 600.

## Installation

On the live system, login is `floatix` and password is `floatix` (also shown in `/etc/issue` on the console). Run:

```bash
sudo floatix-server-install     # opens Calamares in minimal X11 (openbox), no desktop
```

Calamares partitions the disk (BIOS/UEFI), installs the system, configures user, keyboard, network and GRUB. At the end, the installer and the minimal X11 used by it are removed from the installed system. The system boots to a text console with SSH enabled.

## Commands (`floatix-server`)

Every command shows the exact command before running. Use `--dry-run` to only see the commands.

```text
floatix-server status                        overview (host, kernel, init, memory, SSH, firewall)
floatix-server doctor                        read-only health check
floatix-server service list                  /etc/init.d services and boot state
floatix-server service start|stop|restart|enable|disable NAME
floatix-server ssh status|enable|disable     SSH at boot
floatix-server ssh port 2222                 change port (drop-in in /etc/ssh/sshd_config.d)
floatix-server ssh root-login off            block direct root login
floatix-server firewall status|enable|disable
floatix-server firewall allow|deny|delete SPEC
floatix-server user list|add NAME [--sudo]|del NAME|passwd NAME
floatix-server share list|add PATH NAME|remove NAME   (Samba)
floatix-server homelab list|install APP|remove APP
floatix-server enterprise check|harden
floatix-server install                       open the installer (live mode)
```

### Homelab

`floatix-server homelab list` shows ready apps: `files` (Samba), `web` (nginx), `dns` (BIND), `dhcp` (ISC DHCP), `vpn` (WireGuard), `backup` (Borg), `media` (Transmission), `monitor` (Glances) and `print` (CUPS). `install` installs from APT, enables with `update-rc.d` and prints the next step.

### Enterprise

- `floatix-server enterprise check` lists what is missing for a more secure server.
- `floatix-server enterprise harden` applies:
  - SSH without root login, `MaxAuthTries 4`, no X11 forwarding;
  - network and kernel `sysctl` hardening (rp_filter, syncookies, redirects, dmesg_restrict);
  - `unattended-upgrades` enabled (through cron, without systemd);
  - `ufw` denying incoming traffic by default with SSH allowed.

Test a new SSH login before closing the current session.

## Why it is not just Debian Server

- No `systemd`: SysVinit, `update-rc.d` and `/etc/init.d` everywhere.
- Floatix theme, GRUB, MOTD, repository and identity ready.
- Sysadmin, homelab and enterprise helpers in one command, all with `--dry-run`.
- LTS kernel and conservative updates (no backports by default).
- `floatix-doctor` and an installer with Floatix branding.

## Build

```bash
make build-server
bash scripts/verify-repo.sh --iso dist/floatix-server-amd64.iso
```
