# Arquitetura

O Slover é um fork do Clover reconstruído sobre o **Slackware Current**. A árvore de arquivos é a do Slackware (`/etc/rc.d`, `/var/log/packages`, `/etc/slapt-get`, `/etc/slackpkg`) com os pacotes e utilitários do Slover por cima.

## Estrutura do repositório

```
config/                 espelho, URLs de slapt-get/slapt-src/sbopkg, slapt-getrc, edições e package-requires
packaging/              25+ pacotes Slover (control = metadados; payload vira .txz)
scripts/                01-fetch-slackware.sh, 02-slackware-setup.sh, 03-build-iso.sh,
                        build.sh, make-slover-pkgs.sh, build-repo.sh, verify-repo.sh,
                        build-slover-install.sh, smoke-iso.sh
.github/workflows/      build-iso.yml (matriz das 4 edições + smoke QEMU) e build-repo.yml
docs/                   documentação pt-BR e en
site/                   site estático pt-BR e en
```

## Fluxo de build

1. `01-fetch-slackware.sh`: baixa `PACKAGES.TXT` e os `.txz` do Slackware Current e instala no chroot com `installpkg -root`.
2. `02-slackware-setup.sh`: gera/instala os pacotes Slover, `slapt-get`, `slapt-src`, `sbopkg`; nas edições Desktop/Lite compila o Slover installer com Qt6/KF6/KPMcore do Slackware; configura usuário live, `/etc/slapt-get/slapt-getrc`, `/etc/slackpkg/mirrors`, `/etc/slover/slover.conf` e serviços `/etc/rc.d`.
3. `03-build-iso.sh`: cria `rootfs.squashfs`, inclui os `.txz` do Slover em `/slover/pkgs`, monta initrd com busybox + módulos, gera `grub.cfg` e empacota a ISO híbrida BIOS+UEFI com `grub-mkrescue`.

## Edições

| Edição | ISO | Séries Slackware | Desktop | Slover installer |
|---|---|---|---|---|
| Desktop | `slover-amd64.iso` | `a ap d l n x xap kde` | KDE Plasma 6 | sim |
| Lite | `slover-lite-amd64.iso` | `a ap d l n x xap xfce` | Xfce | sim |
| Server | `slover-server-amd64.iso` | `a ap d l n` | nenhum | não |
| Netinstall | `slover-netinstall-amd64.iso` | `a` | nenhum | não |

## Pacotes Slover

Os pacotes ficam em `packaging/<nome>/`. O arquivo `control` é usado apenas como metadado (nome, versão, descrição); `make-slover-pkgs.sh` gera um pacote Slackware `.txz` com `install/slack-desc`, `install/doinst.sh` opcional e `install/slack-required` (dependências de `config/package-requires`).

Principais pacotes: `slover-base-config` (identidade, `/etc/slover/slover.conf`, `/usr/bin/slover`, páginas de manual), `slover-repo` (`slapt-getrc`, `slackpkg` mirrors), `slover-magic` (Sucuri e ferramentas GTK 3), `slover-ui`, `slover-desktop`, `slover-edition`, `slover-conky`, `slover-snapshot`, `slover-power`, `slover-sound`, `slover-themes`, `slover-server`, `slover-slover-install`, `yogurt`.

## Repositório slapt-get

O `build-repo.sh` gera em `slackware64/`:

- `PACKAGES.TXT` e `PACKAGES.TXT.gz`, com `PACKAGE REQUIRED` preenchido (campo lido pelo `slapt-get`);
- `slover/*.txz` (pacotes Slover), `slover/ (slapt-get)`, `slover/ (slapt-src)`, `slover/ (sbopkg)`;
- `MANIFEST.bz2`, `FILELIST.TXT`, `CHECKSUMS.md5` e `.gz`, assinatura opcional `CHECKSUMS.md5.asc`;
- `slapt-getrc`, `slover.list`, `GPG-KEY` e `index.html` na raiz.

## Configuração e serviços

- `/etc/slover/slover.conf`: configuração central em texto puro (`CHAVE=valor`), editável por script e pela interface gráfica.
- `/usr/bin/slover`: utilitário POSIX sh com códigos de saída 0 (ok), 1 (falha), 2 (uso), leitura por stdin e saída limpa para pipes.
- Serviços: `/etc/rc.d/rc.NOME`; habilitar é `chmod +x` (`slover service enable NOME`).
- Man pages offline: `man slover` e `man slover.conf`.

## Instalador Slover installer

O pacote `slover-slover-install` traz `settings.conf`, branding teal `#35bfa4`, módulos (`partition`, `users`, `unpackfs`, `fstab`, `machineid`, `shellprocess`) e os scripts `/usr/lib/slover/slover-install-*.sh`:

- `slover-install-install.sh`: `installpkg -root /target` nos pacotes da ISO, hostname, locale, teclado, limpeza do live e marcador `/etc/slover/installed`;
- `slover-install-boot.sh`: `mkinitrd` (fallback `dracut`), GRUB UEFI/BIOS e `grub.cfg`;
- `slover-install-postremove.sh`: remove Slover installer e o antigo `slover-install` do sistema instalado e agenda a remoção no live.

O binário do Slover installer é compilado no chroot pelo `scripts/build-slover-install.sh` (Slover installer 3.3.14 + yaml-cpp 0.8.0).
