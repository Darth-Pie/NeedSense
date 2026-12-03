"""Per-spec stat weights from one source: Pawn Forever's generated Weights.lua.

For each band (leveling, max) of a spec:
1. Map the upstream stat names to ours (pawn_forever.map_stats).
2. Score per budget point: s = weight / budget, divided by the largest such value among the
   stats that set the scale. Weapon DPS (melee and ranged) and armor are not on the per-point
   scale of the others (a weapon's DPS and a piece's armor are large numbers), so they never
   set it.
3. Per-point weight: w = s * budget.
4. Game-math floor: for every conversion P -> {T: rate}, from the class's `conversions` plus
   the spec's own (a spec entry for the same P replaces the class's), set
   w[P] = max(w[P], sum(rate * w[T])), then recompute s[P] = w[P] / budget[P]. One pass.
   A primary stat is never worth less than what it provably converts into.
5. Plain hit and crit for spell specs: Forever items word hit and crit one way ("Improves
   your chance to hit by 1%"), on caster gear too, so a `spell_ratings` spec gets
   HIT = SPELL_HIT and CRIT = SPELL_CRIT (weight and score). This runs after the floor, so a
   conversion into melee crit (druid AGI -> CRIT) is not raised by a caster's spell crit.
Caps come from the spec's own entry in specs.toml; a spell spec's SPELL_HIT cap also caps HIT.
Agreement is always "medium": there is a single source, so there is nothing to compare.
"""
from __future__ import annotations

from dataclasses import dataclass

from .model import Dataset
from .pawn_forever import map_stats

SCALE_EXEMPT = frozenset({"WEAPON_DPS", "RANGED_DPS", "ARMOR", "ARMOR_BONUS"})
# Step 5: the spell key a spell spec is weighed by -> the key the item's plain line is read as.
PLAIN_LINE = {"SPELL_HIT": "HIT", "SPELL_CRIT": "CRIT"}


@dataclass(frozen=True)
class SpecResult:
    scores: dict[str, float]
    weights: dict[str, float]
    leveling_scores: dict[str, float]
    leveling_weights: dict[str, float]
    caps: dict[str, float]
    agreement: str


def band_scores(weights: dict[str, float], budget: dict[str, float]) -> dict[str, float]:
    raw = {k: v / budget[k] for k, v in weights.items()}
    top = max((v for k, v in raw.items() if k not in SCALE_EXEMPT), default=0.0)
    if top <= 0:
        return {k: 0.0 for k in raw}
    return {k: v / top for k, v in raw.items()}


def _weigh_and_floor(scores: dict[str, float], budget: dict[str, float],
                     conversions: dict[str, dict[str, float]]
                     ) -> tuple[dict[str, float], dict[str, float]]:
    """Steps 3-4: per-point weights (score x budget), then the game-math floor.

    Returns (scores, weights)."""
    scores = dict(scores)
    weights = {k: s * budget[k] for k, s in scores.items()}
    for primary, targets in conversions.items():
        floor = sum(rate * weights.get(t, 0.0) for t, rate in targets.items())
        weights[primary] = max(weights.get(primary, 0.0), floor)
        scores[primary] = weights[primary] / budget[primary]
    return scores, weights


def build_spec(ds: Dataset, spec_id: str) -> SpecResult:
    spec = ds.specs[spec_id]
    budget = {k: st.budget for k, st in ds.stats.items()}
    conversions = {**ds.classes[spec.cls].conversions, **(spec.conversions or {})}
    bands = ds.upstream.bands[(spec.cls, spec.upstream_spec_id)]

    def one(band: str) -> tuple[dict[str, float], dict[str, float]]:
        mapped = map_stats(bands[band], spec.spell_ratings)
        scores, weights = _weigh_and_floor(band_scores(mapped, budget), budget, conversions)
        if spec.spell_ratings:
            _mirror_plain_lines(scores)
            _mirror_plain_lines(weights)
        return scores, weights

    scores, weights = one("max")
    leveling_scores, leveling_weights = one("leveling")
    caps = dict(spec.caps)
    if spec.spell_ratings:
        _mirror_plain_lines(caps)
    return SpecResult(scores, weights, leveling_scores, leveling_weights, caps, "medium")


def _mirror_plain_lines(table: dict[str, float]) -> None:
    """Step 5, in place: give the plain hit and crit keys their spell key's value."""
    for spell, plain in PLAIN_LINE.items():
        if spell in table:
            table[plain] = table[spell]
