from pathlib import Path

import pytest

from needsense_data.pawn_forever import parse_version, parse_weights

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
