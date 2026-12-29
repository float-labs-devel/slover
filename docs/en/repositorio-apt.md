# Slackware/slapt-get repository

The Slover repository is compatible with `slapt-get` and `slackpkg` and is published at:

- https://float-labs-devel.github.io/slover/slackware64/

## Layout

```
slackware64/
├── PACKAGES.TXT(.gz)          # index with PACKAGE REQUIRED
├── MANIFEST.bz2
├── FILELIST.TXT
├── CHECKSUMS.md5(.gz)(.asc)   # optional GPG signature
└── slover/*.txz                # Slover, slapt-get, slapt-src, sbopkg
slapt-getrc                     # ready-to-use config (Slackware Current + Slover)
slover.list                     # source summary
GPG-KEY                         # public key (when signed)
index.html                      # repository page
```

## Dependencies (PACKAGE REQUIRED)

`build-repo.sh` reads `install/slack-required` inside each `.txz` (Salix convention) and/or `config/package-requires`, then writes it to `PACKAGES.TXT`:

```
PACKAGE NAME:  slover-magic-26.12.36-noarch-1.txz
PACKAGE LOCATION:  ./slover
PACKAGE SIZE (compressed):  1234 K
PACKAGE SIZE (uncompressed):  4567 K
PACKAGE REQUIRED:  slover-ui,python3,pygobject3,gtk+3,curl,...
PACKAGE CONFLICTS:
PACKAGE SUGGESTS:
```

`slapt-get` uses this field to resolve and install dependencies automatically. External names are official Slackware Current packages; `slover-*`, `slapt-get`, `slapt-src` and `sbopkg` resolve from this repository itself.

## slapt-src and sbopkg

- `slapt-src`: SlackBuilds.org client integrated with `slapt-get`; the package declares `PACKAGE REQUIRED: slapt-get`. Config in `/etc/slapt-get/slapt-srcrc`.
- `sbopkg`: SlackBuilds.org manager with a dialog interface; config in `/etc/sbopkg/sbopkg.conf`.

```bash
sudo slapt-get --update
sudo slapt-get --install slapt-src sbopkg
sudo slapt-src --update
sudo slapt-src --install firefox
sudo sbopkg -i firefox
```

## Use on Slover

`/etc/slapt-get/slapt-getrc` already has both sources:

```
WORKINGDIR=/var/slapt-get
SOURCE=https://mirror.us.leaseweb.net/slackware/slackware64-current/
SOURCE=https://float-labs-devel.github.io/slover/slackware64/
```

```bash
sudo slapt-get --update
sudo slapt-get --upgrade
slapt-get --search slover
sudo slapt-get --install slover-slover-install
```

## Build locally

```bash
bash scripts/build-repo.sh --out /tmp/slover-repo
# with GPG signature:
bash scripts/build-repo.sh --out /tmp/slover-repo --gpg-key YOUR-KEY
```

In CI, `SLOVER_GPG_PRIVATE_KEY` (ASCII-armored private key) enables signing of `CHECKSUMS.md5`.
