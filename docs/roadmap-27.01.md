# Plano de lançamento: 27.01 (janeiro de 2027)

## Checklist de preparação para 27.01.0

A tag **`27.01-alfa`** publica a linha Desktop/Lite em `27.01.0~alfa`. O script
`clover-upgrade-27.01` atualiza Desktop, Lite Trinity e Lite OpenBox para essa
série; o **Clover Summit LTS** não é movido e permanece em **26.12.32**
(tag `v26.12.32`).

O terreno já está preparado: a Sucuri não tem ações nem traduções duplicadas, o
`clover-doctor` reconhece `elogind-daemon`, `power-profiles-daemon` e
`/usr/sbin/aa-status`, o `clover-apparmor` encontra `aa-status`/`aa-enforce` no
PATH de usuário e o `verify-repo.sh` ignora `__pycache__`/`*.pyc`.

A linha **27.01 alfa** fica na branch `alfa-27.01` (tag `27.01-alfa`) e no componente APT `alfa`; a branch `main` e o componente `main` ficam na linha LTS **26.12.32** do Summit. O script `clover-upgrade-27.01` troca a fonte do Desktop/Lite para `excalibur main alfa`. Para promover a 27.01.0, a branch alfa é integrada em `main` e o componente alfa deixa de ser necessário.

Antes de lançar a **27.01.0**:

1. Rodar `bash scripts/check-release.sh` e `bash scripts/verify-repo.sh --no-iso`
   sem FAIL.
2. Decidir os textos da 27.01.0 (novidades e correções) e adicionar uma seção
   `## 27.01.0` em `docs/versoes.md`, mantendo o histórico das versões 26.12.
3. Trocar a versão atual por `27.01.0` nos pacotes (`DEBIAN/control`),
   `APP_VERSION`, `VERSION` (`CLOVER_VERSION`, `CLOVER_SERIES` e
   `CLOVER_NEXT_VERSION`), `os-release`, `lsb-release`, `issue`, `motd`,
   Calamares, site, README e docs (seguir a seção "Como preparar a próxima
   versão" em `docs/versoes.md`).
4. Rodar de novo `bash scripts/check-release.sh` e `bash scripts/verify-repo.sh`
   e confirmar OK em todos os pacotes, branding e site.
5. Construir as ISOs e rodar o smoke test (`CLOVER_BOOT_OK`) em SysVinit e runit.
6. Criar o commit de release, a tag anotada `v27.01.0` e publicar `main` e a tag.
7. Manter a série 26.12 ativa com hotpatches, segurança e add-ons, e o Summit
   26.12 como LTS até 27.06.

A série **26.12** é ativa e adaptável. Ela recebe correções e hotpatches, pode
receber novos recursos e apps quando o usuário pedir, e recebe atualizações
maiores com correções de segurança e add-ons. Assim, a 26.12 continua sendo uma
base sólida, mas adaptável, sem congelar depois da 27.01.

O **Clover Summit 26.12** é o LTS atual, com suporte até **27.06**, quando entra
o próximo LTS (**Clover Summit 27.06.0**, junho de 2027). A próxima série regular
é **27.01.0** (janeiro de 2027).

## Base e fundação

- Manter a base Devuan estável (Debian 13 sem systemd), SysVinit como PID 1 e
  runit opcional com `/etc/service`, `sv` e retorno seguro ao SysVinit.
- AppArmor habilitado por padrão em todas as edições, com perfis em enforce e
  opção de complain para diagnóstico.
- Firewall UFW com negação de entrada/roteamento, saída permitida, log baixo e
  hardening de rede do kernel (`/etc/sysctl.d/99-clover-firewall.conf`).
- Hardening conservador cedo no boot (`99-clover-foundation.conf`) e
  `polkitd`/`dbus`/`elogind` sempre ativos para diálogos administrativos e
  instalação de temas SDDM.
- Repositório APT assinado, atualizações reproduzíveis, ISOs com limite de
  tamanho verificado no CI e nenhum resquício de systemd/snap.
- Manter a série 26.12 ativa: correções, novos recursos e apps, atualizações de
  segurança e add-ons continuam chegando mesmo depois da 27.01.

## Desktop e integração

- Clover Light/Dark e Breeze/Breeze Dark ao vivo em Plasma, Trinity, OpenBox,
  GTK 2/3/4, Polybar, Rofi, Dunst, Clonky/Conky e telas de login (TDM/LightDM).
- Sucuri com terminal escolhido pelo usuário (`clover-terminal`) ou padrão do
  sistema, usado por `clover-magic-cmd`, Yogurt e todas as ferramentas.
- Clover Enterprise com CLI (`clover-enterprise`) e GUI GTK 3 + Clover-UI
  (`clover-enterprise-gui`), auditoria somente leitura e perfis office, server
  e homelab sobre SysVinit.
- Yogurt com carregamento assíncrono, atalhos (Ctrl+F, F5/Ctrl+R, Esc, Ctrl+Q),
  recarregamento sem fechar a janela e integração com o terminal escolhido.
- Clover Sound e Clover Themes em GTK 3, sem componentes do BigLinux e sem
  systemd, com áudio PipeWire e temas/layouts/papéis de parede para Plasma 6 e
  Trinity Desktop.
- Atalhos da área de trabalho (Sucuri, Yogurt, Ajuda do Clover e Firewatch)
  podem ser apagados pelo usuário e não são recriados no login.

## Metas de comparação (OpenSUSE Leap, Ubuntu e Devuan)

O objetivo é ser uma base mais leve, previsível e controlável — sem promessas
de superioridade genérica:

| Critério | Meta do Clover 27.01 |
|---|---|
| Init | SysVinit por padrão; runit opcional; systemd nunca imposto |
| Tamanho | ISO Desktop enxuta (~1 GB) e edições Lite menores que as do Leap/Ubuntu |
| Segurança | AppArmor + UFW endurecido + hardening sysctl + APT guard + shell guard |
| Atualizações | Repositório APT assinado, hotpatches mensais, série 26.12 ativa com segurança e add-ons, e Summit LTS até 27.06 (próximo LTS 27.06.0) |
| Privacidade | Sem telemetria, sem snap, sem dependência de serviços remotos |
| Administração | Sucuri local (GTK 3 nativo) + helpers CLI com `--dry-run` e logs exatos |
| Enterprise | Perfis office/server/homelab, SSH/UFW/fail2ban, backup e auditoria |
| Base Devuan | Compatibilidade com pacotes Debian/Devuan Excalibur, sem systemd |

## Critérios de saída

- `bash scripts/verify-repo.sh` sem FAIL em todas as edições e workflows.
- ISOs Desktop, Summit, Lite Trinity, Summit Lite Trinity, Lite OpenBox,
  Summit Lite OpenBox, Server e Netinstall construídas pelo CI e verificadas.
- Teste de boot em QEMU com `CLOVER_BOOT_OK` em SysVinit e runit opcional.
- Troca de tema ao vivo validada em Plasma, Trinity, OpenBox e apps GTK 3/4.
- Instalação de tema SDDM/Discover sem o erro de PolicyKit/DBus helper.
- Série 26.12 ainda recebendo hotpatches, correções de segurança, novos apps e
  add-ons, com o Summit 26.12 LTS até 27.06 e o LTS 27.06.0 planejado.
