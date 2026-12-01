from __future__ import annotations

import re
import tomllib
from pathlib import Path

from .model import ClassInfo, Dataset, Source, Spec, Stat

ARMOR_TYPES = ("CLOTH", "LEATHER", "MAIL", "PLATE")
ROLES = ("TANK", "HEALER", "DPS")
KINDS = ("rank", "weights")
# Every field a [[source]] entry may have; anything else is a typo (a `cap`
# for `caps` would silently drop the caps).
SOURCE_FIELDS = ("name", "url", "read_on", "kind", "order", "weights", "caps", "standin", "note")
_DATE = re.compile(r"^\d{4}-\d{2}-\d{2}$")


class DataError(Exception):
    """Invalid stat data; the message starts with the file's path relative to root."""


def _read(root: Path, rel: str) -> dict:
    path = root / rel
    try:
        with open(path, "rb") as f:
            return tomllib.load(f)
    except FileNotFoundError:
        raise DataError(f"{rel}: file not found") from None
    except tomllib.TOMLDecodeError as e:
        raise DataError(f"{rel}: invalid TOML: {e}") from None


def _num(v) -> bool:
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def _req(rel, table, key, typ, where=""):
    if key not in table:
        raise DataError(f"{rel}: {where}missing field '{key}'")
    v = table[key]
    ok = _num(v) if typ is float else isinstance(v, typ) and not (typ is int and isinstance(v, bool))
    if not ok:
        raise DataError(f"{rel}: {where}field '{key}' must be {typ.__name__}")
    return v


def _check_stat(rel, stats, key, where):
    if key not in stats:
        raise DataError(f"{rel}: {where}: unknown stat '{key}'")


def _conversions(rel, raw, stats, where):
    out = {}
    for src, targets in raw.items():
        _check_stat(rel, stats, src, where)
        if not isinstance(targets, dict):
            raise DataError(f"{rel}: {where}: conversions for '{src}' must be a table")
        out[src] = {}
        for dst, ratio in targets.items():
            _check_stat(rel, stats, dst, where)
            if not _num(ratio):
                raise DataError(f"{rel}: {where}: conversion {src}->{dst} must be a number")
            out[src][dst] = ratio
    return out


def _load_stats(root):
    rel = "statdata/stats.toml"
    out = {}
    for key, t in _read(root, rel).get("stats", {}).items():
        w = f"stat {key}: "
        budget = _req(rel, t, "budget", float, w)
        if budget <= 0:
            raise DataError(f"{rel}: {w}budget must be > 0")
        out[key] = Stat(key, _req(rel, t, "name", str, w), budget,
                        _req(rel, t, "budget_source", str, w), _req(rel, t, "estimate", bool, w))
    return out


def _load_classes(root, stats):
    rel = "statdata/classes.toml"
    out = {}
    for key, t in _read(root, rel).get("classes", {}).items():
        w = f"class {key}: "
        armor = _req(rel, t, "armor", dict, w)
        for typ, lvl in armor.items():
            if typ not in ARMOR_TYPES:
                raise DataError(f"{rel}: {w}unknown armor type '{typ}'")
            if not isinstance(lvl, int) or isinstance(lvl, bool):
                raise DataError(f"{rel}: {w}armor level for '{typ}' must be int")
        out[key] = ClassInfo(
            key, _req(rel, t, "name", str, w), dict(armor), list(_req(rel, t, "weapons", list, w)),
            _req(rel, t, "dual_wield", bool, w), _req(rel, t, "shield", bool, w),
            _conversions(rel, t.get("conversions", {}), stats, f"class {key}"),
            _req(rel, t, "conversions_source", str, w), _req(rel, t, "unverified", bool, w))
    return out


