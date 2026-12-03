from pathlib import Path

import pytest

from needsense_data.load import load_dataset
from needsense_data.pawn_forever import map_stats, parse_version, parse_weights

ROOT = Path(__file__).resolve().parents[2]

SNIPPET = """\
local _, PF = ...
PF.Weights = {
  { class = "WARRIOR", classID = 1, key = "arms", specID = 1, label = "Arms Forever",
    leveling = { Agility = 0.8, Armor = 0.04 },
    max = { Strength = 1.0, Armor = 0.02 } },
  { class = "PALADIN", classID = 2, key = "shockadin", specID = nil, label = "Shockadin Forever",
    leveling = { Agility = 0.5 },
    max = { Agility = 0.6 } },
}
"""


def test_parses_standard_specs_and_skips_builds():
    got = parse_weights(SNIPPET)
    assert list(got) == [("WARRIOR", 1)]
    assert got[("WARRIOR", 1)]["max"]["Strength"] == 1.0
    assert got[("WARRIOR", 1)]["leveling"] == {"Agility": 0.8, "Armor": 0.04}


def test_real_copy_has_our_28_specs():
    text = (ROOT / "statdata" / "pawn-forever" / "Weights.lua").read_text(encoding="utf-8")
    got = parse_weights(text)
    assert len(got) == 28
    assert ("DRUID", 4) in got
    assert all(set(v) == {"leveling", "max"} and v["max"] for v in got.values())


def test_parse_version():
    assert parse_version("## Version: 1.4.0\n") == "1.4.0"


def test_parse_version_missing_raises():
    with pytest.raises(ValueError):
        parse_version("## Title: x\n")


def test_spec_without_both_bands_raises():
    bad = SNIPPET.replace("    max = { Strength = 1.0, Armor = 0.02 } },\n", "")
    with pytest.raises(ValueError, match="WARRIOR"):
        parse_weights(bad)


def test_bad_number_raises():
    bad = SNIPPET.replace("Agility = 0.8", "Agility = abc")
    with pytest.raises(ValueError):
        parse_weights(bad)


def test_map_caster_ratings():
    got = map_stats({"HitRating": 11.8, "CritRating": 8.5, "MeleeDps": 1}, True, "MeleeDps")
    assert got == {"SPELL_HIT": 11.8, "SPELL_CRIT": 8.5, "WEAPON_DPS": 1}


def test_map_melee_ratings():
    got = map_stats({"HitRating": 9, "CritRating": 14}, False, "MeleeDps")
    assert got == {"HIT": 9, "CRIT": 14}


def test_map_drops_unmodelled_stats():
    got = map_stats({"ExpertiseRating": 5, "Health": 1, "FireResist": 2, "FeralAp": 0.4,
                     "Mana": 1, "AllResist": 0.1}, False, "MeleeDps")
    assert got == {}


def test_map_armor_and_hunter_ranged():
    got = map_stats({"Armor": 0.2, "RangedDps": 14, "MeleeDps": 0.05}, False, "RangedDps")
    assert got["ARMOR"] == got["ARMOR_BONUS"] == 0.2
    assert got["WEAPON_DPS"] == 14
    assert set(got) == {"ARMOR", "ARMOR_BONUS", "WEAPON_DPS"}


def test_map_direct_stats():
    direct = {
        "Strength": "STR", "Agility": "AGI", "Intellect": "INT", "Spirit": "SPI", "Stamina": "STA",
        "Ap": "AP", "Rap": "RAP", "HasteRating": "HASTE", "SpellDamage": "SPELL_DAMAGE",
        "Healing": "HEALING", "FireSpellDamage": "FIRE_SPELL_DAMAGE",
        "FrostSpellDamage": "FROST_SPELL_DAMAGE", "ArcaneSpellDamage": "ARCANE_SPELL_DAMAGE",
        "ShadowSpellDamage": "SHADOW_SPELL_DAMAGE", "NatureSpellDamage": "NATURE_SPELL_DAMAGE",
        "HolySpellDamage": "HOLY_SPELL_DAMAGE", "DefenseRating": "DEFENSE", "DodgeRating": "DODGE",
        "ParryRating": "PARRY", "BlockRating": "BLOCK", "BlockValue": "BLOCK_VALUE", "Mp5": "MP5",
        "Hp5": "HP5",
    }
    got = map_stats({k: 2.5 for k in direct}, False, "MeleeDps")
    assert got == {v: 2.5 for v in direct.values()}


def test_every_spec_maps_to_one_upstream_spec():
    ds = load_dataset(ROOT)
    keys = [(s.cls, s.upstream_spec_id) for s in ds.specs.values()]
    assert len(keys) == len(set(keys)) == 28
    assert set(keys) == set(ds.upstream.bands)


def test_real_spec_settings():
    ds = load_dataset(ROOT)
    spells = {sid for sid, s in ds.specs.items() if s.spell_ratings}
    assert spells == {
        "PALADIN_HOLY", "PRIEST_DISCIPLINE", "PRIEST_HOLY", "PRIEST_SHADOW", "SHAMAN_ELEMENTAL",
        "SHAMAN_RESTORATION", "MAGE_ARCANE", "MAGE_FIRE", "MAGE_FROST", "WARLOCK_AFFLICTION",
        "WARLOCK_DEMONOLOGY", "WARLOCK_DESTRUCTION", "DRUID_BALANCE", "DRUID_RESTORATION"}
    ranged = {sid for sid, s in ds.specs.items() if s.weapon_dps_from == "RangedDps"}
    assert ranged == {"HUNTER_BEAST_MASTERY", "HUNTER_MARKSMANSHIP"}
    druid = {sid: s.upstream_spec_id for sid, s in ds.specs.items() if s.cls == "DRUID"}
    assert druid == {"DRUID_BALANCE": 1, "DRUID_FERAL_DPS": 2, "DRUID_FERAL_TANK": 3,
                     "DRUID_RESTORATION": 4}
