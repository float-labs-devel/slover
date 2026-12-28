# CI/CD (GitHub Actions)

[Português](../ci-cd.md) | **English**

All workflows live in `.github/workflows/`. Each ISO workflow installs validation tools, runs `scripts/verify-repo.sh --no-iso`, builds the ISO, checks size, runs the structural smoke test and publishes artifacts; on release tags it also creates a GitHub Release.

## `.github/workflows/build-iso.yml`

- Triggered on push to `main`, pull requests touching config/packaging/scripts/Makefile and workflow, manual dispatch, and tags `v*`.
- Jobs: `verify`, `build-iso` (Desktop ISO), `smoke-iso` (QEMU optional) and release upload. Similar workflows exist for Summit, Server, Lite Trinity, Summit Lite Trinity, Lite OpenBox, Summit Lite OpenBox and Netinstall.
- Desktop and Lite workflows also accept the `27.01.3-alfa` tag to publish the Desktop/Lite alpha line.

## `.github/workflows/build-repo.yml`

- Triggered on push to `main` and `alfa-27.01`, on tag `27.01.3-alfa`, and manual dispatch.
- Jobs: `verify` (main branch), `upstream` (rebuilds packages from `upstream/rebuild.conf` with `+floatixN`) and `publish`.
- `publish` checks out `main` at the root and `alfa-27.01` into `alfa-tree`, builds both components with:
  `bash scripts/build-repo.sh --out public --pool-extra upstream-pool --extra-tree alfa-tree --extra-component alfa --gpg-key "$KEYID"`
- Signs the repository with `CLOVER_GPG_PRIVATE_KEY`, verifies with `scripts/verify-repo.sh --no-iso --repo public`, and publishes to the `gh-pages` branch with `peaceiris/actions-gh-pages`.

## Secrets

- `CLOVER_GPG_PRIVATE_KEY`: private signing key. It is imported into a temporary `GNUPGHOME` that is deleted at the end of the job. It never lives in git.

### Rotating the key

1. Generate a new RSA 4096 key with `floatix-archive@users.noreply.github.com`.
2. Export the public key to `repo/floatix-archive-keyring.gpg` and `packaging/floatix-archive-keyring/usr/share/keyrings/floatix-archive-keyring.gpg` (with a new package `Version`).
3. Update the `CLOVER_GPG_PRIVATE_KEY` secret.
4. Push. The workflow rebuilds, signs with the new key and checks against the public key in git.

## GitHub Pages (APT and site in separate repositories)

1. **APT repository (`floatix-devel/floatix`)**: `gh-pages` publishes `/floatix/` (`https://floatix-devel.github.io/floatix/`). It holds APT files (`debian/`, `floatix.list`, `floatix-archive-keyring.gpg`, `InRelease`, `SHA256SUMS`, `packages.manifest`, `backports.policy`, `99-floatix-repo`), `apt.html` and a short `index.html` pointing to the site and `apt.html`. `build-repo.sh` no longer copies `site/` into `gh-pages`.
2. **Site (`floatix-devel/site`)**: separate repository with `index.html`, `assets/`, `build.py` and `.github/workflows/pages.yml`; published at `https://floatix-devel.github.io/site/`. The workflow reads `VERSION` from `floatix-devel/floatix`, counts lines from `packages.manifest`, runs `build.py` (fills `{{CLOVER_VERSION}}` and `{{REPO_PACKAGE_COUNT}}`) and deploys Pages. Source stays in `site/` here and is exported with `bash scripts/publish-site.sh --apply`.

## Migration from `floatingskies` to `floatix-devel`

`scripts/migrate-to-floatix-devel.sh` is dry-run by default; with `--apply` it rewrites old references, transfers the repository via `gh api`, pushes `main` and tags, publishes the site and organization profile and optionally runs `scripts/fix-old-repo-url.sh` to migrate existing installations.

## Running workflows manually

```bash
gh workflow run build-iso.yml -f squash_comp=zstd -f zstd_level=19 --repo floatix-devel/floatix
gh workflow run build-iso-trinity.yml -f squash_comp=zstd -f zstd_level=19 --repo floatix-devel/floatix
gh workflow run build-iso-openbox.yml -f squash_comp=zstd -f zstd_level=19 --repo floatix-devel/floatix
gh workflow run build-repo.yml --repo floatix-devel/floatix
gh run list --repo floatix-devel/floatix
gh run watch <run-id> --repo floatix-devel/floatix
```
