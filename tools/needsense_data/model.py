from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class Stat:
    key: str
    name: str
    budget: float
    budget_source: str
    estimate: bool


@dataclass(frozen=True)
class ClassInfo:
    key: str
    name: str
    armor: dict[str, int]
    weapons: list[str]
    dual_wield: bool
    shield: bool
    conversions: dict[str, dict[str, float]]
    conversions_source: str
    unverified: bool


@dataclass(frozen=True)
class Spec:
    id: str
    cls: str
    name: str
    short: str
    role: str
    tree: int
    aliases: list[str]
    conversions: dict[str, dict[str, float]] | None
    spec_ids: list[int]
    upstream_spec_id: int
    spell_ratings: bool
    caps: dict[str, float]


@dataclass(frozen=True)
class Upstream:
    repo: str
    sha: str
    version: str
    commit_date: str
    path: str
    bands: dict[tuple[str, int], dict[str, dict[str, float]]]


@dataclass(frozen=True)
class ItemSet:
    """An item set whose pieces name no class on the tooltip but are built for one."""
    id: int
    name: str
    cls: str
    items: list[int]


@dataclass(frozen=True)
class Dataset:
    stats: dict[str, Stat]
    classes: dict[str, ClassInfo]
    specs: dict[str, Spec]
    upstream: Upstream
    sets: dict[int, ItemSet]
