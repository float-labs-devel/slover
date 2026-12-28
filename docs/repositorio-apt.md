# Repositório APT e rebuilds upstream

**Português** | [English](en/repositorio-apt.md)

O Floatix tem um repositório APT próprio, assinado, publicado no GitHub Pages:

- **Endereço:** `https://floatix-devel.github.io/floatix/debian`
- **Suíte:** `excalibur` (base Trixie). **Componentes:** `main` (Summit LTS **26.12.34**) e `alfa` (Desktop/Lite **27.01.3~alfa**). **Arquitetura:** `amd64`
- **Repositório principal:** `https://github.com/floatix-devel/floatix` (ISOs, releases, código e pacotes)
- **Branch do APT:** `gh-pages`, publicada pelo workflow `.github/workflows/build-repo.yml`
- **Página do repositório:** `https://floatix-devel.github.io/floatix/` (`index.html` curto + `apt.html`)
- **Lista de pacotes:** `https://floatix-devel.github.io/floatix/apt.html`
- **Site oficial (repositório separado):** `https://floatix-devel.github.io/site/` (`https://github.com/floatix-devel/site`)
- **Endereço antigo:** quem ainda usa `https://floatingskies.github.io/floatix/debian` migra com `sudo bash scripts/fix-old-repo-url.sh` (ou `sudo floatix-migrate`); o `floatix.list` e o pin `99-floatix-repo` passam a apontar para `floatix-devel.github.io`.

## Linhas LTS e alfa (separação)

- **`main`** publica os pacotes da linha **LTS 26.12.34** a partir da branch `main`. É o que o Summit usa: `deb [...] .../debian excalibur main`.
- **`alfa`** publica os pacotes da linha **Desktop/Lite 27.01.3~alfa** a partir da branch `alfa-27.01`. O Summit não tem `alfa` na fonte APT, então `apt upgrade` não recebe a alfa.
- No Desktop/Lite estável (26.12.34), `sudo floatix-upgrade-27.01` ativa `alfa` na fonte (`excalibur main alfa`) e faz `dist-upgrade`; no Summit o script recusa e não altera a fonte.
- O workflow `build-repo.yml` faz checkout de `main` (raiz) e de `alfa-27.01` (`alfa-tree`) e chama `build-repo.sh --extra-tree alfa-tree --extra-component alfa`.

## O que tem no repositório

1. **Pacotes do Floatix** (`packaging/`):
   - `floatix-base-config`, `floatix-magic`, `floatix-calamares`, `floatix-archive-keyring`, `floatix-repo`, `floatix-apt-guard`;
   - metapacotes: `floatix-desktop`, `floatix-extras`, `floatix-gaming`, `floatix-devel`, `floatix-design`, `floatix-multimedia`, `floatix-rescue`;
   - editores: `floatix-vscode` e `floatix-vscodium` (só chave + fonte APT assinada da Microsoft e do VSCodium; o `code` e o `codium` são baixados pelo APT direto dos repositórios oficiais, sem snap e sem `.deb` grande no `gh-pages`);
   - os índices usam `Acquire-By-Hash: yes` (diretório `by-hash/SHA256` com `Packages*` imutáveis) e a página `index.html` lista todos os pacotes com a versão.
2. **Rebuilds upstream** (`upstream/rebuild.conf` e `upstream/patches/<pacote>/`):
   - cada pacote é recompilado do código-fonte do Devuan Excalibur com os patches do Floatix e ganha a versão `<versão>+floatix1`;
   - exemplos: `nano` com números de linha, autoindentação, mouse, `softwrap`, `smarthome`, barra de status (`set constantshow`), `tabsize 4` e `afterends` por padrão; `fastfetch` com o logo do Floatix (`src/logo/ascii/floatix-logo.txt`, gerado a partir do `floatix-logo.txt` da raiz, em verde Floatix 256/34) reconhecido por `ID=floatix`; `htop` com nome do processo (sem caminho) e destaque de processos novos/alterados; `tmux` com mouse, `focus-events` e histórico de 10000 linhas, sem integração systemd (SysVinit); e `tree` com cores por padrão no terminal (respeita `NO_COLOR` e saída em pipe).

## Assinatura

