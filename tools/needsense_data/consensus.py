"""Fixed consensus formula (design 5.5 and 5.7). Changing it changes it for every spec.

1. Rank -> score (per budget point). In a rank source with n listed stats, positions run
   1..n. A stat at position p scores (n - p + 1) / n. Tied stats share the mean of their
   positions' scores. Unlisted stats score 0.
2. Weights source -> score. s = weight / budget, normalized so the max is 1.0.
3. Combine. For each stat, take the arithmetic mean of its score across all of the spec's
   sources, counting missing as 0. Every source gets equal weight, stand-ins included.
4. Per-point weight. w = s * budget. This step is why stat units (1 Agility vs. 1% crit)
   don't distort anything: guide rankings compare stats as they appear on items, which is
   budget-for-budget.
5. Game-math floor (Layer 1). For every conversion P -> {T: rate}, from the class's
   `conversions` plus the spec's own (a spec entry for the same P replaces the class's), set w[P] = max(w[P], sum(rate * w[T])), then
   recompute s[P] = w[P] / budget[P]. It's a single pass. Rationale: a primary stat is never
   worth less than what it provably converts into. This applies the design's "ratio set by
   the math" as a floor, so it never contradicts every source's ordering at once.
6. Caps. For each stat, take the median of the `caps` values stated across sources (if any).
   Past the cap, the weight is 0.
7. Agreement. Turn each source into an order (weights sources sort by score, with equal
   scores tied). For every pair of sources sharing >= 3 stats, compute Kendall tau-b over the
   shared stats, then take the mean over valid pairs: mean >= 0.70 -> high; mean >= 0.40 ->
   medium; otherwise low. Fewer than 2 sources, or no valid pair, also gives low.
"""
from __future__ import annotations

import math
import statistics
from dataclasses import dataclass
from itertools import combinations

from .model import Dataset, Source


@dataclass(frozen=True)
class SpecResult:
    scores: dict[str, float]
    weights: dict[str, float]
    caps: dict[str, float]
    agreement: str
    source_names: list[str]
    standin_count: int
    source_weights: list[tuple[str, dict[str, float]]]


def rank_scores(order: list[list[str]]) -> dict[str, float]:
    n = sum(len(tier) for tier in order)
    out: dict[str, float] = {}
    pos = 1
    for tier in order:
        positions = range(pos, pos + len(tier))
        score = sum((n - p + 1) / n for p in positions) / len(tier)
        for stat in tier:
            out[stat] = score
        pos += len(tier)
    return out


def weight_scores(weights: dict[str, float], budget: dict[str, float]) -> dict[str, float]:
    raw = {k: v / budget[k] for k, v in weights.items()}
    top = max(raw.values(), default=0.0)
    if top <= 0:
        return {k: 0.0 for k in raw}
    return {k: v / top for k, v in raw.items()}


def combine(per_source: list[dict[str, float]]) -> dict[str, float]:
    n = len(per_source)
    stats = {k for s in per_source for k in s}
    return {k: sum(s.get(k, 0.0) for s in per_source) / n for k in stats}


def _tiers(order: list[list[str]]) -> dict[str, int]:
    return {stat: i for i, tier in enumerate(order) for stat in tier}


def kendall_tau_b(a: list[list[str]], b: list[list[str]]) -> float | None:
    """Tie-corrected tau-b over stats shared by both orders (tiers are tied ranks).

    None when fewer than 3 stats are shared or a denominator is zero (all tied)."""
    ra, rb = _tiers(a), _tiers(b)
    shared = sorted(set(ra) & set(rb))
    if len(shared) < 3:
        return None
    conc = disc = ties_a = ties_b = 0
    for x, y in combinations(shared, 2):
        da, db = ra[x] - ra[y], rb[x] - rb[y]
        if da == 0:
            ties_a += 1
        if db == 0:
            ties_b += 1
        if da and db:
            if (da > 0) == (db > 0):
                conc += 1
            else:
                disc += 1
    n0 = len(shared) * (len(shared) - 1) // 2
    denom = math.sqrt((n0 - ties_a) * (n0 - ties_b))
    if denom == 0:
        return None
    return (conc - disc) / denom


def _order_of(source: Source, budget: dict[str, float]) -> list[list[str]]:
    if source.kind == "rank":
        return source.order
    scores = weight_scores(source.weights, budget)
    groups: dict[float, list[str]] = {}
    for stat, s in scores.items():
        groups.setdefault(round(s, 12), []).append(stat)
    return [groups[s] for s in sorted(groups, reverse=True)]


def agreement(sources: list[Source], budget: dict[str, float]) -> str:
    orders = [_order_of(s, budget) for s in sources]
    taus = [t for a, b in combinations(orders, 2)
            if (t := kendall_tau_b(a, b)) is not None]
    if not taus:
        return "low"
    mean = sum(taus) / len(taus)
    if mean >= 0.70:
        return "high"
    if mean >= 0.40:
        return "medium"
    return "low"


def _source_scores(source: Source, budget: dict[str, float]) -> dict[str, float]:
    """Steps 1-2 for one source."""
    if source.kind == "rank":
        return rank_scores(source.order)
    return weight_scores(source.weights, budget)


def _weigh_and_floor(scores: dict[str, float], budget: dict[str, float],
                     conversions: dict[str, dict[str, float]]
                     ) -> tuple[dict[str, float], dict[str, float]]:
    """Steps 4-5: per-point weights (score x budget), then the game-math floor.

    Shared by the consensus and by each source's own weights. Returns (scores, weights)."""
    scores = dict(scores)
    weights = {k: s * budget[k] for k, s in scores.items()}
    for primary, targets in conversions.items():
        floor = sum(rate * weights.get(t, 0.0) for t, rate in targets.items())
        weights[primary] = max(weights.get(primary, 0.0), floor)
        scores[primary] = weights[primary] / budget[primary]
    return scores, weights


def build_spec(ds: Dataset, spec_id: str) -> SpecResult:
    spec = ds.specs[spec_id]
    sources = ds.sources[spec_id]
    budget = {k: st.budget for k, st in ds.stats.items()}
    conversions = {**ds.classes[spec.cls].conversions, **(spec.conversions or {})}

    per_source = [_source_scores(s, budget) for s in sources]
    scores, weights = _weigh_and_floor(combine(per_source), budget, conversions)
    # Each source's own per-point weights: same steps 1-2, 4-5; no averaging, no caps.
    source_weights = [(s.name, _weigh_and_floor(ps, budget, conversions)[1])
                      for s, ps in zip(sources, per_source)]

    stated: dict[str, list[float]] = {}
    for s in sources:
        for stat, v in s.caps.items():
            stated.setdefault(stat, []).append(v)
    caps = {stat: statistics.median(vals) for stat, vals in stated.items()}

    return SpecResult(scores, weights, caps, agreement(sources, budget),
                      [s.name for s in sources], sum(1 for s in sources if s.standin),
                      source_weights)
