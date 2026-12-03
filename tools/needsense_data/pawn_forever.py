"""Parser for the pinned copy of Pawn Forever's generated Weights.lua.

Deliberately independent of load.py (load.py imports this module): malformed input
raises ValueError, and the caller wraps it in its own error type.
"""
from __future__ import annotations

import json
import math
import re
import urllib.error
import urllib.request

_SPEC = re.compile(r'^\s*\{\s*class\s*=\s*"(?P<cls>[A-Z]+)".*?\bspecID\s*=\s*(?P<spec>nil|\d+)\b')
_BAND = re.compile(r"^\s*(?P<band>leveling|max)\s*=\s*\{(?P<body>[^{}]*)\}\s*(?:\}\s*)?,?\s*$")
_PAIR = re.compile(r"\s*(?P<k>[A-Za-z_][A-Za-z0-9_]*)\s*=\s*(?P<v>[^,\s]+)\s*(?:,|$)")
_VERSION = re.compile(r"^##\s*Version:\s*(\S+)\s*$", re.MULTILINE)


_DIRECT = {
    "Strength": "STR", "Agility": "AGI", "Intellect": "INT", "Spirit": "SPI", "Stamina": "STA",
    "Ap": "AP", "Rap": "RAP", "HasteRating": "HASTE",
    "SpellDamage": "SPELL_DAMAGE", "Healing": "HEALING",
    "FireSpellDamage": "FIRE_SPELL_DAMAGE", "FrostSpellDamage": "FROST_SPELL_DAMAGE",
    "ArcaneSpellDamage": "ARCANE_SPELL_DAMAGE", "ShadowSpellDamage": "SHADOW_SPELL_DAMAGE",
    "NatureSpellDamage": "NATURE_SPELL_DAMAGE", "HolySpellDamage": "HOLY_SPELL_DAMAGE",
    "DefenseRating": "DEFENSE", "DodgeRating": "DODGE", "ParryRating": "PARRY",
    "BlockRating": "BLOCK", "BlockValue": "BLOCK_VALUE", "Mp5": "MP5", "Hp5": "HP5",
    # A melee weapon's DPS line is WEAPON_DPS; a ranged-slot item's (bow, gun, crossbow,
    # thrown, wand) is RANGED_DPS. The addon's tooltip reader makes the same split.
    "MeleeDps": "WEAPON_DPS", "RangedDps": "RANGED_DPS",
}


def map_stats(upstream: dict[str, float], spell_ratings: bool) -> dict[str, float]:
    """Translate one upstream band into NeedSense stat keys; stats we do not model are dropped."""
    out: dict[str, float] = {}
    for key, value in upstream.items():
        if key in _DIRECT:
            out[_DIRECT[key]] = value
        elif key == "HitRating":
            out["SPELL_HIT" if spell_ratings else "HIT"] = value
        elif key == "CritRating":
            out["SPELL_CRIT" if spell_ratings else "CRIT"] = value
        elif key == "Armor":
            out["ARMOR"] = value
            out["ARMOR_BONUS"] = value
    return out


def _parse_band(body: str, who: str, band: str) -> dict[str, float]:
    out: dict[str, float] = {}
    pos = 0
    body = body.strip()
    while pos < len(body):
        m = _PAIR.match(body, pos)
        if not m:
            raise ValueError(f"{who}: cannot read {band} entry near {body[pos:pos + 30]!r}")
        try:
            value = float(m.group("v"))
        except ValueError:
            raise ValueError(f"{who}: {band} {m.group('k')} is not a number: {m.group('v')!r}") from None
        if not math.isfinite(value):
            raise ValueError(f"{who}: {band} {m.group('k')} is not a finite number: {m.group('v')!r}")
        out[m.group("k")] = value
        pos = m.end()
    return out


