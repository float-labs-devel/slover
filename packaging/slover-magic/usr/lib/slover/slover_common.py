#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Slover GNU/Linux - slover_common (shared helpers).

Common helpers used by the Slover Python tools: standardised logging to
/var/log/slover/, active init detection (SysVinit vs runit), privilege
checks (root/pkexec), argument helpers (--dry-run/--text) and basic
hardware detection.
"""
import logging
import os
import subprocess
import sys
from pathlib import Path

LOG_DIR = Path("/var/log/slover")
SUPPORTED_INITS = ("sysvinit", "runit")


def ensure_log_dir():
    try:
        LOG_DIR.mkdir(parents=True, exist_ok=True)
    except OSError:
        pass
    return LOG_DIR


def get_logger(name, filename=None):
    ensure_log_dir()
    logger = logging.getLogger(name)
    if logger.handlers:
        return logger
    logger.setLevel(logging.INFO)
    target = LOG_DIR / (filename or (name + ".log"))
    try:
        handler = logging.FileHandler(target, encoding="utf-8")
        handler.setFormatter(logging.Formatter(
            "%(asctime)s [%(levelname)s] %(name)s: %(message)s"))
        logger.addHandler(handler)
    except OSError:
        logger.addHandler(logging.NullHandler())
    return logger


def current_init():
    try:
        return Path("/proc/1/comm").read_text(encoding="utf-8").strip()
    except OSError:
        return "unknown"


def is_runit():
    comm = current_init()
    if comm in ("runit", "runit-init"):
        return True
    if Path("/run/runit").exists():
        return True
    return False


def active_init():
    return "runit" if is_runit() else "sysvinit"


def is_root():
    return os.geteuid() == 0


def has_pkexec():
    return Path("/usr/bin/pkexec").is_file() or Path("/bin/pkexec").is_file()


def escalate_prefix():
    if is_root():
        return []
    if has_pkexec():
        return ["pkexec"]
    if Path("/usr/bin/sudo").is_file():
        return ["sudo"]
    return []


def has_flag(args, *flags):
    return any(a in flags for a in (args or []))


def dry_run(args):
    return has_flag(args, "--dry-run", "-n")


def text_mode(args):
    return has_flag(args, "--text", "-t")


def run(cmd, **kwargs):
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, **kwargs)
        return res.returncode, (res.stdout or ""), (res.stderr or "")
    except Exception as exc:
        return 1, "", str(exc)


def basic_cpu():
    text = ""
    try:
        text = Path("/proc/cpuinfo").read_text(encoding="utf-8", errors="replace")
    except OSError:
        pass
    if "GenuineIntel" in text:
        return "intel"
    if "AuthenticAMD" in text:
        return "amd"
    return "unknown"


def pci_vendors():
    vendors = set()
    base = Path("/sys/bus/pci/devices")
    if not base.is_dir():
        return vendors
    for dev in base.iterdir():
        try:
            vid = (dev / "vendor").read_text(encoding="utf-8").strip().lower()
            vendors.add(vid)
        except OSError:
            pass
    return vendors


def detect_basic_hardware():
    return {
        "cpu": basic_cpu(),
        "pci_vendors": sorted(pci_vendors()),
        "init": active_init(),
    }


if __name__ == "__main__":
    import json
    print(json.dumps(detect_basic_hardware(), indent=2))