def _load_specs(root, stats, classes):
    rel = "statdata/specs.toml"
    out = {}
    aliases = {}  # (class, alias) -> spec id
    spec_ids = {}  # Forever specialization id -> [(spec id, class, role)]
    for sid, t in _read(root, rel).get("specs", {}).items():
        w = f"spec {sid}: "
        cls = _req(rel, t, "class", str, w)
        if cls not in classes:
            raise DataError(f"{rel}: {w}unknown class '{cls}'")
        role = _req(rel, t, "role", str, w)
        if role not in ROLES:
            raise DataError(f"{rel}: {w}role must be one of TANK, HEALER, DPS")
        tree = _req(rel, t, "tree", int, w)
        if tree not in (1, 2, 3):
            raise DataError(f"{rel}: {w}tree must be 1, 2 or 3")
        al = list(_req(rel, t, "aliases", list, w))
        for a in al:
            if (cls, a) in aliases:
                raise DataError(f"{rel}: {w}alias '{a}' used twice in class {cls} "
                                f"(also {aliases[(cls, a)]})")
            aliases[(cls, a)] = sid
        ids = t.get("spec_ids", [])
        if not isinstance(ids, list) or any(
                not isinstance(i, int) or isinstance(i, bool) or i <= 0 for i in ids):
            raise DataError(f"{rel}: {w}spec_ids must be a list of positive ints")
        if len(set(ids)) != len(ids):
            dup = next(i for i in ids if ids.count(i) > 1)
            raise DataError(f"{rel}: {w}spec id {dup} used twice in the same spec")
        for i in ids:
            for osid, ocls, orole in spec_ids.get(i, []):
                if ocls != cls:
                    raise DataError(f"{rel}: {w}spec id {i} used twice "
                                    f"(also {osid}, a {ocls} spec; an id belongs to one class)")
                if orole == role:
                    raise DataError(f"{rel}: {w}spec id {i} used twice in class {cls} "
                                    f"(also {osid}, same role {role})")
            spec_ids.setdefault(i, []).append((sid, cls, role))
        conv = t.get("conversions")
        if conv is not None:
            conv = _conversions(rel, conv, stats, f"spec {sid}")
        out[sid] = Spec(sid, cls, _req(rel, t, "name", str, w), _req(rel, t, "short", str, w),
                        role, tree, al, conv, list(ids))
    return out


def _load_sources(root, stats, specs):
    out = {}
    for sid in specs:
        rel = f"statdata/sources/{sid}.toml"
        if not (root / rel).exists():
            raise DataError(f"{rel}: no sources for spec {sid}")
        entries = _read(root, rel).get("source", [])
        if not entries:
            raise DataError(f"{rel}: no sources for spec {sid}")
        lst = []
        for i, t in enumerate(entries, 1):
            w = f"source #{i}: "
            for key in t:
                if key not in SOURCE_FIELDS:
                    raise DataError(f"{rel}: {w}unknown field '{key}'")
            read_on = _req(rel, t, "read_on", str, w)
            if not _DATE.match(read_on):
                raise DataError(f"{rel}: {w}read_on must be YYYY-MM-DD")
            kind = _req(rel, t, "kind", str, w)
            if kind not in KINDS:
                raise DataError(f"{rel}: {w}kind must be 'rank' or 'weights'")
            order, weights = [], {}
            if kind == "rank":
                order = [list(tier) for tier in _req(rel, t, "order", list, w)]
                if not order or any(not tier for tier in order):
                    raise DataError(f"{rel}: {w}order must not be empty")
                seen = set()
                for tier in order:
                    for s in tier:
                        _check_stat(rel, stats, s, w.rstrip(": "))
                        if s in seen:
                            raise DataError(f"{rel}: {w}stat '{s}' listed twice in order")
                        seen.add(s)
            else:
                weights = dict(_req(rel, t, "weights", dict, w))
                if not weights:
                    raise DataError(f"{rel}: {w}weights must not be empty")
                for s, v in weights.items():
                    _check_stat(rel, stats, s, w.rstrip(": "))
                    if not _num(v):
                        raise DataError(f"{rel}: {w}weight for '{s}' must be a number")
            caps = dict(t.get("caps", {}))
            for s, v in caps.items():
                _check_stat(rel, stats, s, w.rstrip(": "))
                if not _num(v):
                    raise DataError(f"{rel}: {w}cap for '{s}' must be a number")
            lst.append(Source(_req(rel, t, "name", str, w), _req(rel, t, "url", str, w), read_on,
                              kind, order, weights, caps, bool(t.get("standin", False)),
                              str(t.get("note", ""))))
        out[sid] = lst
    return out


def load_dataset(root: Path) -> Dataset:
    root = Path(root)
    stats = _load_stats(root)
    classes = _load_classes(root, stats)
    specs = _load_specs(root, stats, classes)
    sources = _load_sources(root, stats, specs)
    return Dataset(stats, classes, specs, sources)
