from __future__ import annotations

import argparse
import datetime
import json
import sys
from pathlib import Path

from .emit import emit, report
from .load import DataError, load_dataset
from .sources_check import check, fetch_url, fingerprint


def _build(args) -> int:
    root = Path(args.root)
    out = Path(args.out) if args.out else root / "Data"
    ds = load_dataset(root)
    files = emit(ds)
    sys.stdout.write(report(ds))
    if args.check:
        for name, text in files.items():
            p = out / name
            if not p.is_file() or p.read_text(encoding="utf-8", newline="\n") != text:
                print("Data/ is stale; run build", file=sys.stderr)
                return 1
        return 0
    out.mkdir(parents=True, exist_ok=True)
    for name, text in files.items():
        (out / name).write_text(text, encoding="utf-8", newline="\n")
    return 0


def _check_sources(args) -> int:
    root = Path(args.root)
    ds = load_dataset(root)
    urls = sorted({s.url for lst in ds.sources.values() for s in lst})
    path = root / "statdata" / "source-hashes.json"
    known: dict = {}
    if path.is_file():
        known = json.loads(path.read_text(encoding="utf-8", newline="\n"))
    seen: dict[str, str] = {}

    def fetch(url: str) -> str:
        text = fetch_url(url)  # looked up at call time so tests can patch it
        seen[url] = fingerprint(text)
        return text

    results = check(urls, known, fetch)
    for url, status in results:
        print(f"{status}\t{url}")
    if args.update:
        today = datetime.date.today().isoformat()
        new = {}
        for url, status in results:
            if status.startswith("ERROR"):
                if url in known:
                    new[url] = known[url]
            else:
                new[url] = {"sha256": seen[url], "checked_on": today}
        path.write_text(json.dumps(new, sort_keys=True, indent=2) + "\n", encoding="utf-8", newline="\n")
    return 0


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(prog="needsense_data")
    sub = ap.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("build", help="generate Data/*.lua from statdata/")
    b.add_argument("--root", required=True, help="repo root (parent of statdata/)")
    b.add_argument("--out", help="output dir (default <root>/Data)")
    b.add_argument("--check", action="store_true", help="exit 1 if output is stale")
    b.set_defaults(func=_build)
    c = sub.add_parser("check-sources", help="report which source pages changed")
    c.add_argument("--root", required=True, help="repo root (parent of statdata/)")
    c.add_argument("--update", action="store_true", help="rewrite statdata/source-hashes.json")
    c.set_defaults(func=_check_sources)
    args = ap.parse_args(argv)
    try:
        return args.func(args)
    except DataError as e:
        print(f"error: {e}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
