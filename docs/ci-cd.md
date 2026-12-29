# CI/CD (GitHub Actions)

**Português** | [English](en/ci-cd.md)

Cada edição tem o seu workflow de build, todos com o mesmo job de verificação (`verify-repo.sh --no-iso`):

| Workflow | Edição | ISO | Limite |
|---|---|---|---|
| `.github/workflows/build-iso.yml` | Desktop (KDE Plasma 6) | `slover-amd64.iso` | 2050 MB |
| `.github/workflows/build-iso-summit.yml` | Slover Summit (LTS) | `slover-summit-amd64.iso` | 2050 MB |
| `.github/workflows/build-iso-server.yml` | Slover Server | `slover-server-amd64.iso` | 1200 MB |
| `.github/workflows/build-iso-trinity.yml` | Slover Lite Trinity | `slover-lite-trinity-amd64.iso` | 2050 MB |
| `.github/workflows/build-iso-summit-trinity.yml` | Slover Summit Lite Trinity | `slover-summit-lite-trinity-amd64.iso` | 2050 MB |
| `.github/workflows/build-iso-openbox.yml` | Slover Lite OpenBox | `slover-lite-openbox-amd64.iso` | 2050 MB |
| `.github/workflows/build-iso-summit-openbox.yml` | Slover Summit Lite OpenBox | `slover-summit-lite-openbox-amd64.iso` | 2050 MB |

Todos os workflows de edição aceitam `workflow_dispatch` (`squash_comp`, `zstd_level`), rodam em `push` (tags `v*` e `main`) e em `pull_request` quando o workflow muda. Publicam a ISO, `SHA256SUMS`, `packages.manifest` e `backports.policy` como artefatos e em Releases `v*`. Os quatro workflows Lite seguem o mesmo modelo do de Summit: job `verify`, cache de debootstrap por edição, build via `scripts/build.sh`, `make check-size`, `verify-repo.sh --iso`, logs e artefatos com sufixo da edição (`-trinity`, `-summit-trinity`, `-openbox`, `-summit-openbox`).

## `.github/workflows/build-iso.yml`

Roda em `push` em `main` e em tags `v*`, em `pull_request` que mexe em config, packaging, scripts, Makefile ou no próprio workflow, e por `workflow_dispatch` (com os campos `squash_comp` e `zstd_level`).

Jobs:

1. **verify** (`ubuntu-24.04`): instala `shellcheck`, `python3-yaml` e `dpkg-dev`, e roda `scripts/verify-repo.sh --no-iso`.
2. **build-iso** (depende do verify):
   - instala `curl`, `wget`, `xz-utils`, `gpgv`, `xorriso`, `squashfs-tools`, `zstd`, `mtools`, `dosfstools`, `grub-pc-bin`, `grub-efi-amd64-bin`, `grub-common`, `dpkg-dev`, `python3-yaml` e `ovmf`;
   - guarda em cache (`actions/cache`) o `debootstrap`, a chave do Devuan e os `.deb` baixados (`$SLOVER_WORK/cache`), e tenta HTTPS se o HTTP do espelho falhar;
   - roda `scripts/build.sh` uma vez, com `SLOVER_MAX_ISO_MB=2050`, gerando `slover-amd64.iso` (SysVinit);
   - roda `make check-size MAX_ISO_MB=2050` (tamanho e `SHA256SUMS`);
   - roda `verify-repo.sh --iso dist/slover-amd64.iso`;
   - publica os artefatos `slover-amd64.iso`, `SHA256SUMS`, `packages.manifest` e `backports.policy`, além dos logs em `build-logs`;
   - em tags `v*`, cria uma GitHub Release com todos esses arquivos.
3. **smoke-iso** (depende do build-iso): instala `qemu-system-x86`, `ovmf` e `xorriso`, baixa a ISO e roda o boot em QEMU no modo BIOS (kernel/initrd extraídos) e no modo UEFI (`smoke-iso.sh --uefi`, boot real da ISO como CD-ROM pelo OVMF, com o GRUB). Os dois esperam `SLOVER_BOOT_OK init=init` na serial.

## `.github/workflows/build-repo.yml`

Roda em `push` em `main` que mexe em packaging, repo, upstream, config, `slover-logo.txt`, scripts do repositório ou no workflow, e por `workflow_dispatch`. Environment: `curl`, `apt-ftparchive`, `gnupg`. O site (`site/`) fica em repositório separado e não dispara este workflow.

Jobs:

