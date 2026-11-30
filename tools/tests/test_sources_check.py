import json

from needsense_data import __main__ as cli
from needsense_data.__main__ import main
from needsense_data.sources_check import check, fingerprint


def test_fingerprint_ignores_scripts_and_whitespace():
    assert fingerprint("<p>Agi  > Hit</p><script>x=1</script>") == fingerprint("<div>Agi > Hit</div>")


def test_check_statuses():
    known = {"u1": {"sha256": fingerprint("a")}, "u2": {"sha256": fingerprint("b")}}
    pages = {"u1": "a", "u2": "CHANGED", "u3": "new"}

    def fetch(u):
        if u == "u4":
            raise OSError("timeout")
        return pages[u]

    assert check(["u1", "u2", "u3", "u4"], known, fetch) == [
        ("u1", "OK"), ("u2", "CHANGED"), ("u3", "NEW"), ("u4", "ERROR:timeout")]


def test_build_writes_lf_only(fixture_root, tmp_path):
    assert main(["build", "--root", str(fixture_root), "--out", str(tmp_path)]) == 0
    for f in ("Stats.lua", "Classes.lua", "Specs.lua"):
        assert b"\r\n" not in (tmp_path / f).read_bytes()


def _urls(root):
    from needsense_data.load import load_dataset
    ds = load_dataset(root)
    return sorted({s.url for lst in ds.sources.values() for s in lst})


def test_cli_update_writes_hashes(fixture_copy, monkeypatch, capsys):
    urls = _urls(fixture_copy)
    assert urls
    bad = urls[0]
    hashes = fixture_copy / "statdata" / "source-hashes.json"
    old = {bad: {"sha256": "old", "checked_on": "2020-01-01"},
           "http://gone.example/": {"sha256": "x", "checked_on": "2020-01-01"}}
    hashes.write_text(json.dumps(old), encoding="utf-8")

    def fetch(u):
        if u == bad:
            raise OSError("boom")
        return "<p>page " + u + "</p>"

    monkeypatch.setattr(cli, "fetch_url", fetch)
    assert main(["check-sources", "--root", str(fixture_copy), "--update"]) == 0
    out = capsys.readouterr().out.splitlines()
    assert out[0] == f"ERROR:boom\t{bad}"
    assert all(line.split("\t")[0] == "NEW" for line in out[1:])
    data = json.loads(hashes.read_text(encoding="utf-8"))
    assert data[bad] == old[bad]
    assert "http://gone.example/" not in data
    for u in urls[1:]:
        assert data[u]["sha256"] == fingerprint("<p>page " + u + "</p>")
        assert len(data[u]["checked_on"]) == 10
    raw = hashes.read_bytes()
    assert b"\r" not in raw and raw.endswith(b"\n")
    assert list(data) == sorted(data)
