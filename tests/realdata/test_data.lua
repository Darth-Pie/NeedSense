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
    end
  end
end
