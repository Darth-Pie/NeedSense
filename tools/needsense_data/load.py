from __future__ import annotations

import tomllib
from pathlib import Path

from .model import ClassInfo, Dataset, ItemSet, Spec, Stat, Upstream
from .pawn_forever import parse_weights

ARMOR_TYPES = ("CLOTH", "LEATHER", "MAIL", "PLATE")
ROLES = ("TANK", "HEALER", "DPS")
UPSTREAM_SOURCE = "statdata/pawn-forever/source.toml"
UPSTREAM_WEIGHTS = "statdata/pawn-forever/Weights.lua"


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


def _load_specs(root, stats, classes, bands):
    rel = "statdata/specs.toml"
    out = {}
    upstream_ids = {}  # (class, upstream spec id) -> spec id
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
        up_id = _req(rel, t, "upstream_spec_id", int, w)
        if (cls, up_id) not in bands:
            raise DataError(f"{rel}: {w}upstream spec {cls} {up_id} not in {UPSTREAM_WEIGHTS}")
        if (cls, up_id) in upstream_ids:
            raise DataError(f"{rel}: {w}upstream spec {cls} {up_id} used twice "
                            f"(also {upstream_ids[(cls, up_id)]})")
        upstream_ids[(cls, up_id)] = sid
        spell_ratings = _req(rel, t, "spell_ratings", bool, w)
        caps = t.get("caps", {})
        if not isinstance(caps, dict):
            raise DataError(f"{rel}: {w}caps must be a table")
        caps = dict(caps)
        for s, v in caps.items():
            _check_stat(rel, stats, s, w.rstrip(": "))
            if not _num(v):
                raise DataError(f"{rel}: {w}cap for '{s}' must be a number")
        out[sid] = Spec(sid, cls, _req(rel, t, "name", str, w), _req(rel, t, "short", str, w),
                        role, tree, al, conv, list(ids), up_id, spell_ratings, caps)
    return out


def _load_upstream(root):
    rel = UPSTREAM_SOURCE
    t = _read(root, rel)
    fields = [_req(rel, t, k, str) for k in ("repo", "sha", "version", "commit_date", "path")]
    path = root / UPSTREAM_WEIGHTS
    try:
        text = path.read_text(encoding="utf-8")
    except FileNotFoundError:
        raise DataError(f"{UPSTREAM_WEIGHTS}: file not found") from None
    try:
        bands = parse_weights(text)
    except ValueError as e:
        raise DataError(f"{UPSTREAM_WEIGHTS}: {e}") from None
    return Upstream(*fields, bands)


def _load_sets(root, classes):
    rel = "statdata/sets.toml"
    out = {}
    owner = {}  # item id -> set id
    for key, t in _read(root, rel).get("sets", {}).items():
        w = f"set {key}: "
        if not key.isascii() or not key.isdigit() or int(key) <= 0:
            raise DataError(f"{rel}: {w}the key must be the set's numeric id")
        name = _req(rel, t, "name", str, w)
        cls = _req(rel, t, "class", str, w)
        if cls not in classes:
            raise DataError(f"{rel}: {w}unknown class '{cls}'")
        items = _req(rel, t, "items", list, w)
        if not items or any(not isinstance(i, int) or isinstance(i, bool) or i <= 0 for i in items):
            raise DataError(f"{rel}: {w}items must be a non-empty list of positive ints")
        for i in items:
            if i in owner:
                raise DataError(f"{rel}: {w}item {i} used twice (also set {owner[i]})")
            owner[i] = int(key)
        out[int(key)] = ItemSet(int(key), name, cls, list(items))
    return out


def load_dataset(root: Path) -> Dataset:
    root = Path(root)
    stats = _load_stats(root)
    classes = _load_classes(root, stats)
    upstream = _load_upstream(root)
    specs = _load_specs(root, stats, classes, upstream.bands)
    return Dataset(stats, classes, specs, upstream, _load_sets(root, classes))
