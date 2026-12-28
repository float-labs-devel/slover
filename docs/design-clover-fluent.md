# Clover Fluent: visual do flagship

**Português** | [English](en/design-clover-fluent.md)

![Prévia do Clover Fluent](images/clover-fluent-preview.png)

O **Clover Fluent** é o visual padrão do flagship **KDE Plasma Desktop / Summit**. Ele usa os temas do projeto Fluent, de Vince Liuice, com as cores do **Clover Breath**: estilo Plasma e Kvantum do **Fluent-kde**, ícones do **Fluent-icon-theme** e temas GTK do **Fluent-gtk-theme**. O destaque é o verde-água do Breath (`#35bfa4`), com as superfícies claras e escuras do Breath.

Os arquivos do Fluent são originais e usam a licença **GPL-3.0**. O Clover só renomeia os temas para `CloverFluent`, troca as cores para a paleta Breath, escolhe as variantes clara e escura e remove partes que o Clover não usa. Os créditos, os links dos projetos e o texto da GPL-3.0 ficam em `/usr/share/doc/clover-base-config/CLOVER-FLUENT-NOTICE` e `FLUENT-GPL-3.0.txt`.

## Como usar

Abra **Sucuri > Aparência** e escolha **Clover Fluent** ou **Clover Fluent Dark**. Ou rode:

```bash
clover-look fluent        # Claro, com cores Clover Breath
clover-look fluent-dark   # Escuro, com cores Clover Breath Dark
clover-themes apply-theme fluent
clover-themes apply-theme fluent-dark
```

Os temas também aparecem no seletor de temas globais do KDE como **Clover Fluent** e **Clover Fluent Dark**. O Clover Fluent já vem ativo por padrão (`/etc/skel/.config/kdeglobals`, `kwinrc`, GTK 2/3/4 e Kvantum, `/etc/xdg/kdeglobals` e `ksplashrc`). Para voltar ao padrão, rode `clover-look fluent` ou `clover-look fluent-dark`; o Clover Light/Dark segue disponível com `clover-look light` ou `clover-look dark`.

## O que vem no tema

- **Cores:** `CloverFluent` e `CloverFluentDark`, com a mesma paleta de `CloverBreath` e `CloverBreathDark`.
- **Plasma:** estilos `CloverFluent` e `CloverFluentDark`, feitos a partir do Fluent-kde (variante teal) e recoloridos para `#35bfa4`; visual global `org.clover.fluent.desktop` e `org.clover.fluent-dark.desktop`.
- **Kvantum:** estilos `CloverFluent` e `CloverFluentDark` (`widgetStyle=kvantum`), com destaque `#35bfa4`, superfícies do Breath e cantos arredondados do Fluent.
- **Ícones:** temas `CloverFluent` e `CloverFluent-dark`, feitos a partir do Fluent-icon-theme e otimizados: só `scalable` e `symbolic`, SVG sem metadados de editor, PNGs internos recomprimidos sem perda, zero links quebrados e cerca de 9,6 MB de dados reais (4.201 + 2.339 SVGs, com aliases por symlink). As pastas e os ícones de lugar usam o verde-água `#35bfa4`; os simbólicos claros usam o texto Breath `#292f34` e os escuros `#ececec`, e os azuis antigos do Breeze viram `#35bfa4`. O tema escuro herda os escaláveis do claro e troca só os simbólicos.
- **GTK 2/3/4:** temas `CloverFluent` e `CloverFluent-dark`, compilados do Fluent-gtk-theme (variante teal) com a paleta Breath, para Sucuri, Yogurt e todos os apps GTK.
- **Papel de parede padrão:** **Coast of Emerald** (`clover-coast-of-emerald.jpg`) no Plasma, no GRUB 2 e no SDDM. O **Clover Fluent** (`clover-fluent.jpg`), a partir do fundo teal do Fluent-kde, continua no seletor comum do KDE.
- **Decoração de janela (Aurorae):** temas `CloverFluent` e `CloverFluentDark` em `/usr/share/aurorae/themes`, a partir do Fluent-kde, com as superfícies do Breath (`#fcfcfc`/`#f7f7f7` no claro, `#2a2e32`/`#232629` no escuro), texto `#292f34`/`#ececec`, botão fechar nas cores Breath (`#e74c3c`/`#e06c75`) e destaque `#35bfa4` nas abas. O `clover-look fluent|fluent-dark` troca a decoração para Aurorae; Clover Light/Dark e Breeze continuam com Breeze.

