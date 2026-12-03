from __future__ import annotations

import argparse
import sys
from pathlib import Path

from .emit import emit, report
from .load import DataError, load_dataset


def _build(args) -> int:
    root = Path(args.root)
    out = Path(args.out) if args.out else root / "Data"
    ds = load_dataset(root)
    files = emit(ds)
    sys.stdout.write(report(ds))
    if args.check:
        for name, text in files.items():
            p = out / name
            if not p.is_file() or p.read_bytes() != text.encode("utf-8"):
                print("Data/ is stale; run build", file=sys.stderr)
                return 1
        return 0
    out.mkdir(parents=True, exist_ok=True)
    for name, text in files.items():
        (out / name).write_text(text, encoding="utf-8", newline="\n")
    return 0


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(prog="needsense_data")
    sub = ap.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("build", help="generate Data/*.lua from statdata/")
    b.add_argument("--root", required=True, help="repo root (parent of statdata/)")
    b.add_argument("--out", help="output dir (default <root>/Data)")
    b.add_argument("--check", action="store_true", help="exit 1 if output is stale")
    b.set_defaults(func=_build)
    args = ap.parse_args(argv)
    try:
        return args.func(args)
    except DataError as e:
        print(f"error: {e}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
