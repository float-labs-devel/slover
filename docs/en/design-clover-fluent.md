# Clover Fluent: flagship look

**English** | [Português](../design-clover-fluent.md)

![Clover Fluent preview](../images/clover-fluent-preview.png)

**Clover Fluent** is the default look of the **KDE Plasma Desktop / Summit** flagship. It uses the Fluent themes by Vince Liuice with the **Clover Breath** colours: Plasma and Kvantum styles from **Fluent-kde**, icons from **Fluent-icon-theme** and GTK themes from **Fluent-gtk-theme**. The accent is the Breath teal (`#35bfa4`), with the light and dark Breath surfaces.

The Fluent files are original upstream assets under the **GPL-3.0** licence. Clover only renames the themes to `CloverFluent`, changes the colours to the Breath palette, selects the light and dark variants and removes parts that Clover does not use. Credits, project links and the GPL-3.0 text are in `/usr/share/doc/clover-base-config/CLOVER-FLUENT-NOTICE` and `FLUENT-GPL-3.0.txt`.

## How to use it

Open **Sucuri > Appearance** and select **Clover Fluent** or **Clover Fluent Dark**. Or run:

```bash
clover-look fluent        # Light, with Clover Breath colours
clover-look fluent-dark   # Dark, with Clover Breath Dark colours
clover-themes apply-theme fluent
clover-themes apply-theme fluent-dark
```

The themes also appear in the KDE global theme picker as **Clover Fluent** and **Clover Fluent Dark**. Clover Fluent is already the default (`/etc/skel/.config/kdeglobals`, `kwinrc`, GTK 2/3/4 and Kvantum, `/etc/xdg/kdeglobals` and `ksplashrc`). To return to the default, run `clover-look fluent` or `clover-look fluent-dark`; Clover Light/Dark remains available with `clover-look light` or `clover-look dark`.

## What the theme includes

- **Colours:** `CloverFluent` and `CloverFluentDark`, using the same palette as `CloverBreath` and `CloverBreathDark`.
- **Plasma:** `CloverFluent` and `CloverFluentDark` styles built from Fluent-kde (teal variant) and recoloured to `#35bfa4`; global look-and-feel `org.clover.fluent.desktop` and `org.clover.fluent-dark.desktop`.
- **Kvantum:** `CloverFluent` and `CloverFluentDark` styles (`widgetStyle=kvantum`), with the `#35bfa4` highlight, Breath surfaces and Fluent rounded corners.
- **Icons:** `CloverFluent` and `CloverFluent-dark` themes built from Fluent-icon-theme and optimized: only `scalable` and `symbolic`, SVGs without editor metadata, embedded PNGs recompressed losslessly, zero broken links and about 9.6 MB of real data (4,201 + 2,339 SVGs, with symlink aliases). Folders and places use the `#35bfa4` teal; light symbolic icons use Breath text `#292f34` and dark ones `#ececec`, and the old Breeze blues become `#35bfa4`. The dark theme inherits the light scalable icons and replaces only the symbolic ones.
- **GTK 2/3/4:** `CloverFluent` and `CloverFluent-dark` themes compiled from Fluent-gtk-theme (teal variant) with the Breath palette, for Sucuri, Yogurt and every GTK app.
- **Default wallpaper:** **Coast of Emerald** (`clover-coast-of-emerald.jpg`) in Plasma, GRUB 2 and SDDM. **Clover Fluent** (`clover-fluent.jpg`), from the Fluent-kde teal background, stays in the common KDE picker.
- **Window decoration (Aurorae):** `CloverFluent` and `CloverFluentDark` in `/usr/share/aurorae/themes`, from Fluent-kde, with the Breath surfaces (`#fcfcfc`/`#f7f7f7` light, `#2a2e32`/`#232629` dark), `#292f34`/`#ececec` text, close button in the Breath colours (`#e74c3c`/`#e06c75`) and the `#35bfa4` accent on tabs. `clover-look fluent|fluent-dark` switches the decoration to Aurorae; Clover Light/Dark and Breeze keep Breeze.

Kvantum apps that were open before the switch may need to be reopened to show the new style. `clover-look` applies the scheme, Plasma style, Aurorae decoration, icons, Kvantum and GTK live; `clover_theme.py` updates GTK 2/3/4, XSETTINGS, Trinity, OpenBox, Polybar, Rofi, Dunst and Conky.

## BigLinux layouts

**Clover Themes** includes the five BigLinux layouts built only with standard Plasma 6 applets, without BigLinux extensions or plugins (`org.biglinux.*`, `luisbocanegra.*`, `org.kde.windowtitle` or `org.kde.windowbuttons`):

| Layout | Panels and standard applets |
|---|---|
| **Classic** | Fixed 40 px bottom panel with Kicker, minimize all, task list, show desktop, tray and clock. |
| **Modern** | Floating centered 40 px bottom bar (144 to 1280 px) with Kickoff, icontasks, tray, clock and show desktop. |
| **Next-G** | 27 px top bar (show desktop, appmenu, tray and clock) and floating 56 px bottom dock that dodges windows (Kickoff, show desktop, icontasks, lock/logout). |
| **Vanilla** | Full-width floating 44 px bottom panel with Kickoff, icontasks, spacer, tray, clock and show desktop. |
| **K-Unity** | 32 px top bar with appmenu, tray and clock, plus a 40 px vertical left panel with Kickoff, icontasks, trash and spacer. |

Apply with `clover-themes apply-layout <classic|modern|next-g|vanilla|k-unity>`; the `nextg` and `kunity` aliases also work. On Plasma 6 the script rebuilds the panels on every screen; on Trinity Desktop (TDE) it adjusts kicker. The layout does not change the theme or the wallpaper. With **Clover Fluent** active, the layout previews in Clover Themes use the Fluent palette (`#35bfa4` teal and Breath surfaces), and the theme stays applied after switching layouts.

## Main files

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

The `qt-style-kvantum` package is in `config/packages.list` for the Desktop/Summit ISO. The preview at `docs/images/clover-fluent-preview.png` comes from Fluent-kde.

## Source and licence

- Fluent-kde: https://github.com/vinceliuice/Fluent-kde
- Fluent-icon-theme: https://github.com/vinceliuice/Fluent-icon-theme
- Fluent-gtk-theme: https://github.com/vinceliuice/Fluent-gtk-theme

All three projects are by Vince Liuice and contributors, under the GNU GPL v3.
