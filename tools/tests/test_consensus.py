import pytest

from needsense_data.consensus import (agreement, build_spec, combine, kendall_tau_b,
                                      rank_scores, weight_scores)
from needsense_data.load import load_dataset
from needsense_data.model import Source


@pytest.fixture
def fixture_ds(fixture_root):
    return load_dataset(fixture_root)


def src(order=None, weights=None, kind=None):
    kind = kind or ("rank" if order is not None else "weights")
    return Source("s", "u", "2026-11-12", kind, order or [], weights or {}, {}, False, "")


def test_rank_scores_linear_with_ties():
    assert rank_scores([["AGI"], ["HIT", "CRIT"], ["AP"]]) == {"AGI": 1.0, "HIT": 0.625, "CRIT": 0.625, "AP": 0.25}


def test_weight_scores_divides_by_budget_and_normalizes():
    assert weight_scores({"AGI": 1.0, "CRIT": 14.0, "AP": 0.25}, {"AGI": 1, "CRIT": 14, "AP": 0.5}) == {"AGI": 1.0, "CRIT": 1.0, "AP": 0.5}


def test_combine_counts_missing_as_zero():
    assert combine([{"AGI": 1.0, "HIT": 0.5}, {"AGI": 0.5}]) == {"AGI": 0.75, "HIT": 0.25}


def test_per_point_uses_budget_and_floor_raises_primary(fixture_ds):
    r = build_spec(fixture_ds, "HUNTER_MARKSMANSHIP")
    # consensus (before floor): AGI = (1+0)/2 = 0.5, RAP = (0.25+1)/2 = 0.625 -> w[RAP] = 0.3125
    # floor: 2*0.3125 = 0.625 > 0.5, so w[AGI] is raised to 0.625
    assert r.weights["CRIT"] == pytest.approx(r.scores["CRIT"] * 14)
    assert r.weights["RAP"] == pytest.approx(0.3125)
    assert 2 * r.weights["RAP"] > 0.5
    assert r.weights["AGI"] == pytest.approx(2 * r.weights["RAP"])
    assert r.scores["AGI"] == pytest.approx(r.weights["AGI"] / 1)
    assert r.caps == {"HIT": 9}
    assert r.source_names == ["Example Guide", "Example Rank Two"]
    assert r.standin_count == 0


def test_floor_applies_when_primary_has_no_weight(fixture_ds):
    # AGI is listed by no source -> still floored from RAP
    from dataclasses import replace
    srcs = [replace(s, order=[t for t in ([[x for x in tier if x != "AGI"] for tier in s.order]) if t])
            for s in fixture_ds.sources["HUNTER_MARKSMANSHIP"]]
    ds = replace(fixture_ds, sources={**fixture_ds.sources, "HUNTER_MARKSMANSHIP": srcs})
    r = build_spec(ds, "HUNTER_MARKSMANSHIP")
    assert r.weights["AGI"] == pytest.approx(2 * r.weights["RAP"])
    assert r.scores["AGI"] == pytest.approx(r.weights["AGI"])


def test_spec_conversions_add_to_the_class_ones(fixture_ds):
    # Run 4: a Frost mage's Frost spell damage floored at its spell damage. A spec's own
    # conversions add floors; the class's floors still apply (AGI -> RAP here).
    from dataclasses import replace
    spec = replace(fixture_ds.specs["HUNTER_MARKSMANSHIP"], conversions={"HIT": {"RAP": 50}})
    ds = replace(fixture_ds, specs={**fixture_ds.specs, "HUNTER_MARKSMANSHIP": spec})
    r = build_spec(ds, "HUNTER_MARKSMANSHIP")
    assert r.weights["HIT"] == pytest.approx(50 * r.weights["RAP"])
    assert r.weights["AGI"] == pytest.approx(2 * r.weights["RAP"])


def test_caps_take_median(fixture_ds):
    assert build_spec(fixture_ds, "MAGE_FROST").caps == {"SPELL_HIT": 16}


