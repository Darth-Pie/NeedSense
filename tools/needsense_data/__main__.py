from __future__ import annotations

import argparse
import shutil
import sys
import tempfile
from pathlib import Path

import tomllib

from . import pawn_forever
from .emit import emit, report
from .load import UPSTREAM_SOURCE, UPSTREAM_WEIGHTS, DataError, load_dataset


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


def _read_source(root: Path) -> dict:
    try:
        with open(root / UPSTREAM_SOURCE, "rb") as f:
            return tomllib.load(f)
    except (OSError, tomllib.TOMLDecodeError) as e:
        raise DataError(f"{UPSTREAM_SOURCE}: {e}") from None


def _set_source_fields(text: str, fields: dict[str, str]) -> str:
    """Replace the value of each named key, keeping every other line, comment and the key order."""
    out = []
    seen = set()
    for line in text.splitlines(keepends=True):
        key = line.split("=", 1)[0].strip() if "=" in line and not line.lstrip().startswith("#") else None
        if key in fields:
            ending = line[len(line.rstrip("\r\n")):]
            line = f'{key} = "{fields[key]}"{ending}'
            seen.add(key)
        out.append(line)
    missing = set(fields) - seen
    if missing:
        raise DataError(f"{UPSTREAM_SOURCE}: no {', '.join(sorted(missing))} line to update")
    return "".join(out)


def _fetch_error(e: Exception) -> int:
    print(f"error: {e}", file=sys.stderr)
    return 2


def _check(args) -> int:
    root = Path(args.root)
    old = _read_source(root)
    try:
        sha, date, message = pawn_forever.latest_commit(pawn_forever.fetch_json)
    except pawn_forever.FetchError as e:
        return _fetch_error(e)
    if sha == old["sha"]:
        print(f"UP TO DATE {sha}")
        return 0
    print(f"NEW {sha} {date} {message}")
    print(f"https://github.com/{pawn_forever.REPO}/compare/{old['sha']}...{sha}")
    return 3


def _pull(args) -> int:
    root = Path(args.root)
    old = _read_source(root)
    weights_path = root / UPSTREAM_WEIGHTS
    try:
        old_bands = pawn_forever.parse_weights(weights_path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        raise DataError(f"{UPSTREAM_WEIGHTS}: {e}") from None
    try:
        if args.sha:
            sha, date, _ = pawn_forever.commit_at(pawn_forever.fetch_json, args.sha)
        else:
            sha, date, _ = pawn_forever.latest_commit(pawn_forever.fetch_json)
        weights = pawn_forever.fetch_text(pawn_forever.raw_url(sha, "Weights.lua"))
        toc = pawn_forever.fetch_text(pawn_forever.raw_url(sha, "Pawn_Forever.toc"))
    except pawn_forever.FetchError as e:
        return _fetch_error(e)
    try:
        new_bands = pawn_forever.parse_weights(weights)
        version = pawn_forever.parse_version(toc)
    except ValueError as e:
        raise DataError(f"upstream {sha[:7]}: {e}") from None
    jumps = pawn_forever.unit_jumps(old_bands, new_bands)
    if jumps and not args.accept_units:
        print(f"refused: {', '.join(jumps)} changed by 5x or more in most specs "
              f"(a change of units?). Check upstream, then rerun with --accept-units.",
              file=sys.stderr)
        return 4
    source_path = root / UPSTREAM_SOURCE
    new_source = _set_source_fields(source_path.read_text(encoding="utf-8"),
                                    {"sha": sha, "version": version, "commit_date": date})
    with tempfile.TemporaryDirectory() as tmp:
        trial = Path(tmp)
        shutil.copytree(root / "statdata", trial / "statdata")
        (trial / UPSTREAM_WEIGHTS).write_bytes(weights.encode("utf-8"))
        (trial / UPSTREAM_SOURCE).write_text(new_source, encoding="utf-8", newline="")
        emit(load_dataset(trial))
    weights_path.write_bytes(weights.encode("utf-8"))
    source_path.write_text(new_source, encoding="utf-8", newline="")
    print(f"pulled {sha} {date} version {version} (was {old['sha']})")
    return _build(argparse.Namespace(root=args.root, out=None, check=False))


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(prog="needsense_data")
    sub = ap.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("build", help="generate Data/*.lua from statdata/")
    b.add_argument("--root", required=True, help="repo root (parent of statdata/)")
    b.add_argument("--out", help="output dir (default <root>/Data)")
    b.add_argument("--check", action="store_true", help="exit 1 if output is stale")
    b.set_defaults(func=_build)
    p = sub.add_parser("pull-pawn-forever", help="fetch Pawn Forever's Weights.lua, pin it, rebuild")
    p.add_argument("--root", required=True, help="repo root (parent of statdata/)")
    p.add_argument("--sha", help="commit to pin (default: latest touching Weights.lua)")
    p.add_argument("--accept-units", action="store_true",
                   help="allow a pull whose per-1%% stats changed by 5x or more")
    p.set_defaults(func=_pull)
    c = sub.add_parser("check-pawn-forever", help="report whether upstream has a newer Weights.lua")
    c.add_argument("--root", required=True, help="repo root (parent of statdata/)")
    c.set_defaults(func=_check)
    args = ap.parse_args(argv)
    try:
        return args.func(args)
    except DataError as e:
        print(f"error: {e}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
