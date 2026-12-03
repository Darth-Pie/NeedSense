import pytest

from needsense_data.load import DataError, load_dataset


def test_loads_fixture(fixture_root):
    ds = load_dataset(fixture_root)
    assert ds.stats["AGI"].budget == 1
    assert ds.classes["HUNTER"].armor["MAIL"] == 40
    assert ds.classes["HUNTER"].conversions == {"AGI": {"RAP": 2}}
    assert ds.specs["HUNTER_MARKSMANSHIP"].short == "MM"
    assert ds.specs["HUNTER_MARKSMANSHIP"].cls == "HUNTER"
    assert ds.specs["HUNTER_MARKSMANSHIP"].conversions is None
    assert ds.specs["HUNTER_MARKSMANSHIP"].spec_ids == [1484]
    assert ds.specs["MAGE_FROST"].spec_ids == []
    mm, frost = ds.specs["HUNTER_MARKSMANSHIP"], ds.specs["MAGE_FROST"]
    assert (mm.upstream_spec_id, mm.spell_ratings, mm.weapon_dps_from, mm.caps) == (
        2, False, "RangedDps", {"HIT": 9})
    assert (frost.upstream_spec_id, frost.spell_ratings, frost.weapon_dps_from, frost.caps) == (
        3, True, "MeleeDps", {})
    up = ds.upstream
    assert (up.repo, up.version, up.commit_date, up.path) == (
        "example/pawn-forever", "9.9.9", "2026-01-02", "Pawn_Forever/Weights.lua")
    assert up.sha == "0123456789abcdef0123456789abcdef01234567"
    assert set(up.bands) == {("HUNTER", 2), ("HUNTER", 3), ("MAGE", 3)}
    assert up.bands[("MAGE", 3)]["max"]["CritRating"] == 8.5
    assert not hasattr(ds, "sources")


def _edit(root, rel, old, new):
    p = root / "statdata" / rel
    text = p.read_text()
    assert old in text, (rel, old)
    p.write_text(text.replace(old, new, 1))


def _m_unknown_upstream_spec(r):
    _edit(r, "specs.toml", "upstream_spec_id = 3", "upstream_spec_id = 9")


def _m_dup_upstream_spec(r):
    _edit(r, "specs.toml", "upstream_spec_id = 3", "upstream_spec_id = 2")
    _edit(r, "specs.toml", 'class = "MAGE"', 'class = "HUNTER"')


def _m_bad_weapon_dps_from(r):
    _edit(r, "specs.toml", 'weapon_dps_from = "RangedDps"', 'weapon_dps_from = "Dps"')


def _m_cap_unknown_stat(r):
    _edit(r, "specs.toml", "caps = { HIT = 9 }", "caps = { FOO = 9 }")


def _m_cap_not_number(r):
    _edit(r, "specs.toml", "caps = { HIT = 9 }", 'caps = { HIT = "9" }')


def _m_missing_upstream_spec_id(r):
    _edit(r, "specs.toml", "upstream_spec_id = 3\n", "")


def _m_spell_ratings_not_bool(r):
    _edit(r, "specs.toml", "spell_ratings = true", "spell_ratings = 1")


def _m_weights_malformed(r):
    _edit(r, "pawn-forever/Weights.lua", "HitRating = 11.8,", "HitRating = abc,")


def _m_source_missing_field(r):
    _edit(r, "pawn-forever/source.toml", 'sha = "0123456789abcdef0123456789abcdef01234567"\n', "")


def _m_weights_missing(r):
    (r / "statdata/pawn-forever/Weights.lua").unlink()


def _m_alias(r):
    _edit(r, "specs.toml", 'class = "MAGE"', 'class = "HUNTER"')
    _edit(r, "specs.toml", 'aliases = ["frost"]', 'aliases = ["mm"]')


def _m_spec_ids_negative(r):
    _edit(r, "specs.toml", "spec_ids = [1484]", "spec_ids = [-1]")


def _m_spec_ids_string(r):
    _edit(r, "specs.toml", "spec_ids = [1484]", 'spec_ids = ["x"]')


def _m_spec_ids_bool(r):
    _edit(r, "specs.toml", "spec_ids = [1484]", "spec_ids = [true]")


def _m_spec_ids_dup_in_spec(r):
    _edit(r, "specs.toml", "spec_ids = [1484]", "spec_ids = [1484, 1484]")


_FROST = 'class = "MAGE"\nname = "Frost"\nshort = "FR"\nrole = "DPS"'


