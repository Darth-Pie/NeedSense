import shutil
import subprocess
import tomllib
from pathlib import Path

import pytest

from needsense_data.__main__ import main

EXPECTED = Path(__file__).parent / "fixtures" / "expected"
FILES = ("Stats.lua", "Classes.lua", "Specs.lua", "Sets.lua")
LUA = shutil.which("lua5.1") or shutil.which("luajit")


def run_build(root, out):
    assert main(["build", "--root", str(root), "--out", str(out)]) == 0


def test_emit_matches_golden(fixture_root, tmp_path):
    run_build(fixture_root, tmp_path)
    for f in FILES:
        assert (tmp_path / f).read_text() == (EXPECTED / f).read_text()


def test_check_passes_when_fresh(fixture_root, tmp_path):
    run_build(fixture_root, tmp_path)
    assert main(["build", "--root", str(fixture_root), "--out", str(tmp_path), "--check"]) == 0


def test_check_flags_stale(fixture_root, tmp_path):
    run_build(fixture_root, tmp_path)
    (tmp_path / "Specs.lua").write_text("-- edited")
    assert main(["build", "--root", str(fixture_root), "--out", str(tmp_path), "--check"]) == 1


def test_check_missing_files_is_stale(fixture_root, tmp_path):
    assert main(["build", "--root", str(fixture_root), "--out", str(tmp_path), "--check"]) == 1


def test_report_lists_estimates(fixture_root, tmp_path, capsys):
    main(["build", "--root", str(fixture_root), "--out", str(tmp_path)])
    out = capsys.readouterr().out
    assert "estimated budget: AP" in out
    assert "unverified conversions: HUNTER" in out
    assert "unverified conversions: MAGE" not in out
    assert out.index("HUNTER_MARKSMANSHIP") < out.index("MAGE_FROST")


def test_data_error_returns_2(fixture_copy, tmp_path, capsys):
    (fixture_copy / "statdata" / "stats.toml").write_text("[stats.X]\n")
    assert main(["build", "--root", str(fixture_copy), "--out", str(tmp_path)]) == 2
    assert capsys.readouterr().err.startswith("error: ")


@pytest.mark.skipif(LUA is None, reason="no lua5.1/luajit on PATH")
def test_golden_is_valid_lua(tmp_path):
    chunk = (
        "local ns = {}\n"
        "for _, f in ipairs({...}) do assert(loadfile(f))('NeedSense', ns) end\n"
        "assert(ns.Data.Stats.AGI.budget == 1)\n"
        "assert(ns.Data.Classes.HUNTER.weapons.BOW == true)\n"
        "assert(ns.Data.Specs.HUNTER_MARKSMANSHIP.aliases[1] == 'mm')\n"
        "local mm = ns.Data.Specs.HUNTER_MARKSMANSHIP\n"
        "assert(type(mm.weights.AGI) == 'number' and type(mm.scores.AGI) == 'number')\n"
        "assert(mm.caps.HIT == 9 and mm.agreement == 'medium')\n"
        "assert(mm.sourceWeights == nil and mm.sources == nil and mm.standins == nil)\n"
        "assert(type(mm.levelingWeights.AGI) == 'number' and type(mm.levelingScores.AGI) == 'number')\n"
        "assert(ns.Data.WeightsOrigin.name == 'Pawn Forever' and ns.Data.WeightsOrigin.version == '9.9.9')\n"
        "print('ok')\n"
    )
    script = tmp_path / "t.lua"
    script.write_text(chunk)
    r = subprocess.run([LUA, str(script)] + [str(EXPECTED / f) for f in FILES],
                       capture_output=True, text=True)
    assert r.returncode == 0, r.stderr
    assert r.stdout.strip() == "ok"


def test_specs_lua_has_both_bands_and_no_sources(fixture_root, tmp_path):
    run_build(fixture_root, tmp_path)
    text = (tmp_path / "Specs.lua").read_text()
    assert "  levelingScores = {" in text
    assert "  levelingWeights = {" in text
    assert "  levelingWeights = { AGI = 1, HIT = 9, RANGED_DPS = 14 },\n" in text
    assert "  weights = { AGI = 1, HIT = 9.5, RANGED_DPS = 14, WEAPON_DPS = 0.05 },\n" in text
    assert "sourceWeights" not in text
    assert "standins" not in text


def test_weights_origin_line(fixture_root, tmp_path):
    run_build(fixture_root, tmp_path)
    text = (tmp_path / "Specs.lua").read_text()
    line = ('ns.Data.WeightsOrigin = { date = "2026-01-02", name = "Pawn Forever", '
            'sha = "0123456789abcdef0123456789abcdef01234567", version = "9.9.9" }\n')
    assert text.endswith(line)
    assert text.count("WeightsOrigin") == 1


def test_real_data_origin_line():
    from needsense_data.emit import emit
    from needsense_data.load import load_dataset

    root = Path(__file__).resolve().parents[2]
    # The pinned commit's record; every pull changes it.
    src = tomllib.loads((root / "statdata" / "pawn-forever" / "source.toml").read_text(encoding="utf-8"))
    text = emit(load_dataset(root))["Specs.lua"]
    assert text.endswith(
        f'ns.Data.WeightsOrigin = {{ date = "{src["commit_date"]}", name = "Pawn Forever", '
        f'sha = "{src["sha"]}", version = "{src["version"]}" }}\n')


def test_report_lists_upstream_ids(fixture_root, tmp_path, capsys):
    main(["build", "--root", str(fixture_root), "--out", str(tmp_path)])
    out = capsys.readouterr().out
    line = [l for l in out.splitlines() if l.startswith("MAGE_FROST")][0]
    assert "MAGE 3" in line and "medium" in line


def test_spec_ids_emitted_sorted_and_empty(fixture_copy, tmp_path):
    p = fixture_copy / "statdata" / "specs.toml"
    p.write_text(p.read_text().replace("spec_ids = [1484]", "spec_ids = [1500, 1484]"))
    run_build(fixture_copy, tmp_path)
    text = (tmp_path / "Specs.lua").read_text()
    assert "  specIds = { 1484, 1500 },\n" in text
    assert "  specIds = {},\n" in text
