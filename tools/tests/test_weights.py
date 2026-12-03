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
    assert build_spec(ds, "DRUID_BALANCE").caps == {"SPELL_HIT": 17}


def test_every_spec_is_medium(ds):
    assert len(ds.specs) == 28
    for spec_id in ds.specs:
        assert build_spec(ds, spec_id).agreement == "medium", spec_id
