# 27.01 roadmap

Next steps for Slover on Slackware Current:

- **Repository:** keep `PACKAGE REQUIRED` complete and validate `slapt-get` dependency resolution in CI; publish `slover-install` to the repository too.
- **Installer:** test Slover installer under BIOS and UEFI in the QEMU smoke job; expand LUKS/LVM and multi-disk support; translate branding to pt-BR.
- **Curated packages:** browser, multimedia codecs, NVIDIA and container tools in the Slover repository.
- **Source repository:** configure and test `slapt-src`/`sbopkg` against the current SlackBuilds.org on the ISO.
- **Tools:** extend `slover` (POSIX sh) with `doctor`, `snapshot` and `backup`, keeping exit codes and pipe-friendly output.
- **Documentation:** keep pt-BR/en docs and the website in sync with every release.
