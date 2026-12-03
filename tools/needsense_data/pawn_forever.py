"""Parser for the pinned copy of Pawn Forever's generated Weights.lua.

Deliberately independent of load.py (load.py imports this module): malformed input
raises ValueError, and the caller wraps it in its own error type.
"""
from __future__ import annotations

import re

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
}
WEAPON_DPS_KEYS = ("MeleeDps", "RangedDps")


def map_stats(upstream: dict[str, float], spell_ratings: bool, weapon_dps_from: str) -> dict[str, float]:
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
        elif key == weapon_dps_from:
            out["WEAPON_DPS"] = value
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
            out[m.group("k")] = float(m.group("v"))
        except ValueError:
            raise ValueError(f"{who}: {band} {m.group('k')} is not a number: {m.group('v')!r}") from None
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
