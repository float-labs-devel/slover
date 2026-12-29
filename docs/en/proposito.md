# Purpose

Slover GNU/Linux is a fork of Clover based on **Slackware Current**. It keeps Slackware's UNIX philosophy: SysVinit, services in `/etc/rc.d/`, plain-text configuration and `.txz` packages managed by `pkgtools`. On top, it adds everyday ease of use:

- `slapt-get` and `slackpkg` configured for Slackware Current and the Slover repository;
- a Slackware/slapt-get repository with `PACKAGE REQUIRED` metadata for real dependency resolution, plus `slapt-src` and `sbopkg`;
- the POSIX sh `slover` helper and central configuration in `/etc/slover/slover.conf`, with offline man pages (`man slover`, `man slover.conf`);
- a Slover installer installer adapted to Slackware (partitioning, `installpkg` on the target, `mkinitrd`/`dracut`, GRUB BIOS/UEFI);
- Python + GTK 3 tools (Sucuri, Yogurt, Slover Sound, Slover Themes, Slover Power) as an optional graphical layer over the same files and commands.

There is no systemd. The goal is a Slackware distribution that is easy for newcomers without hiding how the system works.
