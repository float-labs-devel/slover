# Purpose and philosophy

[Português](../proposito.md) | **English**

Floatix GNU/Linux is a Linux distribution for anyone. It is easy to test, install and configure. It has its own identity and lets you choose how the system boots.

The base is Devuan Excalibur (Debian 13 without systemd). Floatix does not replace the base: security updates, kernels, KDE Plasma 6, Firefox ESR and PipeWire still come from Devuan and Debian. Floatix only adds its own signed APT repository with project packages, simple tools and a few rebuilt upstream packages with patches (version `+floatixN`).

## Project ideas

1. **You choose the init.** SysVinit is the default. runit is one command away with `floatix-init`. The normal GRUB entry always boots SysVinit, so choosing another init never leaves the system unbootable. systemd is never required.
2. **Nothing breaks the base.** Only official Devuan sources and the signed Floatix repository are used. No mixing with `testing` or `sid`, no `curl | sh`, no unsigned repository.
3. **Everything goes through APT.** Floatix changes are local `.deb` packages registered by dpkg. The only file that can conflict is `/etc/os-release`, and it is handled with `dpkg-divert`. Nothing is overwritten without registration.
4. **Easy for everyone.** Most tasks are in Sucuri with simple text and large buttons. Floatix Breath and Breeze themes (light and dark) switch live without leaving the session. Tools use Python and GTK 3 with the native theme and always show the command before running.
5. **Hardware support.** Firmware and drivers (NVIDIA, Broadcom, Mesa/Vulkan, printers, Bluetooth, scanners, laptop batteries) install when needed from Sucuri.
6. **Light and without tracking.** KDE Plasma 6 without unrequested extras: Floatix Breath theme (based on Manjaro Breath), SDDM Breeze and lightweight KDE Discover (APT only), no PIM suite, no snap, no telemetry and no preinstalled Flatpak. The system is tuned for 10 to 15 year old PCs and modest laptops: zram with lz4 at 75% of RAM, memory tuning, `zswap.enabled=0 nowatchdog`, Baloo disabled, drivers for old graphics and MacBook keyboard/touchpad modules in the initramfs.
7. **Update without reinstalling.** `floatix-migrate` moves an existing installation to the current version: updates packages, ensures the signed repository and syncs the desktop without deleting files or preferences.
8. **Works for any country and language.** Defaults are neutral (English, US keyboard, UTC); language, keyboard and timezone are chosen in the installer or Settings. Tools speak neutral English and Brazilian Portuguese (pt-BR). Sucuri offers **Work and documents** (LibreOffice, Word-compatible fonts, HomeBank, KeePassXC, PDF Arranger, qpdf, OCRmyPDF, Tesseract, Simple Scan and Poppler) for any country without locking the system to one place. Apps Debian does not ship, such as ONLYOFFICE and Zoom, install from Flathub in one click without third-party websites.

## What Floatix is not

- It is not a Debian fork. Packages still come from Devuan and Debian.
- It is not a rolling release. It follows stable Excalibur and backports (priority 100, opt-in).
- It does not force an init or snap. The store is KDE Discover with APT; Flatpak is optional.
- The private repository signing key never lives in git. It is stored as a GitHub Actions secret.
