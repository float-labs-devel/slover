# Clover Summit

**Português** | [English](en/lts.md)

O **Clover Summit** é a edição de longo prazo do Clover para máquinas de trabalho, escolas, laboratórios e ambientes corporativos.

ISO: `clover-summit-amd64.iso` (híbrida BIOS + UEFI, live e instalador).

## Diferenças em relação ao Clover GNU/Linux (Desktop)

- **Kernel LTS apenas:** usa o kernel LTS do Devuan estável (6.12 no Excalibur). Não instala o kernel atual dos backports.
- **Atualizações conservadoras:** backports continuam com prioridade 100 (opt-in). Nada dos backports entra sozinho.
- **Mesmo desktop Clover:** KDE Plasma 6 (X11), tema Clover Fluent, ícones CloverFluent/breeze coloridos, loja Discover, Sucuri, Yogurt e Clover For Everyone.
- **LibreOffice Fresh pré-instalado:** Writer, Calc, Impress, Draw, GTK 3, idioma pt-BR e fontes compatíveis com Word (Carlito, Caladea e Liberation).
- **Identidade própria:** o pacote `clover-summit-release` identifica o sistema como `Clover Summit 26.12.33` em `os-release`, `lsb-release`, `issue`, `motd`, GRUB e `/etc/clover-release`. O arquivo `/etc/clover/edition` contém `summit`; a identidade é reaplicada em cada atualização de pacote e conflita com as releases Desktop e Server.

Tudo o que vale para o Desktop (instalador Calamares que se remove ao final, SysVinit, repositório assinado, sem telemetria) vale para o Summit.

## Janela de suporte LTS

- A série **Summit 26.12** é o LTS atual, com suporte até **27.06**, quando entra o próximo LTS (**27.06.0**, junho de 2027).
- A série **26.12** é o LTS ativo: o Summit recebe o hotpatch **26.12.33** (tag `v26.12.33`, branch `main`, componente APT `main`) e continua recebendo correções e atualizações de segurança até 27.06.
- A série regular **27.01** está em **27.01.2~alfa** (tag `27.01.2-alfa`) na branch `alfa-27.01` e no componente APT `alfa`, só para Desktop e Lite. O script `clover-upgrade-27.01` troca a fonte do Desktop/Lite para `excalibur main alfa` e não altera o Summit LTS; o plano fica em [`roadmap-27.01.md`](roadmap-27.01.md).
- O Summit preserva kernel LTS, backports com prioridade 100 (opt-in), AppArmor habilitado, firewall UFW endurecido e os helpers enterprise com SysVinit (runit opcional).

## Build

```bash
make build-summit
bash scripts/verify-repo.sh --iso dist/clover-summit-amd64.iso
```
