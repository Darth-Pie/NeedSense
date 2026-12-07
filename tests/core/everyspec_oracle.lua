-- Test-only enumerator for the every-spec judge (design 6.1, acceptance 1).
-- A port of sim/lua/every.lua's judge, without its ordering shortcut, and of
-- allAssignments from sim/lua/test-every.lua: it tries EVERY assignment of
-- specs to the players who can use the item and runs the addon's own rules on
-- each (Rank.Evaluate, then Reputation.EvaluateBiggerUpgrade and
-- EvaluateNeedOnGreed). Slow on purpose; the addon never loads it.
--
-- Usage: local O = require("core.everyspec_oracle")(NS, data)
-- The runner loads only test_*.lua, so this file is a helper, not a test.
-- Task 3 adds exemptAny (controller ruling P1), rule2Run (rule 2's oracle:
-- every assignment held fixed for a whole run) and seeded runs.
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
  -- as in the snapshot, except that a user whose gear is out of date
  -- (gearStale) is not inspected, as EverySpec's scan reads him (final
  -- review C1). Every user of an item reaches the rules through this copy.
  local function as(p, s)
    local c = {}
    for k, v in pairs(p) do c[k] = v end
    c.lootSpec, c.talentSpec, c.lootSpecSource = s, s, "talents"
    c.roleUnclear, c.candidateSpecs = false, { s }
    if p.gearStale then c.inspected = false end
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

  -- Master-loot design 4.2, an award to a recipient who cannot use the item:
  -- { bad = bool, results = { { spec = entry|nil, build = entry|nil, pass =
  -- bool }, ... } }, one result per assignment. spec / build: the first
  -- entries of the verdict's lists (the recipient, a non-user, is never in
  -- them); pass: the verdict is complete, both exist and both pass
  -- Reputation.AwardReading with the verdict's consensus margin. bad: some
  -- assignment exists and every one passes; false when the recipient can use
  -- the item or is not in `players` (rule 1 judges a user: O.judge).
  function O.award(item, players, recipientGuid)
    local res = { bad = false, results = {} }
    local recipient
    for _, p in ipairs(players) do
      if p.guid == recipientGuid then recipient = p break end
    end
    if not recipient or canUse(recipient, item) then return res end
    O.allAssignments(players, item, {}, function(list)
      local verdict = NS.Rank.Evaluate(item, list, data)
      local r = { pass = false }
      if not verdict.unscored and #verdict.unchecked == 0 then
        r.spec, r.build = verdict.bySpec[1], verdict.byBuild[1]
        local margin = NS.Rank.ConsensusMargin(verdict.bySpec, data)
        r.pass = r.spec ~= nil and r.build ~= nil and NS.Reputation.AwardReading(r.spec, data, margin)
          and NS.Reputation.AwardReading(r.build, data, margin)
      end
      res.results[#res.results + 1] = r
      return false
    end)
    res.bad = #res.results > 0
    for _, r in ipairs(res.results) do
      if not r.pass then res.bad = false end
    end
    return res
  end

  -- The evidence of a bad award (O.award): the spec-list first entry that
  -- comes last in Rank.Before order over all assignments. nil when not bad.
  function O.awardEvidence(o)
    if not o.bad then return nil end
    local best = nil
    for _, r in ipairs(o.results) do
      if best == nil or NS.Rank.Before(best, r.spec) then best = r.spec end
    end
    return best
  end

  -- True when some assignments give `key` and some do not.
  function O.mixed(o, key)
    local yes, no = false, false
    for _, r in ipairs(o.results) do
      if r[key] then yes = true else no = true end
    end
    return yes and no
  end

  -- True when, with the roller held at one spec, some assignments of the
  -- OTHER users' specs give `key` and some do not.
  function O.mixedAcrossOthers(o, key)
    local by = {}
    for _, r in ipairs(o.results) do
      local s = r.roller.lootSpec
      by[s] = by[s] or {}
      if r[key] then by[s].yes = true else by[s].no = true end
    end
    for _, b in pairs(by) do
      if b.yes and b.no then return true end
    end
    return false
  end

  -- Controller ruling P1: true when some assignment of the other users' specs,
  -- with the roller as `specId`, makes the roll exempt
  -- (Reputation.IsExempt on that assignment's Rank.Evaluate verdict).
  function O.exemptAny(item, players, rollerGuid, specId)
    local fixed = {}
    for j, p in ipairs(players) do
      if p.guid == rollerGuid then fixed[j] = specId end
    end
    return O.allAssignments(players, item, fixed, function(list)
      return NS.Reputation.IsExempt(rollerGuid, NS.Rank.Evaluate(item, list, data))
    end)
  end

  -- Rule 2's oracle (acceptance 1). `needs` = { { item, players, rollerGuid },
  -- ... }, the same players (by GUID, in the same order) in every Need. Every
  -- assignment of specs to those players is held fixed for the whole run:
  -- each Need goes, in order, through a fresh addon Reputation.NewRun() with
  -- Reputation.EvaluateRoll on the copies (users of that Need's item shown as
  -- their assigned spec, the others as they are). Returns { [key] = {
  -- fireAt = i|nil, absorbedAt = i|nil } }, key "guid=spec;..." in player
  -- order: fireAt is the Need on which the roller's run.fired turned true,
  -- absorbedAt the same Need when its returned offense was not TWO_SPECS
  -- (rule 1 or 3 took the roll).
  function O.rule2Run(needs, runData, ctx)
    assert(runData == data, "rule2Run: build the oracle with the same data")
    ctx = ctx or {}
    local cast = needs[1].players
    local out, pick = {}, {}
    local function play()
      local run, res = NS.Reputation.NewRun(), {}
      for i, need in ipairs(needs) do
        local copies, rollerIndex = {}, nil
        for j, p in ipairs(need.players) do
          assert(p.guid == cast[j].guid, "rule2Run: the same players in every Need")
          if canUse(p, need.item) then copies[j] = as(p, pick[j]) else copies[j] = p end
          if p.guid == need.rollerGuid then rollerIndex = j end
        end
        local guid = need.rollerGuid
        local was = run.fired[guid]
        local verdict = NS.Rank.Evaluate(need.item, copies, data)
        local off = NS.Reputation.EvaluateRoll(run, copies[rollerIndex], false, need.item, copies, verdict, data, ctx)
        if not was and run.fired[guid] then
          res.fireAt = i
          if not (off and off.type == "TWO_SPECS") then res.absorbedAt = i end
        end
      end
      return res
    end
    local function walk(k)
      if k > #cast then
        local parts = {}
        for j, p in ipairs(cast) do parts[j] = p.guid .. "=" .. pick[j] end
        out[table.concat(parts, ";")] = play()
        return
      end
      for _, s in ipairs(O.specsOf(cast[k].class)) do
        pick[k] = s
        walk(k + 1)
      end
    end
    walk(1)
    return out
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
  -- Seeded runs (rule 2): real gains under the 15% line, so that a Need is
  -- often stored (someone else gains really) without being a possible rule-1
  -- offense; empty slots and unscaled old items still give big ones.
  local RUN_GAINS = { -0.1, 0.03, 0.07, 0.08, 0.1, 0.12, 0.13 }

  local classes = {}
  for c in pairs(byClass) do
    if data.Classes[c] then classes[#classes + 1] = c end
  end
  table.sort(classes)

  -- Stats some spec values (score >= buildLowScore), weapon damage and base
  -- armor aside: the pool and, per spec, the item "themes". own[id]: the
  -- stats spec id values and no other spec of its class does (seeded runs).
  local pool, themes, own, everyOf = {}, {}, {}, {}
  do
    local seen, ids, valuedBy = {}, {}, {}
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
      valuedBy[id] = valued
      if #valued > 0 then themes[#themes + 1] = valued end
    end
    for stat in pairs(seen) do pool[#pool + 1] = stat end
    table.sort(pool)
    local function values(id, stat)
      for _, s in ipairs(valuedBy[id]) do
        if s == stat then return true end
      end
      return false
    end
    for _, id in ipairs(ids) do
      own[id] = {}
      for _, stat in ipairs(valuedBy[id]) do
        local shared = false
        for _, other in ipairs(byClass[data.Specs[id].class]) do
          if other ~= id and values(other, stat) then shared = true end
        end
        if not shared then own[id][#own[id] + 1] = stat end
      end
    end
    -- everyOf[class]: the stats every spec of the class values.
    for class, specs in pairs(byClass) do
      everyOf[class] = {}
      for _, stat in ipairs(pool) do
        local all = true
        for _, id in ipairs(specs) do
          if not values(id, stat) then all = false end
        end
        if all then everyOf[class][stat] = true end
      end
    end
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
  -- `gains` (seeded runs): the scale list, fewer empty slots, scaled more often.
  local function oldItem(r, item, equip, mixed, gains)
    local u = r.float()
    if u < (gains and 0.05 or 0.1) then return nil end -- an empty slot
    local stats
    if u < (mixed and 0.35 or gains and 0.85 or 0.65) then
      local g = r.pick(gains or GAINS)
      stats = {}
      for k, v in pairs(item.stats) do stats[k] = v / (1 + g) end
    else
      stats = randomStats(r, r.int(3))
      if item.stats.WEAPON_DPS then stats.WEAPON_DPS = 20 + r.int(40) end
    end
    return { name = "Old " .. equip, slot = item.slot, stats = stats, quality = 3, reqLevel = 58 }
  end

  -- `cast` (seeded runs): { class, level, inspected } kept for the whole run.
  -- Without it the draws are exactly as before, so seeded groups do not change.
  local function newPlayer(r, g, i, item, cast)
    local class = cast and cast.class or r.pick(classes)
    local specs = byClass[class]
    local p = {
      guid = ("G%d-%d"):format(g, i), name = ("N%03d%d"):format(g, i), class = class,
      level = r.chance(0.9) and 60 or 45, inspected = not r.chance(0.03),
      lootSpec = r.pick(specs), lootSpecSource = r.pick({ "talents", "declared", "default" }),
      roleUnclear = false, candidateSpecs = {}, equipped = {},
    }
    if cast then p.level, p.inspected = cast.level, cast.inspected end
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
      local old = oldItem(r, item, equip, kit ~= nil, cast and RUN_GAINS)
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
  -- players (default 2 to 5) from the data's classes. opts.nonUser (master
  -- loot): one more player, inspected and level 60, of a class that cannot use
  -- the item at level 60, appended to each group (none when every class can).
  -- Without it the draws are exactly as before, so seeded groups do not change.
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
      if opts.nonUser then
        local cannot = {}
        for _, c in ipairs(classes) do
          local probe = { guid = "probe", class = c, level = 60, inspected = true, equipped = {} }
          if not canUse(probe, item) then cannot[#cannot + 1] = c end
        end
        if #cannot > 0 then
          local i = #players + 1
          local c = r.pick(cannot)
          players[i] = { guid = ("G%d-%d"):format(g, i), name = ("N%03d%d"):format(g, i), class = c, level = 60,
            inspected = true, lootSpec = O.specsOf(c)[1], lootSpecSource = "talents", roleUnclear = false,
            candidateSpecs = {}, equipped = {} }
        end
      end
      out[g] = { item = item, players = players }
    end
    return out
  end

  -- The stats that roller spec s values alone in its class and every spec of
  -- `class` values: an item carrying only these is for s alone among the
  -- roller's specs, and a real upgrade for that class under every spec when
  -- its gain is.
  local function backing(s, class)
    local out = {}
    for _, stat in ipairs(own[s]) do
      if everyOf[class][stat] then out[#out + 1] = stat end
    end
    return out
  end

  -- n seeded runs for rule 2, each { rollerGuid, needs = { { item, players,
  -- rollerGuid }, ... } }: opts.minNeeds to opts.maxNeeds Needs (default 2 to
  -- 5) by the run's first player, among opts.minPlayers to opts.maxPlayers
  -- players (default 2 to 3) of opts.classes (default every class). GUID,
  -- name, class, level and inspected hold for the whole run; each Need is a
  -- new item the roller can use, with everyone's gear for it drawn afresh
  -- (scaled old items from RUN_GAINS).
  -- Rule 2 under every spec needs Needs for different specs of the roller
  -- that someone else gains from under every spec of theirs, so half the
  -- casts are shaped: a roller with two specs some class backs (backing),
  -- and one such class for each. Most items are then neck or finger pieces
  -- carrying backed stats of one roller spec; the rest are plain newItem ones.
  function O.runs(seed, n, runData, opts)
    assert(runData == data, "runs: build the oracle with the same data")
    opts = opts or {}
    local from = opts.classes or classes
    local lo, hi = opts.minPlayers or 2, opts.maxPlayers or 3
    local nlo, nhi = opts.minNeeds or 2, opts.maxNeeds or 5
    -- per class in `from`: its specs that a class in `from` backs, each with
    -- those classes
    local backers, shapedRollers = {}, {}
    for _, c in ipairs(from) do
      backers[c] = {}
      for _, s in ipairs(byClass[c] or {}) do
        local hs = {}
        for _, h in ipairs(from) do
          if #backing(s, h) > 0 then hs[#hs + 1] = h end
        end
        if #hs > 0 then backers[c][#backers[c] + 1] = hs end
      end
      if #backers[c] >= 2 then shapedRollers[#shapedRollers + 1] = c end
    end
    local r = lcg(seed)
    local out = {}
    for g = 1, n do
      local classesOf = {}
      if #shapedRollers > 0 and hi >= 3 and r.chance(0.85) then
        local c = r.pick(shapedRollers)
        local b = backers[c]
        local first = r.int(#b)
        local second = (first + r.int(#b - 1) - 1) % #b + 1
        classesOf = { c, r.pick(b[first]), r.pick(b[second]) }
      else
        for i = 1, lo + r.int(hi - lo + 1) - 1 do classesOf[i] = r.pick(from) end
      end
      local cast = {}
      for i, c in ipairs(classesOf) do
        cast[i] = { class = c, level = r.chance(0.9) and 60 or 45, inspected = not r.chance(0.03) }
      end
      local rollerGuid = ("G%d-1"):format(g)
      local needs = {}
      for k = 1, nlo + r.int(nhi - nlo + 1) - 1 do
        local item, players
        for _ = 1, 100 do
          item = newItem(r, g .. "." .. k)
          -- the roller's specs the others back here, with the backed stats
          local wanted = {}
          for _, s in ipairs(byClass[cast[1].class]) do
            local stats, seen = {}, {}
            for i = 2, #cast do
              for _, stat in ipairs(backing(s, cast[i].class)) do
                if not seen[stat] then seen[stat] = true stats[#stats + 1] = stat end
              end
            end
            if #stats > 0 then wanted[#wanted + 1] = stats end
          end
          if #wanted > 0 and r.chance(0.9) then
            item.slot, item.armorType, item.weaponType = r.pick({ "NECK", "FINGER" }), nil, nil
            item.stats = randomStats(r, r.int(2), r.pick(wanted))
          end
          players = {}
          for i = 1, #cast do players[i] = newPlayer(r, g, i, item, cast[i]) end
          if canUse(players[1], item) then break end
          item = nil
        end
        assert(item, "runs: no item the roller can use")
        needs[k] = { item = item, players = players, rollerGuid = rollerGuid }
      end
      out[g] = { rollerGuid = rollerGuid, needs = needs }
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
  -- rule1MixedOthers, mismatches = { text, ... } }: rule1 / rule3 count the
  -- oracle's offenses, mixed the cases where some assignments give a rule and
  -- others do not, rule1MixedOthers the cases where rule 1 is mixed with the
  -- roller held at one spec (O.mixedAcrossOthers). A mismatch is a
  -- disagreement on either rule, on an offense's evidence (O.evidence), or a
  -- judge that changed the players.
  -- With possibleFn(item, players, rollerGuid) (EverySpec.Possible), also
  -- possibleTrue / possibleFalse (cases where some assignment gives rule 1 or
  -- rule 3 / none does), possibleUnsound (Possible false where some
  -- assignment gives one: ruling 1 broken, never allowed) and possibleDiffers
  -- (every disagreement, either direction). Possible may say true where no
  -- assignment gives one (split lists, test_possible_overapproximates_split_lists),
  -- so possibleDiffers empty is a guard on the generated shapes only.
  function O.compare(groups, judgeFn, ctx, possibleFn)
    local out = { cases = 0, rule1 = 0, rule3 = 0, mixed = 0, rule1MixedOthers = 0, mismatches = {},
      possibleTrue = 0, possibleFalse = 0, possibleUnsound = {}, possibleDiffers = {} }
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
          if O.mixedAcrossOthers(o, "rule1") then out.rule1MixedOthers = out.rule1MixedOthers + 1 end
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
          if possibleFn then
            local some = false
            for _, r in ipairs(o.results) do
              if r.rule1 or r.rule3 then some = true break end
            end
            if some then out.possibleTrue = out.possibleTrue + 1 else out.possibleFalse = out.possibleFalse + 1 end
            local got = possibleFn(item, players, p.guid)
            if sig(players) ~= before then bad(where, "Possible changed the players") end
            if got ~= some then
              local text = ("%s: Possible %s, some assignment's offense %s"):format(where, tostring(got), tostring(some))
              out.possibleDiffers[#out.possibleDiffers + 1] = text
              if some then out.possibleUnsound[#out.possibleUnsound + 1] = text end
            end
          end
        end
      end
    end
    return out
  end

  return O
end
