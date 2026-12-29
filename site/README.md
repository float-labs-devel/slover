# Slover GNU/Linux: site oficial

Site estático da distro Slover, mantido em `site/` no repositório principal e publicado em:

- Site: `https://float-labs-devel.github.io/site/`
- Código: `https://github.com/float-labs-devel/slover`
- Repositório Slackware/slapt-get: `https://float-labs-devel.github.io/slover/slackware64/`

## Conteúdo

- `index.html`: página inicial em português (placeholders `{{SLOVER_VERSION}}` e `{{REPO_PACKAGE_COUNT}}`).
- `en/index.html`: página inicial em inglês.
- `assets/`: CSS, JS, logo, capturas e papéis de parede.
- `build.py`: gera `public/index.html` e `public/en/index.html` e copia `assets/`.

## Testar localmente

```bash
python3 build.py --out /tmp/slover-site --version 26.12.36 --count 28
python3 -m http.server -d /tmp/slover-site 8000
```