def test_caps_even_count_mean_of_middle(fixture_ds):
    from dataclasses import replace
    # two sources capping 10 and 20 -> 15
    ds = fixture_ds
    a = replace(ds.sources["MAGE_FROST"][1], caps={"SPELL_HIT": 10})
    b = replace(ds.sources["MAGE_FROST"][2], caps={"SPELL_HIT": 20})
    ds = replace(ds, sources={**ds.sources, "MAGE_FROST": [a, b]})
    assert build_spec(ds, "MAGE_FROST").caps == {"SPELL_HIT": 15}


def test_kendall_identical_and_reversed():
    o = [["A"], ["B"], ["C"], ["D"]]
    assert kendall_tau_b(o, o) == 1.0
    assert kendall_tau_b(o, list(reversed(o))) == -1.0
    assert kendall_tau_b([["A"], ["B"]], [["A"], ["B"]]) is None


def test_kendall_all_tied_is_invalid():
    assert kendall_tau_b([["A", "B", "C"]], [["A"], ["B"], ["C"]]) is None


BUDGET = {k: 1.0 for k in "ABCDE"}
O1 = [["A"], ["B"], ["C"], ["D"], ["E"]]
# two adjacent swaps (A<->B, C<->D): 10 pairs, 2 discordant, 8 concordant
# tau = (8 - 2) / 10 = 0.6  -> medium
O1_TWO_SWAPS = [["B"], ["A"], ["D"], ["C"], ["E"]]


def test_agreement_levels():
    assert agreement([src(order=O1)], BUDGET) == "low"
    assert agreement([src(order=O1), src(order=O1)], BUDGET) == "high"
    assert kendall_tau_b(O1, O1_TWO_SWAPS) == pytest.approx(0.6)
    assert agreement([src(order=O1), src(order=O1_TWO_SWAPS)], BUDGET) == "medium"
    assert agreement([src(order=O1), src(order=list(reversed(O1)))], BUDGET) == "low"


def test_agreement_weights_source_ties_and_few_shared():
    w = src(weights={"A": 5, "B": 4, "C": 3, "D": 2, "E": 1})
    assert agreement([src(order=O1), w], BUDGET) == "high"
    assert agreement([src(order=[["A"], ["B"]]), src(order=[["A"], ["B"]])], BUDGET) == "low"


def test_source_weights_one_per_source_in_order(fixture_ds):
    r = build_spec(fixture_ds, "MAGE_FROST")
    assert [n for n, _ in r.source_weights] == r.source_names
    assert len(r.source_weights) == len(fixture_ds.sources["MAGE_FROST"])
    r = build_spec(fixture_ds, "HUNTER_MARKSMANSHIP")
    assert [n for n, _ in r.source_weights] == ["Example Guide", "Example Rank Two"]


def test_source_weights_match_single_source_consensus(fixture_ds):
    from dataclasses import replace
    for spec_id, srcs in fixture_ds.sources.items():
        for s in srcs:
            ds = replace(fixture_ds, sources={**fixture_ds.sources, spec_id: [s]})
            r = build_spec(ds, spec_id)
            assert r.source_weights[0][1] == r.weights


def test_source_weights_apply_floor(fixture_ds):
    r = build_spec(fixture_ds, "HUNTER_MARKSMANSHIP")
    for _, w in r.source_weights:
        assert w["AGI"] >= 2 * w["RAP"] - 1e-12
    # Example Rank Two does not list AGI, so AGI is purely the floor
    w = r.source_weights[1][1]
    assert w["RAP"] > 0
    assert w["AGI"] == pytest.approx(2 * w["RAP"])


def test_source_weights_not_averaged_or_capped(fixture_ds):
    r = build_spec(fixture_ds, "MAGE_FROST")
    assert len({tuple(sorted(w.items())) for _, w in r.source_weights}) > 1
    assert r.caps  # caps are reported separately, not baked in
