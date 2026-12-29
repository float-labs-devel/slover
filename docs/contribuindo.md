# Como contribuir

1. Faça um fork de `float-labs-devel/slover` e crie uma branch a partir de `main`.
2. Para novos pacotes, use `packaging/<nome>/` com o arquivo `control` (metadados) e o payload em árvore; declare dependências em `config/package-requires`.
3. Rode as verificações antes de abrir o PR:

```bash
bash scripts/verify-repo.sh --no-iso
bash scripts/check-release.sh
bash -n scripts/*.sh
```

4. Mantenha a filosofia: SysVinit (`/etc/rc.d`), configuração em texto puro em `/etc/slover/`, ferramentas em POSIX sh quando possível, pacotes `.txz` e documentação em pt-BR e inglês.
5. Não introduza systemd nem `apt`/`.deb`.

Repositório: https://github.com/float-labs-devel/slover
