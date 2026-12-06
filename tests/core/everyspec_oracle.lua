-- Test-only enumerator for the every-spec judge (design 6.1, acceptance 1).
-- A port of sim/lua/every.lua's judge, without its ordering shortcut, and of
-- allAssignments from sim/lua/test-every.lua: it tries EVERY assignment of
-- specs to the players who can use the item and runs the addon's own rules on
-- each (Rank.Evaluate, then Reputation.EvaluateBiggerUpgrade and
-- EvaluateNeedOnGreed). Slow on purpose; the addon never loads it.
--
-- Usage: local O = require("core.everyspec_oracle")(NS, data)
-- The runner loads only test_*.lua, so this file is a helper, not a test.
-- Task 3 adds exemptAny (controller ruling P1).
return function(NS, data)
  local O = {}

  -- Sorted spec ids per class.
  local byClass = {}
  do
    local ids = {}
    for id in pairs(data.Specs) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
      local c = data.Specs[id].class
      byClass[c] = byClass[c] or {}
      table.insert(byClass[c], id)
    end
  end

  function O.specsOf(class) return byClass[class] or {} end

  -- A copy of `p` whose talents show spec `s` (design 6.1): everything else
  -- as in the snapshot.
  local function as(p, s)
    local c = {}
    for k, v in pairs(p) do c[k] = v end
    c.lootSpec, c.talentSpec, c.lootSpecSource = s, s, "talents"
    c.roleUnclear, c.candidateSpecs = false, { s }
    return c
  end
  O.as = as

  local function canUse(p, item) return NS.Eligibility.CanUse(p, item, data) end

  -- Reputation.lua's local firstOther: the first entry that is not the roller
  -- and not role-unclear.
  local function firstOther(list, guid)
    for _, e in ipairs(list or {}) do
      if e.player.guid ~= guid and not e.player.roleUnclear then return e end
    end
    return nil
  end

  -- Every assignment of specs to the users of `item`, those in `fixed`
  -- ({ [index] = spec }) held. fn(list) gets the group with each user replaced
  -- by its copy (the others as they are); fn returning true stops the walk.
  function O.allAssignments(players, item, fixed, fn)
    local users, pick = {}, {}
    for j, p in ipairs(players) do
      if canUse(p, item) then users[#users + 1] = j end
    end
    local function walk(k)
      if k > #users then
        local list = {}
        for j, p in ipairs(players) do
          if pick[j] then list[j] = as(p, pick[j]) else list[j] = p end
        end
        return fn(list)
      end
      local j = users[k]
      for _, s in ipairs(fixed[j] and { fixed[j] } or O.specsOf(players[j].class)) do
        pick[j] = s
        if walk(k + 1) then return true end
      end
      return false
    end
    return walk(1)
  end

  -- { rule1 = bool, rule3 = bool, results = { per assignment } }. rule1 /
  -- rule3: every assignment gives that offense (false when there is none:
  -- the roller cannot use the item, or a user's class has no spec). Each
  -- result: { rule1 = offense|nil, rule3 = offense|nil, firstOther = the
  -- roller's first other in the spec list, copies = the group, roller = the
  -- roller's copy, verdict = Rank.Evaluate's }.
  function O.judge(item, players, rollerGuid, ctx)
    local res = { rule1 = false, rule3 = false, results = {} }
    local rollerIndex
    for j, p in ipairs(players) do
      if p.guid == rollerGuid then rollerIndex = j break end
    end
    if not rollerIndex or not canUse(players[rollerIndex], item) then return res end
    O.allAssignments(players, item, {}, function(list)
      local verdict = NS.Rank.Evaluate(item, list, data)
      local roller = list[rollerIndex]
      res.results[#res.results + 1] = {
        rule1 = NS.Reputation.EvaluateBiggerUpgrade(roller, false, verdict, data, ctx),
        rule3 = NS.Reputation.EvaluateNeedOnGreed(roller, false, list, verdict, data, ctx),
        firstOther = firstOther(verdict.bySpec, rollerGuid),
        copies = list, roller = roller, verdict = verdict,
      }
      return false
    end)
    local n = #res.results
    res.rule1, res.rule3 = n > 0, n > 0
    for _, r in ipairs(res.results) do
      if not r.rule1 then res.rule1 = false end
      if not r.rule3 then res.rule3 = false end
    end
    return res
  end

  -- True when some assignments give `key` and some do not.
  function O.mixed(o, key)
    local yes, no = false, false
    for _, r in ipairs(o.results) do
      if r[key] then yes = true else no = true end
    end
    return yes and no
  end

  -- The evidence design 6.1 asks for, read off the oracle's assignments (a
  -- rule-1 or rule-3 offense under every one). Rule 1: best = the first other
  -- that comes last in Rank.Before order over all assignments; rollerGain =
  -- the largest value rule 1 judged for the roller (Rule1Reading's
  -- rollerValue / rollerHigh against that assignment's first other), nil when
  -- the roller's consensus is an empty slot in some assignment; why = "armor"
  -- when a tier-2 roller met only tier-1 first others, else "fit" when the
  -- roller's raw gain is real in some assignment, else nil. Rule 3:
  -- rollerGain = the largest of the assignments' own.
  function O.evidence(o, item)
    local out = {}
    if o.rule1 then
      local best, gain, emptySlot, allTier1, fit = nil, nil, false, true, false
      local tier2
      for _, r in ipairs(o.results) do
        local e = r.firstOther
        if best == nil or NS.Rank.Before(best, e) then best = e end
        if e.tier ~= 1 then allTier1 = false end
        tier2 = NS.Eligibility.Tier(r.roller, item, data) == 2
        local margin = NS.Rank.ConsensusMargin(r.verdict.bySpec, data)
        local rd = NS.Reputation.Rule1Reading(r.roller, item, data, nil, e, tier2, margin)
        local v = math.max(rd.rollerValue, rd.rollerHigh or rd.rollerValue)
        if gain == nil or v > gain then gain = v end
        if rd.gain.emptySlot then emptySlot = true end
        if NS.Fit.IsReal(rd.gain, nil) then fit = true end
      end
      local why = nil
      if tier2 and allTier1 then why = "armor" elseif fit then why = "fit" end
      if emptySlot then gain = nil end
      out.rule1 = { best = best, rollerGain = gain, why = why }
    end
    if o.rule3 then
      local gain = nil
      for _, r in ipairs(o.results) do
        local g = r.rule3.rollerGain
        if g ~= nil and (gain == nil or g > gain) then gain = g end
      end
      out.rule3 = { rollerGain = gain }
    end
    return out
  end

  -- ===== Seeded groups =====

  -- Park-Miller LCG (exact in doubles: 16807 x 2^31 < 2^53). Never math.random.
  local function lcg(seed)
    local m = 2147483647
    local state = seed % m
    if state <= 0 then state = state + m - 1 end
    local r = {}
    function r.float()
      state = (16807 * state) % m
      return (state - 1) / (m - 1)
    end
    function r.int(n) return math.floor(r.float() * n) + 1 end
    function r.pick(list) return list[r.int(#list)] end
    function r.chance(p) return r.float() < p end
    return r
  end

  local INTRINSIC = { WEAPON_DPS = true, RANGED_DPS = true, ARMOR = true, ARMOR_BONUS = true }
  local ARMOR_SLOTS = { "HEAD", "SHOULDER", "CHEST", "WAIST", "LEGS", "FEET", "WRIST", "HANDS" }
  local ARMOR_TYPES = { "CLOTH", "LEATHER", "MAIL", "PLATE" }
  local JEWELRY = { "NECK", "FINGER", "TRINKET", "BACK" }
  local WEAPONS = {
    { slot = "WEAPON_2H", types = { "STAFF", "MACE_2H", "SWORD_2H", "AXE_2H", "POLEARM" } },
    { slot = "WEAPON_1H", types = { "DAGGER", "SWORD_1H", "MACE_1H", "AXE_1H" } },
    { slot = "WEAPON_MH", types = { "DAGGER", "SWORD_1H", "MACE_1H" } },
    { slot = "SHIELD" },
  }
  local SAME_SLOT = { HEAD = true, SHOULDER = true, CHEST = true, WAIST = true, LEGS = true, FEET = true,
    WRIST = true, HANDS = true, NECK = true, BACK = true }
  -- Gains an old item scaled from the new one gives every spec that weighs
  -- one of its stats: many small ones (rule 3), some big ones (rule 1).
  local GAINS = { -0.1, 0, 0.01, 0.02, 0.03, 0.04, 0.07, 0.12, 0.2, 0.3, 0.5, 1.0 }

  local classes = {}
  for c in pairs(byClass) do
    if data.Classes[c] then classes[#classes + 1] = c end
  end
  table.sort(classes)

  -- Stats some spec values (score >= buildLowScore), weapon damage and base
  -- armor aside: the pool and, per spec, the item "themes".
  local pool, themes = {}, {}
  do
    local seen, ids = {}, {}
    for id in pairs(data.Specs) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
      local valued = {}
      for stat, w in pairs(data.Specs[id].weights or {}) do
        local def = data.Stats[stat]
        if def and def.budget and def.budget > 0 and not INTRINSIC[stat]
            and w / def.budget >= NS.Defaults.buildLowScore then
          valued[#valued + 1] = stat
          seen[stat] = true
        end
      end
      table.sort(valued)
      if #valued > 0 then themes[#themes + 1] = valued end
    end
    for stat in pairs(seen) do pool[#pool + 1] = stat end
    table.sort(pool)
  end

  local function amount(r, stat) return (5 + r.int(36)) / data.Stats[stat].budget end

  local function randomStats(r, n, from)
    local stats = {}
    for _ = 1, n do
      local stat = r.pick(from or pool)
      stats[stat] = (stats[stat] or 0) + amount(r, stat)
    end
    return stats
  end

  local function newItem(r, g)
    local item = { name = "Item " .. g, link = "[Item " .. g .. "]", quality = 4, reqLevel = 60, bop = true,
      unscoredEffect = false }
    local kind, weapon = r.float(), false
    if kind < 0.5 then
      item.slot, item.armorType = r.pick(ARMOR_SLOTS), r.pick(ARMOR_TYPES)
    elseif kind < 0.75 then
      item.slot = r.pick(JEWELRY)
      if item.slot == "BACK" then item.armorType = "CLOTH" end
    else
      local w = r.pick(WEAPONS)
      item.slot, weapon = w.slot, w.types ~= nil
      if w.types then item.weaponType = r.pick(w.types) end
    end
    if r.chance(0.7) then
      item.stats = randomStats(r, r.int(3), r.pick(themes))
    else
      item.stats = randomStats(r, r.int(3))
    end
    if weapon and r.chance(0.5) then item.stats.WEAPON_DPS = 20 + r.int(40) end
    if r.chance(0.04) then item.unscoredEffect = true end
    if r.chance(0.05) then item.setClass = r.pick(classes) end
    return item
  end

  -- The equip slots Gain.Compute reads for the item.
  local function equipSlots(item)
    if SAME_SLOT[item.slot] then return { item.slot } end
    if item.slot == "FINGER" then return { "FINGER1", "FINGER2" } end
    if item.slot == "TRINKET" then return { "TRINKET1", "TRINKET2" } end
    if item.slot == "SHIELD" then return { "OFFHAND" } end
    if item.slot == "WEAPON_1H" then return { "MAINHAND", "OFFHAND" } end
    return { "MAINHAND" }
  end

  -- `mixed`: less often scaled. A scaled old item gains the same under every
  -- profile, a build's boosted one included.
  local function oldItem(r, item, equip, mixed)
    local u = r.float()
    if u < 0.1 then return nil end -- an empty slot
    local stats
    if u < (mixed and 0.35 or 0.65) then
      local g = r.pick(GAINS)
      stats = {}
      for k, v in pairs(item.stats) do stats[k] = v / (1 + g) end
    else
      stats = randomStats(r, r.int(3))
      if item.stats.WEAPON_DPS then stats.WEAPON_DPS = 20 + r.int(40) end
    end
    return { name = "Old " .. equip, slot = item.slot, stats = stats, quality = 3, reqLevel = 58 }
  end

  local function newPlayer(r, g, i, item)
    local class = r.pick(classes)
    local specs = byClass[class]
    local p = {
      guid = ("G%d-%d"):format(g, i), name = ("N%03d%d"):format(g, i), class = class,
      level = r.chance(0.9) and 60 or 45, inspected = not r.chance(0.03),
      lootSpec = r.pick(specs), lootSpecSource = r.pick({ "talents", "declared", "default" }),
      roleUnclear = false, candidateSpecs = {}, equipped = {},
    }
    if r.chance(0.5) then p.talentSpec = r.pick(specs) end
    if r.chance(0.1) then p.roleUnclear, p.candidateSpecs = true, specs end
    -- now and then four pieces sharing a stat (below): a build, or off-spec
    -- evidence; often a stat the item carries, so the build reading differs
    local kit
    if r.chance(0.2) then
      kit = r.pick(pool)
      if r.chance(0.7) then
        local carried = {}
        for k in pairs(item.stats) do
          if not INTRINSIC[k] then carried[#carried + 1] = k end
        end
        table.sort(carried)
        if #carried > 0 then kit = r.pick(carried) end
      end
    end
    local slots = equipSlots(item)
    local taken = {}
    for _, equip in ipairs(slots) do
      local old = oldItem(r, item, equip, kit ~= nil)
      if old and kit and r.chance(0.5) then old.stats[kit] = (old.stats[kit] or 0) + amount(r, kit) end
      p.equipped[equip] = old
      taken[equip] = true
    end
    -- a two-hander makes an off-hand item incomparable
    if item.slot == "SHIELD" and r.chance(0.3) then
      p.equipped.MAINHAND = { name = "Old 2H", slot = "WEAPON_2H", stats = randomStats(r, 2), quality = 3, reqLevel = 58 }
    end
    if kit then
      local stat, n = kit, 0
      for _, equip in ipairs(ARMOR_SLOTS) do
        if n < 4 and not taken[equip] then
          local stats = randomStats(r, 1)
          stats[stat] = (stats[stat] or 0) + amount(r, stat)
          p.equipped[equip] = { name = "Kit " .. equip, slot = equip, stats = stats, quality = 3, reqLevel = 58 }
          n = n + 1
        end
      end
    end
    return p
  end

  -- n seeded groups { item, players } of opts.minPlayers to opts.maxPlayers
  -- players (default 2 to 5) from the data's classes.
  function O.groups(seed, n, groupData, opts)
    assert(groupData == data, "groups: build the oracle with the same data")
    opts = opts or {}
    local lo, hi = opts.minPlayers or 2, opts.maxPlayers or 5
    local r = lcg(seed)
    local out = {}
    for g = 1, n do
      local item = newItem(r, g)
      local players = {}
      for i = 1, lo + r.int(hi - lo + 1) - 1 do players[i] = newPlayer(r, g, i, item) end
      out[g] = { item = item, players = players }
    end
    return out
  end

  -- ===== Comparison over generated groups =====

  local function sig(players)
    local parts = {}
    for _, p in ipairs(players) do
      parts[#parts + 1] = table.concat({ tostring(p.guid), tostring(p.lootSpec), tostring(p.lootSpecSource),
        tostring(p.talentSpec), tostring(p.roleUnclear), table.concat(p.candidateSpecs or {}, ","),
        tostring(p.inspected) }, "|")
    end
    return table.concat(parts, ";")
  end

  local function near(a, b)
    if a == nil or b == nil then return a == b end
    if a == b then return true end
    return math.abs(a - b) <= 1e-9 * math.max(1, math.abs(a), math.abs(b))
  end

  -- Runs judgeFn(item, players, rollerGuid, ctx) against O.judge for every
  -- user of every group as roller. Returns { cases, rule1, rule3, mixed,
  -- mismatches = { text, ... } }: rule1 / rule3 count the oracle's offenses,
  -- mixed the cases where some assignments give a rule and others do not.
  -- A mismatch is a disagreement on either rule, on an offense's evidence
  -- (O.evidence), or a judge that changed the players.
  function O.compare(groups, judgeFn, ctx)
    local out = { cases = 0, rule1 = 0, rule3 = 0, mixed = 0, mismatches = {} }
    local function bad(where, text) out.mismatches[#out.mismatches + 1] = where .. ": " .. text end
    for g, grp in ipairs(groups) do
      local item, players = grp.item, grp.players
      for _, p in ipairs(players) do
        if canUse(p, item) then
          local where = ("group %d (%s), roller %s"):format(g, item.slot, p.guid)
          local o = O.judge(item, players, p.guid, ctx)
          local before = sig(players)
          local j = judgeFn(item, players, p.guid, ctx)
          if sig(players) ~= before then bad(where, "the judge changed the players") end
          out.cases = out.cases + 1
          if o.rule1 then out.rule1 = out.rule1 + 1 end
          if o.rule3 then out.rule3 = out.rule3 + 1 end
          if O.mixed(o, "rule1") or O.mixed(o, "rule3") then out.mixed = out.mixed + 1 end
          if (j.rule1 ~= nil) ~= o.rule1 then bad(where, "rule 1: judge " .. tostring(j.rule1 ~= nil) .. ", oracle " .. tostring(o.rule1)) end
          if (j.rule3 ~= nil) ~= o.rule3 then bad(where, "rule 3: judge " .. tostring(j.rule3 ~= nil) .. ", oracle " .. tostring(o.rule3)) end
          local ev = O.evidence(o, item)
          if j.rule1 and ev.rule1 then
            local a, b = j.rule1, ev.rule1
            if not (a.best.name == b.best.player.name and a.best.class == b.best.player.class
                and near(a.best.gainPct, b.best.gainPct) and a.best.emptySlot == b.best.emptySlot
                and a.best.zeroCurrent == b.best.zeroCurrent) then
              bad(where, ("rule 1 best: judge %s %s, oracle %s %s"):format(tostring(a.best.name), tostring(a.best.gainPct),
                tostring(b.best.player.name), tostring(b.best.gainPct)))
            end
            if not near(a.rollerGain, b.rollerGain) then
              bad(where, ("rule 1 rollerGain: judge %s, oracle %s"):format(tostring(a.rollerGain), tostring(b.rollerGain)))
            end
            if a.why ~= b.why then bad(where, ("rule 1 why: judge %s, oracle %s"):format(tostring(a.why), tostring(b.why))) end
          end
          if j.rule3 and ev.rule3 and not near(j.rule3.rollerGain, ev.rule3.rollerGain) then
            bad(where, ("rule 3 rollerGain: judge %s, oracle %s"):format(tostring(j.rule3.rollerGain), tostring(ev.rule3.rollerGain)))
          end
        end
      end
    end
    return out
  end

  return O
end
