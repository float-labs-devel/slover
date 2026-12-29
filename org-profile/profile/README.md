<div align="center">

<img src="https://raw.githubusercontent.com/float-labs-devel/slover/main/slover-logo.png" alt="Slover GNU/Linux" width="120" height="120">

# Slover GNU/Linux

**Uma distro GNU/Linux leve, estável e livre do systemd, feita para durar no seu computador.**

[![Base](https://img.shields.io/badge/base-Devuan%20Excalibur-2f7d3a)](https://www.devuan.org/)
[![Init](https://img.shields.io/badge/init-SysVinit%20(runit%20opcional)-1f6f9e)](https://github.com/float-labs-devel/slover)
[![Desktop](https://img.shields.io/badge/desktop-KDE%20Plasma%206%20(X11)-1d99f3)](https://github.com/float-labs-devel/slover)
[![Pacotes](https://img.shields.io/badge/pacotes-APT%20assinado-35bfa4)](https://float-labs-devel.github.io/slover/debian)

[Site oficial](https://float-labs-devel.github.io/site/) ·
[Repositório APT](https://float-labs-devel.github.io/slover/debian) ·
[Downloads](https://github.com/float-labs-devel/slover/releases) ·
[Documentação](https://github.com/float-labs-devel/slover/tree/main/docs) ·
[Versões](https://github.com/float-labs-devel/slover/blob/main/docs/versoes.md)

</div>

## Propósito

O Slover existe para quem quer usar o computador no dia a dia sem brigar com o sistema. Ele parte do **Devuan Excalibur estável** (base Debian 13, sem `systemd`) e entrega uma experiência pronta: **KDE Plasma 6 em X11**, **SysVinit** (com `runit` opcional), `apt` e os repositórios do Devuan a funcionar como esperado, sem `snap`, sem telemetria e sem pacotes que ninguém pediu.

A ideia não é reescrever o Linux nem inventar modas: é montar uma base **limpa, previsível e auditável**, com as ferramentas práticas que costumam faltar na primeira hora, e que roda bem em PCs de 10 a 15 anos, notebooks modestos e máquinas atuais.

## Objetivo

- **Facilitar o uso diário:** Sucuri com módulos de sistema, atualizações, repositórios, rede, usuários, backups, drivers e ajustes; **Yogurt** (CLI + GUI) como gerenciador de pacotes APT, `.deb` locais, Flatpak e AppImage.
- **Manter atualização segura:** repositório APT próprio, **assinado**, com `Acquire-By-Hash`, pin 600 e proteção contra mistura com `testing`/`sid`; ISOs públicas nas releases.
- **Preservar a liberdade de init:** SysVinit por padrão; trocar de init nunca deixa o sistema sem boot.
- **Ser acessível e internacional:** texto simples, atalhos de teclado, nomes acessíveis (ATK), interface em inglês neutro e português (pt-BR), padrões neutros de idioma, teclado e fuso horário.
- **Crescer sem quebrar:** mudanças pequenas, modulares e empacotadas como `.deb`; migração de instalações existentes sem reinstalar.

## O que mantemos

| Repositório | O que é | Onde |
|---|---|---|
| **`float-labs-devel/slover`** | Distro, código-fonte, empacotamento `.deb`, scripts de build das ISOs, documentação e releases (Desktop, Summit, Server e Netinstall). A branch `gh-pages` publica o **repositório APT assinado** e a página de pacotes (`apt.html`). | [github.com/float-labs-devel/slover](https://github.com/float-labs-devel/slover) |
| **`float-labs-devel/site`** | Site oficial da distro, em **repositório separado**, publicado pelo GitHub Pages com workflow próprio | [Site](https://float-labs-devel.github.io/site/) · [Repositório](https://github.com/float-labs-devel/site) |
| **`float-labs-devel/.github`** | Perfil da organização (este texto) | [github.com/float-labs-devel/.github](https://github.com/float-labs-devel/.github) |

### No repositório principal

- **Sistema base (`slover-base-config`):** identidade, tema Slover Breath, ícones Breeze com a logo do Slover, splash, SDDM Breeze, wallpapers, `sysctl`, `zram` e scripts de sessão.
- **Ferramentas (`slover-magic`):** `central-slover`, `slover-doctor`, `slover-help`, `slover-migrate`, `slover-rescue`, `slover-install`, `slover-services`, `slover-update` e utilitários de desktop.
- **Gerenciador de pacotes (`yogurt`):** CLI e GUI GTK 3 com busca no APT (literal), ícones reais dos apps, aba de atualizações, instalação de `.deb` local e backends opcionais Flatpak/Homebrew/AM.
- **Metapacotes:** `slover-desktop`, `float-labs-devel`, `slover-design`, `slover-extras`, `slover-gaming`, `slover-multimedia`, `slover-rescue` e editores (`slover-vscode`, `slover-vscodium`).
- **Repositório APT:** `slover-repo` + `slover-archive-keyring` + `slover-apt-guard`; rebuilds upstream com patches `+sloverN`.
- **ISOs e releases:** Desktop (`slover-amd64.iso`), Summit (`slover-summit-amd64.iso`, kernel LTS), Server (`slover-server-amd64.iso`) e Netinstall (`slover-netinstall-amd64.iso`).
- **Site e documentação:** fonte do site em `site/`, publicada no repositório separado; manuais em `docs/`.

### O que não está no escopo

- Não somos um fork do Debian: os pacotes continuam vindo do Devuan e do Debian.
- Não é rolling release: seguimos o Excalibur estável e os backports são opt-in (prioridade 100).
- Sem `systemd`, sem `snap`, sem repositórios não assinados e sem `curl | sh`.
- A chave privada que assina o repositório **nunca** fica no git: fica nos segredos do GitHub Actions.

## Usar o repositório APT

```bash
sudo install -m 0644 slover-archive-keyring.gpg /usr/share/keyrings/
echo "deb [signed-by=/usr/share/keyrings/slover-archive-keyring.gpg] https://float-labs-devel.github.io/slover/debian excalibur main" \
  | sudo tee /etc/apt/sources.list.d/slover.list
sudo apt update
```

Ou instale `slover-archive-keyring`, `slover-repo` e `slover-apt-guard` no sistema.

## Participar

- Encontrou um problema? Abra uma [issue](https://github.com/float-labs-devel/slover/issues).
- Quer contribuir? Leia a [documentação](https://github.com/float-labs-devel/slover/tree/main/docs), faça um fork e envie um pull request pequeno e temático.
- Mantido por **floatingskies** e contribuidores da comunidade Slover.
