# NeedSense

NeedSense is a World of Warcraft: Forever addon (Lua 5.1) that helps you judge
gear against what your character actually needs, backed by a Python generator
that builds the addon's stat data. The repository root is the shipped addon
folder.

Design doc: [docs/superpowers/specs/2026-11-30-needsense-design.md](docs/superpowers/specs/2026-11-30-needsense-design.md)

## Development

Lua tests (Lua 5.1 or LuaJIT; on Debian/Ubuntu `apt-get install lua5.1`):

    lua5.1 tests/run.lua

Python tests (Python 3.11+, stdlib only plus pytest):

    pip install -r tools/requirements-dev.txt
    cd tools && python -m pytest -q

Data generator (available once the generator lands):

    cd tools && python -m needsense_data build --root .. --check

Source change detector (fetches every transcribed guide page and compares
against `statdata/source-hashes.json`; add `--update` to record the new hashes):

    cd tools && python -m needsense_data check-sources --root ..

A `CHANGED` result is a hint to re-read the page, not proof that its stat order
changed: page chrome (menus, ads, comments) changes too.

## License

MIT
