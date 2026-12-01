from pathlib import Path

import pytest

MEDIA = Path(__file__).resolve().parents[2] / "Media"
FILES = ["fill4.tga", "fill8.tga", "ring4.tga", "ring8.tga"]


@pytest.mark.parametrize("name", FILES)
def test_media_files_valid(name):
    path = MEDIA / name
    assert path.is_file(), f"{name} is missing from Media/"
    header = path.read_bytes()[:18]
    assert len(header) == 18
    assert header[2] in (2, 10), "not an uncompressed or RLE true-colour TGA"
    assert header[16] == 32, "not 32 bits per pixel"
