# APT repository and upstream rebuilds

[Português](../repositorio-apt.md) | **English**

Floatix has its own signed APT repository published on GitHub Pages.

- **URL:** `https://floatix-devel.github.io/floatix/debian`
- **Suite:** `excalibur` (Trixie base). **Components:** `main` (Summit LTS **26.12.34**) and `alfa` (Desktop/Lite **27.01.3~alfa**). **Architecture:** `amd64`
- **Main repository:** `https://github.com/floatix-devel/floatix`
- **APT branch:** `gh-pages`, published by `.github/workflows/build-repo.yml`
- **Repository page:** `https://floatix-devel.github.io/floatix/`
- **Package list:** `https://floatix-devel.github.io/floatix/apt.html`
- **Official site (separate repository):** `https://floatix-devel.github.io/site/`
- **Old URL:** installations still using `https://floatingskies.github.io/floatix/debian` migrate with `sudo bash scripts/fix-old-repo-url.sh` or `sudo floatix-migrate`.

## LTS and alfa lines (separation)

- **`main`** publishes the **LTS 26.12.34** line from branch `main`. Summit uses `deb [...] .../debian excalibur main`.
- **`alfa`** publishes the **Desktop/Lite 27.01.3~alfa** line from branch `alfa-27.01`. Summit does not have `alfa` in its APT source, so `apt upgrade` never receives alpha packages.
- On stable Desktop/Lite (26.12.34), `sudo floatix-upgrade-27.01` enables `alfa` in the source (`excalibur main alfa`) and runs `dist-upgrade`; on Summit the script refuses and does not change the source.
- `build-repo.yml` checks out `main` at the root and `alfa-27.01` in `alfa-tree`, then runs `build-repo.sh --extra-tree alfa-tree --extra-component alfa`.

## What is in the repository

1. **Floatix packages (`packaging/`):**
   - `floatix-base-config`, `floatix-magic`, `floatix-calamares`, `floatix-archive-keyring`, `floatix-repo`, `floatix-apt-guard`;
   - metapackages: `floatix-desktop`, `floatix-extras`, `floatix-gaming`, `floatix-devel`, `floatix-design`, `floatix-multimedia`, `floatix-rescue`;
   - editors: `floatix-vscode` and `floatix-vscodium` (only key and signed source for Microsoft/VSCodium; `code` and `codium` are downloaded by APT from official repositories, with no snap and no large `.deb` in `gh-pages`);
   - indexes use `Acquire-By-Hash: yes` (`by-hash/SHA256` immutable `Packages*`) and `apt.html` lists every package and version.
2. **Upstream rebuilds (`upstream/rebuild.conf` and `upstream/patches/<package>/`):**
   - each package is rebuilt from Devuan Excalibur source with Floatix patches and gets version `<version>+floatix1`;
   - examples: `nano` with line numbers, autoindent, mouse, softwrap, smarthome, status bar (`set constantshow`), tabsize 4 and afterends defaults; `fastfetch` with the Floatix logo recognized by `ID=floatix`; `htop` showing process names without paths and highlighting new/changed processes; `tmux` with mouse, focus-events, 10000 line history and no systemd integration; `tree` with colours by default (respects `NO_COLOR` and pipes).

## Signing

- Key: **Floatix Archive Signing Key** (`floatix-archive@users.noreply.github.com`), RSA 4096, 5 year validity.
- Public fingerprint: `3AA0EACA866D31DE4ED14FD6C786C78AF852238B`.
- Public key in git: `repo/floatix-archive-keyring.gpg` and package `floatix-archive-keyring`.
- Private key: only in the `CLOVER_GPG_PRIVATE_KEY` GitHub Actions secret, never in git.
- Generated files: `Release`, `InRelease` (clearsign) and `Release.gpg`, with SHA256.
- `build-repo.sh` verifies the signature against the public key in git before accepting the repository.

## Using it on a system

```bash
# 1. public key
sudo wget -O /usr/share/keyrings/floatix-archive-keyring.gpg \
  https://floatix-devel.github.io/floatix/floatix-archive-keyring.gpg

# 2. APT source (signed-by required)
sudo wget -O /etc/apt/sources.list.d/floatix.list \
  https://floatix-devel.github.io/floatix/floatix.list

# 3. update and install
sudo apt update
sudo apt install floatix-repo floatix-apt-guard
```

On Floatix or Devuan you can also install `floatix-archive-keyring` and `floatix-repo`, which configure everything.

`floatix-repo` installs `/etc/apt/preferences.d/99-floatix-repo` with `Pin: origin floatix-devel.github.io` and `Pin-Priority: 600`. Floatix packages and `+floatixN` rebuilds install as normal updates without mixing with `testing` or `sid`. Backports remain at priority 100, only when requested.

On an existing installation, `sudo floatix-migrate` ensures the key and list, updates packages and syncs the desktop without reinstalling.

## Local repository build

```bash
make repo                          # repo-out/ unsigned (local test)
make repo GPG_KEY=<KEYID>          # signed (secret key already in gpg)
bash scripts/verify-repo.sh --no-iso --repo repo-out
```

Besides `.deb` files, the repository publishes `packages.manifest`, `backports.policy`, the `99-floatix-repo` pin rule and `SHA256SUMS`.

`scripts/build-repo.sh` accepts:

- `--out DIR`: output directory (default `repo-out`);
- `--pool-extra DIR`: include upstream rebuild `.deb` files;
- `--extra-tree DIR` and `--extra-component NAME` (default `alfa`): build packages from the alpha branch into `debian/pool/alfa` and generate the `alfa` index in the same suite;
- `--gpg-key KEYID` (or `CLOVER_GPG_KEY_ID`): sign `InRelease` and `Release.gpg`.

Without a key the script generates an unsigned `Release` and warns. The publish workflow requires signing and fails if the secret is missing. `build-repo.sh` also rejects editor `.deb` files (`code`/`codium`) and any file over 90 MB to stay within GitHub Pages limits.

## Available metapackages

```bash
sudo apt install floatix-desktop   # identity + Central + Calamares + repo + guard
sudo apt install floatix-extras    # LibreOffice Fresh + GIMP, Inkscape, Krita, Blender, Kdenlive, OBS + dev tools
sudo apt install floatix-gaming    # GameMode, MangoHud, GOverlay, vkBasalt, Vulkan/Mesa, Wine
sudo apt install floatix-devel     # GCC/Clang, cmake, ninja, gdb, Rust, Python, Node.js, git, jq
sudo apt install floatix-multimedia # VLC, MPV, Audacity, FFmpeg, HandBrake, yt-dlp, GStreamer
sudo apt install floatix-design    # Inkscape, GIMP, Krita and design tools
sudo apt install floatix-rescue    # GParted, TestDisk, ddrescue, smartmontools, Timeshift
```

## Adding a new upstream rebuild

1. Add the package to `upstream/rebuild.conf`.
2. Put patches in `upstream/patches/<package>/`.
3. Test locally with `scripts/rebuild-upstream.sh <package>` (or dry-run options).
4. Push to `main`; the workflow rebuilds and publishes `<version>+floatixN`.

## What `build-repo.yml` does

1. `verify`: runs `verify-repo.sh --no-iso` on `main`.
2. `upstream`: rebuilds packages from `upstream/rebuild.conf` with `+floatixN`.
3. `publish`: imports the signing key, builds both components (`main` and `alfa`), signs, verifies and deploys to `gh-pages`.