def parse_weights(text: str) -> dict[tuple[str, int], dict[str, dict[str, float]]]:
    """Map (class, specID) to {"leveling": {...}, "max": {...}}; specID = nil entries are skipped."""
    lines = text.splitlines()
    result: dict[tuple[str, int], dict[str, dict[str, float]]] = {}
    i = 0
    while i < len(lines):
        head = _SPEC.match(lines[i])
        if not head:
            i += 1
            continue
        cls, spec = head.group("cls"), head.group("spec")
        who = f"line {i + 1} ({cls} specID {spec})"
        bands: dict[str, dict[str, float]] = {}
        j = i + 1
        for want in ("leveling", "max"):
            m = _BAND.match(lines[j]) if j < len(lines) else None
            if not m or m.group("band") != want:
                raise ValueError(f"{who}: expected a '{want}' band on line {j + 1}")
            bands[want] = _parse_band(m.group("body"), who, want)
            j += 1
        if spec != "nil":
            key = (cls, int(spec))
            if key in result:
                raise ValueError(f"{who}: duplicate spec")
            result[key] = bands
        i = j
    return result


def parse_version(toc_text: str) -> str:
    """The `## Version:` value of a TOC file."""
    m = _VERSION.search(toc_text)
    if not m:
        raise ValueError("no '## Version:' line")
    return m.group(1)


# ---- fetching and the pull guard ----

REPO = "turlockmike/pawn-forever"
UPSTREAM_DIR = "Pawn_Forever"
USER_AGENT = "needsense-data"
UNIT_STATS = ("CritRating", "HitRating", "HasteRating", "ExpertiseRating",
              "DodgeRating", "ParryRating", "BlockRating")


class FetchError(Exception):
    """A network or HTTP failure while reading upstream."""


def _get(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return resp.read()
    except urllib.error.HTTPError as e:
        raise FetchError(f"HTTP {e.code} for {url}") from None
    except (urllib.error.URLError, OSError, TimeoutError) as e:
        raise FetchError(f"cannot reach {url}: {e}") from None


def fetch_text(url: str) -> str:
    try:
        return _get(url).decode("utf-8")
    except UnicodeDecodeError:
        raise FetchError(f"{url} is not valid UTF-8") from None


def fetch_json(url: str):
    try:
        return json.loads(_get(url))
    except ValueError:
        raise FetchError(f"{url} did not return JSON") from None


def raw_url(sha: str, name: str) -> str:
    return f"https://raw.githubusercontent.com/{REPO}/{sha}/{UPSTREAM_DIR}/{name}"


def _commit_fields(entry) -> tuple[str, str, str]:
    try:
        sha = entry["sha"]
        date = entry["commit"]["committer"]["date"][:10]
        message = entry["commit"]["message"].splitlines()[0] if entry["commit"]["message"] else ""
    except (KeyError, TypeError, IndexError, AttributeError):
        raise FetchError("unexpected commit JSON from GitHub") from None
    if not isinstance(sha, str) or len(sha) != 40 or len(date) != 10:
        raise FetchError("unexpected commit JSON from GitHub")
    return sha, date, message


def latest_commit(fetch_json) -> tuple[str, str, str]:
    """(sha, YYYY-MM-DD, first message line) of the newest commit touching Weights.lua."""
    url = (f"https://api.github.com/repos/{REPO}/commits"
           f"?path={UPSTREAM_DIR}/Weights.lua&per_page=1")
    data = fetch_json(url)
    if not isinstance(data, list) or not data:
        raise FetchError("GitHub returned no commits for Weights.lua")
    return _commit_fields(data[0])


def commit_at(fetch_json, ref: str) -> tuple[str, str, str]:
    """Full sha, date and message line of the commit named by `ref` (any unambiguous sha prefix)."""
    return _commit_fields(fetch_json(f"https://api.github.com/repos/{REPO}/commits/{ref}"))


def _band_jumped(old_bands, new_bands, stat: str, band: str, factor: float) -> bool:
    weighed = jumped = 0
    for key, old in old_bands.items():
        if key not in new_bands:
            continue
        a = old.get(band, {}).get(stat, 0)
        b = new_bands[key].get(band, {}).get(stat, 0)
        if not a or not b:
            continue
        weighed += 1
        ratio = b / a
        if ratio >= factor or ratio <= 1 / factor:
            jumped += 1
    return bool(weighed) and jumped * 2 > weighed


def unit_jumps(old_bands, new_bands, factor: float = 5.0) -> list[str]:
    """Per-1% stats whose weight changed by `factor` or more in over half the specs weighing them,
    in either band (`max` or `leveling`, each judged on its own)."""
    return sorted(stat for stat in UNIT_STATS
                  if any(_band_jumped(old_bands, new_bands, stat, band, factor)
                         for band in ("max", "leveling")))
