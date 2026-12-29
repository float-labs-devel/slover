# Edições e perfis

Todas as edições usam **Slackware Current**, SysVinit (`/etc/rc.d`), `slapt-get`, `slackpkg`, `slapt-src` e `sbopkg`.

| Edição | ISO | Perfil | Série Slackware | Desktop | Slover installer |
|---|---|---|---|---|---|
| **Desktop** | `slover-amd64.iso` | Uso diário com KDE Plasma 6 | `a ap d l n x xap kde` | KDE Plasma 6 | sim |
| **Lite** | `slover-lite-amd64.iso` | Leve, estilo Salix/SLAX | `a ap d l n x xap xfce` | Xfce | sim |
| **Server** | `slover-server-amd64.iso` | Servidor sem ambiente gráfico | `a ap d l n` | nenhum | não |
| **Netinstall** | `slover-netinstall-amd64.iso` | Base mínima com `slapt-get` | `a` | nenhum | não |

## Desktop

KDE Plasma 6, temas Slover Fluent/Breath, Sucuri, Yogurt, Slover Sound, Slover Themes, Slover Power e instalador Slover installer. O repositório Slover e o Slackware Current são atualizados com `slapt-get` ou `slover update && slover upgrade`.

## Lite

Xfce com as mesmas ferramentas e repositório do Desktop, em uma ISO menor. O pós-instalação do Slover installer remove o instalador do sistema instalado.

## Server

Sem ambiente gráfico. Serviços em `/etc/rc.d` habilitados com `slover service enable NOME` ou `chmod +x`. Ideal para instalar com `slapt-get` e `slackpkg`.

## Netinstall

Imagem mínima com kernel, `pkgtools`, `slapt-get`, `slapt-src` e `sbopkg` para instalar o restante do sistema a partir do Slackware Current e do repositório Slover.
