# Floatix GNU/Linux: site oficial (repositório separado)

Site estático da distro Floatix GNU/Linux, mantido no repositório separado
`floatix-devel/site` e publicado em:

- Site: `https://floatix-devel.github.io/site/`
- Repositório do site: `https://github.com/floatix-devel/site`

O repositório principal da distro é `https://github.com/floatix-devel/floatix`.
O repositório APT assinado fica na branch `gh-pages` de `floatix-devel/floatix`:
`https://floatix-devel.github.io/floatix/debian`.

## Conteúdo

- `index.html`: página inicial em português. A versão `{{CLOVER_VERSION}}` e o
  total de pacotes `{{REPO_PACKAGE_COUNT}}` são substituídos no build.
- `en/index.html`: página inicial em inglês, com o mesmo conteúdo e o seletor
  de idioma.
- `assets/`: CSS, JS, logo, capturas e papéis de parede usados pelo site.
- `build.py`: gera `public/index.html` e `public/en/index.html` com os
  placeholders preenchidos e copia `assets/`.
- `.github/workflows/pages.yml`: busca `VERSION` em `floatix-devel/floatix` e o
  total de pacotes em `packages.manifest` do repositório APT, roda `build.py` e
  publica no GitHub Pages.

## Testar localmente

```bash
python3 build.py --out /tmp/floatix-site --version 26.12.16 --count 22
python3 -m http.server -d /tmp/floatix-site 8000
```

## Publicar mudanças

O site é desenvolvido no diretório `site/` do repositório principal e
exportado para este repositório separado com:

```bash
bash scripts/publish-site.sh            # mostra o plano
bash scripts/publish-site.sh --apply    # envia site/ para floatix-devel/site
```

O workflow `.github/workflows/pages.yml` roda sozinho no push para `main`.
