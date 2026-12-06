local lu = require("luaunit")

TestRepStore = {}

local DAY = 86400

local function R() return NS.RepStore end

-- A plain offense as the recorder would hand it over. `points` is set to a
-- wrong value on purpose: the store must compute it from `won`.
local function offense(time, won, extra)
  local o = { type = "BIGGER_UPGRADE", itemName = "Test Blade", itemLink = "[Test Blade]",
    time = time, instance = "Testhold", won = won, rollerGain = 1, best = 25,
    specSource = "every", points = 99 }
  for k, v in pairs(extra or {}) do o[k] = v end
  return o
end

local function newDb() return R().Init(nil) end

function TestRepStore:test_record_creates_and_weighs()
  local db = newDb()
  -- a stored player with another name and class, so a copy of the old values fails
  db.players.g1 = { name = "Oldname", class = "ROGUE", lastSeen = 5000,
    offenses = { offense(4000, true, { points = 1.0 }) } }
  local won = offense(6000, true)
  lu.assertTrue(R().Record(db, "g1", "Newname", "MAGE", won, 7000))
  lu.assertTrue(R().Record(db, "g2", "Other", "WARLOCK", offense(6500, false), 7100))
  lu.assertEquals(db.players.g1.name, "Newname")
  lu.assertEquals(db.players.g1.class, "MAGE")
  lu.assertEquals(db.players.g1.lastSeen, 7000)
  lu.assertEquals(#db.players.g1.offenses, 2)
  lu.assertEquals(db.players.g1.offenses[2].points, 1.0)
  lu.assertEquals(db.players.g2.offenses[1].points, 0.5)
  lu.assertEquals(db.players.g2.lastSeen, 7100)
  lu.assertEquals(db.players.g2.offenses[1].itemName, "Test Blade")
  -- a copy: the caller's table is untouched and not shared
  lu.assertEquals(won.points, 99)
  lu.assertNotIs(db.players.g1.offenses[2], won)
end

function TestRepStore:test_record_rejects_bad_input()
  local db = newDb()
  lu.assertFalse(R().Record(db, nil, "A", "MAGE", offense(1, true), 5))
  lu.assertFalse(R().Record(db, "g1", "A", "MAGE", "x", 5))
  lu.assertFalse(R().Record(db, "g1", "A", "MAGE", offense(1, true), nil))
  lu.assertEquals(next(db.players), nil)
end

function TestRepStore:test_refresh_never_creates()
  local db = newDb()
  db.players.g1 = { name = "Oldname", class = "ROGUE", lastSeen = 10,
    offenses = { offense(5, false, { points = 0.5 }) } }
  local members = {
    g1 = { guid = "g1", name = "Newname", class = "MAGE" },
    g2 = { guid = "g2", name = "Stranger", class = "PRIEST" },
  }
  R().Refresh(db, members, 500)
  lu.assertEquals(db.players.g1.name, "Newname")
  lu.assertEquals(db.players.g1.class, "MAGE")
  lu.assertEquals(db.players.g1.lastSeen, 500)
  lu.assertEquals(#db.players.g1.offenses, 1)
  lu.assertNil(db.players.g2)
  -- a member without a name or class does not blank the stored ones
  R().Refresh(db, { g1 = { guid = "g1" } }, 600)
  lu.assertEquals(db.players.g1.name, "Newname")
  lu.assertEquals(db.players.g1.class, "MAGE")
  lu.assertEquals(db.players.g1.lastSeen, 600)
end

function TestRepStore:test_caps_evict_oldest_but_not_the_one_just_written()
  local db = newDb()
  local max = NS.Defaults.repMaxPlayers
  lu.assertEquals(max, 500)
  for i = 1, max do
    R().Record(db, "g" .. i, "P" .. i, "MAGE", offense(100, false), 1000 + i)
  end
  local function count() local n = 0; for _ in pairs(db.players) do n = n + 1 end; return n end
  lu.assertEquals(count(), max)
  -- the new record's `now` is older than many stored lastSeen values
  R().Record(db, "gnew", "New", "MAGE", offense(100, true), 1250)
  lu.assertEquals(count(), max)
  lu.assertNotNil(db.players.gnew)
  lu.assertNil(db.players.g1) -- the oldest lastSeen went
  lu.assertNotNil(db.players.g2)
  -- a record older than every stored lastSeen is still kept; the oldest other goes
  R().Record(db, "goldest", "Oldest", "MAGE", offense(100, true), 1)
  lu.assertEquals(count(), max)
  lu.assertNotNil(db.players.goldest)
  lu.assertNil(db.players.g2)
  lu.assertNotNil(db.players.g3)
  -- a hand-added note is a write too: same cap, same protection
  lu.assertTrue(R().AddNote(db, "gnote", "Noted", "ROGUE", "watch this one", 0))
  lu.assertEquals(count(), max)
  lu.assertNotNil(db.players.gnote)
  lu.assertNil(db.players.goldest) -- now the oldest other
  lu.assertNotNil(db.players.g3)
end

function TestRepStore:test_offense_cap_20()
  local db = newDb()
  lu.assertEquals(NS.Defaults.repMaxOffenses, 20)
  -- recorded newest first: the oldest offenses are the LAST written
  for t = 124, 100, -1 do
    R().Record(db, "g1", "A", "MAGE", offense(t, false), 9999)
  end
  local list = db.players.g1.offenses
  lu.assertEquals(#list, 20)
  local lo, hi = math.huge, 0
  for _, o in ipairs(list) do
    if o.time < lo then lo = o.time end
    if o.time > hi then hi = o.time end
  end
  lu.assertEquals(lo, 105)
  lu.assertEquals(hi, 124)
end

function TestRepStore:test_fade_keeps_noted_player()
  local db = newDb()
  local now = 400 * DAY
  local window = 90 * DAY
  db.players.old = { name = "Old", class = "MAGE", lastSeen = now,
    offenses = { offense(now - window - 5, true, { points = 1.0 }) } }
  db.players.noted = { name = "Noted", class = "MAGE", lastSeen = now, note = "ninja",
    offenses = { offense(now - window - 5, true, { points = 1.0 }) } }
  db.players.mixed = { name = "Mixed", class = "MAGE", lastSeen = now,
    offenses = { offense(now - window, true, { points = 1.0 }),
      offense(now - window + 1, false, { points = 0.5 }) } }
  R().Fade(db, now)
  lu.assertNil(db.players.old)
  lu.assertNotNil(db.players.noted)
  lu.assertEquals(#db.players.noted.offenses, 0)
  lu.assertEquals(db.players.noted.note, "ninja")
  -- exactly fadeDays old is gone; one second younger stays
  lu.assertEquals(#db.players.mixed.offenses, 1)
  lu.assertEquals(db.players.mixed.offenses[1].points, 0.5)
end

function TestRepStore:test_note_never_fades()
  local db = newDb()
  lu.assertTrue(R().AddNote(db, "g1", "Thorn", "ROGUE", "ninja'd the blade", 1000))
  local later = 1000 + 200 * DAY
  R().Fade(db, later)
  local e = R().Entry(db, "g1", later)
  lu.assertNotNil(e)
  lu.assertEquals(e.note, "ninja'd the blade")
  lu.assertEquals(e.points, 0)
  lu.assertTrue(R().ShouldWarn(e))
end

function TestRepStore:test_pardon_one_and_whole()
  local db = newDb()
  R().Record(db, "g1", "A", "MAGE", offense(100, true), 100)
  R().Record(db, "g1", "A", "MAGE", offense(200, false), 200)
  R().Record(db, "g1", "A", "MAGE", offense(300, false), 300)
  R().Record(db, "g2", "B", "MAGE", offense(100, true), 100)
  -- one offense, by its stored position
  lu.assertTrue(R().Pardon(db, "g1", 2))
  lu.assertEquals(#db.players.g1.offenses, 2)
  lu.assertEquals(db.players.g1.offenses[1].time, 100)
  lu.assertEquals(db.players.g1.offenses[2].time, 300)
  lu.assertFalse(R().Pardon(db, "g1", 3))
  lu.assertFalse(R().Pardon(db, "g1", 0))
  lu.assertFalse(R().Pardon(db, "nobody", 1))
  lu.assertFalse(R().Pardon(db, "nobody", nil))
  lu.assertEquals(#db.players.g1.offenses, 2)
  -- the last offense of a player without a note takes the player with it
  lu.assertTrue(R().Pardon(db, "g2", 1))
  lu.assertNil(db.players.g2)
  -- a noted player stays when the offenses are gone
  R().AddNote(db, "g3", "C", "MAGE", "a note", 50)
  R().Record(db, "g3", "C", "MAGE", offense(100, true), 100)
  lu.assertTrue(R().Pardon(db, "g3", 1))
  lu.assertNotNil(db.players.g3)
  lu.assertEquals(db.players.g3.note, "a note")
  -- nil index: the whole player, note included
  lu.assertTrue(R().Pardon(db, "g3", nil))
  lu.assertNil(db.players.g3)
  lu.assertTrue(R().Pardon(db, "g1", nil))
  lu.assertNil(db.players.g1)
end

function TestRepStore:test_clear()
  local db = newDb()
  R().Record(db, "g1", "A", "MAGE", offense(100, true), 100)
  R().AddNote(db, "g2", "B", "MAGE", "x", 100)
  local players = db.players
  R().Clear(db)
  lu.assertEquals(db.version, 1)
  lu.assertEquals(next(db.players), nil)
  lu.assertEquals(next(players), nil)
end

function TestRepStore:test_init_from_old_or_malformed()
  for _, bad in ipairs({ "text", 5, true }) do
    local db = R().Init(bad)
    lu.assertEquals(db.version, 1)
    lu.assertEquals(next(db.players), nil)
  end
  local db = R().Init(nil)
  lu.assertEquals(db.version, 1)
  lu.assertEquals(next(db.players), nil)
  lu.assertEquals(next(R().Init({ players = "x" }).players), nil)
  lu.assertEquals(next(R().Init({ version = 1 }).players), nil)

  local saved = { version = 1, junk = "drop me", players = {
    good = { name = "Good", class = "MAGE", lastSeen = 50, junk = 1,
      offenses = { offense(10, true, { points = 1.0 }), "bad", { time = "x", points = 1 },
        { time = 5, points = "y" }, offense(11, false, { points = 0.5 }) } },
    noted = { name = "Noted", lastSeen = 60, note = "hand", offenses = "oops" },
    empty = { name = "Empty", lastSeen = 70, offenses = {} },
    nolast = { name = "NoLast", offenses = { offense(10, true, { points = 1.0 }) } },
    str = "player",
    [7] = { name = "NumKey", lastSeen = 1, note = "x" },
    badname = { name = 42, class = {}, lastSeen = 80, note = "", offenses = { offense(10, true, { points = 1.0 }) } },
  } }
  local out = R().Init(saved)
  lu.assertEquals(out.version, 1)
  lu.assertNil(out.junk)
  lu.assertNotNil(out.players.good)
  lu.assertNil(out.players.good.junk)
  lu.assertEquals(#out.players.good.offenses, 2)
  lu.assertEquals(out.players.good.offenses[2].points, 0.5)
  lu.assertEquals(out.players.noted.note, "hand")
  lu.assertEquals(#out.players.noted.offenses, 0)
  lu.assertNil(out.players.empty)
  lu.assertNil(out.players.nolast)
  lu.assertNil(out.players.str)
  lu.assertNil(out.players[7])
  lu.assertNotNil(out.players.badname)
  lu.assertEquals(out.players.badname.name, "")
  lu.assertNil(out.players.badname.class)
  lu.assertNil(out.players.badname.note)
  -- the kept player is the one that was read, not the saved table itself
  lu.assertNotIs(out.players.good, saved.players.good)
end

function TestRepStore:test_init_applies_caps()
  local offs = {}
  for t = 1, 30 do offs[#offs + 1] = offense(t, false, { points = 0.5 }) end
  local saved = { version = 1, players = { g1 = { name = "A", lastSeen = 5, offenses = offs } } }
  local out = R().Init(saved)
  lu.assertEquals(#out.players.g1.offenses, 20)
  lu.assertEquals(out.players.g1.offenses[1].time, 11)
end

function TestRepStore:test_should_warn_at_2_0()
  local db = newDb()
  for i = 1, 3 do R().Record(db, "g1", "A", "MAGE", offense(100 + i, false), 200) end
  local e = R().Entry(db, "g1", 300)
  lu.assertEquals(e.points, 1.5)
  lu.assertFalse(R().ShouldWarn(e))
  R().Record(db, "g1", "A", "MAGE", offense(104, false), 200)
  e = R().Entry(db, "g1", 300)
  lu.assertEquals(e.points, 2.0)
  lu.assertTrue(R().ShouldWarn(e))
  -- a note warns at any score
  R().Record(db, "g2", "B", "MAGE", offense(100, false), 200)
  R().AddNote(db, "g2", "B", "MAGE", "careful", 200)
  lu.assertTrue(R().ShouldWarn(R().Entry(db, "g2", 300)))
  lu.assertFalse(R().ShouldWarn(nil))
end

function TestRepStore:test_entry_reads_active_newest_first()
  local db = newDb()
  local now = 500 * DAY
  db.players.g1 = { name = "A", class = "MAGE", lastSeen = now - 5, offenses = {
    offense(now - 100 * DAY, true, { points = 1.0 }), -- faded, but not yet deleted
    offense(now - 30 * DAY, false, { points = 0.5 }),
    offense(now - 10 * DAY, true, { points = 1.0 }),
  } }
  local e = R().Entry(db, "g1", now)
  lu.assertEquals(e.name, "A")
  lu.assertEquals(e.class, "MAGE")
  lu.assertEquals(e.lastSeen, now - 5)
  lu.assertEquals(e.points, 1.5)
  lu.assertEquals(#e.offenses, 2)
  lu.assertEquals(e.offenses[1].time, now - 10 * DAY)
  lu.assertEquals(e.offenses[2].time, now - 30 * DAY)
  -- each carries its stored position, for Pardon
  lu.assertEquals(e.offenses[1].index, 3)
  lu.assertEquals(e.offenses[2].index, 2)
  -- the entry is a copy
  e.offenses[1].time = 0
  e.name = "Changed"
  lu.assertEquals(db.players.g1.offenses[3].time, now - 10 * DAY)
  lu.assertEquals(db.players.g1.name, "A")
  lu.assertNil(R().Entry(db, "nobody", now))
end

function TestRepStore:test_add_note_cleans_and_caps_length()
  local db = newDb()
  db.players.g1 = { name = "Old", class = "ROGUE", lastSeen = 5, offenses = { offense(1, true, { points = 1.0 }) } }
  lu.assertTrue(R().AddNote(db, "g1", "New", "MAGE", "a|cffff0000red|r note", 900))
  lu.assertEquals(db.players.g1.note, "acffff0000redr note")
  lu.assertEquals(db.players.g1.name, "New")
  lu.assertEquals(db.players.g1.class, "MAGE")
  lu.assertEquals(db.players.g1.lastSeen, 900)
  lu.assertEquals(#db.players.g1.offenses, 1)
  lu.assertTrue(R().AddNote(db, "g2", "Two", "MAGE", string.rep("x", 200), 900))
  lu.assertEquals(#db.players.g2.note, 120)
  -- a multi-byte character is never split
  lu.assertTrue(R().AddNote(db, "g3", "Three", "MAGE", string.rep("x", 119) .. "\195\169", 900))
  lu.assertEquals(#db.players.g3.note, 119)
  -- empty after cleaning, or not a string: refused, nothing written
  lu.assertFalse(R().AddNote(db, "g4", "Four", "MAGE", "|", 900))
  lu.assertFalse(R().AddNote(db, "g4", "Four", "MAGE", "   ", 900))
  lu.assertFalse(R().AddNote(db, "g4", "Four", "MAGE", 5, 900))
  lu.assertFalse(R().AddNote(db, nil, "Four", "MAGE", "ok", 900))
  lu.assertNil(db.players.g4)
end
