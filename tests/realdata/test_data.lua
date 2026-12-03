local lu = require("luaunit")

-- Checks on the generated data itself.
TestRealData = {}

-- Every alias can be typed as `!ns <alias>` and resolves to its own spec
-- (LootSpec.ParseChat reads one word, so an alias with a space never could).
function TestRealData:test_every_alias_can_be_typed()
  local specs = NS.Data.Specs
  local data = { Stats = NS.Data.Stats, Classes = NS.Data.Classes, Specs = specs }
  for id, spec in pairs(specs) do
    for _, alias in ipairs(spec.aliases or {}) do
      local word = NS.LootSpec.ParseChat("!ns " .. alias)
      lu.assertEquals(word, alias, id .. ": alias '" .. alias .. "' cannot be typed")
      lu.assertEquals(NS.LootSpec.FromAlias(spec.class, word, data), id, id .. ": " .. alias)
      -- !ns help, !ns ? and !ns auto mean something else, so no alias may be one of them
      lu.assertEquals(NS.LootSpec.ChatRequest("!ns " .. alias), "spec", id .. ": alias '" .. alias .. "' is reserved")
    end
  end
end

-- Run 4 (Coldspire Staff): a caster's own spell school is worth a point of spell
-- damage (statdata/specs.toml, school floors), so a Frost-damage staff fits Frost.
function TestRealData:test_own_school_counts_as_spell_damage()
  local specs = NS.Data.Specs
  local own = {
    MAGE_ARCANE = { "ARCANE" }, MAGE_FIRE = { "FIRE" }, MAGE_FROST = { "FROST" },
    PRIEST_SHADOW = { "SHADOW" }, WARLOCK_AFFLICTION = { "SHADOW" },
    WARLOCK_DEMONOLOGY = { "SHADOW" }, WARLOCK_DESTRUCTION = { "SHADOW" },
    SHAMAN_ELEMENTAL = { "NATURE" }, DRUID_BALANCE = { "NATURE", "ARCANE" },
  }
  for id, schools in pairs(own) do
    local w = specs[id].weights
    for _, school in ipairs(schools) do
      local stat = school .. "_SPELL_DAMAGE"
      lu.assertTrue((w[stat] or 0) >= w.SPELL_DAMAGE - 1e-9, id .. ": " .. stat)
    end
  end
  -- the staff from run 4: +13 Frost Resistance (not read) and Frost damage +32
  local fit = NS.Fit.StatFit({ FROST_SPELL_DAMAGE = 32, WEAPON_DPS = 15.1 }, specs.MAGE_FROST, NS.Data)
  lu.assertTrue(fit >= NS.Defaults.minStatFit, "Coldspire Staff fit for Frost: " .. tostring(fit))
end

-- Pawn Forever gives every spec a max-level band and a leveling band (read below
-- Defaults.maxLevel): both weights and per-budget scores, none empty.
function TestRealData:test_every_spec_has_both_bands()
  local n = 0
  for id, spec in pairs(NS.Data.Specs) do
    n = n + 1
    for _, field in ipairs({ "weights", "scores", "levelingWeights", "levelingScores" }) do
      lu.assertEquals(type(spec[field]), "table", id .. "." .. field)
      lu.assertNotNil(next(spec[field]), id .. "." .. field .. " is empty")
    end
  end
  lu.assertTrue(n > 0)
end

-- The !ns whisper for every class: the spec words the spec promises for Druid,
-- and every line within the chat limit.
function TestRealData:test_help_reply_every_class()
  local data = NS.Data
  lu.assertStrContains(NS.Format.HelpReply({ guessed = true }, "DRUID", data)[1],
    " Spec words for Druid: balance, bear, cat, resto. ")
  for class in pairs(data.Classes) do
    local words = NS.LootSpec.ClassWords(class, data)
    lu.assertTrue(#words >= 1, class .. " has no spec words")
    for id, s in pairs(data.Specs) do
      if s.class == class then
        local lines = NS.Format.HelpReply({ specId = id, source = "user", guessed = false }, class, data)
        for _, line in ipairs(lines) do
          lu.assertTrue(#line <= NS.Defaults.maxLineBytes, class .. ": " .. line)
        end
      end
    end
  end
end