- Chave: **Floatix Archive Signing Key** (`floatix-archive@users.noreply.github.com`), RSA 4096, validade de 5 anos.
- Fingerprint público: `3AA0EACA866D31DE4ED14FD6C786C78AF852238B`.
- Chave pública no git: `repo/floatix-archive-keyring.gpg` (e no pacote `floatix-archive-keyring`).
- Chave privada: só no secret `CLOVER_GPG_PRIVATE_KEY` do GitHub Actions, nunca no git.
- Arquivos gerados: `Release`, `InRelease` (clearsign) e `Release.gpg` (assinatura destacada), com SHA256.
- O `build-repo.sh` confere a assinatura com a chave pública do git antes de dar o repositório como válido.

## Como usar no sistema

```bash
# 1. chave pública
sudo wget -O /usr/share/keyrings/floatix-archive-keyring.gpg \
  https://floatix-devel.github.io/floatix/floatix-archive-keyring.gpg

# 2. fonte APT (signed-by obrigatório)
sudo wget -O /etc/apt/sources.list.d/floatix.list \
  https://floatix-devel.github.io/floatix/floatix.list

# 3. atualizar e instalar
sudo apt update
sudo apt install floatix-repo floatix-apt-guard
```

No Floatix ou no Devuan, também dá para instalar os pacotes `floatix-archive-keyring` e `floatix-repo`, que já configuram tudo.

O `floatix-repo` também instala `/etc/apt/preferences.d/99-floatix-repo` com `Pin: origin floatix-devel.github.io` e `Pin-Priority: 600`. Assim os pacotes do Floatix e os rebuilds `+floatixN` entram como atualização, sem misturar com `testing` ou `sid`. Os backports continuam com prioridade 100, só quando você pedir.

Numa instalação existente, `sudo floatix-migrate` garante a chave e a lista do repositório, atualiza os pacotes e sincroniza o desktop sem reinstalar.

## Build local do repositório

```bash
make repo                          # repo-out/ sem assinatura (teste local)
make repo GPG_KEY=<KEYID>          # assinado (chave secreta já importada no gpg)
bash scripts/verify-repo.sh --no-iso --repo repo-out
```

Além dos `.deb`, o repositório publica `packages.manifest`, `backports.policy`, a regra de pinning `99-floatix-repo` e `SHA256SUMS` (conferido pelo `build-repo.sh`).

O script `scripts/build-repo.sh` aceita:

- `--out DIR`: diretório de saída (padrão `repo-out`);
- `--pool-extra DIR`: inclui `.deb` de rebuilds upstream;
- `--extra-tree DIR` e `--extra-component NOME` (padrão `alfa`): constrói os pacotes da branch alfa em `debian/pool/alfa` e gera o índice `alfa` na mesma suíte;
- `--gpg-key KEYID` (ou `CLOVER_GPG_KEY_ID`): assina `InRelease` e `Release.gpg`.

Sem chave, o script gera um `Release` sem assinatura e avisa. O workflow de publicação exige assinatura e falha se o secret não existir. O `build-repo.sh` também recusa `.deb` de editor (`code`/`codium`) e qualquer arquivo acima de 90 MB, para não estourar o limite do GitHub Pages.

## Metapacotes disponíveis

```bash
sudo apt install floatix-desktop   # identidade + Central + Calamares + repo + guarda
sudo apt install floatix-extras    # LibreOffice Fresh 26.x + GIMP, Inkscape, Krita, Blender, Kdenlive, OBS + ferramentas de desenvolvimento (o que é pesado fica fora da ISO padrão)
sudo apt install floatix-gaming    # GameMode, MangoHud, GOverlay, vkBasalt, Vulkan/Mesa, Wine e sysctl de jogos (estilo MX Linux)
sudo apt install floatix-devel     # GCC/G++ e Clang/LLD, cmake, ninja, gdb, Rust (rustc/cargo), Python 3, Node.js/npm, git, jq, shellcheck
sudo apt install floatix-design    # GIMP, Inkscape, Krita, Blender, Kdenlive, OBS Studio
sudo apt install floatix-multimedia # VLC, MPV, Audacity, FFmpeg, HandBrake, yt-dlp, plugins do GStreamer
# Os editores não ficam no repositório do Floatix (os .deb passam de 100 MB,
# limite do GitHub Pages). O pacote floatix-* só adiciona a chave e a fonte
# assinada; o APT baixa o editor do repositório oficial:
sudo apt install floatix-vscode && sudo apt install code     # VS Code (repositório oficial assinado da Microsoft)
sudo apt install floatix-vscodium && sudo apt install codium # VSCodium (editor livre, repositório oficial assinado)
sudo apt install floatix-rescue    # GParted, TestDisk, smartmontools, ddrescue, partclone, fsarchiver, memtest86+, Timeshift
```

