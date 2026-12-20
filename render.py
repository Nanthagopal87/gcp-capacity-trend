#!/usr/bin/env python3
"""Render sql/*.sql into out/*.sql by replacing ${NAME} placeholders with values from config.env.

Usage:  python render.py [config.env]
Standard library only. Fails if a value is missing, still a <placeholder>, or if any ${...} is left.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
PLACEHOLDER = re.compile(r"\$\{([A-Z0-9_]+)\}")


def read_config(path: Path) -> dict:
    values = {}
    for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if "=" not in line:
            sys.exit(f"{path.name}:{n}: expected KEY=VALUE")
        key, value = (s.strip() for s in line.split("=", 1))
        values[key] = value
    return values


def main() -> None:
    cfg_path = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "config.env"
    if not cfg_path.exists():
        sys.exit(f"{cfg_path} not found: copy config.example.env to config.env and fill it in")
    cfg = read_config(cfg_path)

    unfilled = [k for k, v in cfg.items() if not v or "<" in v]
    if unfilled:
        sys.exit("fill these in config.env first: " + ", ".join(unfilled))

    out = ROOT / "out"
    out.mkdir(exist_ok=True)
    problems = []
    for src in sorted((ROOT / "sql").glob("*.sql")):
        text = src.read_text(encoding="utf-8")
        missing = sorted({m for m in PLACEHOLDER.findall(text) if m not in cfg})
        if missing:
            problems.append(f"{src.name}: no value for {', '.join(missing)}")
            continue
        rendered = PLACEHOLDER.sub(lambda m: cfg[m.group(1)], text)
        (out / src.name).write_text(rendered, encoding="utf-8", newline="\n")
        print(f"rendered out/{src.name}")
    if problems:
        sys.exit("\n".join(problems))


if __name__ == "__main__":
    main()
