from pathlib import Path

import pytest

from needsense_data.load import load_dataset
from needsense_data.weights import SCALE_EXEMPT, band_scores, build_spec

REPO = Path(__file__).resolve().parents[2]


@pytest.fixture(scope="module")
def ds():
    return load_dataset(REPO)


def test_scale_exempt_is_fixed():
    assert SCALE_EXEMPT == frozenset({"WEAPON_DPS", "RANGED_DPS", "ARMOR", "ARMOR_BONUS"})


def test_ranged_dps_does_not_set_the_scale():
    s = band_scores({"AGI": 1.0, "RANGED_DPS": 14.0, "WEAPON_DPS": 0.05},
                    {"AGI": 1.0, "RANGED_DPS": 1.0, "WEAPON_DPS": 1.0})
    assert s == {"AGI": 1.0, "RANGED_DPS": 14.0, "WEAPON_DPS": 0.05}


def test_band_scores_divides_by_budget_and_by_largest_non_exempt():
    s = band_scores({"AGI": 2.0, "CRIT": 14.0, "WEAPON_DPS": 30.0},
                    {"AGI": 1.0, "CRIT": 14.0, "WEAPON_DPS": 1.0})
    # raw: AGI 2, CRIT 1, WEAPON_DPS 30; the largest non-exempt is 2.
    assert s == {"AGI": 1.0, "CRIT": 0.5, "WEAPON_DPS": 15.0}


def test_band_scores_with_nothing_to_scale_by_is_all_zero():
    assert band_scores({"WEAPON_DPS": 3.0}, {"WEAPON_DPS": 1.0}) == {"WEAPON_DPS": 0.0}


def test_weapon_dps_and_armor_do_not_set_the_scale(ds):
    r = build_spec(ds, "ROGUE_ASSASSINATION")
    assert r.scores["AGI"] == pytest.approx(1.0)
    assert r.scores["WEAPON_DPS"] > 1
    p = build_spec(ds, "PALADIN_PROTECTION")
    assert p.scores["STA"] == pytest.approx(1.0)


def test_weights_keep_upstream_proportions(ds):
    r = build_spec(ds, "ROGUE_COMBAT")
    assert r.weights["HIT"] / r.weights["AGI"] == pytest.approx(12.3469 / 1, abs=1e-6)


def test_school_floor_still_applies(ds):
    r = build_spec(ds, "MAGE_FROST")
    assert r.weights["FROST_SPELL_DAMAGE"] >= r.weights["SPELL_DAMAGE"]


def test_leveling_band_differs(ds):
    r = build_spec(ds, "WARRIOR_ARMS")
    assert r.leveling_weights["STA"] > r.weights["STA"]
    assert set(r.leveling_scores) == set(r.leveling_weights)


def test_caps_come_from_specs_toml(ds):
    assert build_spec(ds, "WARRIOR_ARMS").caps == {"HIT": 8}


PLAIN_OF = {"SPELL_HIT": "HIT", "SPELL_CRIT": "CRIT"}


def test_spell_specs_weigh_the_plain_hit_and_crit_lines(ds):
    # Forever words hit and crit the same on caster gear as on melee gear (no item in the
    # database says "with spells"), so a spell_ratings spec weighs the plain line at its
    # spell value, in both bands, as weight and as score.
    seen = 0
    for spec_id, spec in ds.specs.items():
        if not spec.spell_ratings:
            continue
        seen += 1
        r = build_spec(ds, spec_id)
        for table in (r.weights, r.scores, r.leveling_weights, r.leveling_scores):
            for spell, plain in PLAIN_OF.items():
                assert table.get(plain) == table.get(spell), f"{spec_id} {plain}"
    assert seen == 14
    frost = build_spec(ds, "MAGE_FROST")
    assert frost.weights["CRIT"] > 0 and frost.weights["HIT"] > 0
    assert frost.leveling_weights["CRIT"] > 0 and frost.leveling_weights["HIT"] > 0


def test_melee_specs_get_no_spell_keys(ds):
    r = build_spec(ds, "ROGUE_COMBAT")
    assert "SPELL_HIT" not in r.weights and "SPELL_CRIT" not in r.weights


def test_plain_crit_of_a_spell_spec_does_not_raise_the_agility_floor(ds):
    # Agility converts into melee crit (classes.toml: druid AGI -> CRIT 0.05), which a caster
    # does not use. The floor must run before the plain line is given its spell value.
    r = build_spec(ds, "DRUID_BALANCE")
    assert r.weights["CRIT"] > 0
    assert r.weights["AGI"] < 0.05 * r.weights["CRIT"]


def test_spell_hit_cap_also_caps_the_plain_line(ds):
    assert build_spec(ds, "DRUID_BALANCE").caps == {"SPELL_HIT": 17, "HIT": 17}
    assert build_spec(ds, "PRIEST_HOLY").caps == {}


def test_every_spec_is_medium(ds):
    assert len(ds.specs) == 28
    for spec_id in ds.specs:
        assert build_spec(ds, spec_id).agreement == "medium", spec_id
