# Floatix Fluent: visual do flagship

**Português** | [English](en/design-floatix-fluent.md)

![Prévia do Floatix Fluent](images/floatix-fluent-preview.png)

O **Floatix Fluent** é o visual padrão do flagship **KDE Plasma Desktop / Summit**. Ele usa os temas do projeto Fluent, de Vince Liuice, com as cores do **Floatix Breath**: estilo Plasma e Kvantum do **Fluent-kde**, ícones do **Fluent-icon-theme** e temas GTK do **Fluent-gtk-theme**. O destaque é o verde-água do Breath (`#35bfa4`), com as superfícies claras e escuras do Breath.

Os arquivos do Fluent são originais e usam a licença **GPL-3.0**. O Floatix só renomeia os temas para `FloatixFluent`, troca as cores para a paleta Breath, escolhe as variantes clara e escura e remove partes que o Floatix não usa. Os créditos, os links dos projetos e o texto da GPL-3.0 ficam em `/usr/share/doc/floatix-base-config/CLOVER-FLUENT-NOTICE` e `FLUENT-GPL-3.0.txt`.

## Como usar

Abra **Sucuri > Aparência** e escolha **Floatix Fluent** ou **Floatix Fluent Dark**. Ou rode:

```bash
floatix-look fluent        # Claro, com cores Floatix Breath
floatix-look fluent-dark   # Escuro, com cores Floatix Breath Dark
floatix-themes apply-theme fluent
floatix-themes apply-theme fluent-dark
```

Os temas também aparecem no seletor de temas globais do KDE como **Floatix Fluent** e **Floatix Fluent Dark**. O Floatix Fluent já vem ativo por padrão (`/etc/skel/.config/kdeglobals`, `kwinrc`, GTK 2/3/4 e Kvantum, `/etc/xdg/kdeglobals` e `ksplashrc`). Para voltar ao padrão, rode `floatix-look fluent` ou `floatix-look fluent-dark`; o Floatix Light/Dark segue disponível com `floatix-look light` ou `floatix-look dark`.

## O que vem no tema

- **Cores:** `FloatixFluent` e `FloatixFluentDark`, com a mesma paleta de `FloatixBreath` e `FloatixBreathDark`.
- **Plasma:** estilos `FloatixFluent` e `FloatixFluentDark`, feitos a partir do Fluent-kde (variante teal) e recoloridos para `#35bfa4`; visual global `org.floatix.fluent.desktop` e `org.floatix.fluent-dark.desktop`.
- **Kvantum:** estilos `FloatixFluent` e `FloatixFluentDark` (`widgetStyle=kvantum`), com destaque `#35bfa4`, superfícies do Breath e cantos arredondados do Fluent.
- **Ícones:** temas `FloatixFluent` e `FloatixFluent-dark`, feitos a partir do Fluent-icon-theme e otimizados: só `scalable` e `symbolic`, SVG sem metadados de editor, PNGs internos recomprimidos sem perda, zero links quebrados e cerca de 9,6 MB de dados reais (4.201 + 2.339 SVGs, com aliases por symlink). As pastas e os ícones de lugar usam o verde-água `#35bfa4`; os simbólicos claros usam o texto Breath `#292f34` e os escuros `#ececec`, e os azuis antigos do Breeze viram `#35bfa4`. O tema escuro herda os escaláveis do claro e troca só os simbólicos.
- **GTK 2/3/4:** temas `FloatixFluent` e `FloatixFluent-dark`, compilados do Fluent-gtk-theme (variante teal) com a paleta Breath, para Sucuri, Yogurt e todos os apps GTK.
- **Papel de parede padrão:** **Coast of Emerald** (`floatix-coast-of-emerald.jpg`) no Plasma, no GRUB 2 e no SDDM. O **Floatix Fluent** (`floatix-fluent.jpg`), a partir do fundo teal do Fluent-kde, continua no seletor comum do KDE.
- **Decoração de janela (Aurorae):** temas `FloatixFluent` e `FloatixFluentDark` em `/usr/share/aurorae/themes`, a partir do Fluent-kde, com as superfícies do Breath (`#fcfcfc`/`#f7f7f7` no claro, `#2a2e32`/`#232629` no escuro), texto `#292f34`/`#ececec`, botão fechar nas cores Breath (`#e74c3c`/`#e06c75`) e destaque `#35bfa4` nas abas. O `floatix-look fluent|fluent-dark` troca a decoração para Aurorae; Floatix Light/Dark e Breeze continuam com Breeze.

