# Contributing to Floatix GNU/Linux

**English** | [Português](../contribuindo.md)

Thank you for helping Floatix. This guide shows where things live, how to test changes and how to release them safely.

## Repository map

| Path | What lives here |
|---|---|
| `packaging/` | Sources of every local `.deb` package (`DEBIAN/` + files). Edit tools here. |
| `config/` | Parent package lists, Devuan sources, apt preferences and edition definitions (`config/editions/`). |
| `scripts/` | ISO build, package builder, repository builder, verification and release scripts. |
| `upstream/` | `rebuild.conf` and patches for upstream packages built as `<version>+floatixN`. |
| `site/` | Source of the official website (published to `floatix-devel/site`). `site/index.html` is pt-BR, `site/en/index.html` is English. |
| `docs/` | Documentation in Portuguese; `docs/en/` has the English translation. |
| `repo/` | Public archive keyring and `floatix.list`. |
| `.github/workflows/` | CI: ISO builds, APT repository and site publishing. |
| `org-profile/` | Source of the `floatix-devel` organization profile. |

## Where to change what

- **Tool behavior or UI text:** `packaging/floatix-magic/usr/local/bin/` (`central-floatix` is Sucuri; `floatix_i18n.py` has pt-BR strings; `floatix_ui.py` is shared UI).
- **Default theme, skeleton files, wallpapers:** `packaging/floatix-base-config/`.
- **Lite Trinity:** `packaging/floatix-trinity/`; **Lite OpenBox:** `packaging/floatix-openbox/`.
- **Calamares installer:** `packaging/floatix-calamares/`.
- **Package lists per edition:** `config/packages.list`, `config/packages-trinity.list`, `config/packages-openbox.list`, `config/packages-server.list` and `config/editions/*.env`.
- **Website copy:** both `site/index.html` and `site/en/index.html` (keep both languages in sync).
- **Documentation:** Portuguese file in `docs/` and English mirror in `docs/en/` (keep both in sync).

## Local checks

```bash
bash scripts/check-release.sh          # version consistency across packages, site and docs
bash scripts/verify-repo.sh --no-iso   # lint, packaging, policies, dry-runs and site checks
python3 -m py_compile <changed-python-script>
bash -n <changed-shell-script>
```

Remove any `__pycache__` created by tests before committing. `verify-repo.sh` checks for stray images at the repository root; keep source images inside `packaging/`.

## Building packages and testing

```bash
bash scripts/make-local-pkgs.sh /tmp/floatix-pkgs
ls /tmp/floatix-pkgs
# inspect a package:
dpkg-deb -c /tmp/floatix-pkgs/floatix-magic_*.deb
# test installing on a disposable system or build the ISO:
sudo make build
make verify
```

To test a single binary without installing, run it with `PYTHONDONTWRITEBYTECODE=1`, `--dry-run` or `--text` when available (for example `CLOVER_LANG=en python3 packaging/floatix-themes/usr/local/bin/floatix-themes --dry-run apply-layout modern`).

## Repository line rules

- `main` is the **Summit LTS 26.12.34** line and APT component `main`.
- `alfa-27.01` is the **Desktop/Lite 27.01.3~alfa** line and APT component `alfa`.
- Changes for the LTS line go to `main`; changes for the alpha line go to `alfa-27.01` (and later merge to `main` when 27.01 becomes stable).
- Never put alpha versions in `main`. Verify `check-release.sh` and the APT checks before pushing.

## Commit and release conventions

- Write clear commits in Portuguese or English, one topic per commit.
- Use project identity: `git -c user.name='Floatix GNU/Linux' -c user.email='floatix@localhost' commit ...`.
- Do not add co-authorship trailers for this project.
- Release flow: bump versions, update docs and site, run `check-release.sh` and `verify-repo.sh`, build packages/ISOs, commit, tag (`v26.12.x` on `main`, `27.01.3-alfa` on `alfa-27.01`) and push the branch and tag.
- Never commit private signing keys. The repository key lives in the `CLOVER_GPG_PRIVATE_KEY` GitHub secret.

## Documentation and translation

- New docs must exist in Portuguese (`docs/<name>.md`) and English (`docs/en/<name>.md`), linked from both indexes.
- Use simple sentences and active voice. Keep commands and package names unchanged.
- Site text must be updated in both `site/index.html` and `site/en/index.html`.

## Reporting bugs and suggesting features

Open a GitHub issue with: edition, Floatix version, `floatix-doctor --text` output when relevant, steps to reproduce and what you expected. Hardware tests, translations and small pull requests are welcome.
