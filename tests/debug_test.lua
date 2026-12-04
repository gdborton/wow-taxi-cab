#!/usr/bin/env lua
-- Run: lua tests/debug_test.lua

local Taxi = assert(loadfile((arg[0]:match("^(.*)[/\\]") or ".") .. "/harness.lua"))()

local failed = 0
local function eq(name, got, want)
  if got ~= want then
    failed = failed + 1
    print(string.format("FAIL  %s\n  got:  %s\n  want: %s", name, tostring(got), tostring(want)))
  else
    print("ok    " .. name)
  end
end

eq("debug starts inactive", Taxi.Debug.Active(), false)
eq("real class mage", Taxi.Util.PlayerClass(), "MAGE")
eq("real level 60", Taxi.Util.PlayerLevel(), 60)

-- Queue a fake channel item then enter debug → muted + cleared.
Taxi.Comms.queue[#Taxi.Comms.queue + 1] = { body = "x", prio = 1, notBefore = 0 }
Taxi.Debug.Enter()
eq("debug active", Taxi.Debug.Active(), true)
eq("queue cleared on enter", #Taxi.Comms.queue, 0)

Taxi.Debug.SetClass("WARLOCK")
eq("override class warlock", Taxi.Util.PlayerClass(), "WARLOCK")
eq("enter seeds faction", Taxi.Util.PlayerFaction(), "Horde")
Taxi.Debug.SetFaction("Alliance")
eq("override faction alliance", Taxi.Util.PlayerFaction(), "Alliance")
eq("alliance capitals", Taxi.Util.FactionCapitals()[1], "Stormwind City")
Taxi.Debug.SetFaction("Horde")
eq("override faction horde", Taxi.Util.PlayerFaction(), "Horde")
Taxi.Debug.SetLevel(40)
eq("override level 40", Taxi.Util.PlayerLevel(), 40)
Taxi.Debug.SetHasMats(true)
eq("warlock mats on", Taxi.Util.SoulShards(), 1)
Taxi.Debug.SetHasMats(false)
eq("warlock mats off", Taxi.Util.SoulShards(), 0)
Taxi.Debug.SetHasParty(true)
eq("party ready count", Taxi.Util.PartySameZoneCount(), 3)
eq("clicker assist debug", Taxi.Util.ClickerSummonAssistReady(), true)
Taxi.Debug.SetHasParty(false)
eq("party solo count", Taxi.Util.PartySameZoneCount(), 1)
Taxi.newestPeerVersion = nil
eq("no peer update", Taxi.Util.UpdateAvailable(), false)
Taxi.Debug.SetUpdateAvailable(true)
eq("debug forces update", Taxi.Util.UpdateAvailable(), true)
Taxi.Debug.SetUpdateAvailable(false)
eq("debug clears update", Taxi.Util.UpdateAvailable(), false)

-- Drain must not send while muted.
Taxi.Comms.queue[#Taxi.Comms.queue + 1] = { body = "y", prio = 1, notBefore = 0 }
Taxi.Comms.DrainQueue()
eq("drain clears while debug", #Taxi.Comms.queue, 0)

Taxi.Debug.SetClass("MAGE")
Taxi.Debug.SetHasMats(true)
Taxi.Debug.SetHasParty(false)
eq("mage runes on", Taxi.Util.PortalRunes(), 1)

-- Reagent Economy (Legacy) counts as having portal mats.
eq("no economy by default", Taxi.Util.HasReagentEconomy(), false)
IsPlayerSpell = function(id) return id == Taxi.REAGENT_ECONOMY_SPELL_ID end
Taxi.Debug.reagentEconomy = nil -- use live detect while still in debug for HasMats path
-- Force real path: clear debug economy override
Taxi.Debug.reagentEconomy = nil
-- HasReagentEconomy uses debug override when set; clear and test Real:
eq("economy via IsPlayerSpell", Taxi.Util.HasReagentEconomyReal(), true)
Taxi.Debug.SetReagentEconomy(true)
eq("economy override on", Taxi.Util.HasReagentEconomy(), true)
Taxi.Debug.SetHasMats(false)
-- With economy override, PortalRunes still returns 1 even if hasMats false?
-- hasMats debug takes precedence in PortalRunes — set economy alone:
Taxi.Debug.hasMats = nil
eq("economy implies portal mats", Taxi.Util.PortalRunes() >= 1, true)
Taxi.Debug.SetHasMats(true)
IsPlayerSpell = nil

-- Snapshot: mage is ready with a rune and no party of 3.
do
  local chunk = assert(loadfile((arg[0]:match("^(.*)[/\\]") or ".") .. "/../SelfService.lua"))
  chunk("TaxiCab", Taxi)
  TaxiCharDB = {
    offerSummon = true, summonPrice = 5000,
    offerPortal = true, portalPrice = 5000,
    offerClicker = true, clickerMinPrice = 1000,
    settingsVersion = 2,
  }
  local snap = Taxi.Self.Snapshot()
  local mage
  for _, r in ipairs(snap.roles) do
    if r.role == Taxi.ROLES.MAGE then mage = r end
  end
  eq("mage role present", mage ~= nil, true)
  eq("mage party not required", mage and mage.party or 0, 1)
  eq("mage ready with mats only", mage and mage.ready, true)
  Taxi.Debug.SetHasMats(false)
  snap = Taxi.Self.Snapshot()
  mage = nil
  for _, r in ipairs(snap.roles) do
    if r.role == Taxi.ROLES.MAGE then mage = r end
  end
  eq("mage not ready without mats", mage and mage.ready, false)

  -- Full party → not ready even with mats.
  Taxi.Debug.SetHasMats(true)
  Taxi.Debug.SetPartyFull(true)
  snap = Taxi.Self.Snapshot()
  mage = nil
  for _, r in ipairs(snap.roles) do
    if r.role == Taxi.ROLES.MAGE then mage = r end
  end
  eq("mage party full not ready", mage and mage.ready, false)
  Taxi.Debug.SetPartyFull(false)

  -- Warlock + offerSummon + offerClicker → summoner only (not clicker).
  Taxi.Debug.SetClass("WARLOCK")
  Taxi.Debug.SetHasMats(true)
  Taxi.Debug.SetHasParty(true)
  snap = Taxi.Self.Snapshot()
  local lock, clicker
  for _, r in ipairs(snap.roles) do
    if r.role == Taxi.ROLES.WARLOCK then lock = r end
    if r.role == Taxi.ROLES.CLICKER then clicker = r end
  end
  eq("warlock summoner role", lock ~= nil, true)
  eq("warlock ready with party of 3", lock and lock.ready, true)
  eq("warlock not also clicker", clicker == nil, true)
  Taxi.Debug.SetPartyFull(true)
  snap = Taxi.Self.Snapshot()
  lock = nil
  for _, r in ipairs(snap.roles) do
    if r.role == Taxi.ROLES.WARLOCK then lock = r end
  end
  eq("warlock party full not ready", lock and lock.ready, false)
  Taxi.Debug.SetPartyFull(false)

  -- PublishLocal: summoning-to defaults to standing zone.
  local published = Taxi.Self.PublishLocal()
  local me = published and published.name
  local row = me and Taxi.Registry.Get(Taxi.ROLES.WARLOCK, me)
  eq("publish summon dest = zone", row and row.dest, "Undercity")
  eq("publish summoningTo UC", Taxi.Util.EntrySummonDest(row), "Undercity")
  eq("publish dest not chat-locked", row and row.destFromChat, false)

  -- Simulate trade spam (ChatWatch skips our own lines).
  Taxi.Registry.Upsert({
    name = me,
    role = Taxi.ROLES.WARLOCK,
    source = Taxi.SOURCES.TRADE,
    dest = "tb",
    price = 7000,
    lastSeen = Taxi.Util.Now(),
    raw = "WTS TB summon 70s",
  })
  row = Taxi.Registry.Get(Taxi.ROLES.WARLOCK, me)
  eq("publish chat dest tb", row and row.dest, "tb")
  eq("publish chat locked", row and row.destFromChat, true)
  eq("publish still addon", row and row.source, Taxi.SOURCES.ADDON)
  Taxi.Self.PublishLocal()
  row = Taxi.Registry.Get(Taxi.ROLES.WARLOCK, me)
  eq("publish keeps chat dest same zone", row and row.dest, "tb")
end

-- Fixtures: solo clicker + soft-summon team; party full; cleared on exit.
Taxi.Debug.SetClass("WARRIOR")
Taxi.Debug.AddClickerScenario("solo")
eq("solo clicker listed", Taxi.Registry.Get(Taxi.ROLES.CLICKER, "DbgClick Solo 1") ~= nil, true)
local solo = Taxi.Registry.Get(Taxi.ROLES.CLICKER, "DbgClick Solo 1")
eq("solo not assist", solo and solo.summonAssist, false)
eq("solo debug flag", solo and solo.debug, true)

Taxi.Debug.AddClickerScenario("withLockMats")
local soft = Taxi.Registry.Get(Taxi.ROLES.CLICKER, "DbgClick Soft 2")
local lock = Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "DbgLock Soft 3")
eq("soft clicker assist", soft and soft.summonAssist, true)
eq("soft lock has mats", lock and lock.shards, 1)
eq("soft lock no addon", lock and lock.hasAddon, false)

Taxi.Debug.AddClickerScenario("withLockNoMats")
local lock2 = Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "DbgLock Soft 5")
eq("soft lock no mats", lock2 and lock2.shards, 0)
eq("soft lock not ready", lock2 and lock2.ready, false)

Taxi.Debug.SetPartyFull(true)
eq("party full count 5", Taxi.Util.PartySameZoneCount(), 5)
eq("clicker full still soft summoner", Taxi.Util.ClickerSummonAssistReady(), true)

Taxi.Debug.SetClass("WARRIOR")
Taxi.Debug.SetHasParty(true)
Taxi.Debug.SetPartyFull(true)
do
  local chunk = assert(loadfile((arg[0]:match("^(.*)[/\\]") or ".") .. "/../SelfService.lua"))
  chunk("TaxiCab", Taxi)
  TaxiCharDB = {
    offerSummon = false, summonPrice = 5000,
    offerPortal = false, portalPrice = 5000,
    offerClicker = true, clickerMinPrice = 1000,
    settingsVersion = 2,
  }
  local snap = Taxi.Self.Snapshot()
  local clicker
  for _, r in ipairs(snap.roles) do
    if r.role == Taxi.ROLES.CLICKER then clicker = r end
  end
  eq("warrior clicker role", clicker ~= nil, true)
  eq("warrior full party still listed", clicker and clicker.summonAssist, true)
  eq("warrior full party not ready", clicker and clicker.ready, false)
end

-- Outbound chat is mocked while debug is open (no real SendChatMessage).
do
  local sent = {}
  SendChatMessage = function(msg, chatType, _, target)
    sent[#sent + 1] = { msg = msg, chatType = chatType, target = target }
  end
  local logs = {}
  DEFAULT_CHAT_FRAME = {
    AddMessage = function(_, line) logs[#logs + 1] = line end,
  }
  Taxi.Debug.Enter()
  eq("mock active", Taxi.Util.DebugMockActive(), true)
  local ok, why = Taxi.Util.SendOutboundChat("hello", "WHISPER", "Bob", "Bob")
  eq("mock send ok", ok, true)
  eq("mock send why", why, "mock")
  eq("no real whisper", #sent, 0)
  eq("mock log has sending", logs[1] and logs[1]:find('sending "hello - Taxi Cab addon" to Bob', 1, true) ~= nil, true)
  Taxi.Util.RequestInviteFrom("Bob")
  eq("mock invite log", logs[2] and logs[2]:find("requesting invite from Bob", 1, true) ~= nil, true)
  Taxi.Debug.Exit()
  eq("mock inactive after exit", Taxi.Util.DebugMockActive(), false)
  SendChatMessage = nil
  DEFAULT_CHAT_FRAME = nil
end

-- Who success gaps (rate-limit probe on debug Who tab).
do
  Taxi.Debug.Enter()
  local t = 1000
  Taxi.Util.Now = function() return t end
  Taxi.Debug.LogWho({ kind = "results", n = 1, note = "name who", filter = 'n-"A"' })
  local s0 = Taxi.Debug.WhoSuccessStats()
  eq("who success needs 2", s0.minGap, nil)
  t = 1002.15
  Taxi.Debug.LogWho({ kind = "results", n = 1, note = "name who", filter = 'n-"B"' })
  local s1 = Taxi.Debug.WhoSuccessStats()
  eq("who success min ~2.15", s1.minGap and math.abs(s1.minGap - 2.15) < 0.001, true)
  eq("who success gaps 1", s1.gaps, 1)
  t = 1005.0
  Taxi.Debug.LogWho({ kind = "results", n = 0, note = "name who empty", filter = 'n-"C"' })
  local s2 = Taxi.Debug.WhoSuccessStats()
  eq("who success keeps min", s2.minGap and math.abs(s2.minGap - 2.15) < 0.001, true)
  eq("who success last ~2.85", s2.lastGap and math.abs(s2.lastGap - 2.85) < 0.001, true)
  Taxi.Debug.LogWho({ kind = "results", n = 0, note = "no response (timeout)" })
  eq("timeout not success", Taxi.Debug.WhoSuccessStats().gaps, 2)
  Taxi.Debug.LogWho({ kind = "rateLimited", wait = 2 })
  eq("rate limit not success", Taxi.Debug.WhoSuccessStats().gaps, 2)
  Taxi.Debug.ClearWhoLog()
  eq("clear resets min", Taxi.Debug.WhoSuccessStats().minGap, nil)
  Taxi.Debug.Exit()
end

-- Comms tab: raw addon-channel in/out while debug is open.
do
  Taxi.Debug.Enter()
  eq("comms log starts empty", #(Taxi.Debug.CommsLog() or {}), 0)
  local out = Taxi.Debug.LogComms({
    dir = "out",
    body = "2~HELLO~Me~WARLOCK~Orgrimmar~0.1.0",
    muted = true,
    note = "muted",
  })
  eq("comms out logged", out and out.dir, "out")
  eq("comms out muted", out.muted, true)
  eq("comms out kind", out.kind, "HELLO")
  local inn = Taxi.Debug.LogComms({
    dir = "in",
    body = "2~PUT~warlock~Peer~50~~Orgrimmar~",
    sender = "Peer",
    dist = "CHANNEL",
  })
  eq("comms in logged", inn and inn.dir, "in")
  eq("comms in sender", inn.sender, "Peer")
  eq("comms in kind", inn.kind, "PUT")
  eq("comms log size", #Taxi.Debug.CommsLog(), 2)
  -- Mute path via enqueue while debug active.
  Taxi.Comms.EnqueuePut({
    name = "Fixture",
    role = Taxi.ROLES.WARLOCK,
    price = 30,
    from = "Orgrimmar",
    dest = "Undercity",
    zone = "Orgrimmar",
    class = "WARLOCK",
    hasAddon = true,
    ready = true,
    party = 3,
    shards = 1,
  }, 3, 0)
  local log = Taxi.Debug.CommsLog()
  local last = log[#log]
  eq("enqueue muted out", last and last.dir, "out")
  eq("enqueue muted flag", last and last.muted, true)
  eq("enqueue body present", last and type(last.body) == "string" and last.body:find("PUT", 1, true) ~= nil, true)
  Taxi.Comms.Receive(Taxi.PREFIX, "2~HELLO~Other~MAGE~Stormwind~0.1.0", "CHANNEL", "Other")
  last = Taxi.Debug.CommsLog()[#Taxi.Debug.CommsLog()]
  eq("receive in logged", last and last.dir, "in")
  eq("receive body raw", last and last.body, "2~HELLO~Other~MAGE~Stormwind~0.1.0")
  Taxi.Debug.ClearCommsLog()
  eq("comms clear", #Taxi.Debug.CommsLog(), 0)
  Taxi.Debug.Exit()
  eq("comms cleared on exit", #Taxi.Debug.CommsLog(), 0)
  Taxi.Debug.LogComms({ dir = "in", body = "2~GO~X" })
  eq("comms ignore when inactive", #Taxi.Debug.CommsLog(), 0)
end

Taxi.Debug.SetFaction("Alliance")
Taxi.Debug.Exit()
eq("debug inactive after exit", Taxi.Debug.Active(), false)
eq("class restored", Taxi.Util.PlayerClass(), "MAGE")
eq("faction restored", Taxi.Util.PlayerFaction(), "Horde")
eq("level restored", Taxi.Util.PlayerLevel(), 60)
eq("fixtures cleared", Taxi.Registry.Get(Taxi.ROLES.CLICKER, "DbgClick Solo 1"), nil)
eq("soft fixtures cleared", Taxi.Registry.Get(Taxi.ROLES.CLICKER, "DbgClick Soft 2"), nil)

if failed > 0 then
  print(string.format("\n%d failure(s)", failed))
  os.exit(1)
end
print("\nall passed")