Apps Kvantum abertos antes da troca podem precisar ser reabertos para mostrar o estilo novo. O `floatix-look` aplica o esquema, o estilo Plasma, a decoração Aurorae, os ícones, o Kvantum e o GTK ao vivo; o `floatix_theme.py` atualiza GTK 2/3/4, XSETTINGS, Trinity, OpenBox, Polybar, Rofi, Dunst e Conky.

## Layouts BigLinux

O **Floatix Themes** traz os cinco layouts do BigLinux feitos só com applets padrão do Plasma 6, sem extensões nem plugins do BigLinux (`org.biglinux.*`, `luisbocanegra.*`, `org.kde.windowtitle` ou `org.kde.windowbuttons`):

| Layout | Painéis e applets padrão |
|---|---|
| **Classic** | Painel inferior fixo de 40 px com Kicker, minimizar tudo, lista de tarefas, mostrar desktop, bandeja e relógio. |
| **Modern** | Barra inferior flutuante e centralizada de 40 px (144 a 1280 px) com Kickoff, icontasks, bandeja, relógio e mostrar desktop. |
| **Next-G** | Barra superior de 27 px (mostrar desktop, appmenu, bandeja e relógio) e dock inferior flutuante de 56 px que esquiva janelas (Kickoff, mostrar desktop, icontasks, travar/sair). |
| **Vanilla** | Painel inferior flutuante de 44 px e largura total com Kickoff, icontasks, separador, bandeja, relógio e mostrar desktop. |
| **K-Unity** | Barra superior de 32 px com appmenu, bandeja e relógio, mais painel esquerdo vertical de 40 px com Kickoff, icontasks, lixeira e espaçador. |

Aplique com `floatix-themes apply-layout <classic|modern|next-g|vanilla|k-unity>`; os aliases `nextg` e `kunity` também funcionam. No Plasma 6 o script recria os painéis em todas as telas; no Trinity Desktop (TDE) ele ajusta o kicker. O layout não troca o tema nem o papel de parede. Com **Floatix Fluent** ativo, as prévias dos layouts na janela do Floatix Themes usam a paleta do Fluent (verde-água `#35bfa4` e superfícies Breath), e o tema continua aplicado depois da troca de layout.

## Arquivos principais

- `packaging/floatix-base-config/usr/share/color-schemes/FloatixFluent*.colors`
- `packaging/floatix-base-config/usr/share/plasma/desktoptheme/FloatixFluent*`
- `packaging/floatix-base-config/usr/share/plasma/look-and-feel/org.floatix.fluent*.desktop`
- `packaging/floatix-base-config/usr/share/aurorae/themes/FloatixFluent*`
- `packaging/floatix-base-config/usr/share/Kvantum/FloatixFluent*`
- `packaging/floatix-base-config/usr/share/icons/FloatixFluent*`
- `packaging/floatix-base-config/usr/share/themes/FloatixFluent*`
- `packaging/floatix-base-config/usr/share/backgrounds/floatix/floatix-fluent.jpg`
- `packaging/floatix-base-config/usr/share/wallpapers/Floatix-fluent`
- `packaging/floatix-base-config/usr/share/doc/floatix-base-config/CLOVER-FLUENT-NOTICE`

O pacote `qt-style-kvantum` está em `config/packages.list` para o ISO Desktop/Summit. A prévia em `docs/images/floatix-fluent-preview.png` vem do Fluent-kde.

## Origem e licença

- Fluent-kde: https://github.com/vinceliuice/Fluent-kde
- Fluent-icon-theme: https://github.com/vinceliuice/Fluent-icon-theme
- Fluent-gtk-theme: https://github.com/vinceliuice/Fluent-gtk-theme

Os três projetos são de Vince Liuice e contribuidores, com licença GNU GPL v3.
