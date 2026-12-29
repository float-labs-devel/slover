# Editions and profiles

All editions use **Slackware Current**, SysVinit (`/etc/rc.d`), `slapt-get`, `slackpkg`, `slapt-src` and `sbopkg`.

| Edition | ISO | Profile | Slackware series | Desktop | Slover installer |
|---|---|---|---|---|---|
| **Desktop** | `slover-amd64.iso` | Daily use with KDE Plasma 6 | `a ap d l n x xap kde` | KDE Plasma 6 | yes |
| **Lite** | `slover-lite-amd64.iso` | Lightweight, Salix/SLAX style | `a ap d l n x xap xfce` | Xfce | yes |
| **Server** | `slover-server-amd64.iso` | Server without a desktop | `a ap d l n` | none | no |
| **Netinstall** | `slover-netinstall-amd64.iso` | Minimal base with `slapt-get` | `a` | none | no |

## Desktop

KDE Plasma 6, Slover Fluent/Breath themes, Sucuri, Yogurt, Slover Sound, Slover Themes, Slover Power and the Slover installer installer. Slackware Current and the Slover repository update with `slapt-get` or `slover update && slover upgrade`.

## Lite

Xfce with the same tools and repository as Desktop in a smaller ISO. Slover installer post-install removes the installer from the installed system.

## Server

No graphical environment. Services in `/etc/rc.d` are enabled with `slover service enable NAME` or `chmod +x`. Good for installing with `slapt-get` and `slackpkg`.

## Netinstall

Minimal image with kernel, `pkgtools`, `slapt-get`, `slapt-src` and `sbopkg` to install the rest of the system from Slackware Current and the Slover repository.
