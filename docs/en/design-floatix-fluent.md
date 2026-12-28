# Floatix Fluent: flagship look

**English** | [Português](../design-floatix-fluent.md)

![Floatix Fluent preview](../images/floatix-fluent-preview.png)

**Floatix Fluent** is the default look of the **KDE Plasma Desktop / Summit** flagship. It uses the Fluent themes by Vince Liuice with the **Floatix Breath** colours: Plasma and Kvantum styles from **Fluent-kde**, icons from **Fluent-icon-theme** and GTK themes from **Fluent-gtk-theme**. The accent is the Breath teal (`#35bfa4`), with the light and dark Breath surfaces.

The Fluent files are original upstream assets under the **GPL-3.0** licence. Floatix only renames the themes to `FloatixFluent`, changes the colours to the Breath palette, selects the light and dark variants and removes parts that Floatix does not use. Credits, project links and the GPL-3.0 text are in `/usr/share/doc/floatix-base-config/CLOVER-FLUENT-NOTICE` and `FLUENT-GPL-3.0.txt`.

## How to use it

Open **Sucuri > Appearance** and select **Floatix Fluent** or **Floatix Fluent Dark**. Or run:

```bash
floatix-look fluent        # Light, with Floatix Breath colours
floatix-look fluent-dark   # Dark, with Floatix Breath Dark colours
floatix-themes apply-theme fluent
floatix-themes apply-theme fluent-dark
```

The themes also appear in the KDE global theme picker as **Floatix Fluent** and **Floatix Fluent Dark**. Floatix Fluent is already the default (`/etc/skel/.config/kdeglobals`, `kwinrc`, GTK 2/3/4 and Kvantum, `/etc/xdg/kdeglobals` and `ksplashrc`). To return to the default, run `floatix-look fluent` or `floatix-look fluent-dark`; Floatix Light/Dark remains available with `floatix-look light` or `floatix-look dark`.

## What the theme includes

- **Colours:** `FloatixFluent` and `FloatixFluentDark`, using the same palette as `FloatixBreath` and `FloatixBreathDark`.
- **Plasma:** `FloatixFluent` and `FloatixFluentDark` styles built from Fluent-kde (teal variant) and recoloured to `#35bfa4`; global look-and-feel `org.floatix.fluent.desktop` and `org.floatix.fluent-dark.desktop`.
- **Kvantum:** `FloatixFluent` and `FloatixFluentDark` styles (`widgetStyle=kvantum`), with the `#35bfa4` highlight, Breath surfaces and Fluent rounded corners.
- **Icons:** `FloatixFluent` and `FloatixFluent-dark` themes built from Fluent-icon-theme and optimized: only `scalable` and `symbolic`, SVGs without editor metadata, embedded PNGs recompressed losslessly, zero broken links and about 9.6 MB of real data (4,201 + 2,339 SVGs, with symlink aliases). Folders and places use the `#35bfa4` teal; light symbolic icons use Breath text `#292f34` and dark ones `#ececec`, and the old Breeze blues become `#35bfa4`. The dark theme inherits the light scalable icons and replaces only the symbolic ones.
- **GTK 2/3/4:** `FloatixFluent` and `FloatixFluent-dark` themes compiled from Fluent-gtk-theme (teal variant) with the Breath palette, for Sucuri, Yogurt and every GTK app.
- **Default wallpaper:** **Coast of Emerald** (`floatix-coast-of-emerald.jpg`) in Plasma, GRUB 2 and SDDM. **Floatix Fluent** (`floatix-fluent.jpg`), from the Fluent-kde teal background, stays in the common KDE picker.
- **Window decoration (Aurorae):** `FloatixFluent` and `FloatixFluentDark` in `/usr/share/aurorae/themes`, from Fluent-kde, with the Breath surfaces (`#fcfcfc`/`#f7f7f7` light, `#2a2e32`/`#232629` dark), `#292f34`/`#ececec` text, close button in the Breath colours (`#e74c3c`/`#e06c75`) and the `#35bfa4` accent on tabs. `floatix-look fluent|fluent-dark` switches the decoration to Aurorae; Floatix Light/Dark and Breeze keep Breeze.

Kvantum apps that were open before the switch may need to be reopened to show the new style. `floatix-look` applies the scheme, Plasma style, Aurorae decoration, icons, Kvantum and GTK live; `floatix_theme.py` updates GTK 2/3/4, XSETTINGS, Trinity, OpenBox, Polybar, Rofi, Dunst and Conky.

## BigLinux layouts

**Floatix Themes** includes the five BigLinux layouts built only with standard Plasma 6 applets, without BigLinux extensions or plugins (`org.biglinux.*`, `luisbocanegra.*`, `org.kde.windowtitle` or `org.kde.windowbuttons`):

| Layout | Panels and standard applets |
|---|---|
| **Classic** | Fixed 40 px bottom panel with Kicker, minimize all, task list, show desktop, tray and clock. |
| **Modern** | Floating centered 40 px bottom bar (144 to 1280 px) with Kickoff, icontasks, tray, clock and show desktop. |
| **Next-G** | 27 px top bar (show desktop, appmenu, tray and clock) and floating 56 px bottom dock that dodges windows (Kickoff, show desktop, icontasks, lock/logout). |
| **Vanilla** | Full-width floating 44 px bottom panel with Kickoff, icontasks, spacer, tray, clock and show desktop. |
| **K-Unity** | 32 px top bar with appmenu, tray and clock, plus a 40 px vertical left panel with Kickoff, icontasks, trash and spacer. |

Apply with `floatix-themes apply-layout <classic|modern|next-g|vanilla|k-unity>`; the `nextg` and `kunity` aliases also work. On Plasma 6 the script rebuilds the panels on every screen; on Trinity Desktop (TDE) it adjusts kicker. The layout does not change the theme or the wallpaper. With **Floatix Fluent** active, the layout previews in Floatix Themes use the Fluent palette (`#35bfa4` teal and Breath surfaces), and the theme stays applied after switching layouts.

## Main files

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

The `qt-style-kvantum` package is in `config/packages.list` for the Desktop/Summit ISO. The preview at `docs/images/floatix-fluent-preview.png` comes from Fluent-kde.

## Source and licence

- Fluent-kde: https://github.com/vinceliuice/Fluent-kde
- Fluent-icon-theme: https://github.com/vinceliuice/Fluent-icon-theme
- Fluent-gtk-theme: https://github.com/vinceliuice/Fluent-gtk-theme

All three projects are by Vince Liuice and contributors, under the GNU GPL v3.