Apps Kvantum abertos antes da troca podem precisar ser reabertos para mostrar o estilo novo. O `clover-look` aplica o esquema, o estilo Plasma, a decoração Aurorae, os ícones, o Kvantum e o GTK ao vivo; o `clover_theme.py` atualiza GTK 2/3/4, XSETTINGS, Trinity, OpenBox, Polybar, Rofi, Dunst e Conky.

## Layouts BigLinux

O **Clover Themes** traz os cinco layouts do BigLinux feitos só com applets padrão do Plasma 6, sem extensões nem plugins do BigLinux (`org.biglinux.*`, `luisbocanegra.*`, `org.kde.windowtitle` ou `org.kde.windowbuttons`):

| Layout | Painéis e applets padrão |
|---|---|
| **Classic** | Painel inferior fixo de 40 px com Kicker, minimizar tudo, lista de tarefas, mostrar desktop, bandeja e relógio. |
| **Modern** | Barra inferior flutuante e centralizada de 40 px (144 a 1280 px) com Kickoff, icontasks, bandeja, relógio e mostrar desktop. |
| **Next-G** | Barra superior de 27 px (mostrar desktop, appmenu, bandeja e relógio) e dock inferior flutuante de 56 px que esquiva janelas (Kickoff, mostrar desktop, icontasks, travar/sair). |
| **Vanilla** | Painel inferior flutuante de 44 px e largura total com Kickoff, icontasks, separador, bandeja, relógio e mostrar desktop. |
| **K-Unity** | Barra superior de 32 px com appmenu, bandeja e relógio, mais painel esquerdo vertical de 40 px com Kickoff, icontasks, lixeira e espaçador. |

Aplique com `clover-themes apply-layout <classic|modern|next-g|vanilla|k-unity>`; os aliases `nextg` e `kunity` também funcionam. No Plasma 6 o script recria os painéis em todas as telas; no Trinity Desktop (TDE) ele ajusta o kicker. O layout não troca o tema nem o papel de parede. Com **Clover Fluent** ativo, as prévias dos layouts na janela do Clover Themes usam a paleta do Fluent (verde-água `#35bfa4` e superfícies Breath), e o tema continua aplicado depois da troca de layout.

## Arquivos principais

- `packaging/clover-base-config/usr/share/color-schemes/CloverFluent*.colors`
- `packaging/clover-base-config/usr/share/plasma/desktoptheme/CloverFluent*`
- `packaging/clover-base-config/usr/share/plasma/look-and-feel/org.clover.fluent*.desktop`
- `packaging/clover-base-config/usr/share/aurorae/themes/CloverFluent*`
- `packaging/clover-base-config/usr/share/Kvantum/CloverFluent*`
- `packaging/clover-base-config/usr/share/icons/CloverFluent*`
- `packaging/clover-base-config/usr/share/themes/CloverFluent*`
- `packaging/clover-base-config/usr/share/backgrounds/clover/clover-fluent.jpg`
- `packaging/clover-base-config/usr/share/wallpapers/Clover-fluent`
- `packaging/clover-base-config/usr/share/doc/clover-base-config/CLOVER-FLUENT-NOTICE`

O pacote `qt-style-kvantum` está em `config/packages.list` para o ISO Desktop/Summit. A prévia em `docs/images/clover-fluent-preview.png` vem do Fluent-kde.

## Origem e licença

- Fluent-kde: https://github.com/vinceliuice/Fluent-kde
- Fluent-icon-theme: https://github.com/vinceliuice/Fluent-icon-theme
- Fluent-gtk-theme: https://github.com/vinceliuice/Fluent-gtk-theme

Os três projetos são de Vince Liuice e contribuidores, com licença GNU GPL v3.
