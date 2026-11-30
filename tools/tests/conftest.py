import shutil
from pathlib import Path

import pytest

FIXTURES = Path(__file__).parent / "fixtures"


@pytest.fixture
def fixture_root() -> Path:
    return FIXTURES


@pytest.fixture
def fixture_copy(tmp_path) -> Path:
    dst = tmp_path / "fixtures"
    shutil.copytree(FIXTURES, dst)
    return dst
