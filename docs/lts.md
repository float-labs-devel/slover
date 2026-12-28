# Clover Summit

O **Clover Summit** é a edição de longo prazo do Clover para máquinas de trabalho, escolas, laboratórios e ambientes corporativos.

ISO: `clover-summit-amd64.iso` (híbrida BIOS + UEFI, live e instalador).

## Diferenças em relação ao Clover GNU/Linux (Desktop)

- **Kernel LTS apenas:** usa o kernel LTS do Devuan estável (6.12 no Excalibur). Não instala o kernel atual dos backports.
- **Atualizações conservadoras:** backports continuam com prioridade 100 (opt-in). Nada dos backports entra sozinho.
- **Mesmo desktop Clover:** KDE Plasma 6 (X11), tema Clover Breath, ícones Breeze coloridos, loja Discover, Sucuri, Yogurt e Clover For Everyone.
- **LibreOffice Fresh pré-instalado:** Writer, Calc, Impress, Draw, GTK 3, idioma pt-BR e fontes compatíveis com Word (Carlito, Caladea e Liberation).
- **Identidade própria:** o pacote `clover-summit-release` identifica o sistema como `Clover Summit 26.12.32` em `os-release`, `lsb-release`, `issue`, `motd`, GRUB e `/etc/clover-release`. O arquivo `/etc/clover/edition` contém `summit`; a identidade é reaplicada em cada atualização de pacote e conflita com as releases Desktop e Server.

Tudo o que vale para o Desktop (instalador Calamares que se remove ao final, SysVinit, repositório assinado, sem telemetria) vale para o Summit.

## Janela de suporte LTS

- A série **Summit 26.12** é o LTS atual, com suporte até **27.06**, quando entra o próximo LTS (**27.06.0**, junho de 2027).
- A série **26.12** é ativa e adaptável: `26.12.32` recebe correções, pode receber novos recursos e apps e recebe atualizações maiores de segurança e add-ons até 27.06.
- A próxima série regular é **27.01.0** (janeiro de 2027), com o plano em [`roadmap-27.01.md`](roadmap-27.01.md).
- O Summit preserva kernel LTS, backports com prioridade 100 (opt-in), AppArmor habilitado, firewall UFW endurecido e os helpers enterprise com SysVinit (runit opcional).

## Build

```bash
make build-summit
bash scripts/verify-repo.sh --iso dist/clover-summit-amd64.iso
```
