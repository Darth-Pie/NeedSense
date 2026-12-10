import tomllib
from pathlib import Path

import pytest

from needsense_data.load import load_dataset
from needsense_data.pawn_forever import map_stats, parse_version, parse_weights

ROOT = Path(__file__).resolve().parents[2]
# The upstream commit the repository is pinned to; every pull changes it.
PINNED_SHA = tomllib.loads((ROOT / "statdata" / "pawn-forever" / "source.toml").read_text(encoding="utf-8"))["sha"]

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


@pytest.mark.parametrize("value", ["inf", "-inf", "nan", "Infinity", "1e999"])
def test_non_finite_number_raises(value):
    bad = SNIPPET.replace("Agility = 0.8", "Agility = " + value)
    with pytest.raises(ValueError, match="not a finite number"):
        parse_weights(bad)


def test_map_caster_ratings():
    got = map_stats({"HitRating": 11.8, "CritRating": 8.5, "MeleeDps": 1}, True)
    assert got == {"SPELL_HIT": 11.8, "SPELL_CRIT": 8.5, "WEAPON_DPS": 1}


def test_map_melee_ratings():
    got = map_stats({"HitRating": 9, "CritRating": 14}, False)
    assert got == {"HIT": 9, "CRIT": 14}


def test_map_drops_unmodelled_stats():
    got = map_stats({"ExpertiseRating": 5, "Health": 1, "FireResist": 2, "FeralAp": 0.4,
                     "Mana": 1, "AllResist": 0.1}, False)
    assert got == {}


def test_map_armor_and_both_weapon_dps_keys():
    got = map_stats({"Armor": 0.2, "RangedDps": 14, "MeleeDps": 0.05}, False)
    assert got["ARMOR"] == got["ARMOR_BONUS"] == 0.2
    assert got["RANGED_DPS"] == 14
    assert got["WEAPON_DPS"] == 0.05
    assert set(got) == {"ARMOR", "ARMOR_BONUS", "RANGED_DPS", "WEAPON_DPS"}


# Upstream's numbers at the pinned commit (Pawn Forever 1.4.2): a pull that changes
# them fails here, and the new values are read off statdata/pawn-forever/Weights.lua.
@pytest.mark.parametrize("cls, up_id, band, melee, ranged", [
    ("HUNTER", 1, "leveling", 0.05, 14),   # Beast Mastery
    ("HUNTER", 1, "max", 0.05, 3.29),
    ("HUNTER", 2, "leveling", 0.05, 14),   # Marksmanship
    ("HUNTER", 2, "max", 0.05, 3.29),
    ("HUNTER", 3, "leveling", 10, 6),      # Survival
    ("HUNTER", 3, "max", 2.79, 0.23),
    ("WARRIOR", 1, "leveling", 7, None),   # Arms
    ("WARRIOR", 1, "max", 7.5955, None),
    ("ROGUE", 2, "leveling", 15, None),    # Combat
    ("ROGUE", 2, "max", 3.4439, None),
    ("MAGE", 3, "leveling", None, 7),      # Frost: wands below 60 only
    ("MAGE", 3, "max", None, None),
    ("SHAMAN", 1, "leveling", None, None),  # Elemental: neither
    ("SHAMAN", 1, "max", None, None),
])
def test_map_real_specs_melee_and_ranged_dps(cls, up_id, band, melee, ranged):
    # MeleeDps is WEAPON_DPS and RangedDps is RANGED_DPS for every spec, in both bands.
    ds = load_dataset(ROOT)
    got = map_stats(ds.upstream.bands[(cls, up_id)][band], False)
    assert got.get("WEAPON_DPS") == melee
    assert got.get("RANGED_DPS") == ranged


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
    got = map_stats({k: 2.5 for k in direct}, False)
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
    assert not any(hasattr(s, "weapon_dps_from") for s in ds.specs.values())
    druid = {sid: s.upstream_spec_id for sid, s in ds.specs.items() if s.cls == "DRUID"}
    assert druid == {"DRUID_BALANCE": 1, "DRUID_FERAL_DPS": 2, "DRUID_FERAL_TANK": 3,
                     "DRUID_RESTORATION": 4}


