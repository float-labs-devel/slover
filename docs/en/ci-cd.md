# CI/CD (GitHub Actions)

Workflows live in `.github/workflows/`.

## `build-iso.yml`

Runs on pushes to `main`, tags `v*`, pull requests touching `config/`, `packaging/`, `scripts/`, `Makefile` or the workflow itself, and on `workflow_dispatch`.

1. **verify**: installs validation tools and runs `scripts/verify-repo.sh --no-iso`.
2. **build-iso**: matrix with the 4 editions (`desktop`, `lite`, `server`, `netinstall`). Each job:
   - installs host dependencies (`xorriso`, `squashfs-tools`, `zstd`, BIOS/UEFI GRUB, OVMF, busybox);
   - caches Slackware Current packages per edition;
   - runs `scripts/build.sh` with the edition, ISO name and size limit from the matrix;
   - checks size and `SHA256SUMS` (`make check-size`);
   - validates the ISO layout (`scripts/verify-repo.sh --iso`);
   - uploads logs and publishes the ISO artifact.
3. **smoke-iso**: downloads the Desktop ISO and runs `scripts/smoke-iso.sh` in QEMU under BIOS and OVMF (UEFI).
4. **release**: on tags `v*`, attaches ISOs, `SHA256SUMS` and manifests to the GitHub release.

## `build-repo.yml`

Runs on pushes to `main`, tags and `workflow_dispatch`.

1. **verify**: runs `scripts/verify-repo.sh --no-iso`.
2. **build-repo**: builds the repository with `scripts/build-repo.sh` (Slover `.txz` packages with `PACKAGE REQUIRED`, `slapt-get`, `slapt-src`, `sbopkg`, `PACKAGES.TXT`, `MANIFEST.bz2`, `FILELIST.TXT`, `CHECKSUMS.md5` and optional GPG signature with `SLOVER_GPG_PRIVATE_KEY`) and publishes it to the `gh-pages` branch.

## Published URLs

- Repository: https://float-labs-devel.github.io/slover/slackware64/
- `slapt-getrc`: https://float-labs-devel.github.io/slover/slapt-getrc
- `PACKAGES.TXT`: https://float-labs-devel.github.io/slover/slackware64/PACKAGES.TXT

## Secrets

- `SLOVER_GPG_PRIVATE_KEY`: ASCII-armored private key to sign `CHECKSUMS.md5`. Without it, the repository is published unsigned.

## Local runs

```bash
bash scripts/verify-repo.sh --no-iso
bash scripts/build-repo.sh --out /tmp/slover-repo
make verify
```
