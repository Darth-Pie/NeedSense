"""statdata/sets.toml: item sets whose pieces name no class but are built for one."""
from pathlib import Path

import pytest

from needsense_data.__main__ import main
from needsense_data.load import DataError, load_dataset

REPO = Path(__file__).resolve().parents[2]
EXPECTED = Path(__file__).parent / "fixtures" / "expected"


def test_loads_fixture_sets(fixture_root):
    ds = load_dataset(fixture_root)
    assert set(ds.sets) == {186}
    s = ds.sets[186]
    assert (s.id, s.name, s.cls, s.items) == (186, "Beaststalker Armor", "HUNTER", [16675, 16674])


def test_emits_one_class_per_item_sorted_by_id(fixture_root, tmp_path):
    assert main(["build", "--root", str(fixture_root), "--out", str(tmp_path)]) == 0
    text = (tmp_path / "Sets.lua").read_text()
    assert text == (EXPECTED / "Sets.lua").read_text()
    assert text.index("[16674]") < text.index("[16675]")


def test_check_notices_a_stale_sets_file(fixture_root, tmp_path):
    assert main(["build", "--root", str(fixture_root), "--out", str(tmp_path)]) == 0
    (tmp_path / "Sets.lua").write_text("-- edited")
    assert main(["build", "--root", str(fixture_root), "--out", str(tmp_path), "--check"]) == 1


def _write(root, text):
    (root / "statdata" / "sets.toml").write_text(text)


ONE = '[sets.186]\nname = "Beaststalker Armor"\nclass = "HUNTER"\nitems = [16674]\n'


@pytest.mark.parametrize("text,needle", [
    (ONE.replace("HUNTER", "BARD"), "set 186: unknown class 'BARD'"),
    (ONE.replace("[16674]", "[]"), "set 186: items must be a non-empty list of positive ints"),
    (ONE.replace("[16674]", '["x"]'), "set 186: items must be a non-empty list of positive ints"),
    (ONE.replace("[16674]", "[0]"), "set 186: items must be a non-empty list of positive ints"),
    (ONE.replace("[16674]", "[true]"), "set 186: items must be a non-empty list of positive ints"),
    (ONE.replace("[16674]", "[16674, 16674]"), "set 186: item 16674 used twice (also set 186)"),
    (ONE + ONE.replace("186", "515"), "set 515: item 16674 used twice (also set 186)"),
    (ONE.replace("sets.186", "sets.beast"), "set beast: the key must be the set's numeric id"),
    (ONE.replace('name = "Beaststalker Armor"\n', ""), "set 186: missing field 'name'"),
])
def test_validation_errors(fixture_copy, text, needle):
    _write(fixture_copy, text)
    with pytest.raises(DataError) as e:
        load_dataset(fixture_copy)
    assert str(e.value) == "statdata/sets.toml: " + needle


def test_missing_file_is_an_error(fixture_copy):
    (fixture_copy / "statdata" / "sets.toml").unlink()
    with pytest.raises(DataError) as e:
        load_dataset(fixture_copy)
    assert str(e.value) == "statdata/sets.toml: file not found"


CLASS_OF = {
    181: "MAGE", 182: "PRIEST", 183: "WARLOCK", 184: "ROGUE", 185: "DRUID", 186: "HUNTER", 187: "SHAMAN",
    188: "PALADIN", 189: "WARRIOR", 511: "WARRIOR", 512: "ROGUE", 513: "DRUID", 514: "PRIEST", 515: "HUNTER",
    516: "PALADIN", 517: "MAGE", 518: "WARLOCK", 519: "SHAMAN",
}


def test_real_data_has_the_dungeon_sets():
    # Dungeon Set 1 (181-189) and 2 (511-519): eight pieces each, one set of each tier per class.
    ds = load_dataset(REPO)
    assert {k: s.cls for k, s in ds.sets.items()} == CLASS_OF
    assert all(len(s.items) == 8 for s in ds.sets.values())
    assert len({i for s in ds.sets.values() for i in s.items}) == 144
    assert ds.sets[513].name == "Feralheart Raiment" and 22113 in ds.sets[513].items
