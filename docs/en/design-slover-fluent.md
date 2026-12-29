# Slover Fluent: flagship look

**English** | [Português](../design-slover-fluent.md)

![Slover Fluent preview](../images/slover-fluent-preview.png)

**Slover Fluent** is the default look of the **KDE Plasma Desktop / Summit** flagship. It uses the Fluent themes by Vince Liuice with the **Slover Breath** colours: Plasma and Kvantum styles from **Fluent-kde**, icons from **Fluent-icon-theme** and GTK themes from **Fluent-gtk-theme**. The accent is the Breath teal (`#35bfa4`), with the light and dark Breath surfaces.

The Fluent files are original upstream assets under the **GPL-3.0** licence. Slover only renames the themes to `SloverFluent`, changes the colours to the Breath palette, selects the light and dark variants and removes parts that Slover does not use. Credits, project links and the GPL-3.0 text are in `/usr/share/doc/slover-base-config/SLOVER-FLUENT-NOTICE` and `FLUENT-GPL-3.0.txt`.

## How to use it

Open **Sucuri > Appearance** and select **Slover Fluent** or **Slover Fluent Dark**. Or run:

```bash
slover-look fluent        # Light, with Slover Breath colours
slover-look fluent-dark   # Dark, with Slover Breath Dark colours
slover-themes apply-theme fluent
slover-themes apply-theme fluent-dark
```

The themes also appear in the KDE global theme picker as **Slover Fluent** and **Slover Fluent Dark**. Slover Fluent is already the default (`/etc/skel/.config/kdeglobals`, `kwinrc`, GTK 2/3/4 and Kvantum, `/etc/xdg/kdeglobals` and `ksplashrc`). To return to the default, run `slover-look fluent` or `slover-look fluent-dark`; Slover Light/Dark remains available with `slover-look light` or `slover-look dark`.

## What the theme includes

- **Colours:** `SloverFluent` and `SloverFluentDark`, using the same palette as `SloverBreath` and `SloverBreathDark`.
- **Plasma:** `SloverFluent` and `SloverFluentDark` styles built from Fluent-kde (teal variant) and recoloured to `#35bfa4`; global look-and-feel `org.slover.fluent.desktop` and `org.slover.fluent-dark.desktop`.
- **Kvantum:** `SloverFluent` and `SloverFluentDark` styles (`widgetStyle=kvantum`), with the `#35bfa4` highlight, Breath surfaces and Fluent rounded corners.
- **Icons:** `SloverFluent` and `SloverFluent-dark` themes built from Fluent-icon-theme and optimized: only `scalable` and `symbolic`, SVGs without editor metadata, embedded PNGs recompressed losslessly, zero broken links and about 9.6 MB of real data (4,201 + 2,339 SVGs, with symlink aliases). Folders and places use the `#35bfa4` teal; light symbolic icons use Breath text `#292f34` and dark ones `#ececec`, and the old Breeze blues become `#35bfa4`. The dark theme inherits the light scalable icons and replaces only the symbolic ones.
- **GTK 2/3/4:** `SloverFluent` and `SloverFluent-dark` themes compiled from Fluent-gtk-theme (teal variant) with the Breath palette, for Sucuri, Yogurt and every GTK app.
- **Default wallpaper:** **Coast of Emerald** (`slover-coast-of-emerald.jpg`) in Plasma, GRUB 2 and SDDM. **Slover Fluent** (`slover-fluent.jpg`), from the Fluent-kde teal background, stays in the common KDE picker.
- **Window decoration (Aurorae):** `SloverFluent` and `SloverFluentDark` in `/usr/share/aurorae/themes`, from Fluent-kde, with the Breath surfaces (`#fcfcfc`/`#f7f7f7` light, `#2a2e32`/`#232629` dark), `#292f34`/`#ececec` text, close button in the Breath colours (`#e74c3c`/`#e06c75`) and the `#35bfa4` accent on tabs. `slover-look fluent|fluent-dark` switches the decoration to Aurorae; Slover Light/Dark and Breeze keep Breeze.

Kvantum apps that were open before the switch may need to be reopened to show the new style. `slover-look` applies the scheme, Plasma style, Aurorae decoration, icons, Kvantum and GTK live; `slover_theme.py` updates GTK 2/3/4, XSETTINGS, Trinity, OpenBox, Polybar, Rofi, Dunst and Conky.

## BigLinux layouts

**Slover Themes** includes the five BigLinux layouts built only with standard Plasma 6 applets, without BigLinux extensions or plugins (`org.biglinux.*`, `luisbocanegra.*`, `org.kde.windowtitle` or `org.kde.windowbuttons`):

| Layout | Panels and standard applets |
|---|---|
| **Classic** | Fixed 40 px bottom panel with Kicker, minimize all, task list, show desktop, tray and clock. |
| **Modern** | Floating centered 40 px bottom bar (144 to 1280 px) with Kickoff, icontasks, tray, clock and show desktop. |
| **Next-G** | 27 px top bar (show desktop, appmenu, tray and clock) and floating 56 px bottom dock that dodges windows (Kickoff, show desktop, icontasks, lock/logout). |
| **Vanilla** | Full-width floating 44 px bottom panel with Kickoff, icontasks, spacer, tray, clock and show desktop. |
| **K-Unity** | 32 px top bar with appmenu, tray and clock, plus a 40 px vertical left panel with Kickoff, icontasks, trash and spacer. |

Apply with `slover-themes apply-layout <classic|modern|next-g|vanilla|k-unity>`; the `nextg` and `kunity` aliases also work. On Plasma 6 the script rebuilds the panels on every screen; on Trinity Desktop (TDE) it adjusts kicker. The layout does not change the theme or the wallpaper. With **Slover Fluent** active, the layout previews in Slover Themes use the Fluent palette (`#35bfa4` teal and Breath surfaces), and the theme stays applied after switching layouts.

## Main files

- `packaging/slover-base-config/usr/share/color-schemes/SloverFluent*.colors`
- `packaging/slover-base-config/usr/share/plasma/desktoptheme/SloverFluent*`
- `packaging/slover-base-config/usr/share/plasma/look-and-feel/org.slover.fluent*.desktop`
- `packaging/slover-base-config/usr/share/aurorae/themes/SloverFluent*`
- `packaging/slover-base-config/usr/share/Kvantum/SloverFluent*`
- `packaging/slover-base-config/usr/share/icons/SloverFluent*`
- `packaging/slover-base-config/usr/share/themes/SloverFluent*`
- `packaging/slover-base-config/usr/share/backgrounds/slover/slover-fluent.jpg`
- `packaging/slover-base-config/usr/share/wallpapers/Slover-fluent`
- `packaging/slover-base-config/usr/share/doc/slover-base-config/SLOVER-FLUENT-NOTICE`

The `qt-style-kvantum` package is in `config/packages.list` for the Desktop/Summit ISO. The preview at `docs/images/slover-fluent-preview.png` comes from Fluent-kde.

## Source and licence

- Fluent-kde: https://github.com/vinceliuice/Fluent-kde
- Fluent-icon-theme: https://github.com/vinceliuice/Fluent-icon-theme
- Fluent-gtk-theme: https://github.com/vinceliuice/Fluent-gtk-theme

All three projects are by Vince Liuice and contributors, under the GNU GPL v3.
