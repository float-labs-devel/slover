#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Clover GNU/Linux - website builder (separate site repository).

Renders the Portuguese (index.html) and English (en/index.html) templates
into an output directory and copies the static assets. Used by
.github/workflows/pages.yml (clover-devel/site) and for local previews.

Usage:
  python3 build.py --out public --version 27.01.5~alfa --count 26
"""
import argparse
import shutil
import sys
from pathlib import Path

PLACEHOLDERS = ("{{CLOVER_VERSION}}", "{{REPO_PACKAGE_COUNT}}")
PAGES = (
    ("index.html", Path("index.html")),
    ("en/index.html", Path("en/index.html")),
)


def render(template_path: Path, out_path: Path, version: str, count: str) -> None:
    if not template_path.is_file():
        raise SystemExit(f"ERRO: {template_path} ausente")
    html = template_path.read_text(encoding="utf-8")
    missing = [token for token in PLACEHOLDERS if token not in html]
    if missing:
        raise SystemExit(
            f"ERRO: {template_path} sem placeholder: " + ", ".join(missing)
        )
    html = html.replace("{{CLOVER_VERSION}}", version)
    html = html.replace("{{REPO_PACKAGE_COUNT}}", count)
    if "{{" in html:
        raise SystemExit(f"ERRO: {template_path} ficou com placeholder nao substituido")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(html, encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser(description="Render the Clover website")
    ap.add_argument("--out", required=True, help="output directory (published as-is)")
    ap.add_argument("--version", required=True, help="Clover version, e.g. 27.01.5~alfa")
    ap.add_argument("--count", required=True, help="number of packages in the APT repository")
    args = ap.parse_args()

    here = Path(__file__).resolve().parent
    out = Path(args.out)
    assets = here / "assets"
    if not assets.is_dir():
        print("ERRO: site/assets ausente", file=sys.stderr)
        return 1

    count = str(args.count).strip()
    if not count.isdigit():
        print("ERRO: --count precisa ser um numero", file=sys.stderr)
        return 1
    version = args.version.strip()
    if not version or any(ch in version for ch in "<>\"'&"):
        print("ERRO: --version invalido", file=sys.stderr)
        return 1

    for rel, template in PAGES:
        render(here / template, out / rel, version, count)

    target_assets = out / "assets"
    if target_assets.exists():
        shutil.rmtree(target_assets)
    shutil.copytree(assets, target_assets)
    print(f"Site gerado em {out} (versao {version}, {count} pacotes, pt-BR e en)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
