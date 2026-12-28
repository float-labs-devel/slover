# Perfil da organização Floatix-devel

Este diretório é a fonte do perfil público da organização
[`floatix-devel`](https://github.com/floatix-devel) no GitHub.

- `profile/README.md` é publicado no repositório especial
  [`floatix-devel/.github`](https://github.com/floatix-devel/.github) como
  `profile/README.md`.
- O script `scripts/migrate-to-floatix-devel.sh` cria o repositório `.github`
  (se faltar) e envia `org-profile/` para `main`.

Para atualizar o perfil:

```bash
bash scripts/migrate-to-floatix-devel.sh --apply --skip-transfer --skip-push --skip-site
```