# ---- pull-pawn-forever / check-pawn-forever (the network functions are patched) ----

import re
import shutil

from needsense_data import pawn_forever
from needsense_data.__main__ import main
from needsense_data.pawn_forever import FetchError, latest_commit, unit_jumps

NEW_SHA = "b" * 40
NEW_DATE = "2026-12-05"


def _snapshot(root: Path) -> dict[str, bytes]:
    return {p.relative_to(root).as_posix(): p.read_bytes()
            for sub in ("statdata", "Data") for p in sorted((root / sub).rglob("*")) if p.is_file()}


@pytest.fixture
def repo(tmp_path) -> Path:
    for sub in ("statdata", "Data"):
        shutil.copytree(ROOT / sub, tmp_path / sub)
    return tmp_path


def _real_text() -> str:
    return (ROOT / "statdata" / "pawn-forever" / "Weights.lua").read_text(encoding="utf-8")


def _scale_max_crit(text: str, factor: float, only_first: bool = False, band: str = "max") -> str:
    out, done = [], False
    for line in text.splitlines(keepends=True):
        if line.lstrip().startswith(band + " =") and not (only_first and done):
            new = re.sub(r"CritRating = ([0-9.]+)",
                         lambda m: "CritRating = %s" % (float(m.group(1)) * factor), line)
            done = done or new != line
            line = new
        out.append(line)
    return "".join(out)


def _arms_strength_changed(text: str) -> str:
    out, seen = [], False
    for line in text.splitlines(keepends=True):
        if seen is False and line.lstrip().startswith("max =") and "Strength = 1 }" in line:
            line = line.replace("Strength = 1 }", "Strength = 1.1 }")
            seen = True
        out.append(line)
    assert seen
    return "".join(out)


def _commit_json(sha: str, date: str = NEW_DATE) -> dict:
    return {"sha": sha, "commit": {"committer": {"date": date + "T10:00:00Z"},
                                   "message": "Tune things\n\nlonger body"}}


def _patch_net(monkeypatch, weights: str, sha: str = NEW_SHA, calls: list | None = None):
    def fetch_json(url):
        if calls is not None:
            calls.append(url)
        if "/commits?path=" in url:
            return [_commit_json(sha)]
        if "/commits/" in url:
            return _commit_json(sha)
        raise AssertionError(url)

    def fetch_text(url):
        if calls is not None:
            calls.append(url)
        if url.endswith("/Pawn_Forever/Weights.lua"):
            return weights
        if url.endswith("/Pawn_Forever/Pawn_Forever.toc"):
            return "## Interface: 30300\n## Version: 1.5.0\n"
        raise AssertionError(url)

    monkeypatch.setattr(pawn_forever, "fetch_json", fetch_json)
    monkeypatch.setattr(pawn_forever, "fetch_text", fetch_text)


def test_check_writes_nothing(repo, monkeypatch, capsys):
    _patch_net(monkeypatch, _real_text())
    before = _snapshot(repo)
    assert main(["check-pawn-forever", "--root", str(repo)]) == 3
    out = capsys.readouterr().out
    assert out.startswith("NEW ")
    assert NEW_SHA in out and NEW_DATE in out and "Tune things" in out
    assert "compare/" + PINNED_SHA + "..." + NEW_SHA in out
    assert _snapshot(repo) == before


def test_check_up_to_date(repo, monkeypatch, capsys):
    _patch_net(monkeypatch, _real_text(), sha=PINNED_SHA)
    assert main(["check-pawn-forever", "--root", str(repo)]) == 0
    assert capsys.readouterr().out.strip() == "UP TO DATE " + PINNED_SHA


def test_check_fetch_error_exits_2(repo, monkeypatch, capsys):
    def boom(url):
        raise FetchError("GitHub unreachable")
    monkeypatch.setattr(pawn_forever, "fetch_json", boom)
    before = _snapshot(repo)
    assert main(["check-pawn-forever", "--root", str(repo)]) == 2
    assert "GitHub unreachable" in capsys.readouterr().err
    assert _snapshot(repo) == before


