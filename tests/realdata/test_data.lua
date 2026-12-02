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

-- The !ns whisper for every class: the spec words the spec promises for Druid,
-- and every line within the chat limit.
function TestRealData:test_help_reply_every_class()
  local data = NS.Data
  lu.assertEquals(NS.Format.HelpReply({ guessed = true }, "DRUID", data)[2],
    "[NeedSense] Spec words for Druid: balance, bear, cat, resto")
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
