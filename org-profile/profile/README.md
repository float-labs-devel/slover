<div align="center">

<img src="https://raw.githubusercontent.com/floatix-devel/floatix/main/floatix-logo.png" alt="Floatix GNU/Linux" width="120" height="120">

# Floatix GNU/Linux

**Uma distro GNU/Linux leve, estável e livre do systemd, feita para durar no seu computador.**

[![Base](https://img.shields.io/badge/base-Devuan%20Excalibur-2f7d3a)](https://www.devuan.org/)
[![Init](https://img.shields.io/badge/init-SysVinit%20(runit%20opcional)-1f6f9e)](https://github.com/floatix-devel/floatix)
[![Desktop](https://img.shields.io/badge/desktop-KDE%20Plasma%206%20(X11)-1d99f3)](https://github.com/floatix-devel/floatix)
[![Pacotes](https://img.shields.io/badge/pacotes-APT%20assinado-35bfa4)](https://floatix-devel.github.io/floatix/debian)

[Site oficial](https://floatix-devel.github.io/site/) ·
[Repositório APT](https://floatix-devel.github.io/floatix/debian) ·
[Downloads](https://github.com/floatix-devel/floatix/releases) ·
[Documentação](https://github.com/floatix-devel/floatix/tree/main/docs) ·
[Versões](https://github.com/floatix-devel/floatix/blob/main/docs/versoes.md)

</div>

## Propósito

O Floatix existe para quem quer usar o computador no dia a dia sem brigar com o sistema. Ele parte do **Devuan Excalibur estável** (base Debian 13, sem `systemd`) e entrega uma experiência pronta: **KDE Plasma 6 em X11**, **SysVinit** (com `runit` opcional), `apt` e os repositórios do Devuan a funcionar como esperado, sem `snap`, sem telemetria e sem pacotes que ninguém pediu.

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
| **`floatix-devel/floatix`** | Distro, código-fonte, empacotamento `.deb`, scripts de build das ISOs, documentação e releases (Desktop, Summit, Server e Netinstall). A branch `gh-pages` publica o **repositório APT assinado** e a página de pacotes (`apt.html`). | [github.com/floatix-devel/floatix](https://github.com/floatix-devel/floatix) |
| **`floatix-devel/site`** | Site oficial da distro, em **repositório separado**, publicado pelo GitHub Pages com workflow próprio | [Site](https://floatix-devel.github.io/site/) · [Repositório](https://github.com/floatix-devel/site) |
| **`floatix-devel/.github`** | Perfil da organização (este texto) | [github.com/floatix-devel/.github](https://github.com/floatix-devel/.github) |

### No repositório principal

- **Sistema base (`floatix-base-config`):** identidade, tema Floatix Breath, ícones Breeze com a logo do Floatix, splash, SDDM Breeze, wallpapers, `sysctl`, `zram` e scripts de sessão.
- **Ferramentas (`floatix-magic`):** `central-floatix`, `floatix-doctor`, `floatix-help`, `floatix-migrate`, `floatix-rescue`, `floatix-install`, `floatix-services`, `floatix-update` e utilitários de desktop.
- **Gerenciador de pacotes (`yogurt`):** CLI e GUI GTK 3 com busca no APT (literal), ícones reais dos apps, aba de atualizações, instalação de `.deb` local e backends opcionais Flatpak/Homebrew/AM.
- **Metapacotes:** `floatix-desktop`, `floatix-devel`, `floatix-design`, `floatix-extras`, `floatix-gaming`, `floatix-multimedia`, `floatix-rescue` e editores (`floatix-vscode`, `floatix-vscodium`).
- **Repositório APT:** `floatix-repo` + `floatix-archive-keyring` + `floatix-apt-guard`; rebuilds upstream com patches `+floatixN`.
- **ISOs e releases:** Desktop (`floatix-amd64.iso`), Summit (`floatix-summit-amd64.iso`, kernel LTS), Server (`floatix-server-amd64.iso`) e Netinstall (`floatix-netinstall-amd64.iso`).
- **Site e documentação:** fonte do site em `site/`, publicada no repositório separado; manuais em `docs/`.

### O que não está no escopo

- Não somos um fork do Debian: os pacotes continuam vindo do Devuan e do Debian.
- Não é rolling release: seguimos o Excalibur estável e os backports são opt-in (prioridade 100).
- Sem `systemd`, sem `snap`, sem repositórios não assinados e sem `curl | sh`.
- A chave privada que assina o repositório **nunca** fica no git: fica nos segredos do GitHub Actions.

## Usar o repositório APT

```bash
sudo install -m 0644 floatix-archive-keyring.gpg /usr/share/keyrings/
echo "deb [signed-by=/usr/share/keyrings/floatix-archive-keyring.gpg] https://floatix-devel.github.io/floatix/debian excalibur main" \
  | sudo tee /etc/apt/sources.list.d/floatix.list
sudo apt update
```

Ou instale `floatix-archive-keyring`, `floatix-repo` e `floatix-apt-guard` no sistema.

## Participar

- Encontrou um problema? Abra uma [issue](https://github.com/floatix-devel/floatix/issues).
- Quer contribuir? Leia a [documentação](https://github.com/floatix-devel/floatix/tree/main/docs), faça um fork e envie um pull request pequeno e temático.
- Mantido por **floatingskies** e contribuidores da comunidade Floatix.