def test_pull_refuses_unit_jump(repo, monkeypatch, capsys):
    _patch_net(monkeypatch, _scale_max_crit(_real_text(), 10))
    before = _snapshot(repo)
    assert main(["pull-pawn-forever", "--root", str(repo)]) == 4
    assert "CritRating" in capsys.readouterr().err
    assert _snapshot(repo) == before


def test_pull_refuses_unit_jump_in_the_leveling_band_only(repo, monkeypatch, capsys):
    scaled = _scale_max_crit(_real_text(), 10, band="leveling")
    old_bands, new_bands = parse_weights(_real_text()), parse_weights(scaled)
    assert all(new_bands[k]["max"] == old_bands[k]["max"] for k in old_bands)
    assert new_bands[("WARRIOR", 1)]["leveling"]["CritRating"] == pytest.approx(
        10 * old_bands[("WARRIOR", 1)]["leveling"]["CritRating"])
    _patch_net(monkeypatch, scaled)
    before = _snapshot(repo)
    assert main(["pull-pawn-forever", "--root", str(repo)]) == 4
    assert "CritRating" in capsys.readouterr().err
    assert _snapshot(repo) == before


def _weights_of(specs_lua: str, spec: str) -> dict[str, float]:
    """The max-band `weights` table of one spec in a generated Specs.lua."""
    start = specs_lua.index('ns.Data.Specs["%s"] = {' % spec)
    block = specs_lua[start:specs_lua.index("\n}\n", start)]
    body = re.search(r"\n  weights = \{([^}]*)\}", block).group(1)
    return {k: float(v) for k, v in re.findall(r"([A-Z_]+) = ([0-9.]+)", body)}


def test_pull_accept_units_lifts_the_refusal(repo, monkeypatch):
    scaled = _scale_max_crit(_real_text(), 10)
    _patch_net(monkeypatch, scaled)
    old_specs = (repo / "Data" / "Specs.lua").read_text(encoding="utf-8")
    assert main(["pull-pawn-forever", "--root", str(repo), "--accept-units"]) == 0
    # the pulled values reached the pinned copy ...
    assert (repo / "statdata/pawn-forever/Weights.lua").read_text(encoding="utf-8") == scaled
    ds = load_dataset(repo)
    real = parse_weights(_real_text())
    arms = ds.upstream.bands[("WARRIOR", 1)]
    assert arms["max"]["CritRating"] == pytest.approx(10 * real[("WARRIOR", 1)]["max"]["CritRating"])
    assert arms["leveling"]["CritRating"] == real[("WARRIOR", 1)]["leveling"]["CritRating"]
    # ... and Data/Specs.lua, rebuilt from them (Arms' max-band CRIT weight moved).
    new_specs = (repo / "Data" / "Specs.lua").read_text(encoding="utf-8")
    from needsense_data.emit import emit
    assert new_specs == emit(ds)["Specs.lua"]
    old_w, new_w = _weights_of(old_specs, "WARRIOR_ARMS"), _weights_of(new_specs, "WARRIOR_ARMS")
    # weights are rescaled to the top stat, so compare CRIT against STR
    assert new_w["CRIT"] / new_w["STR"] == pytest.approx(10 * old_w["CRIT"] / old_w["STR"], rel=0.01)


def test_pull_writes_copy_and_rebuilds(repo, monkeypatch):
    new_text = _arms_strength_changed(_real_text())
    calls: list[str] = []
    _patch_net(monkeypatch, new_text, calls=calls)
    before = _snapshot(repo)
    assert main(["pull-pawn-forever", "--root", str(repo)]) == 0
    assert any(("/" + NEW_SHA + "/Pawn_Forever/Weights.lua") in u for u in calls)
    assert (repo / "statdata/pawn-forever/Weights.lua").read_text(encoding="utf-8") == new_text
    toml = (repo / "statdata/pawn-forever/source.toml").read_text(encoding="utf-8")
    assert 'sha = "%s"' % NEW_SHA in toml
    assert 'commit_date = "%s"' % NEW_DATE in toml
    assert 'version = "1.5.0"' in toml
    assert 'repo = "turlockmike/pawn-forever"' in toml and 'path = "Pawn_Forever/Weights.lua"' in toml
    assert toml.index("repo =") < toml.index("sha =") < toml.index("version =") < toml.index("commit_date =")
    after = _snapshot(repo)
    changed = {k for k in after if after[k] != before[k]}
    assert changed == {"statdata/pawn-forever/Weights.lua", "statdata/pawn-forever/source.toml",
                       "Data/Specs.lua"}
    old_lines = before["Data/Specs.lua"].decode("utf-8").split("\n")
    new_lines = after["Data/Specs.lua"].decode("utf-8").split("\n")
    assert len(old_lines) == len(new_lines)
    start = old_lines.index('ns.Data.Specs["WARRIOR_ARMS"] = {')
    end = start + old_lines[start:].index("}")
    diff = [i for i, (a, b) in enumerate(zip(old_lines, new_lines)) if a != b]
    assert diff
    for i in diff:
        assert start <= i <= end or new_lines[i].startswith("ns.Data.WeightsOrigin"), new_lines[i]
    assert any(new_lines[i].startswith("ns.Data.WeightsOrigin") for i in diff)


