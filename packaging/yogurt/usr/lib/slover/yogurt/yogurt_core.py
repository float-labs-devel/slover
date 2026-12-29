#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Slover GNU/Linux - Yogurt core
=====================================================================
Unified package backend parser for:
  - slapt-get / Slackware pkgtools (default native backend)
  - Flatpak (flatpak)
  - Homebrew (brew, Linuxbrew)
  - AM (AppImage manager, ivan-hc/AM)

Also turns compatible GitHub/GitLab releases with Linux binary assets into
binary Slackware .txz packages that slapt-get and yogurt can install.

This module is shared by the yogurt CLI and yogurt-gui.
"""
from __future__ import annotations

import hashlib
import json
import os
import platform
import re
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
import unicodedata
from pathlib import Path
from typing import Callable, Iterable, Optional

APP_NAME = "Yogurt"
APP_VERSION = "26.12.36"
SOURCES = ("apt", "flatpak", "brew", "am", "appimage")

# ANSI colours: used only in a terminal (or SLOVER_COLOR=1). --no-color disables.
RESET = "\033[0m"
BOLD = "\033[1m"
DIM = "\033[2m"
RED = "\033[1;31m"
GREEN = "\033[1;32m"
YELLOW = "\033[1;33m"
BLUE = "\033[1;34m"
MAGENTA = "\033[1;35m"
CYAN = "\033[1;36m"
_FORCE_COLOR = None

def set_color(enabled):
    global _FORCE_COLOR
    _FORCE_COLOR = bool(enabled)

def color_enabled():
    if _FORCE_COLOR is False:
        return False
    if os.environ.get("NO_COLOR") is not None or os.environ.get("SLOVER_NO_COLOR"):
        return False
    if _FORCE_COLOR is True or os.environ.get("SLOVER_COLOR"):
        return True
    try:
        return sys.stdout.isatty()
    except Exception:
        return False

def paint(text, *codes):
    if not codes or not color_enabled():
        return str(text)
    return "".join(codes) + str(text) + RESET
SOURCE_LABELS = {
    "apt": "slapt-get",
    "flatpak": "Flatpak",
    "brew": "Homebrew",
    "appimage": "AppImage",
    "am": "AM",
}
SOURCE_ICONS = {
    "apt": "system-software-install",
    "flatpak": "flatpak",
    "brew": "applications-utilities",
    "appimage": "application-x-appimage",
    "am": "application-x-appimage",
}

# Backends grouped by how the packages are delivered (shown in the Yogurt GUI).
BACKEND_GROUPS = (
    ("native", "System packages", "Pacotes do sistema", ("apt",)),
    ("universal", "Universal apps", "Apps universais", ("flatpak",)),
    ("development", "Development tools", "Ferramentas de desenvolvimento", ("brew",)),
    ("appimage", "AppImage apps", "Apps AppImage", ("appimage",)),
    ("am", "AM apps", "Apps AM", ("am",)),
)
BACKEND_INFO = {
    "apt": ("Native Slackware Current packages via slapt-get (default).",
            "Pacotes nativos do Slackware Current via slapt-get (padrão)."),
    "flatpak": ("Sandboxed universal apps from Flathub (optional).",
                "Apps universais em sandbox do Flathub (opcional)."),
    "brew": ("Homebrew/Linuxbrew formulas for command-line tools (optional).",
             "Fórmulas Homebrew/Linuxbrew para ferramentas de terminal (opcional)."),
        "appimage": ("Local AppImage files managed by Yogurt.",
                 "Arquivos AppImage locais gerenciados pelo Yogurt."),
}

# App-store categories used by the GUI sidebar.
RECOMMENDED = (
    "firefox-esr", "thunderbird", "libreoffice", "vlc", "gimp", "telegram-desktop",
    "qbittorrent", "obs-studio", "krita", "kdenlive", "keepassxc", "mpv",
    "steam", "audacity", "transmission-gtk", "okular", "ark", "htop",
)

CATEGORIES = (
    ("all", "All", "Todas", "package-x-generic"),
    ("office", "Office", "Escritório", "applications-office"),
    ("internet", "Internet", "Internet", "applications-internet"),
    ("graphics", "Graphics", "Gráficos", "applications-graphics"),
    ("multimedia", "Multimedia", "Multimídia", "applications-multimedia"),
    ("games", "Games", "Jogos", "applications-games"),
    ("development", "Development", "Desenvolvimento", "applications-development"),
    ("system", "System", "Sistema", "applications-system"),
    ("utilities", "Utilities", "Acessórios", "applications-utilities"),
    ("other", "Other", "Outros", "applications-other"),
)


def category_for_package(name="", source="", summary="", fields=None):
    """Classify a package/app into one of CATEGORIES for sidebar filtering."""
    fields = fields or {}
    text = f"{name} {summary}".lower()
    rules = (
        ("games", ("game", "steam", "lutris", "emulator", "retroarch", "heroic", "mangohud", "gamemode")),
        ("office", ("libreoffice", "writer", "calc", "impress", "office", "pdf", "homebank", "keepass", "note", "calendar", "word", "spreadsheet", "ocr", "tesseract", "okular", "evince", "papers", "gnumeric", "abiword", "onlyoffice", "obsidian", "logseq", "zim")),
        ("system", ("kernel", "driver", "firmware", "linux-", "dpkg", "boot", "grub", "disk", "gparted", "partition", "filesystem", "mount", "zram", "swap", "firewall", "ufw", "backup", "timeshift", "security", "admin", "hardware", "bluetooth", "bluez", "printer", "cups", "plasma", "kde-config", "kwin", "sddm", "systemsettings", "xserver", "mesa", "vulkan", "network-manager", "pipewire", "wireplumber", "pulseaudio", "alsa", "libfuse", "flatpak", "snapd")),
        ("development", ("devel", "programming", "compiler", "gcc", "clang", "python", "pip", "nodejs", "npm", "rust", "cargo", "git", "vim", "neovim", "emacs", "code", "vscode", "codium", "ide", "sdk", "cmake", "gdb", "debug", "sqlite", "postgres", "docker", "podman", "jupyter")),
        ("internet", ("firefox", "chromium", "chrome", "brave", "thunderbird", "browser", "web", "mail", "torrent", "transmission", "telegram", "discord", "signal", "zoom", "network", "wifi", "remote", "ssh", "ftp", "curl", "wget", "qbittorrent")),
        ("multimedia", ("vlc", "mpv", "audacity", "ffmpeg", "handbrake", "yt-dlp", "video", "audio", "music", "sound", "player", "codec", "gstreamer", "obs-studio", "obs ", "kdenlive", "rhythmbox", "spotify", "podcast", "mixer")),
        ("graphics", ("gimp", "inkscape", "krita", "blender", "imagemagick", "graphic", "photo", "image", "draw", "svg", "scan", "screenshot", "spectacle", "gwenview", "kcolorchooser", "digikam", "darktable", "pdfarranger")),
        ("utilities", ("editor", "text editor", "calculator", "archive", "zip", "unzip", "file manager", "dolphin", "terminal", "konsole", "shell", "monitor", "cleaner", "utility", "tool", "screenshot", "clipboard", "font", "keyboard", "mouse", "accessibility", "compress", "qalculate", "galculator", "ark", "p7zip")),
    )
    for cat, words in rules:
        for word in words:
            if word in text:
                return cat
    section = str(fields.get("Section") or "").lower().split("/")[0].strip()
    section_map = {
        "office": "office", "editors": "utilities", "text": "office",
        "net": "internet", "web": "internet", "comm": "internet", "mail": "internet",
        "graphics": "graphics", "photo": "graphics", "video": "multimedia",
        "sound": "multimedia", "audio": "multimedia", "multimedia": "multimedia",
        "games": "games", "game": "games",
        "devel": "development", "development": "development", "programming": "development",
        "admin": "system", "kernel": "system", "system": "system", "security": "system",
        "utils": "utilities", "shells": "utilities", "interpreters": "development",
        "science": "utilities", "education": "utilities", "fonts": "utilities", "libs": "other",
    }
    if section in section_map:
        return section_map[section]
    if name.startswith("lib") or name.startswith("fonts-") or name.startswith("firmware-"):
        return "system"
    if source in ("flatpak", "appimage"):
        return "utilities"
    return "other"


def package_category(pkg):
    """Classify a Package dataclass or an info dict."""
    if isinstance(pkg, dict):
        return category_for_package(pkg.get("name", ""), pkg.get("source", ""),
                                    pkg.get("summary", ""), pkg.get("fields") or {})
    return category_for_package(pkg.name, pkg.source, pkg.summary, getattr(pkg, "extra", None) or {})


class YogurtError(Exception):
    """User-facing error."""


import gettext as _gettext_core


def _core_gettext(en: str) -> str:
    lang = os.environ.get("SLOVER_LANG", "").strip().lower()
    if not lang:
        try:
            base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
            lang = (Path(base) / "slover" / "language").read_text(encoding="utf-8").strip().lower()
        except OSError:
            lang = ""
    if not lang:
        for name in ("LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"):
            value = os.environ.get(name, "").strip()
            if not value:
                continue
            first = value.split(":", 1)[0].strip().lower()
            if first in ("c", "posix", "c.utf-8", "c.utf8"):
                continue
            lang = first
            break
    locale_name = "pt_BR" if lang.startswith("pt") else lang or "en"
    try:
        translation = _gettext_core.translation(
            "slover", localedir="/usr/share/locale", languages=[locale_name], fallback=True)
        result = translation.gettext(en)
        if result and result != en:
            return result
    except Exception:
        pass
    return en


def tr(en: str, pt: str) -> str:
    """Return pt or en. Follows SLOVER_LANG, the saved choice, then system locale."""
    result = _core_gettext(en)
    if result != en:
        return result
    lang = os.environ.get("SLOVER_LANG", "").strip().lower()
    if not lang:
        try:
            base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
            lang = (Path(base) / "slover" / "language").read_text(encoding="utf-8").strip().lower()
        except OSError:
            lang = ""
    if not lang:
        for name in ("LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"):
            value = os.environ.get(name, "").strip()
            if not value:
                continue
            first = value.split(":", 1)[0].strip().lower()
            if first in ("c", "posix", "c.utf-8", "c.utf8"):
                continue
            lang = first
            break
    return pt if lang.startswith("pt") else en


def have(name: str) -> Optional[str]:
    return shutil.which(name)


def root_prefix() -> list:
    if os.geteuid() == 0:
        return []
    if have("sudo"):
        return ["sudo"]
    return []


def _clean_text(value: str) -> str:
    return re.sub(r"\x1b\[[0-9;]*[A-Za-z]", "", value or "").strip()


def _run_quiet(args: list, timeout: int = 20, env: Optional[dict] = None) -> tuple:
    try:
        res = subprocess.run(args, capture_output=True, text=True, timeout=timeout,
                             check=False, env=env, stdin=subprocess.DEVNULL)
        return res.stdout or "", res.returncode
    except (OSError, subprocess.SubprocessError):
        return "", 1


_SAFE_NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9@+._:/~-]*$")
_TERM_RE = re.compile(r"^[\w@+.:/~-]+$", re.UNICODE)


def _fold_text(value: str) -> str:
    """Fold accents/case for accent-insensitive search matching."""
    norm = unicodedata.normalize("NFKD", str(value or ""))
    return "".join(ch for ch in norm if not unicodedata.combining(ch)).lower()


def validate_name(name, kind="package") -> str:
    """Reject empty names, options and shell/package special characters."""
    value = str(name or "").strip()
    kind_pt = {"package": "pacote"}.get(kind, kind)
    if not value:
        raise YogurtError(tr("Empty " + kind + " name.", "Nome de " + kind_pt + " vazio."))
    if value.startswith("-") or not _SAFE_NAME_RE.match(value):
        raise YogurtError(tr("Invalid " + kind + " name: ", "Nome de " + kind_pt + " inválido: ") + str(name))
    return value


def validate_terms(terms) -> list:
    """Validate search terms; each term is non-empty and has no option/regex junk."""
    result = []
    for raw in terms or []:
        value = str(raw or "").strip()
        if not value:
            continue
        if value.startswith("-") or not _TERM_RE.match(value):
            raise YogurtError(tr("Invalid search term: ", "Termo de busca inválido: ") + str(raw))
        if value not in result:
            result.append(value)
    if not result:
        raise YogurtError(tr("Usage: yogurt search <term>", "Uso: yogurt search <termo>"))
    return result


def _apt_regex(term: str) -> str:
    """Escape a search term so slapt-get --search it as literal text."""
    return re.sub(r"([][(){}.*+?^$|\\])", r"\\\1", term)


def _warn(message, echo=None):
    """Write a message to stderr without breaking custom echo callbacks."""
    echo = echo or print
    try:
        echo(message, file=sys.stderr)
    except TypeError:
        echo(message)


def _safe_url(url: str) -> str:
    parsed = urllib.parse.urlparse(str(url or ""))
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        raise YogurtError(tr("Unsupported URL: ", "URL não suportado: ") + str(url))
    return str(url)


def _max_download_bytes() -> int:
    try:
        mb = int(os.environ.get("YOGURT_MAX_DOWNLOAD_MB", "2048"))
    except ValueError:
        mb = 2048
    return max(1, mb) * 1024 * 1024


@dataclass
class Package:
    source: str
    name: str
    version: str = ""
    summary: str = ""
    installed: bool = False
    extra: dict = field(default_factory=dict)

    @property
    def ref(self) -> str:
        return f"{self.source}:{self.name}"

    @property
    def label(self) -> str:
        return SOURCE_LABELS.get(self.source, self.source)

    def as_dict(self) -> dict:
        return {
            "source": self.source,
            "name": self.name,
            "version": self.version,
            "summary": self.summary,
            "installed": self.installed,
            "ref": self.ref,
            "label": self.label,
            "extra": self.extra,
        }


# ===========================================================================
# Backends
# ===========================================================================

class Backend:
    id = ""
    label = ""
    icon = "package-x-generic"
    commands = ("",)
    binary_names = ("",)

    def available(self) -> bool:
        return any(have(c) for c in self.commands)

    def missing_hint(self) -> str:
        return ""

    def search(self, terms: list, installed: set) -> list:
        raise NotImplementedError

    def info(self, name: str) -> Optional[dict]:
        raise NotImplementedError

    def installed(self) -> list:
        raise NotImplementedError

    def is_installed(self, name: str) -> bool:
        return any(p.name == name for p in self.installed())

    def action_command(self, action: str, names: list, purge: bool = False) -> tuple:
        """Return (argv, elevate) for a mutating action."""
        raise NotImplementedError

    def clean_command(self) -> Optional[tuple]:
        return None

    def update_command(self) -> Optional[tuple]:
        return None

    def upgrade_command(self) -> Optional[tuple]:
        return None

    def upgradable(self) -> list:
        """Packages with an update available in this source."""
        return []


class AptBackend(Backend):
    """Native Slackware backend: slapt-get + pkgtools (/var/log/packages)."""
    id = "apt"
    label = "slapt-get"
    icon = SOURCE_ICONS["apt"]
    commands = ("slapt-get", "installpkg", "removepkg")
    binary_names = ("slapt-get",)

    def available(self) -> bool:
        return bool(have("slapt-get") or os.path.isfile("/usr/sbin/slapt-get") or os.path.isfile("/sbin/slapt-get"))

    def _bin(self, name: str = "slapt-get") -> str:
        return have(name) or ("/usr/sbin/" + name if os.path.isfile("/usr/sbin/" + name) else name)

    def installed(self) -> list:
        rows = []
        pkglog = Path("/var/log/packages")
        if pkglog.is_dir():
            for f in pkglog.iterdir():
                if not f.is_file():
                    continue
                m = re.match(r"^(.+?)-([^-]+)-([^-]+)-([^-]+)$", f.name)
                if not m:
                    continue
                rows.append(Package("apt", m.group(1), m.group(2), "", True))
        rows.sort(key=lambda p: p.name.lower())
        return rows

    def _parse_search(self, out: str, installed: set) -> list:
        rows = []
        seen = set()
        for line in out.splitlines():
            line = line.strip()
            if not line:
                continue
            name = ver = desc = ""
            m = re.match(r"^(\S+)\s+\(([^)]+)\)(?:\s+\[installed\])?\s*[:\-]\s*(.*)$", line)
            if m:
                name, ver, desc = m.group(1), m.group(2), m.group(3)
            else:
                m = re.match(r"^(\S+)\s+\[installed\]\s*[:\-]\s*(.*)$", line)
                if m:
                    name, desc = m.group(1), m.group(2)
                elif " - " in line:
                    left, desc = line.split(" - ", 1)
                    name = left.strip()
                else:
                    parts = line.split(None, 1)
                    name = parts[0]
                    desc = parts[1] if len(parts) > 1 else ""
            m2 = re.match(r"^(.+?)-([^-]+)-([^-]+)-([^-]+)$", name)
            if m2 and not ver:
                name, ver = m2.group(1), m2.group(2)
            if not name or name in seen or not _SAFE_NAME_RE.match(name):
                continue
            seen.add(name)
            rows.append(Package("apt", name, ver, desc.strip(), name in installed))
        return rows

    def _raw_search(self, pattern: str, installed: set, timeout: int = 25) -> list:
        out, rc = _run_quiet([self._bin(), "--search", pattern], timeout=timeout)
        if rc != 0 and not out.strip():
            return []
        return self._parse_search(out, installed)

    def search(self, terms: list, installed: set) -> list:
        terms = validate_terms(terms)
        rows = []
        for term in terms:
            found = self._raw_search(term, installed)
            seen = {r.name for r in rows}
            for r in found:
                if r.name not in seen:
                    rows.append(r)
                    seen.add(r.name)
        low_terms = [t.lower() for t in terms]
        def rank(row):
            name = row.name.lower()
            if all(t in name for t in low_terms):
                score = 0
            elif all(t in (name + " " + (row.summary or "").lower()) for t in low_terms):
                score = 1
            else:
                score = 2
            return (score, name)
        rows.sort(key=rank)
        return rows

    def info(self, name: str) -> Optional[dict]:
        name = validate_name(name)
        out, rc = _run_quiet([self._bin(), "--show", name], timeout=15)
        fields = {}
        if out.strip():
            for line in out.splitlines():
                if ":" in line:
                    k, v = line.split(":", 1)
                    fields[k.strip().replace(" ", "_")] = v.strip()
                if " - " in line and "Description" not in fields:
                    fields["Description"] = line.split(" - ", 1)[1].strip()
        inst = name in {p.name for p in self.installed()}
        if rc != 0 and not out.strip():
            return None
        pkgname = fields.get("Package", fields.get("Package_Name", name))
        ver = fields.get("Version", fields.get("Package_Version", "?"))
        desc = fields.get("Description", fields.get("Package_Description", ""))
        return {
            "source": "apt",
            "name": pkgname,
            "version": ver,
            "summary": desc.splitlines()[0] if desc else "",
            "installed": inst,
            "fields": fields,
            "description": desc,
        }

    def action_command(self, action: str, names: list, purge: bool = False) -> tuple:
        slapt = self._bin()
        if action in ("install", "upgrade"):
            args = [slapt, "--install", "--no-prompt"] + list(names)
        elif action == "remove":
            args = [slapt, "--remove", "--no-prompt"] + list(names)
        elif action == "upgrade-all":
            args = [slapt, "--upgrade", "--no-prompt"]
        elif action in ("autoremove", "clean"):
            args = [slapt, "--clean"]
        else:
            raise YogurtError("Unsupported action for slapt-get: " + action)
        return args, True

    def update_command(self) -> Optional[tuple]:
        return [self._bin(), "--update"], True

    def upgrade_command(self) -> Optional[tuple]:
        return [self._bin(), "--upgrade", "--no-prompt"], True

    def clean_command(self) -> Optional[tuple]:
        return [self._bin(), "--clean"], False

    def upgradable(self) -> list:
        out, rc = _run_quiet([self._bin(), "--upgrade", "--simulate"], timeout=40)
        if rc != 0 and not out.strip():
            return []
        rows = []
        seen = set()
        for line in out.splitlines():
            line = line.strip()
            if not line or ("upgrad" not in line.lower() and "->" not in line):
                continue
            m = re.search(r"([A-Za-z0-9][A-Za-z0-9+_.-]*?)-[0-9][^- ]*-[^- ]+-[^- ]+\s*->\s*([^ ]+)", line)
            if m:
                name, newver = m.group(1), m.group(2)
            else:
                m = re.match(r"^(?:Upgrading\s+)?([A-Za-z0-9][A-Za-z0-9+_.-]*)[: ]", line)
                if not m:
                    continue
                name, newver = m.group(1), "?"
            if name in seen:
                continue
            seen.add(name)
            rows.append(Package("apt", name, newver, tr("Update available", "Atualização disponível"), True))
        return rows


class FlatpakBackend(Backend):
    id = "flatpak"
    label = "Flatpak"
    icon = SOURCE_ICONS["flatpak"]
    commands = ("flatpak",)
    binary_names = ("flatpak",)

    def available(self) -> bool:
        return bool(have("flatpak") or os.path.isfile("/usr/bin/flatpak"))

    def _bin(self) -> str:
        return have("flatpak") or "/usr/bin/flatpak"

    def _remotes(self) -> list:
        out, rc = _run_quiet([self._bin(), "remotes", "--columns=name"], timeout=10)
        if rc != 0:
            return []
        return [line.strip() for line in out.splitlines() if line.strip()]

    def installed(self) -> list:
        out, rc = _run_quiet([self._bin(), "list", "--app", "--columns=application,version,origin"], timeout=15)
        rows = []
        if rc == 0:
            for line in out.splitlines():
                parts = line.split("\t")
                if not parts or not parts[0].strip():
                    continue
                name = parts[0].strip()
                ver = parts[1].strip() if len(parts) > 1 else ""
                origin = parts[2].strip() if len(parts) > 2 else ""
                rows.append(Package("flatpak", name, ver, f"Flatpak app ({origin})" if origin else "Flatpak app", True,
                                    {"origin": origin}))
        rows.sort(key=lambda p: p.name.lower())
        return rows

    def search(self, terms: list, installed: set) -> list:
        terms = validate_terms(terms)
        term = " ".join(terms)
        out, rc = _run_quiet([self._bin(), "search", "--columns=application,name,description,version,remotes", term],
                             timeout=30)
        if rc != 0:
            out, rc = _run_quiet([self._bin(), "search", term], timeout=30)
            rows = []
            if rc != 0:
                return rows
            for line in out.splitlines():
                line = _clean_text(line)
                if not line or " - " not in line:
                    continue
                name, desc = line.split(" - ", 1)
                name = name.strip()
                if not name or not _SAFE_NAME_RE.match(name):
                    continue
                rows.append(Package("flatpak", name, "", desc.strip(), name in installed))
            return rows
        rows = []
        for line in out.splitlines():
            line = _clean_text(line)
            if not line:
                continue
            parts = line.split("\t")
            if len(parts) >= 3:
                app_id = parts[0].strip()
                title = parts[1].strip()
                desc = parts[2].strip()
                ver = parts[3].strip() if len(parts) > 3 else ""
                remote = parts[4].strip() if len(parts) > 4 else ""
                if not app_id or not _SAFE_NAME_RE.match(app_id):
                    continue
                summary = desc or title
                rows.append(Package("flatpak", app_id, ver, summary, app_id in installed,
                                    {"title": title, "remote": remote}))
            elif " - " in line:
                name, desc = line.split(" - ", 1)
                name = name.strip()
                if name and _SAFE_NAME_RE.match(name):
                    rows.append(Package("flatpak", name, "", desc.strip(), name in installed))
        return rows

    def _parse_fields(self, out: str) -> dict:
        fields = {}
        for line in out.splitlines():
            if ":" in line:
                k, v = line.split(":", 1)
                fields[k.strip()] = v.strip()
        return fields

    def info(self, name: str) -> Optional[dict]:
        name = validate_name(name)
        installed = name in {p.name for p in self.installed()}
        fields = {}
        out, rc = _run_quiet([self._bin(), "info", name], timeout=15)
        if rc == 0 and out.strip():
            fields = self._parse_fields(out)
        else:
            # Not installed yet: read the remote metadata for version and summary.
            for remote in (self._remotes() or ["flathub"]):
                out, rc = _run_quiet([self._bin(), "remote-info", remote, name], timeout=20)
                if rc == 0 and out.strip():
                    fields = self._parse_fields(out)
                    break
            if not fields:
                return None
        summary = (fields.get("Subject") or fields.get("Description") or
                   fields.get("Name") or "Flatpak application")
        return {
            "source": "flatpak",
            "name": fields.get("ID", fields.get("Ref", name)) or name,
            "version": fields.get("Version") or fields.get("Branch") or "?",
            "summary": summary.splitlines()[0],
            "installed": installed,
            "fields": fields,
            "description": summary,
        }

    def action_command(self, action: str, names: list, purge: bool = False) -> tuple:
        fp = self._bin()
        remotes = self._remotes()
        if action == "install":
            if "flathub" not in remotes:
                # Ensure the default remote exists before installing.
                cmd = (fp + " remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo && "
                       + fp + " install -y --system flathub " + " ".join(names))
                return (["/bin/sh", "-c", cmd], True)
            args = [fp, "install", "-y", "--system"]
            if "flathub" in remotes and names:
                args += ["flathub"]
            args += list(names)
        elif action == "remove":
            args = [fp, "uninstall", "-y", "--system"]
            if purge:
                args.append("--delete-data")
            args += list(names)
        elif action == "upgrade":
            args = [fp, "update", "-y", "--system"] + list(names)
        elif action == "clean":
            args = [fp, "uninstall", "--unused", "-y"]
        else:
            raise YogurtError("Unsupported Flatpak action: " + action)
        return args, action != "clean"

    def update_command(self) -> Optional[tuple]:
        return [self._bin(), "update", "--appstream", "-y"], True

    def upgrade_command(self) -> Optional[tuple]:
        return [self._bin(), "update", "-y", "--system"], True

    def clean_command(self) -> Optional[tuple]:
        return [self._bin(), "uninstall", "--unused", "-y"], False

    def upgradable(self) -> list:
        out, rc = _run_quiet([self._bin(), "remote-ls", "--updates",
                              "--columns=application,name,version"], timeout=30)
        if rc != 0:
            return []
        rows = []
        for line in out.splitlines():
            parts = _clean_text(line).split("\t")
            if len(parts) < 3 or not parts[0].strip():
                continue
            app_id = parts[0].strip()
            if not _SAFE_NAME_RE.match(app_id):
                continue
            rows.append(Package("flatpak", app_id, parts[2].strip(),
                                parts[1].strip() or tr("Update available", "Atualização disponível"), True,
                                {"title": parts[1].strip()}))
        rows.sort(key=lambda p: p.name.lower())
        return rows


class BrewBackend(Backend):
    id = "brew"
    label = "Homebrew"
    icon = SOURCE_ICONS["brew"]
    commands = ("brew",)
    binary_names = ("brew",)

    def _bin(self) -> Optional[str]:
        found = have("brew")
        if found:
            return found
        for cand in (
            "/home/linuxbrew/.linuxbrew/bin/brew",
            os.path.expanduser("~/.linuxbrew/bin/brew"),
            "/opt/homebrew/bin/brew",
            "/usr/local/Homebrew/bin/brew",
        ):
            if os.path.isfile(cand) and os.access(cand, os.X_OK):
                return cand
        return None

    def available(self) -> bool:
        return self._bin() is not None

    def missing_hint(self) -> str:
        return tr("Homebrew is not installed. Install Linuxbrew to use brew packages.",
                  "O Homebrew não está instalado. Instale o Linuxbrew para usar pacotes brew.")

    def _env(self) -> dict:
        env = os.environ.copy()
        env.setdefault("HOMEBREW_NO_AUTO_UPDATE", "1")
        env.setdefault("HOMEBREW_NO_INSTALL_CLEANUP", "1")
        return env

    def _run(self, args: list, timeout: int = 30) -> tuple:
        brew = self._bin()
        if not brew:
            return "", 1
        try:
            res = subprocess.run([brew] + args, capture_output=True, text=True, timeout=timeout,
                                 check=False, env=self._env())
            return res.stdout or "", res.returncode
        except (OSError, subprocess.SubprocessError):
            return "", 1

    def installed(self) -> list:
        rows = []
        out, rc = self._run(["list", "--versions"], timeout=20)
        if rc == 0:
            for line in out.splitlines():
                parts = line.split()
                if parts:
                    rows.append(Package("brew", parts[0], " ".join(parts[1:]), "Homebrew formula", True))
        out, rc = self._run(["list", "--cask", "--versions"], timeout=20)
        if rc == 0:
            for line in out.splitlines():
                parts = line.split()
                if parts and not any(p.name == parts[0] for p in rows):
                    rows.append(Package("brew", parts[0], " ".join(parts[1:]), "Homebrew cask", True))
        rows.sort(key=lambda p: p.name.lower())
        return rows

    def search(self, terms: list, installed: set) -> list:
        terms = validate_terms(terms)
        out, rc = self._run(["search", " ".join(terms)], timeout=30)
        if rc != 0:
            return []
        rows = []
        seen = set()
        for line in out.splitlines():
            line = _clean_text(line)
            if not line or line.startswith("==>") or line.startswith("Error:") or line.startswith("Warning:"):
                continue
            for token in line.split():
                token = token.strip()
                if not token or token in seen or token.startswith("-"):
                    continue
                if not re.match(r"^[A-Za-z0-9][A-Za-z0-9@+._/-]*$", token):
                    continue
                seen.add(token)
                rows.append(Package("brew", token, "", "Homebrew package", token in installed))
        return rows

    def info(self, name: str) -> Optional[dict]:
        name = validate_name(name)
        out, rc = self._run(["info", "--json=v2", name], timeout=25)
        if rc == 0 and out.strip():
            try:
                data = json.loads(out)
                items = data.get("formulae") or data.get("casks") or []
                if items:
                    item = items[0]
                    if "formulae" in data and data.get("formulae"):
                        ver = str(item.get("versions", {}).get("stable", "?"))
                        desc = item.get("desc", "")
                        homepage = item.get("homepage", "")
                        installed = bool(item.get("installed"))
                    else:
                        ver = str(item.get("version", "?"))
                        desc = item.get("desc", "")
                        homepage = item.get("homepage", "")
                        installed = bool(item.get("installed"))
                    return {
                        "source": "brew",
                        "name": item.get("name") or item.get("token") or name,
                        "version": ver,
                        "summary": desc or "Homebrew package",
                        "installed": installed or name in {p.name for p in self.installed()},
                        "fields": {"Homepage": homepage, "Cask": str("casks" in data)},
                        "description": desc,
                    }
            except (ValueError, TypeError):
                pass
        out, rc = self._run(["info", name], timeout=20)
        if rc != 0 or not out.strip():
            return None
        lines = [l.strip() for l in out.splitlines() if l.strip()]
        first = lines[0] if lines else name
        desc = " ".join(lines[1:3]) if len(lines) > 1 else "Homebrew package"
        return {
            "source": "brew",
            "name": name,
            "version": "?",
            "summary": desc,
            "installed": name in {p.name for p in self.installed()},
            "fields": {"Info": first},
            "description": "\n".join(lines[:12]),
        }

    def action_command(self, action: str, names: list, purge: bool = False) -> tuple:
        brew = self._bin() or "brew"
        if action == "install":
            args = [brew, "install"] + list(names)
        elif action == "remove":
            args = [brew, "uninstall"]
            if purge:
                args.append("--zap")
            args += list(names)
        elif action == "upgrade":
            args = [brew, "upgrade"] + list(names)
        elif action == "autoremove":
            args = [brew, "autoremove"]
        elif action == "clean":
            args = [brew, "cleanup"]
        else:
            raise YogurtError("Unsupported Homebrew action: " + action)
        return args, False

    def update_command(self) -> Optional[tuple]:
        brew = self._bin()
        if not brew:
            return None
        return [brew, "update"], False

    def upgrade_command(self) -> Optional[tuple]:
        brew = self._bin()
        if not brew:
            return None
        return [brew, "upgrade"], False

    def clean_command(self) -> Optional[tuple]:
        brew = self._bin()
        if not brew:
            return None
        return [brew, "cleanup"], False


class AmBackend(Backend):
    id = "am"
    label = "AM"
    icon = SOURCE_ICONS["am"]
    commands = ("am",)
    binary_names = ("am",)

    def _bin(self) -> Optional[str]:
        for cand in (have("am"), "/usr/local/bin/am", "/usr/bin/am"):
            if cand and os.path.isfile(cand) and os.access(cand, os.X_OK):
                return cand
        if os.path.isfile("/opt/am/APP-MANAGER"):
            return "/opt/am/APP-MANAGER"
        return None

    def available(self) -> bool:
        return self._bin() is not None

    def missing_hint(self) -> str:
        return tr("AM is not installed (slover-magic provides /usr/local/bin/am).",
                  "O AM não está instalado (o slover-magic fornece /usr/local/bin/am).")

    def _run(self, args: list, timeout: int = 30) -> tuple:
        am = self._bin()
        if not am:
            return "", 1
        env = dict(os.environ)
        env["NO_COLOR"] = "1"
        env["AMSYNC"] = "1"
        env["TERM"] = "dumb"
        env["COLUMNS"] = "200"
        out, rc = _run_quiet([am] + args, timeout=timeout, env=env)
        return out, rc

    def _parse_lines(self, out: str, installed: set, default_summary: str,
                     stop_at_list: bool = False) -> list:
        raw_lines = out.splitlines()
        lines = []
        for raw in raw_lines:
            line = _clean_text(raw)
            if not line:
                continue
            if stop_at_list and re.match(r"^(LIST OF THE|TO LIST ALL)", line, re.I):
                break
            lines.append(line)
        bullets = [line for line in lines if line.startswith("◆")]
        # AM prints bullets as "◆ app : description" (search) and
        # "◆ app version" (installed list). Continuation/wrapped lines are ignored.
        if bullets:
            candidates = bullets
        else:
            candidates = [line for line in lines
                          if not re.match(r"^(==+|-{2,}|\[|AM\b|Search|Found|Total|List|Available|Installed|No\b|Usage|Error|Do you|Press|Shell completion|AppMan Mode)", line, re.I)]
        rows = []
        seen = set()
        for line in candidates:
            text = line.lstrip("◆").strip()
            if not text:
                continue
            name, desc = "", ""
            if " : " in text:
                left, right = text.split(" : ", 1)
                name = left.strip().split()[0] if left.strip() else ""
                desc = right.strip()
            elif "\t" in text:
                parts = text.split("\t")
                left = parts[0].replace("|", " ").strip()
                name = left.split()[0] if left else ""
                desc = " ".join(parts[1:]).strip().strip("|").strip()
            elif " | " in text:
                left, right = text.split(" | ", 1)
                name = left.strip().split()[0] if left.strip() else ""
                desc = right.strip()
            elif " - " in text:
                left, right = text.split(" - ", 1)
                name = left.strip().split()[0] if left.strip() else ""
                desc = right.strip()
            elif ":" in text:
                left, right = text.split(":", 1)
                name = left.strip().split()[0] if left.strip() else ""
                desc = right.strip()
            else:
                parts = text.split()
                name = parts[0] if parts else ""
                desc = " ".join(parts[1:]).strip()
            name = name.strip(".,:;[]()")
            if not name or name.startswith("-") or name.lower() in ("name", "package", "app", "id", "size"):
                continue
            if not re.match(r"^[A-Za-z0-9][A-Za-z0-9@+._-]*$", name):
                continue
            if name in seen:
                continue
            seen.add(name)
            rows.append(Package("am", name, "", desc or default_summary, name in installed))
        return rows

    def installed(self) -> list:
        out, rc = self._run(["-l"], timeout=25)
        if rc != 0 or not out.strip():
            return []
        return self._parse_lines(out, set(), "AppImage app (AM)", stop_at_list=True)

    def search(self, terms: list, installed: set) -> list:
        terms = validate_terms(terms)
        out, rc = self._run(["-q"] + terms, timeout=35)
        if rc != 0 or not out.strip():
            return []
        return self._parse_lines(out, installed, "AppImage app (AM)")

    def info(self, name: str) -> Optional[dict]:
        name = validate_name(name)
        out, rc = self._run(["-q", name], timeout=25)
        rows = self._parse_lines(out, {p.name for p in self.installed()}, "AppImage app (AM)") if rc == 0 else []
        for row in rows:
            if row.name.lower() == name.lower():
                return {
                    "source": "am",
                    "name": row.name,
                    "version": "?",
                    "summary": row.summary,
                    "installed": row.installed,
                    "fields": {"AppImage": row.name},
                    "description": row.summary,
                }
        if name in {p.name for p in self.installed()}:
            return {
                "source": "am",
                "name": name,
                "version": "?",
                "summary": "AppImage app installed with AM",
                "installed": True,
                "fields": {"AppImage": name},
                "description": "AppImage app installed with AM.",
            }
        return None

    def action_command(self, action: str, names: list, purge: bool = False) -> tuple:
        am = self._bin() or "am"
        if action == "install":
            args = [am, "-y", "-i"] + list(names)
        elif action == "remove":
            args = [am, "-y", "-r"] + list(names)
        elif action == "upgrade":
            args = [am, "-y", "-u", "--apps"]
        else:
            raise YogurtError("Unsupported AM action: " + action)
        return args, True

    def update_command(self) -> Optional[tuple]:
        am = self._bin()
        if not am:
            return None
        return [am, "-y", "-u"], True

    def upgrade_command(self) -> Optional[tuple]:
        am = self._bin()
        if not am:
            return None
        return [am, "-y", "-u", "--apps"], True

class AppImageBackend(Backend):
    id = "appimage"
    label = "AppImage"
    icon = SOURCE_ICONS["appimage"]
    commands = ()
    binary_names = ()

    _DIRS = (
        os.path.expanduser("~/.local/bin"),
        os.path.expanduser("~/Applications"),
        "/opt",
        "/usr/local/bin",
    )

    def _scan(self) -> list:
        rows = []
        seen = set()
        for d in self._DIRS:
            try:
                entries = sorted(os.listdir(d))
            except OSError:
                continue
            for fn in entries:
                low = fn.lower()
                if not (low.endswith(".appimage")):
                    continue
                path = os.path.join(d, fn)
                if not os.path.isfile(path):
                    continue
                if fn in seen:
                    continue
                seen.add(fn)
                rows.append((fn, path))
        return rows

    def available(self) -> bool:
        return True

    def installed(self) -> list:
        rows = []
        for name, path in self._scan():
            rows.append(Package("appimage", name, "", "Local AppImage", True,
                                {"path": path}))
        rows.sort(key=lambda p: p.name.lower())
        return rows

    def search(self, terms: list, installed: set) -> list:
        terms = validate_terms(terms)
        low_terms = [t.lower() for t in terms]
        rows = []
        for name, path in self._scan():
            text = name.lower()
            if all(t in text for t in low_terms):
                rows.append(Package("appimage", name, "", "Local AppImage", name in installed,
                                    {"path": path}))
        rows.sort(key=lambda p: p.name.lower())
        return rows

    def info(self, name: str) -> Optional[dict]:
        name = validate_name(name)
        for n, path in self._scan():
            if n.lower() == name.lower():
                return {
                    "source": "appimage",
                    "name": n,
                    "version": "?",
                    "summary": "Local AppImage",
                    "installed": True,
                    "fields": {"Path": path, "AppImage": n},
                    "description": "Local AppImage file: " + path,
                }
        if os.path.isfile(name) and name.lower().endswith(".appimage"):
            ap = os.path.abspath(name)
            return {
                "source": "appimage",
                "name": os.path.basename(name),
                "version": "?",
                "summary": "Local AppImage",
                "installed": False,
                "fields": {"Path": ap, "AppImage": os.path.basename(name)},
                "description": "Local AppImage file: " + ap,
            }
        return None

    def _paths_for(self, names: list) -> list:
        found = []
        scan = {n.lower(): p for n, p in self._scan()}
        for name in names:
            if os.path.isfile(name):
                found.append(os.path.abspath(name))
                continue
            p = scan.get(str(name).lower())
            if p:
                found.append(p)
        return found

    def action_command(self, action: str, names: list, purge: bool = False) -> tuple:
        if action == "install":
            paths = [os.path.abspath(n) for n in names if os.path.isfile(n)]
            if not paths:
                raise YogurtError(tr("No local AppImage file found.", "Nenhum arquivo AppImage local encontrado."))
            code = ("import os,sys\n"
                    "for f in sys.argv[1:]:\n"
                    "    try: os.chmod(f,0o755)\n"
                    "    except OSError: pass\n"
                    "    d=os.path.join(os.environ.get('XDG_DATA_HOME',os.path.join(os.path.expanduser('~'),'.local','share')),'applications')\n"
                    "    os.makedirs(d,exist_ok=True)\n"
                    "    base=os.path.basename(f)\n"
                    "    with open(os.path.join(d,base+'.desktop'),'w') as fh:\n"
                    "        fh.write('[Desktop Entry]\\nType=Application\\nName=%s\\nExec=%s\\nIcon=application-x-appimage\\nCategories=Utility;\\n' % (base,f))\n")
            return (["python3","-c",code]+paths, False)
        if action == "remove":
            paths = self._paths_for(names)
            if not paths:
                raise YogurtError(tr("AppImage not found.", "AppImage não encontrado."))
            code = ("import os,sys\n"
                    "for f in sys.argv[1:]:\n"
                    "    try: os.remove(f)\n"
                    "    except FileNotFoundError: pass\n"
                    "    d=os.path.join(os.environ.get('XDG_DATA_HOME',os.path.join(os.path.expanduser('~'),'.local','share')),'applications')\n"
                    "    try: os.remove(os.path.join(d,os.path.basename(f)+'.desktop'))\n"
                    "    except FileNotFoundError: pass\n")
            return (["python3","-c",code]+paths, False)
        raise YogurtError("Unsupported AppImage action: " + action)

    def update_command(self) -> Optional[tuple]:
        return None

    def upgrade_command(self) -> Optional[tuple]:
        return None

    def clean_command(self) -> Optional[tuple]:
        return None



_ICON_ROOTS = (
    Path.home() / ".local" / "share" / "icons",
    Path("/usr/share/icons"),
    Path("/usr/local/share/icons"),
)


def _find_icon(name: str, exec_path: str = "") -> str:
    """Resolve an icon from a companion file, an executable, or installed themes."""
    if exec_path:
        pth = Path(exec_path)
        for ext in (".png", ".svg", ".xpm", ".ico"):
            cand = pth.with_suffix(ext)
            if cand.is_file():
                return str(cand)
    stems = []
    if exec_path:
        stems.append(Path(exec_path).stem)
    if name and name not in stems:
        stems.append(name)
    if not stems:
        stems.append(name)
    for stem in stems:
        for root in _ICON_ROOTS:
            if not root.exists():
                continue
            try:
                for cand in root.rglob(stem + ".*"):
                    if cand.suffix.lower() in (".png", ".svg", ".xpm"):
                        return str(cand)
            except Exception:
                continue
    return ""


def _appimage_icon(path: Path) -> str:
    """Best-effort icon lookup for an AppImage."""
    return _find_icon(path.stem, str(path)) or "application-x-appimage"


def integrate_appimages_menu() -> list:
    """Create .desktop entries for AppImages found in the scan dirs."""
    out = []
    apps_dir = Path.home() / ".local" / "share" / "applications"
    apps_dir.mkdir(parents=True, exist_ok=True)
    scan_dirs = (
        Path.home() / "Applications",
        Path.home() / ".local" / "bin",
        Path("/opt"),
    )
    existing = {p.stem.lower() for p in apps_dir.glob("*.desktop")}
    for scan_dir in scan_dirs:
        if not scan_dir.exists():
            continue
        try:
            files = list(scan_dir.rglob("*.AppImage")) + list(scan_dir.rglob("*.appimage"))
        except Exception:
            continue
        for f in files:
            try:
                if not f.is_file():
                    continue
                name = f.stem
                if name.lower() in existing:
                    continue
                desktop = apps_dir / (name + ".desktop")
                icon = _appimage_icon(f)
                try:
                    desktop.write_text(
                        "[Desktop Entry]\n"
                        "Type=Application\n"
                        f"Name={name}\n"
                        f"Exec={f}\n"
                        f"Icon={icon}\n"
                        "Terminal=false\n"
                        "Categories=Utility;\n"
                        "StartupNotify=true\n",
                        encoding="utf-8",
                    )
                    out.append(str(desktop))
                    existing.add(name.lower())
                except Exception:
                    continue
            except Exception:
                continue
    try:
        subprocess.run(["update-desktop-database", str(apps_dir)], capture_output=True)
    except Exception:
        pass
    return out


def integrate_am_menu() -> list:
    """Inspect AM-created launchers, fill missing icons, refresh desktop databases."""
    modified = integrate_appimages_menu()
    app_dirs = (
        Path.home() / ".local" / "share" / "applications",
        Path("/usr/local/share/applications"),
        Path("/usr/share/applications"),
    )
    generic_icons = {"", "application-x-appimage", "package-x-generic",
                     "application-default-icon"}
    for app_dir in app_dirs:
        if not app_dir.exists():
            continue
        try:
            desktops = list(app_dir.glob("*.desktop"))
        except Exception:
            continue
        for desktop in desktops:
            try:
                text = desktop.read_text(encoding="utf-8", errors="replace")
            except Exception:
                continue
            lines = text.splitlines()
            exec_path = ""
            icon = ""
            for line in lines:
                if line.startswith("Exec="):
                    exec_path = line[5:].strip().split()[0] if line[5:].strip() else ""
                elif line.startswith("Icon="):
                    icon = line[5:].strip()
            if icon not in generic_icons:
                continue
            new_icon = _find_icon(desktop.stem, exec_path) or "application-x-appimage"
            if new_icon == icon:
                continue
            new_lines = []
            inserted = False
            for line in lines:
                if line.startswith("Icon="):
                    new_lines.append("Icon=" + new_icon)
                    inserted = True
                else:
                    new_lines.append(line)
            if not inserted:
                for i, line in enumerate(new_lines):
                    if line.startswith("Name="):
                        new_lines.insert(i + 1, "Icon=" + new_icon)
                        inserted = True
                        break
                if not inserted:
                    new_lines.append("Icon=" + new_icon)
            try:
                desktop.write_text("\n".join(new_lines) + "\n", encoding="utf-8")
                if str(desktop) not in modified:
                    modified.append(str(desktop))
            except Exception:
                continue
        try:
            subprocess.run(["update-desktop-database", str(app_dir)], capture_output=True)
        except Exception:
            pass
    return modified


BACKENDS = {
    "apt": AptBackend(),
    "flatpak": FlatpakBackend(),
    "brew": BrewBackend(),
    "am": AmBackend(),
    "appimage": AppImageBackend(),
}


def available_backends(sources: Optional[Iterable[str]] = None) -> list:
    ids = list(sources) if sources else list(SOURCES)
    result = []
    for sid in ids:
        if sid not in BACKENDS:
            continue
        backend = BACKENDS[sid]
        if backend.available():
            result.append(backend)
    return result


def backend_for(source: str) -> Backend:
    if source not in BACKENDS:
        raise YogurtError("Unknown package source: " + str(source))
    return BACKENDS[source]


def parse_ref(ref: str) -> tuple:
    """Parse 'source:name' or a local .deb path. Returns (source, name, local_path)."""
    raw = ref.strip()
    if os.path.isfile(raw) and raw.lower().endswith(".deb"):
        return "apt", os.path.abspath(raw), os.path.abspath(raw)
    if os.path.isfile(raw) and raw.lower().endswith(".appimage"):
        return "appimage", os.path.abspath(raw), os.path.abspath(raw)
    if ":" in raw:
        source, name = raw.split(":", 1)
        if source in SOURCES:
            if not name.strip():
                raise YogurtError("Empty package name in: " + ref)
            return source, validate_name(name), None
    return "", raw, None


def resolve_package(ref: str, allow_default_apt: bool = True) -> tuple:
    """Resolve a package reference to (backend, name, local_path)."""
    source, name, local = parse_ref(ref)
    if local:
        if str(local).lower().endswith(".appimage"):
            return BACKENDS["appimage"], local, local
        return BACKENDS["apt"], local, local
    name = validate_name(name)
    if source:
        backend = backend_for(source)
        if not backend.available():
            hint = backend.missing_hint() or (backend.label + " is not available on this system.")
            raise YogurtError(hint)
        return backend, name, None
    # No prefix: APT exact package first, then other backends exact matches.
    apt = BACKENDS["apt"]
    if apt.available():
        out, rc = _run_quiet([apt._bin("slapt-get"), "show", name], timeout=10)
        if rc == 0 and out.strip():
            return apt, name, None
    matches = []
    for backend in available_backends(("flatpak", "brew", "appimage")):
        try:
            rows = backend.search([name], set())
        except Exception:
            rows = []
        for row in rows:
            if row.name.lower() == name.lower():
                matches.append((backend, name, None))
                break
    if len(matches) == 1:
        return matches[0]
    if len(matches) > 1:
        names = ", ".join(f"{b.id}:{n}" for b, n, _ in matches)
        raise YogurtError(tr("Package name is ambiguous. Use a source prefix: ",
                             "Nome de pacote ambíguo. Use um prefixo de fonte: ") + names)
    if allow_default_apt and apt.available():
        return apt, name, None
    raise YogurtError(tr("Package not found: ", "Pacote não encontrado: ") + ref)


_search_cache = {}
_SEARCH_CACHE_TTL = 5.0


def invalidate_search_cache() -> None:
    """Clear cached search results after packages change."""
    _search_cache.clear()

def search_packages(terms: list, sources: Optional[Iterable[str]] = None) -> list:
    terms = validate_terms(terms)
    key = (tuple(terms), tuple(sorted(sources or SOURCES)))
    now = time.time()
    cached = _search_cache.get(key)
    if cached is not None and now - cached[0] < _SEARCH_CACHE_TTL:
        return list(cached[1])
    backends = available_backends(sources)
    if not backends:
        return []

    def run_backend(backend):
        try:
            installed = {p.name for p in backend.installed()}
        except Exception:
            installed = set()
        try:
            return backend.search(terms, installed)
        except Exception:
            return []

    # Query the sources in parallel so one slow optional backend does not
    # delay results from the others.
    results_by_id = {}
    with ThreadPoolExecutor(max_workers=min(4, len(backends))) as pool:
        futures = {pool.submit(run_backend, b): b.id for b in backends}
        for fut, sid in futures.items():
            try:
                results_by_id[sid] = fut.result()
            except Exception:
                results_by_id[sid] = []
    result = []
    seen = set()
    for backend in backends:
        for row in results_by_id.get(backend.id, []):
            if row.ref in seen:
                continue
            seen.add(row.ref)
            result.append(row)
    _search_cache[key] = (time.time(), result)
    return result


def info_package(ref: str) -> dict:
    backend, name, local = resolve_package(ref, allow_default_apt=False)
    if local and str(local).lower().endswith(".appimage"):
        return {
            "source": "appimage",
            "name": os.path.basename(local),
            "version": "?",
            "summary": "Local AppImage package",
            "installed": False,
            "fields": {"Path": local},
            "description": "Local AppImage file.",
            "local": local,
        }
    if local:
        fields = {}
        out, rc = _run_quiet([have("dpkg-deb") or "dpkg-deb", "-f", local, "Package", "Version", "Architecture", "Description"])
        if rc == 0:
            for line in out.splitlines():
                if ":" in line:
                    k, v = line.split(":", 1)
                    fields[k.strip()] = v.strip()
        return {
            "source": "apt",
            "name": fields.get("Package", os.path.basename(local)),
            "version": fields.get("Version", "?"),
            "summary": fields.get("Description", "Local .deb package"),
            "installed": False,
            "fields": fields,
            "description": fields.get("Description", ""),
            "local": local,
        }
    data = backend.info(name)
    if not data:
        raise YogurtError(tr("Package not found: ", "Pacote não encontrado: ") + ref)
    return data


def list_installed(sources: Optional[Iterable[str]] = None) -> list:
    rows = []
    for backend in available_backends(sources):
        try:
            rows.extend(backend.installed())
        except Exception:
            continue
    rows.sort(key=lambda p: (p.source, p.name.lower()))
    return rows


def list_available(sources: Optional[Iterable[str]] = None) -> list:
    """List available APT packages for browsing (empty search)."""
    ids = list(sources) if sources is not None else list(SOURCES)
    if "apt" not in ids:
        return []
    backend = BACKENDS["apt"]
    if not backend.available():
        return []
    try:
        installed = {p.name for p in backend.installed()}
    except Exception:
        installed = set()
    try:
        rows = backend.search(["."], installed)
    except Exception:
        rows = []
    rows.sort(key=lambda p: p.name.lower())
    return rows


def list_upgradable(sources: Optional[Iterable[str]] = None) -> list:
    """List installed packages that have an update (APT and Flatpak)."""
    ids = list(sources) if sources is not None else ["apt", "flatpak"]
    rows = []
    for sid in ids:
        backend = BACKENDS.get(sid)
        if backend is None or not backend.available():
            continue
        try:
            rows.extend(backend.upgradable())
        except Exception:
            continue
    rows.sort(key=lambda p: (p.source, p.name.lower()))
    return rows


def build_commands(action: str, refs: list, sources: Optional[Iterable[str]] = None,
                   purge: bool = False) -> list:
    """Return list of (argv, elevate) for a unified action."""
    commands = []
    if action in ("search", "info", "list"):
        return commands
    if action in ("update", "clean") or (action == "upgrade" and not refs):
        backends = available_backends(sources)
        for backend in backends:
            if action == "update":
                entry = backend.update_command()
            elif action == "upgrade":
                entry = backend.upgrade_command()
            else:
                entry = backend.clean_command()
            if entry:
                commands.append(entry)
        return commands
    if action in ("autoremove",):
        backends = available_backends(sources)
        for backend in backends:
            if backend.id == "apt":
                commands.append(backend.action_command("autoremove", []))
            elif backend.id == "brew":
                commands.append(backend.action_command("autoremove", []))
        return commands
    grouped = {}
    order = []
    for ref in refs:
        backend, name, local = resolve_package(ref)
        if local:
            if str(local).lower().endswith(".appimage"):
                if action == "remove":
                    cmd = BACKENDS["appimage"].action_command("remove", [local])
                else:
                    cmd = BACKENDS["appimage"].action_command("install", [local])
                commands.append(cmd)
                continue
            if action == "remove":
                # local .deb removal not supported via path; fall through not possible, raise
                pass
            cmd = ([have("installpkg") or "installpkg", local], True)
            commands.append(cmd)
            continue
        key = (backend.id, False)
        if key not in grouped:
            grouped[key] = (backend, [])
            order.append(key)
        grouped[key][1].append(name)
    for key in order:
        backend, names = grouped[key]
        commands.append(backend.action_command(action, names, purge=purge))
    return commands


def run_commands(commands: list, dry_run: bool = False, echo: Callable[[str], None] = print) -> int:
    status = 0
    for args, elevate in commands:
        cmd = (root_prefix() if elevate else []) + list(args)
        if dry_run:
            echo(paint(" ".join(cmd), YELLOW))
            continue
        if elevate and os.geteuid() != 0 and not root_prefix():
            _warn(paint(tr("Error: root is required. Run with sudo.", "Erro: precisa de root. Rode com sudo."), RED), echo)
            return 1
        echo(paint("$ ", DIM) + paint(" ".join(cmd), CYAN))
        try:
            rc = subprocess.call(cmd)
        except OSError as exc:
            _warn(paint(tr("Error running command: ", "Erro ao rodar comando: ") + str(exc), RED), echo)
            return 1
        if rc != 0:
            status = rc
    return status


def doctor_report() -> tuple:
    lines = []
    ok = True
    for sid in SOURCES:
        backend = BACKENDS[sid]
        if backend.available():
            if sid == "apt":
                path = backend._bin("slapt-get")
            elif hasattr(backend, "_bin"):
                path = backend._bin() or "available"
            else:
                path = "available"
            lines.append(f"[OK] {backend.label}: " + str(path))
        else:
            lines.append(f"[SKIP] {backend.label}: " + (backend.missing_hint() or "not installed"))
    apt = BACKENDS["apt"]
    if apt.available():
        if Path("/var/log/packages").is_dir():
            lines.append("[OK] pkgtools database (/var/log/packages)")
        else:
            lines.append("[WARN] /var/log/packages not found")
            ok = False
        out, rc = _run_quiet([apt._bin("slapt-get"), "--update"], timeout=30)
        if rc == 0:
            lines.append("[OK] slapt-get package lists")
        else:
            lines.append("[WARN] slapt-get --update: " + (out.strip() or str(rc)))
    return ok, lines


# ===========================================================================
# GitHub / GitLab release -> binary .deb package
# ===========================================================================

@dataclass
class ReleaseInfo:
    host: str
    slug: str
    project_path: str
    web_url: str
    api_url: str
    tag: str
    name: str
    notes: str
    assets: list = field(default_factory=list)


def detect_repo(url: str) -> dict:
    raw = (url or "").strip()
    if not raw:
        raise YogurtError(tr("Empty repository URL.", "URL do repositório vazio."))
    host = ""
    path = ""
    if raw.startswith("gh:"):
        host, path = "github", raw[3:]
    elif raw.startswith("github:"):
        host, path = "github", raw[7:]
    elif raw.startswith("gl:"):
        host, path = "gitlab", raw[3:]
    elif raw.startswith("gitlab:"):
        host, path = "gitlab", raw[7:]
    elif "github.com" in raw or "gitlab.com" in raw:
        if "://" not in raw:
            raw = "https://" + raw
        parsed = urllib.parse.urlparse(raw)
        host = "github" if "github.com" in parsed.netloc.lower() else "gitlab"
        path = parsed.path
    else:
        # owner/repo defaults to GitHub
        if re.match(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/?$", raw):
            host, path = "github", raw
        else:
            raise YogurtError(tr("Unsupported repository URL: ", "URL de repositório não suportado: ") + url)
    parts = [p for p in path.strip("/").split("/") if p]
    if host == "github":
        if len(parts) < 2:
            raise YogurtError(tr("GitHub URL needs owner/repo: ", "URL do GitHub precisa de owner/repo: ") + url)
        owner = parts[0]
        repo = parts[1]
        if repo.endswith(".git"):
            repo = repo[:-4]
        project_path = f"{owner}/{repo}"
        slug = repo.lower()
        web_url = f"https://github.com/{owner}/{repo}"
        api_url = f"https://api.github.com/repos/{owner}/{repo}"
    else:
        if len(parts) < 2:
            raise YogurtError(tr("GitLab URL needs group/project: ", "URL do GitLab precisa de grupo/projeto: ") + url)
        if parts[-1].endswith(".git"):
            parts[-1] = parts[-1][:-4]
        project_path = "/".join(parts)
        slug = parts[-1].lower()
        web_url = "https://gitlab.com/" + project_path
        api_url = "https://gitlab.com/api/v4/projects/" + urllib.parse.quote(project_path, safe="")
    return {
        "host": host,
        "slug": slug,
        "project_path": project_path,
        "web_url": web_url,
        "api_url": api_url,
    }


def _http_json(url: str, headers: dict, timeout: int = 30):
    url = _safe_url(url)
    req = urllib.request.Request(url, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        raise YogurtError(f"HTTP {exc.code} from {url}") from exc
    except (urllib.error.URLError, TimeoutError, OSError, ValueError) as exc:
        raise YogurtError(tr("Network error: ", "Erro de rede: ") + str(exc)) from exc


def fetch_release(url: str, tag: Optional[str] = None, timeout: int = 30) -> ReleaseInfo:
    info = detect_repo(url)
    headers = {
        "User-Agent": f"{APP_NAME}/{APP_VERSION} (Slover GNU/Linux)",
        "Accept": "application/json",
    }
    if info["host"] == "github":
        token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
        if token:
            headers["Authorization"] = "Bearer " + token
        api = info["api_url"] + ("/releases/tags/" + urllib.parse.quote(tag) if tag else "/releases/latest")
        data = _http_json(api, headers, timeout=timeout)
        assets = []
        for a in data.get("assets") or []:
            assets.append({
                "name": a.get("name", ""),
                "url": a.get("browser_download_url") or a.get("url", ""),
                "size": a.get("size", 0),
            })
        rel = ReleaseInfo(
            host="github",
            slug=info["slug"],
            project_path=info["project_path"],
            web_url=data.get("html_url") or info["web_url"],
            api_url=info["api_url"],
            tag=str(data.get("tag_name") or data.get("name") or "0.0.0"),
            name=str(data.get("name") or info["slug"]),
            notes=str(data.get("body") or ""),
            assets=assets,
        )
    else:
        token = os.environ.get("GITLAB_TOKEN") or os.environ.get("GL_TOKEN")
        if token:
            headers["PRIVATE-TOKEN"] = token
        api = info["api_url"] + "/releases/" + (urllib.parse.quote(tag, safe="") if tag else "permalink/latest")
        data = _http_json(api, headers, timeout=timeout)
        assets = []
        for link in (data.get("assets") or {}).get("links") or []:
            url = link.get("direct_asset_url") or link.get("url", "")
            if url.startswith("/"):
                url = "https://gitlab.com" + url
            assets.append({
                "name": link.get("name") or os.path.basename(url),
                "url": url,
                "size": 0,
            })
        for src in (data.get("assets") or {}).get("sources") or []:
            assets.append({
                "name": "source-" + str(src.get("format", "tar.gz")),
                "url": src.get("url", ""),
                "size": 0,
                "source": True,
            })
        rel = ReleaseInfo(
            host="gitlab",
            slug=info["slug"],
            project_path=info["project_path"],
            web_url=info["web_url"] + "/-/releases/" + urllib.parse.quote(str(data.get("tag_name") or ""), safe=""),
            api_url=info["api_url"],
            tag=str(data.get("tag_name") or data.get("name") or "0.0.0"),
            name=str(data.get("name") or info["slug"]),
            notes=str(data.get("description") or ""),
            assets=assets,
        )
    return rel


def current_deb_arch() -> str:
    machine = platform.machine().lower()
    mapping = {
        "x86_64": "amd64", "amd64": "amd64",
        "aarch64": "arm64", "arm64": "arm64",
        "armv7l": "armhf", "armv6l": "armhf",
        "i386": "i386", "i686": "i386",
    }
    return mapping.get(machine, machine or "amd64")


_ARCH_TOKENS = {
    "amd64": ("x86_64", "x86-64", "amd64", "x64"),
    "arm64": ("aarch64", "arm64"),
    "armhf": ("armv6", "armv7", "armhf", "armv7l"),
    "i386": ("386", "i386", "i686", "x86"),
}
_OTHER_ARCHES = ("arm64", "aarch64", "armhf", "armv7", "armv6", "i386", "i686", "x86_64", "x64", "amd64", "x86-64", "ppc64", "riscv64", "s390x", "loong64", "wasm")
_BAD_WORDS = ("windows", "win32", "win64", "darwin", "macos", "osx", "mac-", "mac_", "android", "ios", "freebsd", "openbsd", "netbsd", "source", "src", "sha256", "sha512", "checksum", "signature", ".sig", ".asc", "sbom", "symbols", "debug", "headers", "sdk", "docs", "documentation", "installer", "setup.exe", ".msi", ".dmg", ".pkg", ".exe", ".apk", ".ipa", ".jar", ".sh", "install.sh", "uninstall.sh")
_ARCHIVE_EXTS = (".tar.gz", ".tgz", ".tar.xz", ".txz", ".tar.zst", ".tar.bz2", ".tbz2", ".zip")
_BINARY_EXTS = (".appimage", ".bin", ".run", "")


def _asset_arch_ok(name: str, arch: str) -> bool:
    low = name.lower()
    wanted = _ARCH_TOKENS.get(arch, (arch,))
    for other_arch, tokens in _ARCH_TOKENS.items():
        if other_arch == arch:
            continue
        for token in tokens:
            if token == "x86":
                if re.search(r"(^|[^a-z0-9])x86([^_a-z0-9]|$)", low):
                    return False
                continue
            if token == "386":
                if re.search(r"(^|[^0-9])386([^0-9]|$)", low):
                    return False
                continue
            if token in low:
                return False
    for token in wanted:
        if token == "386":
            if re.search(r"(^|[^0-9])386([^0-9]|$)", low):
                return True
            continue
        if token in low:
            return True
    return True


def asset_is_compatible(name: str, arch: Optional[str] = None) -> bool:
    low = (name or "").lower()
    if not low or any(word in low for word in _BAD_WORDS):
        return False
    if low.endswith((".sha256", ".sha512", ".md5", ".asc", ".sig", ".txt", ".json", ".rpm", ".snap")):
        return False
    if not _asset_arch_ok(low, arch or current_deb_arch()):
        return False
    if low.endswith(".deb"):
        return True
    if low.endswith(".appimage"):
        return True
    if low.endswith(_ARCHIVE_EXTS):
        return True
    if low.endswith((".bin", ".run")):
        return True
    if low.endswith((".exe", ".msi", ".dmg", ".pkg", ".rpm", ".snap", ".apk", ".ipa", ".jar")):
        return False
    if re.search(r"\.(txt|md|json|yml|yaml|xml|html?|pdf|docx?|xlsx?|pptx?|csv|log|ini|conf|cfg|toml|map|pdb|dll|so|dylib)$", low):
        return False
    # Extensionless release binaries often have version dots in the name
    # (for example demo-2.3.4-linux-amd64): accept them.
    return True


def select_asset(assets: list, arch: Optional[str] = None, asset_name: Optional[str] = None) -> dict:
    arch = arch or current_deb_arch()
    if asset_name:
        for a in assets:
            if a.get("name") == asset_name:
                return a
        for a in assets:
            if asset_name.lower() in (a.get("name") or "").lower():
                return a
        raise YogurtError(tr("Release asset not found: ", "Arquivo da release não encontrado: ") + asset_name)
    candidates = [a for a in assets if asset_is_compatible(a.get("name", ""), arch)]
    if not candidates:
        names = ", ".join(a.get("name", "?") for a in assets) or tr("none", "nenhum")
        raise YogurtError(tr("No compatible Linux binary asset found. Assets: ",
                             "Nenhum binário Linux compatível encontrado. Arquivos: ") + names)

    def score(a):
        n = (a.get("name") or "").lower()
        s = 0
        if n.endswith(".deb"):
            s += 12
        elif n.endswith(".appimage"):
            s += 10
        elif n.endswith(_ARCHIVE_EXTS):
            s += 6
        else:
            s += 5
        if any(tok in n for tok in _ARCH_TOKENS.get(arch, (arch,))):
            s += 5
        if "linux" in n:
            s += 4
        if "gnu" in n:
            s += 2
        if n.endswith((".tar.gz", ".tgz")):
            s += 1
        return s

    candidates.sort(key=score, reverse=True)
    return candidates[0]


def sanitize_pkg_name(name: str) -> str:
    s = (name or "").strip().lower()
    s = re.sub(r"\.(git|tar\.gz|tgz|tar\.xz|zip|deb)$", "", s)
    s = re.sub(r"[^a-z0-9+.-]+", "-", s)
    s = re.sub(r"-+", "-", s).strip("-.")
    if not s:
        s = "yogurt-package"
    if not s[0].isalnum():
        s = "pkg-" + s
    if len(s) < 2:
        s += "-app"
    return s[:48]


def sanitize_version(tag: str) -> str:
    v = (tag or "").strip()
    v = re.sub(r"^[vV](?=\d)", "", v)
    v = v.replace("_", ".").replace(" ", ".").replace(":", ".").replace("/", ".")
    v = re.sub(r"[^A-Za-z0-9.+~-]", ".", v)
    v = re.sub(r"\.+", ".", v).strip(".-")
    if not v:
        v = "0.0.0"
    if not v[0].isdigit():
        v = "0." + v
    return v[:60]


def _download(url: str, dest: Path, headers: Optional[dict] = None, timeout: int = 120,
              log: Optional[Callable[[str], None]] = None) -> Path:
    url = _safe_url(url)
    headers = headers or {}
    headers.setdefault("User-Agent", f"{APP_NAME}/{APP_VERSION} (Slover GNU/Linux)")
    req = urllib.request.Request(url, headers=headers)
    dest.parent.mkdir(parents=True, exist_ok=True)
    limit = _max_download_bytes()
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp, open(dest, "wb") as fh:
            total = int(resp.headers.get("Content-Length") or 0)
            if total > limit:
                raise YogurtError(tr("Download is too large (limit: ", "Download muito grande (limite: ") +
                                  f"{limit // (1024 * 1024)} MiB): {url}")
            done = 0
            last = 0
            while True:
                chunk = resp.read(1024 * 256)
                if not chunk:
                    break
                done += len(chunk)
                if done > limit:
                    raise YogurtError(tr("Download is too large (limit: ", "Download muito grande (limite: ") +
                                      f"{limit // (1024 * 1024)} MiB): {url}")
                fh.write(chunk)
                if log and time.time() - last > 2:
                    last = time.time()
                    if total:
                        log(f"  {done // 1024} / {total // 1024} KiB")
                    else:
                        log(f"  {done // 1024} KiB")
    except urllib.error.HTTPError as exc:
        raise YogurtError(f"HTTP {exc.code} downloading {url}") from exc
    except YogurtError:
        try:
            dest.unlink()
        except OSError:
            pass
        raise
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        try:
            dest.unlink()
        except OSError:
            pass
        raise YogurtError(tr("Download failed: ", "Falha no download: ") + str(exc)) from exc
    return dest


def _maybe_checksum(assets: list, selected: dict, headers: dict, tmp: Path,
                    log: Optional[Callable[[str], None]] = None) -> Optional[str]:
    for a in assets:
        name = (a.get("name") or "").lower()
        if name in ("sha256sums", "sha256sums.txt", "checksums.txt", "checksums.sha256") or name.endswith((".sha256", ".sha256sum")):
            try:
                path = _download(a.get("url", ""), tmp / ("checksum-" + os.path.basename(name)),
                                 headers=headers, timeout=30)
                text = path.read_text(encoding="utf-8", errors="ignore")
            except Exception:
                continue
            wanted = selected.get("name", "")
            for line in text.splitlines():
                m = re.search(r"([a-fA-F0-9]{64})", line)
                if not m:
                    continue
                if wanted and wanted not in line and os.path.basename(wanted) not in line:
                    continue
                if not wanted or wanted in line or os.path.basename(wanted) in line:
                    return m.group(1).lower()
            if name.endswith(".sha256") and len(re.findall(r"[a-fA-F0-9]{64}", text)) == 1:
                return re.findall(r"[a-fA-F0-9]{64}", text)[0].lower()
    return None


def _sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def _safe_extract(archive: Path, dest: Path) -> None:
    dest.mkdir(parents=True, exist_ok=True)
    low = archive.name.lower()
    if low.endswith(".zip"):
        with zipfile.ZipFile(archive) as zf:
            for info in zf.infolist():
                out = (dest / info.filename).resolve()
                if not str(out).startswith(str(dest.resolve()) + os.sep) and out != dest.resolve():
                    raise YogurtError("Unsafe path in archive: " + info.filename)
                zf.extract(info, dest)
                mode = (info.external_attr >> 16) & 0o777
                if mode and out.is_file():
                    os.chmod(out, mode | 0o600)
        return
    base = dest.resolve()
    with tarfile.open(archive) as tf:
        for member in tf.getmembers():
            out = (dest / member.name).resolve()
            if not str(out).startswith(str(base) + os.sep) and out != base:
                raise YogurtError("Unsafe path in archive: " + member.name)
            if member.issym() or member.islnk():
                # Avoid links that escape the extraction directory.
                link_base = out.parent if member.issym() else base
                target = (link_base / member.linkname).resolve()
                if not str(target).startswith(str(base) + os.sep) and target != base:
                    continue
            if member.isdev() or member.isfifo():
                continue
            try:
                tf.extract(member, dest, set_attrs=True, filter="data")
            except TypeError:
                tf.extract(member, dest, set_attrs=True)
            if member.isfile():
                try:
                    os.chmod(out, (member.mode & 0o777) | 0o600)
                except OSError:
                    pass


def _looks_like_binary(path: Path) -> bool:
    try:
        with open(path, "rb") as fh:
            head = fh.read(4)
            fh.seek(0)
            data = fh.read(512)
    except OSError:
        return False
    if head == b"\x7fELF":
        return True
    if head[:2] == b"#!":
        first = data.splitlines()[0].decode("utf-8", "ignore").lower()
        if any(bad in first for bad in ("bash", "sh", "python", "perl", "ruby")) and b"appimage" not in first:
            return False
        return True
    if path.name.lower().endswith(".appimage"):
        return True
    return False


def _binary_name_from_asset(asset_name: str, fallback: str) -> str:
    base = os.path.basename(asset_name)
    base = re.sub(r"\.(appimage|bin|run|tar\.gz|tgz|tar\.xz|txz|tar\.zst|tar\.bz2|zip)$", "", base, flags=re.I)
    base = re.sub(r"[-_.](x86_64|amd64|x64|aarch64|arm64|armhf|armv7|linux|gnu|musl|unknown)+.*$", "", base, flags=re.I)
    base = re.sub(r"[^A-Za-z0-9._+-]+", "-", base).strip("-._")
    return base or fallback


def _installed_size_kb(root: Path) -> int:
    total = 0
    for dirpath, _dirs, files in os.walk(root):
        for name in files:
            try:
                total += os.path.getsize(os.path.join(dirpath, name))
            except OSError:
                pass
    return max(1, total // 1024)


def _clean_summary(notes: str, fallback: str) -> str:
    for line in (notes or "").splitlines():
        line = re.sub(r"^[#>*\-\s]+", "", line).strip()
        if line and not line.startswith(("```", "http://", "https://")):
            line = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", line)
            line = line.replace("`", "")
            return line[:120]
    return fallback[:120]


def _write_control(stage: Path, pkg: str, version: str, arch: str, summary: str,
                   upstream_url: str, rel_host: str, rel_tag: str, asset_name: str) -> None:
    size = _installed_size_kb(stage)
    desc = re.sub(r"[\x00-\x1f\x7f]+", " ", summary or "").strip()[:120] or "Package built by Yogurt"
    lines = [
        f"Package: {pkg}",
        f"Version: {version}",
        f"Architecture: {arch}",
        "Maintainer: Slover GNU/Linux <slover@localhost>",
        f"Installed-Size: {size}",
        "Section: utils",
        "Priority: optional",
        f"Description: {desc}",
        f" Binary package built by Yogurt from {rel_host} release {rel_tag}.",
        f" Upstream: {upstream_url}",
        f" Asset: {asset_name}",
    ]
    (stage / "DEBIAN").mkdir(parents=True, exist_ok=True)
    (stage / "DEBIAN" / "control").write_text("\n".join(lines) + "\n", encoding="utf-8")
    doc = stage / "usr" / "share" / "doc" / pkg
    doc.mkdir(parents=True, exist_ok=True)
    (doc / "README.yogurt").write_text(
        f"Package generated by Yogurt {APP_VERSION}.\n"
        f"Source: {upstream_url}\nRelease: {rel_tag}\nAsset: {asset_name}\n",
        encoding="utf-8",
    )
    try:
        os.chmod(doc / "README.yogurt", 0o644)
    except OSError:
        pass


def _sh_dq(value: str) -> str:
    """Escape text for a double-quoted shell string."""
    return (str(value).replace("\\", "\\\\").replace('"', '\\"')
            .replace("$", "\\$").replace("`", "\\`"))


def _make_wrapper(wrapper_path: Path, target_path: str, lib_dirs: Optional[list] = None) -> None:
    wrapper_path.parent.mkdir(parents=True, exist_ok=True)
    lines = ["#!/bin/sh"]
    if lib_dirs:
        libs = ":".join(_sh_dq(d) for d in lib_dirs)
        lines.append('LD_LIBRARY_PATH="' + libs + '${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"')
        lines.append("export LD_LIBRARY_PATH")
    lines.append(f'exec "{_sh_dq(target_path)}" "$@"')
    wrapper_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    os.chmod(wrapper_path, 0o755)


def _find_executables(root: Path) -> list:
    found = []
    skip_names = {"install.sh", "uninstall.sh", "README", "LICENSE", "LICENSE.txt", "COPYING", "CHANGELOG", "appimagetool"}
    for dirpath, dirs, files in os.walk(root):
        dirs[:] = [d for d in dirs if d not in (".git", "__MACOSX")]
        for name in files:
            p = Path(dirpath) / name
            low = name.lower()
            if low in skip_names or low.endswith((".so", ".a", ".h", ".desktop", ".png", ".svg", ".jpg", ".txt", ".md", ".json", ".xml", ".1", ".man", ".mo", ".qm")):
                continue
            if "/.lib/" in str(p) or low.endswith(".pyc"):
                continue
            mode = p.stat().st_mode
            if _looks_like_binary(p) and (mode & stat.S_IXUSR or p.parent.name in ("bin", "sbin") or p.suffix.lower() == ".appimage"):
                found.append(p)
    return sorted(found, key=lambda p: (p.parent.name not in ("bin", "sbin"), len(str(p))))


def _flatten_single_dir(root: Path) -> Path:
    entries = [p for p in root.iterdir() if p.name not in ("__MACOSX",)]
    if len(entries) == 1 and entries[0].is_dir():
        return entries[0]
    return root


def build_deb_from_asset(asset_path: Path, asset_name: str, pkg: str, version: str, arch: str,
                         release: ReleaseInfo, summary: str, output_dir: Path,
                         log: Optional[Callable[[str], None]] = None) -> dict:
    """Turn a downloaded binary asset into a .deb package."""
    log = log or (lambda _m: None)
    output_dir = Path(output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)
    pkg = sanitize_pkg_name(pkg)
    version = sanitize_version(version)
    arch = arch or current_deb_arch()
    low_name = (asset_name or asset_path.name).lower()

    if low_name.endswith(".deb"):
        # Pass through an upstream .deb after validating it.
        dpkg_deb = have("dpkg-deb") or "dpkg-deb"
        out, rc = _run_quiet([dpkg_deb, "-f", str(asset_path), "Package", "Version", "Architecture"])
        if rc != 0:
            raise YogurtError(tr("Downloaded .deb is not valid: ", "O .deb baixado não é válido: ") + asset_name)
        fields = {}
        for line in out.splitlines():
            if ":" in line:
                k, v = line.split(":", 1)
                fields[k.strip()] = v.strip()
        dest = output_dir / os.path.basename(asset_name)
        shutil.copy2(asset_path, dest)
        return {
            "path": str(dest),
            "package": fields.get("Package", pkg),
            "version": fields.get("Version", version),
            "arch": fields.get("Architecture", arch),
            "asset": asset_name,
            "source": release.web_url,
            "upstream_deb": True,
        }

    with tempfile.TemporaryDirectory(prefix="yogurt-build-") as td:
        tmp = Path(td)
        stage = tmp / "stage"
        opt_pkg = stage / "opt" / pkg
        opt_pkg.mkdir(parents=True, exist_ok=True)
        wrappers = []
        is_archive = low_name.endswith(_ARCHIVE_EXTS)
        if is_archive:
            extract_dir = tmp / "extract"
            _safe_extract(asset_path, extract_dir)
            src_root = _flatten_single_dir(extract_dir)
            for item in src_root.iterdir():
                dest = opt_pkg / item.name
                if item.is_dir():
                    shutil.copytree(item, dest, symlinks=True, dirs_exist_ok=True)
                else:
                    shutil.copy2(item, dest)
            execs = _find_executables(opt_pkg)
            if not execs:
                raise YogurtError(tr("No Linux executable found in archive: ",
                                     "Nenhum executável Linux encontrado no arquivo: ") + asset_name)
            for exe in execs[:12]:
                rel = exe.relative_to(opt_pkg)
                bname = exe.name[:-8] if exe.name.lower().endswith(".appimage") else exe.name
                bname = re.sub(r"[^A-Za-z0-9._+-]+", "-", bname).strip("-._")
                if not bname:
                    continue
                target = f"/opt/{pkg}/{rel}"
                w = stage / "usr" / "local" / "bin" / bname
                libs = [f"/opt/{pkg}/{d}" for d in ("lib", "lib64") if (opt_pkg / d).is_dir()]
                _make_wrapper(w, target, lib_dirs=libs)
                wrappers.append(bname)
        else:
            # Single binary or AppImage.
            try:
                with open(asset_path, "rb") as fh:
                    head = fh.read(4)
            except OSError as exc:
                raise YogurtError(str(exc)) from exc
            is_elf = head == b"\x7fELF"
            is_script = head[:2] == b"#!"
            is_appimage = low_name.endswith(".appimage")
            if not (is_elf or is_script or is_appimage):
                raise YogurtError(tr("Asset is not a Linux ELF/AppImage binary: ",
                                     "O arquivo não é um binário Linux ELF/AppImage: ") + asset_name)
            filename = re.sub(r"[^A-Za-z0-9._+-]+", "_", os.path.basename(asset_path.name)).strip("._") or "app"
            dest = opt_pkg / filename
            shutil.copy2(asset_path, dest)
            os.chmod(dest, 0o755)
            bname = _binary_name_from_asset(asset_name, pkg)
            bname = re.sub(r"[^A-Za-z0-9._+-]+", "-", bname).strip("-._") or pkg
            w = stage / "usr" / "local" / "bin" / bname
            _make_wrapper(w, f"/opt/{pkg}/{filename}")
            wrappers.append(bname)

        if not wrappers:
            raise YogurtError(tr("No executable name found for package.",
                                 "Nenhum nome de executável encontrado para o pacote."))
        _write_control(stage, pkg, version, arch, summary, release.web_url, release.host,
                       release.tag, asset_name)
        shutil.rmtree(stage / "DEBIAN", ignore_errors=True)
        install_dir = stage / "install"
        install_dir.mkdir(parents=True, exist_ok=True)
        desc_lines = [f"{pkg}: {summary}"] + [f"{pkg}: built by yogurt from {release.host}:{release.project_path}"] + [f"{pkg}:"] * 9
        (install_dir / "slack-desc").write_text("\n".join(desc_lines[:11]) + "\n", encoding="utf-8")
        out_txz = output_dir / f"{pkg}-{version}-{arch}-1.txz"
        res = subprocess.run(["tar", "--owner=0", "--group=0", "--numeric-owner", "-C", str(stage), "-cJf", str(out_txz), "."],
                             capture_output=True, text=True, check=False)
        if res.returncode != 0:
            raise YogurtError(tr("tar failed: ", "tar falhou: ") + (res.stderr.strip() or res.stdout.strip()))
        log(tr("Built package: ", "Pacote gerado: ") + str(out_txz))
        return {
            "path": str(out_txz),
            "package": pkg,
            "version": version,
            "arch": arch,
            "asset": asset_name,
            "source": release.web_url,
            "binaries": wrappers,
            "upstream_deb": False,
        }


def build_from_repo(url: str, output_dir: Optional[str] = None, asset: Optional[str] = None,
                    tag: Optional[str] = None, arch: Optional[str] = None,
                    log: Optional[Callable[[str], None]] = None) -> dict:
    log = log or (lambda _m: None)
    info = detect_repo(url)
    log(tr("Repository: ", "Repositório: ") + f"{info['host']}:{info['project_path']}")
    release = fetch_release(url, tag=tag)
    log(tr("Release: ", "Versão: ") + f"{release.tag}" + (f" ({release.name})" if release.name else ""))
    if not release.assets:
        raise YogurtError(tr("The release has no downloadable assets.", "A release não tem arquivos para baixar."))
    arch = arch or current_deb_arch()
    chosen = select_asset(release.assets, arch=arch, asset_name=asset)
    log(tr("Asset: ", "Arquivo: ") + chosen.get("name", "?"))
    out_dir = Path(output_dir or (Path.home() / ".local" / "share" / "yogurt" / "packages"))
    headers = {"User-Agent": f"{APP_NAME}/{APP_VERSION} (Slover GNU/Linux)"}
    if info["host"] == "github":
        token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
        if token:
            headers["Authorization"] = "Bearer " + token
    else:
        token = os.environ.get("GITLAB_TOKEN") or os.environ.get("GL_TOKEN")
        if token:
            headers["PRIVATE-TOKEN"] = token
    with tempfile.TemporaryDirectory(prefix="yogurt-dl-") as td:
        tmp = Path(td)
        downloaded = tmp / os.path.basename(chosen.get("name", "asset"))
        log(tr("Downloading: ", "Baixando: ") + chosen.get("url", ""))
        _download(chosen.get("url", ""), downloaded, headers=headers, log=log)
        expected = _maybe_checksum(release.assets, chosen, headers, tmp, log=log)
        if expected:
            actual = _sha256(downloaded)
            if actual != expected:
                raise YogurtError(tr("SHA256 mismatch for ", "SHA256 incorreto para ") + chosen.get("name", ""))
            log(tr("SHA256 verified.", "SHA256 verificado."))
        summary = _clean_summary(release.notes, f"{release.slug} from {release.host}")
        pkg = sanitize_pkg_name(release.slug)
        result = build_deb_from_asset(downloaded, chosen.get("name", downloaded.name), pkg,
                                      release.tag, arch, release, summary, out_dir, log=log)
    result["host"] = info["host"]
    result["project"] = info["project_path"]
    result["tag"] = release.tag
    return result


__all__ = [
    "APP_NAME", "APP_VERSION", "SOURCES", "SOURCE_LABELS", "SOURCE_ICONS",
    "YogurtError", "Package", "BACKENDS", "available_backends", "backend_for",
    "parse_ref", "resolve_package", "search_packages", "info_package",
    "list_installed", "list_upgradable", "build_commands", "run_commands", "doctor_report",
    "detect_repo", "fetch_release", "select_asset", "asset_is_compatible",
    "current_deb_arch", "sanitize_pkg_name", "sanitize_version",
    "build_deb_from_asset", "build_from_repo", "tr", "root_prefix", "have",
    "validate_name", "validate_terms",
]