1. **verify**: o mesmo lint, empacotamento e políticas (`verify-repo.sh --no-iso`).
2. **upstream**: instala as ferramentas de compilação e recompila cada pacote de `upstream/rebuild.conf` com `scripts/rebuild-upstream.sh`; artefato `upstream-debs`.
3. **publish**:
   - importa a chave do secret `SLOVER_GPG_PRIVATE_KEY` num chaveiro isolado em `$RUNNER_TEMP/slover-gnupg` (removido no fim do job) e pega o `KEYID`;
   - roda `scripts/build-repo.sh --out public --pool-extra upstream-pool --gpg-key "$KEYID"` (gera `packages.manifest`, `backports.policy`, `99-slover-repo` e `SHA256SUMS`);
   - roda `scripts/verify-repo.sh --no-iso --repo public`;
   - o `build-repo.sh` recusa `.deb` de editor (`code`/`codium`) e arquivos acima de 90 MB antes de publicar;
   - publica `public/` (somente o repositório APT, `apt.html` e um `index.html` curto) na branch `gh-pages` com `peaceiris/actions-gh-pages@v4`.

Concorrência: grupo `slover-apt-repo`, sem cancelar builds em andamento.

## Segredos

| Secret | Uso |
|---|---|
| `SLOVER_GPG_PRIVATE_KEY` | chave privada ASCII-armored que assina `InRelease` e `Release.gpg`. Obrigatória no job `publish`. |

Não há outros segredos. O `GITHUB_TOKEN` (com permissão `contents: write`) é usado para a branch `gh-pages` e para a Release.

### Trocar a chave

1. Gere uma chave RSA 4096 nova (`Slover Archive Signing Key <slover-archive@users.noreply.github.com>`).
2. Exporte a pública para `repo/slover-archive-keyring.gpg` e para `packaging/slover-archive-keyring/usr/share/keyrings/slover-archive-keyring.gpg` (com `Version` novo no control do pacote).
3. Atualize o secret `SLOVER_GPG_PRIVATE_KEY`.
4. Faça push. O workflow recompila o repositório, assina com a chave nova e confere com a pública do git.

## GitHub Pages (APT e site em repositórios separados)

A organização `float-labs-devel` publica duas páginas independentes:

1. **Repositório APT (`float-labs-devel/slover`)**: a branch `gh-pages` publica `/slover/` (`https://float-labs-devel.github.io/slover/`). Continuam nela os arquivos do APT (`debian/`, `slover.list`, `slover-archive-keyring.gpg`, `InRelease`, `SHA256SUMS`, `packages.manifest`, `backports.policy`, `99-slover-repo`), a lista completa de pacotes em `apt.html` e um `index.html` curto que aponta para o site e para `apt.html`. O `build-repo.sh` não copia mais `site/` para o `gh-pages`.
2. **Site (`float-labs-devel/site`)**: repositório separado (`https://github.com/float-labs-devel/site`) com `index.html`, `assets/`, `build.py` e `.github/workflows/pages.yml`; publica em `https://float-labs-devel.github.io/site/`. O workflow busca `VERSION` no `float-labs-devel/slover`, conta as linhas de `https://float-labs-devel.github.io/slover/packages.manifest`, roda `build.py` (substitui `{{SLOVER_VERSION}}` e `{{REPO_PACKAGE_COUNT}}`) e publica o Pages. A fonte continua em `site/` no repositório principal e é exportada com `bash scripts/publish-site.sh --apply` (ou pelo script de migração).

## Migração de `floatingskies` para `float-labs-devel`

O script de manutenção `scripts/migrate-to-float-labs-devel.sh` roda em dry-run por padrão; com `--apply` ele:

- reescreve referências antigas (`floatingskies/slover` e `floatingskies.github.io/slover`) nos arquivos rastreados;
- transfere `floatingskies/slover` para `float-labs-devel/slover` via `gh api` (ou só atualiza o `origin` se o repositório novo já existir);
- envia `main` e tags para o repositório novo;
- publica o site em `float-labs-devel/site` (`scripts/publish-site.sh`) e configura o Pages;
- publica o perfil da organização em `float-labs-devel/.github` (fonte em `org-profile/`);
- com `--apt`, roda `scripts/fix-old-repo-url.sh` para migrar `slover.list` e o pin `99-slover-repo` de instalações existentes.

O `fix-old-repo-url.sh` também está disponível separadamente para atualizar instalações antigas (`sudo bash scripts/fix-old-repo-url.sh`), e o `slover-migrate` faz a mesma troca de endereço antes do `apt-get update`.

## Rodando os workflows na mão

```bash
gh workflow run build-iso.yml  -f squash_comp=zstd -f zstd_level=19 --repo float-labs-devel/slover
gh workflow run build-iso-trinity.yml -f squash_comp=zstd -f zstd_level=19 --repo float-labs-devel/slover
gh workflow run build-iso-summit-trinity.yml -f squash_comp=zstd -f zstd_level=19 --repo float-labs-devel/slover
gh workflow run build-iso-openbox.yml -f squash_comp=zstd -f zstd_level=19 --repo float-labs-devel/slover
gh workflow run build-iso-summit-openbox.yml -f squash_comp=zstd -f zstd_level=19 --repo float-labs-devel/slover
gh workflow run build-repo.yml --repo float-labs-devel/slover
gh run list --repo float-labs-devel/slover
gh run watch <run-id> --repo float-labs-devel/slover
```
