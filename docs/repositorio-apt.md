# Repositório Slackware/slapt-get

O repositório do Slover é compatível com `slapt-get` e `slackpkg` e fica publicado em:

- https://float-labs-devel.github.io/slover/slackware64/

## Estrutura

```
slackware64/
├── PACKAGES.TXT(.gz)          # índice com PACKAGE REQUIRED
├── MANIFEST.bz2
├── FILELIST.TXT
├── CHECKSUMS.md5(.gz)(.asc)   # assinatura GPG opcional
└── slover/*.txz                # Slover, slapt-get, slapt-src, sbopkg
slapt-getrc                     # configuração pronta (Slackware Current + Slover)
slover.list                     # resumo das fontes
GPG-KEY                         # chave pública (quando assinado)
index.html                      # página do repositório
```

## Dependências (PACKAGE REQUIRED)

O `build-repo.sh` lê `install/slack-required` de dentro de cada `.txz` (convenção Salix) e/ou `config/package-requires` e grava no `PACKAGES.TXT`:

```
PACKAGE NAME:  slover-magic-26.12.36-noarch-1.txz
PACKAGE LOCATION:  ./slover
PACKAGE SIZE (compressed):  1234 K
PACKAGE SIZE (uncompressed):  4567 K
PACKAGE REQUIRED:  slover-ui,python3,pygobject3,gtk+3,curl,...
PACKAGE CONFLICTS:
PACKAGE SUGGESTS:
```

O `slapt-get` usa esse campo para resolver e instalar dependências automaticamente. Os nomes externos são pacotes oficiais do Slackware Current; os nomes `slover-*`, `slapt-get`, `slapt-src` e `sbopkg` são resolvidos no próprio repositório.

## slapt-src e sbopkg

- `slapt-src`: cliente de SlackBuilds.org integrado ao `slapt-get`; o pacote declara `PACKAGE REQUIRED: slapt-get`. Configuração em `/etc/slapt-get/slapt-srcrc`.
- `sbopkg`: gerenciador de SlackBuilds.org com interface dialog; configuração em `/etc/sbopkg/sbopkg.conf`.

```bash
sudo slapt-get --update
sudo slapt-get --install slapt-src sbopkg
sudo slapt-src --update
sudo slapt-src --install firefox
sudo sbopkg -i firefox
```

## Usar no Slover

O `/etc/slapt-get/slapt-getrc` já vem com as duas fontes:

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

## Gerar localmente

```bash
bash scripts/build-repo.sh --out /tmp/slover-repo
# com assinatura GPG:
bash scripts/build-repo.sh --out /tmp/slover-repo --gpg-key SUA-CHAVE
```

No CI, `SLOVER_GPG_PRIVATE_KEY` (chave privada ASCII-armored) ativa a assinatura de `CHECKSUMS.md5`.