def _share_id_same_class(r, role):
    _edit(r, "specs.toml", _FROST,
          f'class = "HUNTER"\nname = "Frost"\nshort = "FR"\nrole = "{role}"')
    _edit(r, "specs.toml", 'aliases = ["frost"]', 'aliases = ["frost"]\nspec_ids = [1484]')


def _m_spec_ids_same_class_same_role(r):
    _share_id_same_class(r, role="DPS")


def _m_spec_ids_cross_class(r):
    _edit(r, "specs.toml", 'aliases = ["frost"]', 'aliases = ["frost"]\nspec_ids = [1484]')


def _m_tree(r):
    _edit(r, "specs.toml", "tree = 3", "tree = 4")


def _m_budget(r):
    _edit(r, "stats.toml", "budget = 1\n", "budget = 0\n")


def _m_unknown_class(r):
    _edit(r, "specs.toml", 'class = "MAGE"', 'class = "BARD"')


def _m_unknown_conv_stat(r):
    _edit(r, "classes.toml", "RAP = 2", "BAR = 2")


@pytest.mark.parametrize("mutate,needle", [
    (_m_dup_upstream_spec, "upstream spec HUNTER 2 used twice"),
    (_m_cap_not_number, "cap for 'HIT' must be a number"),
    (_m_missing_upstream_spec_id, "missing field 'upstream_spec_id'"),
    (_m_spell_ratings_not_bool, "field 'spell_ratings' must be bool"),
    (_m_alias, "alias 'mm' used twice"),
    (_m_spec_ids_negative, "spec_ids must be a list of positive ints"),
    (_m_spec_ids_string, "spec_ids must be a list of positive ints"),
    (_m_spec_ids_bool, "spec_ids must be a list of positive ints"),
    (_m_spec_ids_dup_in_spec, "spec id 1484 used twice"),
    (_m_spec_ids_same_class_same_role, "spec id 1484 used twice"),
    (_m_spec_ids_cross_class, "spec id 1484 used twice"),
    (_m_tree, "tree must be 1, 2 or 3"),
    (_m_budget, "budget must be > 0"),
    (_m_unknown_class, "unknown class 'BARD'"),
    (_m_unknown_conv_stat, "unknown stat 'BAR'"),
])
def test_validation_errors(fixture_copy, mutate, needle):
    mutate(fixture_copy)
    with pytest.raises(DataError) as e:
        load_dataset(fixture_copy)
    assert needle in str(e.value)
    assert str(e.value).startswith("statdata/")


def _load_error(root):
    with pytest.raises(DataError) as e:
        load_dataset(root)
    return str(e.value)


def test_unknown_upstream_spec_is_an_error(fixture_copy):
    _m_unknown_upstream_spec(fixture_copy)
    msg = _load_error(fixture_copy)
    assert msg.startswith("statdata/specs.toml: spec MAGE_FROST: ")
    assert "MAGE 9" in msg


def test_bad_weapon_dps_from_is_an_error(fixture_copy):
    _m_bad_weapon_dps_from(fixture_copy)
    msg = _load_error(fixture_copy)
    assert msg.startswith("statdata/specs.toml: spec HUNTER_MARKSMANSHIP: ")
    assert "weapon_dps_from must be 'MeleeDps' or 'RangedDps'" in msg


def test_cap_on_unknown_stat_is_an_error(fixture_copy):
    _m_cap_unknown_stat(fixture_copy)
    msg = _load_error(fixture_copy)
    assert msg.startswith("statdata/specs.toml: ")
    assert "unknown stat 'FOO'" in msg and "HUNTER_MARKSMANSHIP" in msg


@pytest.mark.parametrize("mutate,prefix,needle", [
    (_m_weights_malformed, "statdata/pawn-forever/Weights.lua: ", "HitRating is not a number"),
    (_m_source_missing_field, "statdata/pawn-forever/source.toml: ", "missing field 'sha'"),
    (_m_weights_missing, "statdata/pawn-forever/Weights.lua: ", "file not found"),
])
def test_upstream_file_errors_carry_the_path(fixture_copy, mutate, prefix, needle):
    mutate(fixture_copy)
    with pytest.raises(DataError) as e:
        load_dataset(fixture_copy)
    assert str(e.value).startswith(prefix)
    assert needle in str(e.value)


def test_same_class_different_roles_may_share_spec_id(fixture_copy):
    _share_id_same_class(fixture_copy, role="TANK")
    ds = load_dataset(fixture_copy)
    assert ds.specs["HUNTER_MARKSMANSHIP"].spec_ids == [1484]
    assert ds.specs["MAGE_FROST"].spec_ids == [1484]
    assert ds.specs["MAGE_FROST"].role == "TANK"
