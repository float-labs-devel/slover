# Contributing

1. Fork `float-labs-devel/slover` and create a branch from `main`.
2. For new packages, use `packaging/<name>/` with the `control` file (metadata) and the payload tree; declare dependencies in `config/package-requires`.
3. Run the checks before opening a PR:

```bash
bash scripts/verify-repo.sh --no-iso
bash scripts/check-release.sh
bash -n scripts/*.sh
```

4. Keep the philosophy: SysVinit (`/etc/rc.d`), plain-text configuration in `/etc/slover/`, POSIX sh tools when possible, `.txz` packages and pt-BR/English documentation.
5. Do not add systemd or `apt`/`.deb`.

Repository: https://github.com/float-labs-devel/slover