def test_pull_explicit_sha_uses_the_commit_endpoint(repo, monkeypatch):
    calls: list[str] = []
    _patch_net(monkeypatch, _arms_strength_changed(_real_text()), calls=calls)
    assert main(["pull-pawn-forever", "--root", str(repo), "--sha", "bbbbbbb"]) == 0
    assert any(u.endswith("/commits/bbbbbbb") for u in calls)
    assert "/commits?path=" not in " ".join(calls)
    assert 'sha = "%s"' % NEW_SHA in (repo / "statdata/pawn-forever/source.toml").read_text(encoding="utf-8")


def test_pull_unparseable_upstream_writes_nothing(repo, monkeypatch, capsys):
    _patch_net(monkeypatch, "PF.Weights = {\n  { class = \"WARRIOR\", specID = 1,\n")
    before = _snapshot(repo)
    assert main(["pull-pawn-forever", "--root", str(repo)]) == 2
    assert capsys.readouterr().err.startswith("error:")
    assert _snapshot(repo) == before


def test_pull_fetch_error_writes_nothing(repo, monkeypatch, capsys):
    _patch_net(monkeypatch, _real_text())

    def boom(url):
        raise FetchError("HTTP 500 for " + url)
    monkeypatch.setattr(pawn_forever, "fetch_text", boom)
    before = _snapshot(repo)
    assert main(["pull-pawn-forever", "--root", str(repo)]) == 2
    assert "HTTP 500" in capsys.readouterr().err
    assert _snapshot(repo) == before


def _band_set(old: float, new: float, specs: int, jump_specs: int) -> tuple[dict, dict]:
    keys = [("C", i) for i in range(specs)]
    olds = {k: {"leveling": {}, "max": {"CritRating": old}} for k in keys}
    news = {k: {"leveling": {}, "max": {"CritRating": new if i < jump_specs else old}}
            for i, k in enumerate(keys)}
    return olds, news


def test_unit_jumps_ignores_one_spec():
    old, new = _band_set(2.0, 20.0, 5, 1)
    assert unit_jumps(old, new) == []


def test_unit_jumps_flags_majority_both_directions_and_sorts():
    old, new = _band_set(20.0, 2.0, 5, 4)
    assert unit_jumps(old, new) == ["CritRating"]
    both_old = {k: {"leveling": {}, "max": {"HitRating": 1.0, "CritRating": 1.0}} for k in range(3)}
    both_new = {k: {"leveling": {}, "max": {"HitRating": 9.0, "CritRating": 9.0}} for k in range(3)}
    assert unit_jumps(both_old, both_new) == ["CritRating", "HitRating"]


def test_unit_jumps_checks_the_leveling_band_too():
    keys = range(3)
    old = {k: {"leveling": {"CritRating": 1.0}, "max": {"CritRating": 1.0}} for k in keys}
    new = {k: {"leveling": {"CritRating": 10.0}, "max": {"CritRating": 1.0}} for k in keys}
    assert unit_jumps(old, new) == ["CritRating"]
    # each band is judged on its own: one jumped spec per band is still a minority
    new = {0: {"leveling": {"CritRating": 10.0}, "max": {"CritRating": 1.0}},
           1: {"leveling": {"CritRating": 1.0}, "max": {"CritRating": 10.0}},
           2: {"leveling": {"CritRating": 1.0}, "max": {"CritRating": 1.0}}}
    assert unit_jumps(old, new) == []


