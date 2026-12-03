local _, PF = ...
PF.Weights = {
  { class = "HUNTER", classID = 3, key = "marksmanship", specID = 2, label = "Marksmanship Forever",
    leveling = { Agility = 1.0, HitRating = 9.0, RangedDps = 14.0 },
    max = { Agility = 1.0, HitRating = 9.5, RangedDps = 14.0, MeleeDps = 0.05 } },
  { class = "HUNTER", classID = 3, key = "survival", specID = 3, label = "Survival Forever",
    leveling = { Agility = 1.0, HitRating = 9.0 },
    max = { Agility = 1.0, HitRating = 9.5 } },
  { class = "MAGE", classID = 8, key = "frost", specID = 3, label = "Frost Forever",
    leveling = { SpellDamage = 1.0, HitRating = 11.8 },
    max = { SpellDamage = 1.0, HitRating = 11.8, CritRating = 8.5 } },
}
