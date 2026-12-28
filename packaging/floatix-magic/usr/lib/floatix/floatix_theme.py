#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Floatix GNU/Linux - shared theme engine (floatix_theme)
=====================================================================
Applies one Floatix look to every Floatix ecosystem, without logout:

  - GTK 2/3/4 settings (light and dark, gtk-application-prefer-dark-theme)
  - XSETTINGS for GTK apps (xsettingsd): Sucuri, Yogurt and every GTK tool
  - KDE Plasma is applied by floatix-look (kwriteconfig/plasma-apply)
  - Trinity Desktop: ~/.trinity/share/config/kdeglobals (scheme + icons)
  - OpenBox: ~/.config/openbox/rc.xml theme (FloatixBreath/FloatixBreathDark/
    Breeze/BreezeDark)
  - Polybar colors, Rofi theme, Dunst colors and active Clonky/Conky colors
  - Login screens: TDM and LightDM greeter (apply-system, root only)

Look modes (canonical): light, dark, fluent, fluent-dark, breeze, breeze-dark.
The user-facing names are Floatix Light, Floatix Dark, Floatix Fluent,
Floatix Fluent Dark, Breeze and Breeze Dark. Floatix Light/Dark use the Floatix
Breath base; Floatix Fluent uses the Fluent KDE, icon and GTK themes recoloured
with the Floatix Breath palette (Kvantum style, Fluent icons and FloatixFluent
GTK themes).
"""
from __future__ import annotations

import argparse
import os
import re
import shutil
import sys
from pathlib import Path

VERSION = "26.12.34"

# Colours shared by the shell integrations (Polybar, Rofi, Dunst, Conky).
PALETTES = {
    "light": {
        "bg": "#ececec", "bg_alt": "#d7d7d7", "base": "#ffffff",
        "fg": "#292f34", "muted": "#6b7a85", "border": "#bbbdbe",
        "accent": "#35bfa4", "accent_alt": "#16a085",
        "alert": "#e74c3c", "alert_bg": "#3a2024", "alert_fg": "#ffffff",
    },
    "dark": {
        "bg": "#292f34", "bg_alt": "#21262b", "base": "#252b2f",
        "fg": "#ececec", "muted": "#9aa5ad", "border": "#5f6367",
        "accent": "#35bfa4", "accent_alt": "#16a085",
        "alert": "#e06c75", "alert_bg": "#3a2024", "alert_fg": "#ffffff",
    },
    "breeze": {
        "bg": "#eff0f1", "bg_alt": "#dce0e3", "base": "#ffffff",
        "fg": "#232629", "muted": "#7f8c8d", "border": "#bdc3c7",
        "accent": "#3daee9", "accent_alt": "#2980b9",
        "alert": "#da4453", "alert_bg": "#3a2024", "alert_fg": "#ffffff",
    },
    "breeze-dark": {
        "bg": "#232629", "bg_alt": "#1b1e20", "base": "#2a2e32",
        "fg": "#eff0f1", "muted": "#a0a6ab", "border": "#4d4f53",
        "accent": "#3daee9", "accent_alt": "#2980b9",
        "alert": "#da4453", "alert_bg": "#3a2024", "alert_fg": "#ffffff",
    },
    "fluent": {
        "bg": "#ececec", "bg_alt": "#d7d7d7", "base": "#ffffff",
        "fg": "#292f34", "muted": "#6b7a85", "border": "#bbbdbe",
        "accent": "#35bfa4", "accent_alt": "#16a085",
        "alert": "#e74c3c", "alert_bg": "#3a2024", "alert_fg": "#ffffff",
    },
    "fluent-dark": {
        "bg": "#292f34", "bg_alt": "#21262b", "base": "#252b2f",
        "fg": "#ececec", "muted": "#9aa5ad", "border": "#5f6367",
        "accent": "#35bfa4", "accent_alt": "#16a085",
        "alert": "#e06c75", "alert_bg": "#3a2024", "alert_fg": "#ffffff",
    },
}

THEMES = {
    "light": {
        "key": "light", "name": "Floatix Light", "desc": "Floatix Light (Floatix Breath base)",
        "scheme": "FloatixBreath", "plasma": "FloatixBreath",
        "icons": "breeze", "gtk": "Breath", "gtk_dark": False,
        "color_scheme": "default",
        "tde_scheme": "FloatixBreath", "tde_icons": "crystalsvg",
        "openbox": "FloatixBreath", "rofi": "floatix-light.rasi",
    },
    "dark": {
        "key": "dark", "name": "Floatix Dark", "desc": "Floatix Dark (Floatix Breath Dark base)",
        "scheme": "FloatixBreathDark", "plasma": "FloatixBreathDark",
        "icons": "breeze-dark", "gtk": "Breath-Dark", "gtk_dark": True,
        "color_scheme": "prefer-dark",
        "tde_scheme": "FloatixBreathDark", "tde_icons": "crystalsvg",
        "openbox": "FloatixBreathDark", "rofi": "floatix-dark.rasi",
    },
    "fluent": {
        "key": "fluent", "name": "Floatix Fluent", "desc": "Floatix Fluent (Fluent look with Floatix Breath colours, light)",
        "scheme": "FloatixFluent", "plasma": "FloatixFluent",
        "icons": "FloatixFluent", "gtk": "FloatixFluent", "gtk_dark": False,
        "color_scheme": "default",
        "tde_scheme": "FloatixBreath", "tde_icons": "crystalsvg",
        "openbox": "FloatixBreath", "rofi": "floatix-light.rasi",
    },
    "fluent-dark": {
        "key": "fluent-dark", "name": "Floatix Fluent Dark", "desc": "Floatix Fluent Dark (Fluent look with Floatix Breath colours, dark)",
        "scheme": "FloatixFluentDark", "plasma": "FloatixFluentDark",
        "icons": "FloatixFluent-dark", "gtk": "FloatixFluent-dark", "gtk_dark": True,
        "color_scheme": "prefer-dark",
        "tde_scheme": "FloatixBreathDark", "tde_icons": "crystalsvg",
        "openbox": "FloatixBreathDark", "rofi": "floatix-dark.rasi",
    },
    "breeze": {
        "key": "breeze", "name": "Breeze", "desc": "Breeze (Light)",
        "scheme": "Breeze", "plasma": "breeze",
        "icons": "breeze", "gtk": "Breeze", "gtk_dark": False,
        "color_scheme": "default",
        "tde_scheme": "Breeze", "tde_icons": "crystalsvg",
        "openbox": "Breeze", "rofi": "breeze.rasi",
    },
    "breeze-dark": {
        "key": "breeze-dark", "name": "Breeze Dark", "desc": "Breeze Dark",
        "scheme": "BreezeDark", "plasma": "breeze-dark",
        "icons": "breeze-dark", "gtk": "Breeze-Dark", "gtk_dark": True,
        "color_scheme": "prefer-dark",
        "tde_scheme": "BreezeDark", "tde_icons": "crystalsvg",
        "openbox": "BreezeDark", "rofi": "breeze-dark.rasi",
    },
}

SKEL = Path("/etc/skel")


def palette(theme):
    return PALETTES[theme["key"]]


def read_text(path: Path, default: str = "") -> str:
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return default


def write_text(path: Path, text: str) -> bool:
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_name(path.name + ".floatix-tmp")
        tmp.write_text(text, encoding="utf-8")
        os.replace(tmp, path)
        return True
    except OSError:
        try:
            tmp.unlink()
        except Exception:
            pass
        return False


def set_ini_key(text: str, section: str, key: str, value: str, sep: str = "=") -> str:
    """Replace or add key=value inside an INI section, keeping other lines."""
    lines = text.splitlines()
    out = []
    i = 0
    target = "[" + section + "]"
    found = False
    while i < len(lines):
        line = lines[i]
        if line.strip() == target:
            found = True
            out.append(line)
            i += 1
            body = []
            while i < len(lines) and not lines[i].strip().startswith("["):
                body.append(lines[i])
                i += 1
            replaced = False
            for b in body:
                stripped = b.lstrip()
                if ("=" in b and b.split("=", 1)[0].strip() == key
                        and not stripped.startswith(("#", ";"))):
                    if not replaced:
                        out.append(f"{key}{sep}{value}")
                        replaced = True
                else:
                    out.append(b)
            if not replaced:
                while out and out[-1].strip() == "":
                    out.pop()
                out.append(f"{key}{sep}{value}")
            if i < len(lines):
                out.append("")
            continue
        out.append(line)
        i += 1
    if not found:
        while out and out[-1].strip() == "":
            out.pop()
        if out:
            out.append("")
        out.append(target)
        out.append(f"{key}{sep}{value}")
    return "\n".join(out) + "\n"


def update_ini(path: Path, section: str, updates, create: bool = True,
               base: str = "", sep: str = "=") -> bool:
    if not path.exists() and not create:
        return False
    text = read_text(path, base)
    for key, value in updates.items():
        text = set_ini_key(text, section, key, str(value), sep)
    return write_text(path, text)


def gtk_settings_text(theme) -> str:
    prefer = "true" if theme["gtk_dark"] else "false"
    return (
        "[Settings]\n"
        f"gtk-theme-name={theme['gtk']}\n"
        f"gtk-icon-theme-name={theme['icons']}\n"
        f"gtk-application-prefer-dark-theme={prefer}\n"
        "gtk-font-name=Noto Sans 10\n"
        "gtk-xft-antialias=1\n"
        "gtk-xft-hinting=1\n"
        "gtk-xft-hintstyle=hintslight\n"
        "gtk-xft-rgba=rgb\n"
        "gtk-xft-dpi=98304\n"
    )


def gtk2_text(theme) -> str:
    # GTK 2 has no prefer-dark key; the theme name carries light/dark.
    return (
        "# Floatix GNU/Linux - GTK 2 theme written by floatix-look\n"
        f'gtk-theme-name = "{theme["gtk"]}"\n'
        f'gtk-icon-theme-name = "{theme["icons"]}"\n'
        'gtk-font-name = "Noto Sans 10"\n'
    )


def xsettings_text(theme) -> str:
    prefer = 1 if theme["gtk_dark"] else 0
    return (
        f'Net/ThemeName "{theme["gtk"]}"\n'
        f'Net/IconThemeName "{theme["icons"]}"\n'
        f"Gtk/ApplicationPreferDarkTheme {prefer}\n"
        'Gtk/FontName "Noto Sans 10"\n'
        "Xft/Antialias 1\n"
        "Xft/Hinting 1\n"
        'Xft/HintStyle "hintslight"\n'
        'Xft/RGBA "rgb"\n'
        "Xft/DPI 98304\n"
    )


def sync_xsettings(home: Path) -> None:
    """Regenerate the xsettingsd config from the active GTK 3 settings."""
    cfg = home / ".config"
    gtk3 = cfg / "gtk-3.0" / "settings.ini"
    text = read_text(gtk3) if gtk3.is_file() else read_text(Path("/etc/gtk-3.0/settings.ini"))
    theme_name = "Breath"
    icon_theme = "breeze"
    font_name = "Noto Sans 10"
    prefer = 0
    dpi = "98304"
    hint = "hintslight"
    rgba = "rgb"
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith(("#", ";", "[")) or "=" not in line:
            continue
        key, val = [part.strip() for part in line.split("=", 1)]
        if key == "gtk-theme-name" and val:
            theme_name = val
        elif key == "gtk-icon-theme-name" and val:
            icon_theme = val
        elif key == "gtk-font-name" and val:
            font_name = val
        elif key == "gtk-application-prefer-dark-theme":
            prefer = 1 if val.lower() in ("1", "true", "yes") else 0
        elif key == "gtk-xft-dpi" and val.isdigit():
            dpi = val
        elif key == "gtk-xft-hintstyle" and val:
            hint = val
        elif key == "gtk-xft-rgba" and val:
            rgba = val
    content = (
        f'Net/ThemeName "{theme_name}"\n'
        f'Net/IconThemeName "{icon_theme}"\n'
        f"Gtk/ApplicationPreferDarkTheme {prefer}\n"
        f'Gtk/FontName "{font_name}"\n'
        "Xft/Antialias 1\n"
        "Xft/Hinting 1\n"
        f'Xft/HintStyle "{hint}"\n'
        f'Xft/RGBA "{rgba}"\n'
        f"Xft/DPI {dpi}\n"
    )
    write_text(cfg / "xsettingsd" / "xsettingsd.conf", content)


def apply_gtk(home: Path, theme) -> None:
    cfg = home / ".config"
    content = gtk_settings_text(theme)
    write_text(cfg / "gtk-3.0" / "settings.ini", content)
    write_text(cfg / "gtk-4.0" / "settings.ini", content)
    gtk2 = gtk2_text(theme)
    write_text(cfg / "gtk-2.0" / "gtkrc", gtk2)
    write_text(home / ".gtkrc-2.0", gtk2)
    write_text(cfg / "xsettingsd" / "xsettingsd.conf", xsettings_text(theme))
    write_text(cfg / "floatix" / "look", theme["name"] + "\n")


TDE_GENERAL_COLOR_KEYS = (
    "alternateBackground", "background", "buttonBackground", "buttonForeground",
    "foreground", "linkColor", "selectBackground", "selectForeground",
    "visitedLinkColor", "windowBackground", "windowForeground",
)
TDE_WM_COLOR_KEYS = (
    "activeBackground", "activeBlend", "activeForeground", "activeTitleBtnBg",
    "inactiveBackground", "inactiveBlend", "inactiveForeground", "inactiveTitleBtnBg",
)


def read_tde_color_scheme(scheme: str, tdehome: Path) -> dict:
    candidates = [
        tdehome / "share" / "apps" / "tdedisplay" / "color-schemes" / (scheme + ".kcsrc"),
        Path("/opt/trinity/share/apps/tdedisplay/color-schemes") / (scheme + ".kcsrc"),
        Path("/usr/share/apps/tdedisplay/color-schemes") / (scheme + ".kcsrc"),
    ]
    for path in candidates:
        if not path.is_file():
            continue
        values = {}
        section = ""
        for raw in read_text(path).splitlines():
            line = raw.strip()
            if not line or line.startswith(("#", ";")):
                continue
            if line.startswith("[") and line.endswith("]"):
                section = line[1:-1].strip().lower()
                continue
            if section == "color scheme" and "=" in line:
                key, value = line.split("=", 1)
                values[key.strip()] = value.strip()
        return values
    return {}


def apply_trinity(home: Path, theme) -> None:
    if not (Path("/opt/trinity").is_dir() or (home / ".trinity").exists()):
        return
    tdehome = home / ".trinity"
    env_tde = os.environ.get("TDEHOME")
    if env_tde:
        candidate = Path(env_tde).expanduser()
        try:
            candidate.resolve().relative_to(home.resolve())
            tdehome = candidate
        except ValueError:
            pass
    path = tdehome / "share" / "config" / "kdeglobals"
    base = read_text(Path("/etc/trinity/kdeglobals")) if not path.exists() else ""
    text = read_text(path, base)
    scheme = theme["tde_scheme"]
    text = set_ini_key(text, "General", "ColorScheme", scheme)
    text = set_ini_key(text, "KDE", "colorScheme", scheme + ".kcsrc")
    text = set_ini_key(text, "Icons", "Theme", theme["tde_icons"])
    colors = read_tde_color_scheme(scheme, tdehome)
    for key in TDE_GENERAL_COLOR_KEYS:
        if key in colors:
            text = set_ini_key(text, "General", key, colors[key])
    if "contrast" in colors:
        text = set_ini_key(text, "KDE", "contrast", colors["contrast"])
    for key in TDE_WM_COLOR_KEYS:
        if key in colors:
            text = set_ini_key(text, "WM", key, colors[key])
    write_text(path, text)


def apply_openbox(home: Path, theme) -> None:
    cfg = home / ".config"
    if not (cfg / "openbox").is_dir() and not Path("/usr/bin/openbox").is_file():
        return
    rc = cfg / "openbox" / "rc.xml"
    if not rc.is_file() and (SKEL / ".config" / "openbox" / "rc.xml").is_file():
        write_text(rc, read_text(SKEL / ".config" / "openbox" / "rc.xml"))
    if rc.is_file():
        text = read_text(rc)
        text = re.sub(
            r"(<theme>\s*<name>)([^<]*)(</name>)",
            lambda m: m.group(1) + theme["openbox"] + m.group(3),
            text,
            count=1,
            flags=re.S,
        )
        write_text(rc, text)


def apply_rofi(home: Path, theme) -> None:
    cfg = home / ".config"
    if not (cfg / "rofi").is_dir() and not Path("/usr/bin/rofi").is_file():
        return
    rofi_dir = cfg / "rofi"
    config = rofi_dir / "config.rasi"
    if not config.is_file() and (SKEL / ".config" / "rofi" / "config.rasi").is_file():
        write_text(config, read_text(SKEL / ".config" / "rofi" / "config.rasi"))
    if not config.is_file():
        return
    rasi = rofi_dir / theme["rofi"]
    if not rasi.is_file():
        src = SKEL / ".config" / "rofi" / theme["rofi"]
        if src.is_file():
            write_text(rasi, read_text(src))
    text = read_text(config)
    text = re.sub(
        r'(theme:\s*")[^"]*(")',
        lambda m: m.group(1) + "~/.config/rofi/" + theme["rofi"] + m.group(2),
        text,
        count=1,
    )
    write_text(config, text)


def apply_polybar(home: Path, theme) -> None:
    cfg = home / ".config"
    if not (cfg / "polybar").is_dir() and not Path("/usr/bin/polybar").is_file():
        return
    path = cfg / "polybar" / "config.ini"
    if not path.is_file() and (SKEL / ".config" / "polybar" / "config.ini").is_file():
        write_text(path, read_text(SKEL / ".config" / "polybar" / "config.ini"))
    if not path.is_file():
        return
    pal = palette(theme)
    updates = {
        "background": pal["bg"],
        "background-alt": pal["bg_alt"],
        "foreground": pal["fg"],
        "accent": pal["accent"],
        "accent-alt": pal["accent_alt"],
        "muted": pal["muted"],
        "alert": pal["alert"],
    }
    update_ini(path, "colors", updates, create=True, sep=" = ")


def apply_dunst(home: Path, theme) -> None:
    cfg = home / ".config"
    if not (cfg / "dunst").is_dir() and not Path("/usr/bin/dunst").is_file():
        return
    path = cfg / "dunst" / "dunstrc"
    if not path.is_file() and (SKEL / ".config" / "dunst" / "dunstrc").is_file():
        write_text(path, read_text(SKEL / ".config" / "dunst" / "dunstrc"))
    if not path.is_file():
        return
    pal = palette(theme)
    sections = {
        "global": {"background": pal["bg"], "foreground": pal["fg"], "frame_color": pal["accent"]},
        "urgency_low": {"background": pal["bg"], "foreground": pal["muted"]},
        "urgency_normal": {"background": pal["bg"], "foreground": pal["fg"]},
        "urgency_critical": {"background": pal["alert_bg"], "foreground": pal["alert_fg"], "frame_color": pal["alert"]},
    }
    lines = read_text(path).splitlines()
    out = []
    current = ""
    for raw in lines:
        s = raw.strip()
        if s.startswith("[") and s.endswith("]"):
            current = s[1:-1].strip()
            out.append(raw)
            continue
        updated = False
        if current in sections and "=" in raw:
            key = raw.split("=", 1)[0].strip()
            if key in sections[current] and not s.startswith(("#", ";")):
                indent = raw[: len(raw) - len(raw.lstrip())]
                out.append(f'{indent}{key} = "{sections[current][key]}"')
                updated = True
        if not updated:
            out.append(raw)
    write_text(path, "\n".join(out) + "\n")


def apply_conky(home: Path, theme) -> None:
    cfg = home / ".config" / "conky"
    if not cfg.is_dir():
        return
    pal = palette(theme)
    files = [cfg / "conky.conf"] + sorted((cfg / "active").glob("*.conf"))
    values = {
        "default_color": pal["fg"].lstrip("#"),
        "default_shade_color": pal["border"].lstrip("#"),
        "color0": pal["accent"].lstrip("#"),
        "color1": pal["fg"].lstrip("#"),
        "color2": pal["muted"].lstrip("#"),
    }
    for path in files:
        if not path.is_file():
            continue
        text = read_text(path)
        original = text
        for key, value in values.items():
            text = re.sub(
                r"(?m)^(\s*)" + re.escape(key) + r"\s*=\s*'[^']*'",
                lambda m, k=key, v=value: f"{m.group(1)}{k} = '{v}'",
                text,
                count=1,
            )
        if text != original:
            write_text(path, text)


def apply_user(home: Path, mode: str) -> int:
    theme = THEMES[mode]
    apply_gtk(home, theme)
    apply_trinity(home, theme)
    apply_openbox(home, theme)
    apply_rofi(home, theme)
    apply_polybar(home, theme)
    apply_dunst(home, theme)
    apply_conky(home, theme)
    print(f"floatix-theme: applied {theme['name']} ({theme['scheme']}, {theme['gtk']}, {theme['icons']})")
    return 0


def apply_system(mode: str) -> int:
    theme = THEMES[mode]
    # TDM (Trinity Display Manager) greeter.
    tdmrc = Path("/etc/trinity/tdm/tdmrc")
    if tdmrc.is_file():
        update_ini(tdmrc, "X-*-Greeter", {"ColorScheme": theme["tde_scheme"]}, create=False)
    # LightDM GTK greeter (Floatix OpenBox).
    greeter = Path("/etc/lightdm/lightdm-gtk-greeter.conf.d/10-floatix.conf")
    if greeter.is_file():
        update_ini(
            greeter,
            "greeter",
            {"theme-name": theme["gtk"], "icon-theme-name": theme["icons"]},
            create=False,
        )
    print(f"floatix-theme: system login screens set to {theme['name']}")
    return 0


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(prog="floatix_theme")
    parser.add_argument("--version", action="store_true")
    sub = parser.add_subparsers(dest="command")
    p_apply = sub.add_parser("apply")
    p_apply.add_argument("--home", required=True)
    p_apply.add_argument("--mode", required=True)
    p_sys = sub.add_parser("apply-system")
    p_sys.add_argument("--mode", required=True)
    p_x = sub.add_parser("sync-xsettings")
    p_x.add_argument("--home", required=True)
    args = parser.parse_args(argv)
    if args.version:
        print(f"floatix_theme {VERSION}")
        return 0
    if args.command == "apply":
        if args.mode not in THEMES:
            print(f"floatix_theme: unknown mode: {args.mode}", file=sys.stderr)
            return 2
        return apply_user(Path(args.home), args.mode)
    if args.command == "apply-system":
        if args.mode not in THEMES:
            print(f"floatix_theme: unknown mode: {args.mode}", file=sys.stderr)
            return 2
        return apply_system(args.mode)
    if args.command == "sync-xsettings":
        sync_xsettings(Path(args.home))
        return 0
    parser.print_help()
    return 2


if __name__ == "__main__":
    sys.exit(main())
