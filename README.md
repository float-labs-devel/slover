# Slover GNU/Linux

**Português** | [English](README.en.md)

Slover é um fork do [Clover GNU/Linux](https://github.com/clover-devel/clover) com base no **Slackware Current**. Ele mantém a filosofia UNIX do Slackware: SysVinit, scripts em `/etc/rc.d/`, configuração em texto puro e pacotes `.txz` gerenciados pelo `pkgtools`. Por cima, entrega as facilidades do Clover e um gerenciador de pacotes moderno com **slapt-get** e **slackpkg**.

- Organização: https://github.com/float-labs-devel/slover
- Repositório Slackware/slapt-get (GitHub Pages): https://float-labs-devel.github.io/slover/slackware64/
- Site: https://float-labs-devel.github.io/site/

## Edições

| Edição | ISO | Perfil |
|---|---|---|
| **Desktop** | `slover-amd64.iso` | KDE Plasma 6 sobre Slackware Current |
| **Lite** | `slover-lite-amd64.iso` | Xfce leve, estilo Salix/SLAX |
| **Server** | `slover-server-amd64.iso` | Sem ambiente gráfico |
| **Netinstall** | `slover-netinstall-amd64.iso` | Imagem mínima com `slapt-get` para instalar o resto |

Todas usam SysVinit e `/etc/rc.d/`. Não há systemd. As edições Desktop e Lite incluem o instalador **Slover installer** adaptado ao Slackware (particionamento, `installpkg` no destino, `mkinitrd`/`dracut`, GRUB BIOS/UEFI e remoção do instalador após instalar).

## Gestão de pacotes

- **slapt-get** já vem na ISO, com `/etc/slapt-get/slapt-getrc` apontando para o Slackware Current e para o repositório Slover.
- **slackpkg** também está disponível, com `/etc/slackpkg/mirrors` configurado.
- **slapt-get** no repositório Slover é indexado no formato Slackware (`PACKAGES.TXT`, `PACKAGES.TXT.gz`, `MANIFEST.bz2`, `FILELIST.TXT`, `CHECKSUMS.md5` e assinatura GPG opcional em `CHECKSUMS.md5.asc`).
- **PACKAGE REQUIRED**: o `build-repo.sh` gera metadados de dependência no `PACKAGES.TXT` a partir de `install/slack-required` e de `config/package-requires`, para o `slapt-get` resolver dependências.
- **slapt-src** e **sbopkg** vêm no repositório e na ISO para compilar pacotes do SlackBuilds.org (`.txz`).
- **yogurt** (CLI e GTK 3) foi adaptado para usar `slapt-get` e `pkgtools` (`/var/log/packages`) no backend nativo.

Comandos:

```bash
sudo slapt-get --update
sudo slapt-get --upgrade
sudo slapt-get --install firefox
sudo slackpkg update && sudo slackpkg upgrade-all
sudo slapt-get --install slapt-src   # SlackBuilds.org via slapt-src
sudo slapt-get --install sbopkg      # SlackBuilds.org via sbopkg
sudo slapt-src --update && sudo slapt-src --install firefox
```

## Instalador Slover installer (Slackware)

A ISO live abre o Slover installer pelo atalho **Instalar Slover** (`/usr/bin/slover-install`). O pacote `slover-slover-install` traz a configuração e os scripts Slackware:

- particionamento com `partition` (KPMcore) e opção de apagar o disco;
- `unpackfs` descompacta `/live/rootfs.squashfs` no destino (`/target`);
- `installpkg -root /target` instala os pacotes Slover `.txz` incluídos na ISO em `/slover/pkgs`;
- `mkinitrd` do Slackware (fallback `dracut`) gera o initrd e o GRUB é instalado em UEFI ou BIOS;
- o pós-instalação remove o Slover installer e o antigo `slover-install` do sistema instalado.

## Utilitário `slover` (POSIX sh) e configuração em `/etc/slover/`

O Slover tem um utilitário único em shell POSIX, `/usr/bin/slover`, que segue a filosofia UNIX: saída limpa, códigos de saída padronizados, leitura pelo stdin e configuração em texto puro.

```bash
slover install firefox          # instala (alias: slover get)
printf 'nano\nhtop\n' | slover install
slover remove firefox
slover update && slover upgrade
slover search browser
slover info firefox
slover list | grep nano         # lista pacotes instalados, um por linha
slover service list
slover service enable NetworkManager   # chmod +x /etc/rc.d/rc.NetworkManager
slover service restart NetworkManager
slover conf                     # mostra /etc/slover/slover.conf
```

A configuração central fica em `/etc/slover/slover.conf` (formato `CHAVE=valor`): edição, ambiente gráfico, idioma, teclado, caminho do `slapt-get`, diretório `/etc/rc.d`, cor de destaque `#35bfa4` e atualização automática. A interface gráfica é só uma camada opcional que lê e grava essas mesmas chaves.

Documentação offline:

```bash
man slover
man slover.conf
```

## Serviços (SysVinit/BSD)

Serviços ficam em `/etc/rc.d/rc.NOME`. Para habilitar no boot, basta dar permissão de execução:

```bash
slover service enable NetworkManager
# equivale a: chmod +x /etc/rc.d/rc.NetworkManager
```

O `slover-services` também foi adaptado para trabalhar com `/etc/rc.d` do Slackware.

## Documentação

Guias em português e inglês em [`docs/README.md`](docs/README.md): propósito, edições, build da ISO, CI/CD, arquitetura, repositório slapt-get, servidor e solução de problemas. Site: https://float-labs-devel.github.io/site/.

## Apps do Clover adaptados

- `slover-update`: usa `slapt-get --update`, `--upgrade` e `--clean`.
- `yogurt` e `yogurt-gui`: backend nativo `slapt-get` + `/var/log/packages`; gera pacotes `.txz` do Slackware.
- `slover-doctor`, `slover-magic`, `central-slover` (Sucuri): comandos adaptados para `slapt-get` e serviços em `/etc/rc.d`.
- Marca Slover em todos os pacotes e arquivos (`slover-*`, tema verde-água `#35bfa4`, `os-release` com `ID=slover`, `ID_LIKE=slackware`, `INIT=sysvinit`).
- Hierarquia de temas: **Slover Fluent** e o padrao nas edicoes Desktop/Summit; **Slover Breath** (Slover Light/Dark) nas edicoes Lite e como alternativa no `slover-look`.

## Build e CI

O GitHub Actions constrói as ISOs e o repositório:

- `.github/workflows/build-iso.yml`: valida a árvore, baixa o Slackware Current, monta o rootfs com o `pkgtools`, instala os pacotes Slover e o `slapt-get`, gera `rootfs.squashfs`, `initrd.img` com busybox e ISO híbrida BIOS/UEFI via `grub-mkrescue` com volume `SLOVER`; faz smoke test no QEMU (BIOS e UEFI) e publica releases em tags `v*`.
- `.github/workflows/build-repo.yml`: gera o repositório Slackware/slapt-get a partir de `packaging/` (`.txz`), inclui o pacote `slapt-get`, assina `CHECKSUMS.md5` quando existe o secret `SLOVER_GPG_PRIVATE_KEY` e publica no branch `gh-pages`.

Build local:

```bash
make verify              # lint, .txz, políticas, repositório de teste
make repo                # gera repo-out/ (slapt-get rc em repo-out/slapt-getrc)
make build               # Desktop (precisa de root)
make build-lite          # Lite (Xfce)
make build-server        # Server
make build-netinstall    # Netinstall
```

## Estrutura

| Caminho | Uso |
|---|---|
| `config/` | Espelho Slackware Current, `slapt-getrc`, edições (`desktop`, `lite`, `server`, `netinstall`) |
| `packaging/` | Pacotes Slover em formato de árvore; `make-slover-pkgs.sh` gera `.txz` |
| `scripts/` | Build da ISO (01 fetch, 02 setup, 03 ISO), pacotes, repositório e validação |
| `.github/workflows/` | CI da ISO e do repositório |
| `docs/` | Documentação em português e inglês |

## Equipe e créditos

- Fork mantido por **Float Labs** (`float-labs-devel`).
- Base original: **Clover GNU/Linux** (`floatingskies`, `Gugamineyt13`, `Narayanls`, Casual Knowledge Group).
- Base de pacotes: **Slackware Current**, de Patrick Volkerding e comunidade.

**Versão atual:** `26.12.36`.
