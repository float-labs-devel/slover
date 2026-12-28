# APT repository and upstream rebuilds

[Português](../repositorio-apt.md) | **English**

Clover has its own signed APT repository published on GitHub Pages.

- **URL:** `https://clover-devel.github.io/clover/debian`
- **Suite:** `excalibur` (Trixie base). **Components:** `main` (Summit LTS **26.12.33**) and `alfa` (Desktop/Lite **27.01.1~alfa**). **Architecture:** `amd64`
- **Main repository:** `https://github.com/clover-devel/clover`
- **APT branch:** `gh-pages`, published by `.github/workflows/build-repo.yml`
- **Repository page:** `https://clover-devel.github.io/clover/`
- **Package list:** `https://clover-devel.github.io/clover/apt.html`
- **Official site (separate repository):** `https://clover-devel.github.io/site/`
- **Old URL:** installations still using `https://floatingskies.github.io/clover/debian` migrate with `sudo bash scripts/fix-old-repo-url.sh` or `sudo clover-migrate`.

## LTS and alfa lines (separation)

- **`main`** publishes the **LTS 26.12.33** line from branch `main`. Summit uses `deb [...] .../debian excalibur main`.
- **`alfa`** publishes the **Desktop/Lite 27.01.1~alfa** line from branch `alfa-27.01`. Summit does not have `alfa` in its APT source, so `apt upgrade` never receives alpha packages.
- On stable Desktop/Lite (26.12.33), `sudo clover-upgrade-27.01` enables `alfa` in the source (`excalibur main alfa`) and runs `dist-upgrade`; on Summit the script refuses and does not change the source.
- `build-repo.yml` checks out `main` at the root and `alfa-27.01` in `alfa-tree`, then runs `build-repo.sh --extra-tree alfa-tree --extra-component alfa`.

## What is in the repository

1. **Clover packages (`packaging/`):**
   - `clover-base-config`, `clover-magic`, `clover-calamares`, `clover-archive-keyring`, `clover-repo`, `clover-apt-guard`;
   - metapackages: `clover-desktop`, `clover-extras`, `clover-gaming`, `clover-devel`, `clover-design`, `clover-multimedia`, `clover-rescue`;
   - editors: `clover-vscode` and `clover-vscodium` (only key and signed source for Microsoft/VSCodium; `code` and `codium` are downloaded by APT from official repositories, with no snap and no large `.deb` in `gh-pages`);
   - indexes use `Acquire-By-Hash: yes` (`by-hash/SHA256` immutable `Packages*`) and `apt.html` lists every package and version.
2. **Upstream rebuilds (`upstream/rebuild.conf` and `upstream/patches/<package>/`):**
   - each package is rebuilt from Devuan Excalibur source with Clover patches and gets version `<version>+clover1`;
   - examples: `nano` with line numbers, autoindent, mouse, softwrap, smarthome, status bar (`set constantshow`), tabsize 4 and afterends defaults; `fastfetch` with the Clover logo recognized by `ID=clover`; `htop` showing process names without paths and highlighting new/changed processes; `tmux` with mouse, focus-events, 10000 line history and no systemd integration; `tree` with colours by default (respects `NO_COLOR` and pipes).

## Signing

- Key: **Clover Archive Signing Key** (`clover-archive@users.noreply.github.com`), RSA 4096, 5 year validity.
- Public fingerprint: `3AA0EACA866D31DE4ED14FD6C786C78AF852238B`.
- Public key in git: `repo/clover-archive-keyring.gpg` and package `clover-archive-keyring`.
- Private key: only in the `CLOVER_GPG_PRIVATE_KEY` GitHub Actions secret, never in git.
- Generated files: `Release`, `InRelease` (clearsign) and `Release.gpg`, with SHA256.
- `build-repo.sh` verifies the signature against the public key in git before accepting the repository.

## Using it on a system

```bash
# 1. public key
sudo wget -O /usr/share/keyrings/clover-archive-keyring.gpg \
  https://clover-devel.github.io/clover/clover-archive-keyring.gpg

# 2. APT source (signed-by required)
sudo wget -O /etc/apt/sources.list.d/clover.list \
  https://clover-devel.github.io/clover/clover.list

# 3. update and install
sudo apt update
sudo apt install clover-repo clover-apt-guard
```

On Clover or Devuan you can also install `clover-archive-keyring` and `clover-repo`, which configure everything.

`clover-repo` installs `/etc/apt/preferences.d/99-clover-repo` with `Pin: origin clover-devel.github.io` and `Pin-Priority: 600`. Clover packages and `+cloverN` rebuilds install as normal updates without mixing with `testing` or `sid`. Backports remain at priority 100, only when requested.

On an existing installation, `sudo clover-migrate` ensures the key and list, updates packages and syncs the desktop without reinstalling.

## Local repository build

```bash
make repo                          # repo-out/ unsigned (local test)
make repo GPG_KEY=<KEYID>          # signed (secret key already in gpg)
bash scripts/verify-repo.sh --no-iso --repo repo-out
```

Besides `.deb` files, the repository publishes `packages.manifest`, `backports.policy`, the `99-clover-repo` pin rule and `SHA256SUMS`.

`scripts/build-repo.sh` accepts:

- `--out DIR`: output directory (default `repo-out`);
- `--pool-extra DIR`: include upstream rebuild `.deb` files;
- `--extra-tree DIR` and `--extra-component NAME` (default `alfa`): build packages from the alpha branch into `debian/pool/alfa` and generate the `alfa` index in the same suite;
- `--gpg-key KEYID` (or `CLOVER_GPG_KEY_ID`): sign `InRelease` and `Release.gpg`.

Without a key the script generates an unsigned `Release` and warns. The publish workflow requires signing and fails if the secret is missing. `build-repo.sh` also rejects editor `.deb` files (`code`/`codium`) and any file over 90 MB to stay within GitHub Pages limits.

## Available metapackages

```bash
sudo apt install clover-desktop   # identity + Central + Calamares + repo + guard
sudo apt install clover-extras    # LibreOffice Fresh + GIMP, Inkscape, Krita, Blender, Kdenlive, OBS + dev tools
sudo apt install clover-gaming    # GameMode, MangoHud, GOverlay, vkBasalt, Vulkan/Mesa, Wine
sudo apt install clover-devel     # GCC/Clang, cmake, ninja, gdb, Rust, Python, Node.js, git, jq
sudo apt install clover-multimedia # VLC, MPV, Audacity, FFmpeg, HandBrake, yt-dlp, GStreamer
sudo apt install clover-design    # Inkscape, GIMP, Krita and design tools
sudo apt install clover-rescue    # GParted, TestDisk, ddrescue, smartmontools, Timeshift
```

## Adding a new upstream rebuild

1. Add the package to `upstream/rebuild.conf`.
2. Put patches in `upstream/patches/<package>/`.
3. Test locally with `scripts/rebuild-upstream.sh <package>` (or dry-run options).
4. Push to `main`; the workflow rebuilds and publishes `<version>+cloverN`.

## What `build-repo.yml` does

1. `verify`: runs `verify-repo.sh --no-iso` on `main`.
2. `upstream`: rebuilds packages from `upstream/rebuild.conf` with `+cloverN`.
3. `publish`: imports the signing key, builds both components (`main` and `alfa`), signs, verifies and deploys to `gh-pages`.