def test_unit_jumps_skips_zero_and_missing_and_non_unit_stats():
    old = {1: {"max": {"CritRating": 0, "Strength": 1.0}}, 2: {"max": {"CritRating": 1.0}},
           3: {"max": {}}}
    new = {1: {"max": {"CritRating": 50, "Strength": 100.0}}, 2: {"max": {}}, 4: {"max": {"CritRating": 9}}}
    assert unit_jumps(old, new) == []


def test_unit_jumps_denominator_counts_only_specs_weighing_the_stat():
    old = {1: {"max": {"CritRating": 1.0}}, 2: {"max": {"CritRating": 1.0}}, 3: {"max": {"CritRating": 0}}}
    new = {1: {"max": {"CritRating": 10.0}}, 2: {"max": {"CritRating": 1.0}}, 3: {"max": {"CritRating": 5}}}
    assert unit_jumps(old, new) == []
    new[2]["max"]["CritRating"] = 10.0
    assert unit_jumps(old, new) == ["CritRating"]


def _crit(pairs: list[tuple[float, float]]) -> tuple[dict, dict]:
    old = {i: {"max": {"CritRating": a}} for i, (a, _) in enumerate(pairs)}
    new = {i: {"max": {"CritRating": b}} for i, (_, b) in enumerate(pairs)}
    return old, new


def test_unit_jumps_zero_weight_specs_do_not_dilute_the_denominator():
    old, new = _crit([(1.0, 10.0), (1.0, 10.0), (0, 0), (0, 0)])
    assert unit_jumps(old, new) == ["CritRating"]


def test_unit_jumps_zero_weight_specs_do_not_inflate_the_denominator_either():
    old, new = _crit([(1.0, 10.0), (1.0, 1.0), (0, 0), (0, 0)])
    assert unit_jumps(old, new) == []
    old, new = _crit([(1.0, 10.0), (1.0, 1.0), (1.0, 1.0), (0, 0)])
    assert unit_jumps(old, new) == []


def test_unit_jumps_exactly_half_is_not_flagged():
    old, new = _crit([(1.0, 10.0), (1.0, 10.0), (1.0, 1.0), (1.0, 1.0)])
    assert unit_jumps(old, new) == []


def test_unit_jumps_ratio_exactly_at_the_factor_counts_in_both_directions():
    old, new = _crit([(1.0, 5.0), (1.0, 5.0)])
    assert unit_jumps(old, new) == ["CritRating"]
    old, new = _crit([(5.0, 1.0), (5.0, 1.0)])
    assert unit_jumps(old, new) == ["CritRating"]
    old, new = _crit([(1.0, 4.9), (1.0, 4.9)])
    assert unit_jumps(old, new) == []


def test_latest_commit_reads_sha_date_and_first_message_line():
    seen = []

    def fake(url):
        seen.append(url)
        return [_commit_json(NEW_SHA)]
    assert latest_commit(fake) == (NEW_SHA, NEW_DATE, "Tune things")
    assert seen == ["https://api.github.com/repos/turlockmike/pawn-forever/commits"
                    "?path=Pawn_Forever/Weights.lua&per_page=1"]


def _drop_spec(text: str, cls: str, spec_id: int) -> str:
    lines = text.splitlines(keepends=True)
    out, i = [], 0
    while i < len(lines):
        if lines[i].lstrip().startswith('{ class = "%s"' % cls) and "specID = %d," % spec_id in lines[i]:
            i += 3
            continue
        out.append(lines[i])
        i += 1
    assert len(out) == len(lines) - 3
    return "".join(out)


def test_pull_refuses_missing_spec(repo, monkeypatch, capsys):
    _patch_net(monkeypatch, _drop_spec(_real_text(), "WARRIOR", 1))
    before = _snapshot(repo)
    assert main(["pull-pawn-forever", "--root", str(repo)]) == 2
    err = capsys.readouterr().err
    assert "WARRIOR" in err and err.count("\n") == 1
    assert _snapshot(repo) == before
