# Solução de problemas

| Sintoma | Causa provável | Solução |
|---|---|---|
| Download do Slackware Current falha (404) | URL montada errada ou espelho fora do ar | Confira `config/slackware-mirror` e rode `bash scripts/01-fetch-slackware.sh`; o script usa `xargs -d '\n'` para não quebrar o par local/arquivo |
| `slapt-get --update` não encontra o repositório Slover | `slapt-getrc` sem a fonte do Slover ou GitHub Pages ainda não publicado | Use `/etc/slapt-get/slapt-getrc` do pacote `slover-repo` ou copie `slapt-getrc` de https://float-labs-devel.github.io/slover/slapt-getrc |
| `slapt-get` reclama de dependência ausente | Pacote sem `PACKAGE REQUIRED` ou nome fora do Slackware Current | Rode `bash scripts/build-repo.sh` e confira o campo no `PACKAGES.TXT`; ajuste `config/package-requires` |
| Slover installer não abre na ISO | Slover installer não foi compilado ou faltam Qt6/KF6/KPMcore | Verifique `SLOVER_INSTALLER=1` na edição e o log da etapa `02-slackware-setup.sh`; rode `scripts/make-slover-pkgs.sh` |
| Sistema não inicia após instalar | GRUB/initrd ausente ou modo UEFI/BIOS errado | Inicie a ISO live, monte a raiz e rode `/usr/lib/slover/slover-install-boot.sh` com `/target` montado, ou reinstale com o Slover installer |
| `slover` retorna código 2 | Uso incorreto do comando | Veja `slover help` ou `man slover` |
| Serviço não sobe no boot | Script sem permissão de execução | `slover service enable NOME` (equivale a `chmod +x /etc/rc.d/rc.NOME`) |
| `slapt-src`/`sbopkg` não instalam | Falta `slapt-get` ou cache desatualizado | `sudo slapt-get --update && sudo slapt-get --install slapt-src sbopkg` |
| Build do CI falha ao baixar pacotes | Cache corrompido ou espelho mudou | Limpe o cache do workflow e rode de novo; confira `PACKAGES.TXT` do espelho |
| Página do repositório desatualizada | Workflow `build-repo.yml` não rodou | Rode `workflow_dispatch` em Actions ou `bash scripts/build-repo.sh` localmente |
