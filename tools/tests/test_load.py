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
    assert ds.sources["HUNTER_MARKSMANSHIP"][0].order[0] == ["AGI"]
    assert ds.sources["HUNTER_MARKSMANSHIP"][0].caps == {"HIT": 9}
    frost = ds.sources["MAGE_FROST"][0]
    assert frost.kind == "weights" and frost.order == [] and frost.standin is False
    assert frost.note == "" and frost.caps == {}


def _edit(root, rel, old, new):
    p = root / "statdata" / rel
    text = p.read_text()
    assert old in text, (rel, old)
    p.write_text(text.replace(old, new, 1))


def _m_unknown_stat(r):
    _edit(r, "sources/HUNTER_MARKSMANSHIP.toml", '["HIT"]', '["FOO"]')


def _m_no_sources(r):
    (r / "statdata/sources/MAGE_FROST.toml").unlink()


def _m_dup_stat(r):
    _edit(r, "sources/HUNTER_MARKSMANSHIP.toml", '["HIT"]', '["AGI"]')


def _m_bad_date(r):
    _edit(r, "sources/HUNTER_MARKSMANSHIP.toml", "2026-11-12", "12/11/2026")


def _m_empty_weights(r):
    _edit(r, "sources/MAGE_FROST.toml", "weights = { SPELL_DAMAGE = 1.0, SPELL_CRIT = 0.8, SPELL_HIT = 1.2 }", "weights = {}")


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


def _m_unknown_weight_stat(r):
    _edit(r, "sources/MAGE_FROST.toml", "SPELL_CRIT = 0.8", "FOO = 0.8")


def _m_unknown_cap_stat(r):
    _edit(r, "sources/HUNTER_MARKSMANSHIP.toml", "HIT = 9", "FOO = 9")


def _m_unknown_source_key(r):
    # a typo for `caps` must not silently drop the caps
    _edit(r, "sources/HUNTER_MARKSMANSHIP.toml", "caps = { HIT = 9 }", "cap = { HIT = 9 }")


@pytest.mark.parametrize("mutate,needle", [
    (_m_unknown_stat, "unknown stat 'FOO'"),
    (_m_no_sources, "no sources for spec"),
    (_m_dup_stat, "listed twice"),
    (_m_bad_date, "read_on must be YYYY-MM-DD"),
    (_m_empty_weights, "weights must not be empty"),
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
    (_m_unknown_weight_stat, "unknown stat 'FOO'"),
    (_m_unknown_cap_stat, "unknown stat 'FOO'"),
    (_m_unknown_source_key, "source #1: unknown field 'cap'"),
])
def test_validation_errors(fixture_copy, mutate, needle):
    mutate(fixture_copy)
    with pytest.raises(DataError) as e:
        load_dataset(fixture_copy)
    assert needle in str(e.value)
    assert str(e.value).startswith("statdata/")


def test_same_class_different_roles_may_share_spec_id(fixture_copy):
    _share_id_same_class(fixture_copy, role="TANK")
    ds = load_dataset(fixture_copy)
    assert ds.specs["HUNTER_MARKSMANSHIP"].spec_ids == [1484]
    assert ds.specs["MAGE_FROST"].spec_ids == [1484]
    assert ds.specs["MAGE_FROST"].role == "TANK"
