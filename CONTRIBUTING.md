# Contributing to Floatix GNU/Linux / Como contribuir

**Português** | **English**

- [Guia completo em português](docs/contribuindo.md)
- [Full English guide](docs/en/contributing.md)

## Quick start

```bash
bash scripts/check-release.sh
bash scripts/verify-repo.sh --no-iso
bash scripts/make-local-pkgs.sh /tmp/floatix-pkgs
```

Mapa rápido / Quick map:

| Path | Purpose |
|---|---|
| `packaging/` | Local `.deb` packages (tools, configs, themes, wallpapers) |
| `config/` | Package lists, Devuan sources and edition definitions |
| `scripts/` | ISO build, package/repository builders and verification |
| `upstream/` | Patches and list for `+floatixN` upstream rebuilds |
| `site/` | Website source (pt-BR `site/index.html`, English `site/en/index.html`) |
| `docs/` | Portuguese docs; `docs/en/` has English translations |
| `.github/workflows/` | CI builds and publishing |

Keep `main` for the Summit LTS line (`26.12.34`) and `alfa-27.01` for the Desktop/Lite alpha line (`27.01.3~alfa`). Update Portuguese and English docs and both site pages together. Use `git -c user.name='Floatix GNU/Linux' -c user.email='floatix@localhost'` and never commit private keys.
