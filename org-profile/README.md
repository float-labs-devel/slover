# Perfil da organização Slover-devel

Este diretório é a fonte do perfil público da organização
[`float-labs-devel`](https://github.com/float-labs-devel) no GitHub.

- `profile/README.md` é publicado no repositório especial
  [`float-labs-devel/.github`](https://github.com/float-labs-devel/.github) como
  `profile/README.md`.
- O script `scripts/migrate-to-float-labs-devel.sh` cria o repositório `.github`
  (se faltar) e envia `org-profile/` para `main`.

Para atualizar o perfil:

```bash
bash scripts/migrate-to-float-labs-devel.sh --apply --skip-transfer --skip-push --skip-site
```
