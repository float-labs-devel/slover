# CI/CD (GitHub Actions)

Os workflows ficam em `.github/workflows/`.

## `build-iso.yml`

Dispara em push para `main`, tags `v*`, pull requests que mexem em `config/`, `packaging/`, `scripts/`, `Makefile` ou no próprio workflow, e por `workflow_dispatch`.

1. **verify**: instala dependências de validação e roda `scripts/verify-repo.sh --no-iso`.
2. **build-iso**: matriz com as 4 edições (`desktop`, `lite`, `server`, `netinstall`). Cada job:
   - instala as dependências do host (`xorriso`, `squashfs-tools`, `zstd`, GRUB BIOS/UEFI, OVMF, busybox);
   - guarda o cache de pacotes do Slackware Current por edição;
   - roda `scripts/build.sh` com a edição, ISO e limite de tamanho da matriz;
   - confere tamanho e `SHA256SUMS` (`make check-size`);
   - valida a estrutura da ISO (`scripts/verify-repo.sh --iso`);
   - salva logs e publica a ISO como artefato.
3. **smoke-iso**: baixa a ISO Desktop e roda `scripts/smoke-iso.sh` em QEMU no BIOS e com OVMF (UEFI).
4. **release**: em tags `v*`, anexa as ISOs, `SHA256SUMS` e manifestos à release do GitHub.

## `build-repo.yml`

Dispara em push para `main`, tags e `workflow_dispatch`.

1. **verify**: roda `scripts/verify-repo.sh --no-iso`.
2. **build-repo**: constrói o repositório com `scripts/build-repo.sh` (pacotes Slover `.txz` com `PACKAGE REQUIRED`, `slapt-get`, `slapt-src`, `sbopkg`, `PACKAGES.TXT`, `MANIFEST.bz2`, `FILELIST.TXT`, `CHECKSUMS.md5` e assinatura GPG opcional com `SLOVER_GPG_PRIVATE_KEY`) e publica na branch `gh-pages`.

## URLs publicadas

- Repositório: https://float-labs-devel.github.io/slover/slackware64/
- `slapt-getrc`: https://float-labs-devel.github.io/slover/slapt-getrc
- `PACKAGES.TXT`: https://float-labs-devel.github.io/slover/slackware64/PACKAGES.TXT

## Segredos

- `SLOVER_GPG_PRIVATE_KEY`: chave privada ASCII-armored para assinar `CHECKSUMS.md5`. Sem o segredo, o repositório é publicado sem assinatura.

## Rodando localmente

```bash
bash scripts/verify-repo.sh --no-iso
bash scripts/build-repo.sh --out /tmp/slover-repo
make verify
```
