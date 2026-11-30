"""Change detector for transcribed guide pages."""
from __future__ import annotations

import hashlib
import html
import re
import urllib.request
from typing import Callable

_BLOCKS = re.compile(r"<(script|style)\b[^>]*>.*?</\1\s*>", re.I | re.S)
_TAGS = re.compile(r"<[^>]*>")
_WS = re.compile(r"\s+")


def fingerprint(text: str) -> str:
    text = _BLOCKS.sub(" ", text)
    text = _TAGS.sub(" ", text)
    text = _WS.sub(" ", html.unescape(text)).strip()
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def check(urls: list[str], known: dict[str, dict], fetch: Callable[[str], str]) -> list[tuple[str, str]]:
    out = []
    for url in urls:
        try:
            fp = fingerprint(fetch(url))
        except Exception as e:  # noqa: BLE001 - any fetch failure is reported
            out.append((url, f"ERROR:{e}"))
            continue
        prev = known.get(url)
        if prev is None:
            out.append((url, "NEW"))
        elif prev.get("sha256") == fp:
            out.append((url, "OK"))
        else:
            out.append((url, "CHANGED"))
    return out


def fetch_url(url: str) -> str:
    req = urllib.request.Request(url, headers={"User-Agent": "NeedSense-source-check"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        data = resp.read()
        charset = resp.headers.get_content_charset()
    if charset:
        try:
            return data.decode(charset, errors="replace")
        except LookupError:
            pass
    return data.decode("utf-8", errors="replace")
