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


@dataclass(frozen=True)
class Source:
    name: str
    url: str
    read_on: str
    kind: str
    order: list[list[str]]
    weights: dict[str, float]
    caps: dict[str, float]
    standin: bool
    note: str


@dataclass(frozen=True)
class Dataset:
    stats: dict[str, Stat]
    classes: dict[str, ClassInfo]
    specs: dict[str, Spec]
    sources: dict[str, list[Source]]