Aplicativos que o Debian não traz entram pelo Flathub, com um clique na Sucuri (ação **OnlyOffice and Zoom (Flatpak)**) ou no KDE Discover depois de ativar o Flatpak: `org.onlyoffice.desktopeditors` e `us.zoom.Zoom`.

## Adicionar um novo rebuild upstream

1. Crie `upstream/patches/<pacote>/meu-patch.patch` (formato `patch -p1`, caminhos `a/...` e `b/...`).
2. Adicione uma linha em `upstream/rebuild.conf`:

   ```text
   <pacote>|upstream/patches/<pacote>|Descrição curta que entra no changelog
   ```

   A 4ª coluna é opcional: lista de dependências mínimas de compilação, separadas por vírgula (exemplo: `fastfetch|upstream/patches/fastfetch|Logo do Floatix|cmake,debhelper-compat,pkgconf,libdbus-1-dev|yyjson`). Quando ela existe, o script instala só essas dependências e compila com `dpkg-buildpackage -d`, para não depender de Build-Depends opcionais que faltam no runner. A 5ª coluna, também opcional, é uma lista de dependências compiladas do código-fonte em `/usr/local`. Hoje é o `yyjson` 0.10.0, porque o runner Ubuntu não tem `libyyjson-dev`.

3. Faça push em `main` ou em `alfa-27.01` (ou rode `workflow_dispatch`). O job `upstream` compila e o job `publish` publica `.deb` `<versão>+floatix1` no componente `main` e os pacotes da branch `alfa-27.01` no componente `alfa`.

### Teste local do rebuild

```bash
sudo make upstream-rebuild PKG=nano
# ou só até aplicar patches e changelog (sem compilar):
sudo env CLOVER_SKIP_BUILD=1 bash scripts/rebuild-upstream.sh nano upstream-pool
```

O que o `scripts/rebuild-upstream.sh` faz:

1. monta um `sourceparts` privado com as fontes binárias do host (para resolver dependências) e uma lista temporária `deb-src` do Excalibur, updates e security com `signed-by` da chave Devuan em `config/devuan-archive-keyring.gpg`;
2. roda `apt-get update` em um diretório de listas próprio (`$CLOVER_WORK/upstream/<pkg>/lists`), sem mexer no `sources.list` do sistema;
3. instala o `build-dep` do pacote (ou as dependências mínimas da 4ª coluna do `rebuild.conf`, compilando com `-d`);
4. baixa as fontes com `apt-get source`;
5. aplica os patches com `patch -p1 --forward`;
6. adiciona `+floatix1` no `debian/changelog` com `dch` (`--distribution excalibur`);
7. compila só os binários com `dpkg-buildpackage -b -us -uc -j$(nproc)` e `DEB_BUILD_OPTIONS=nocheck`;
8. copia os `.deb` para `upstream-pool/`.

## O que o workflow `build-repo.yml` faz

1. **verify:** roda `verify-repo.sh --no-iso` (lint, `.deb`, políticas).
2. **upstream:** instala `build-essential`, `dpkg-dev`, `devscripts`, `fakeroot`, `patch` e `quilt`; recompila cada linha de `upstream/rebuild.conf`; salva o artefato `upstream-debs`.
3. **publish:** importa `CLOVER_GPG_PRIVATE_KEY`, roda `build-repo.sh --out public --pool-extra upstream-pool --gpg-key <KEYID>`, valida com `verify-repo.sh --no-iso --repo public` e publica `public/` na branch `gh-pages` (somente APT, `apt.html` e `index.html` curto; o site é publicado pelo repositório separado `floatix-devel/site`).
