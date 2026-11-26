#!/usr/bin/env lua
-- Run: lua tests/comms_sync_test.lua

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

local function trueish(name, got)
  eq(name, got and true or false, true)
end

-- Fake clock + send capture
local fakeNow = 1000
Taxi.Util.Now = function() return fakeNow end

local sent = {}
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() end
C_ChatInfo.IsAddonMessagePrefixRegistered = function() return true end
C_ChatInfo.SendAddonMessage = function(prefix, body, chatType, target)
  sent[#sent + 1] = { prefix = prefix, body = body, chatType = chatType, target = target }
  return 0 -- Success
end
GetChannelName = function() return 7 end
JoinTemporaryChannel = function() end
Taxi.Comms.registered = true
Taxi.Comms.channelId = 7
Taxi.Comms.tokens = 10
Taxi.Comms.queue = {}
Taxi.Comms.pendingTimers = {}
Taxi.Comms.seenGo = {}
Taxi.Comms.seenHashAt = {}
Taxi.Comms.seenDelAt = {}
Taxi.Comms.advertised = {}

-- Semver compare + update hint
do
  eq("semver equal", Taxi.Util.CompareSemver("0.0.1", "0.0.1"), 0)
  eq("semver older", Taxi.Util.CompareSemver("0.0.1", "0.0.2"), -1)
  eq("semver newer", Taxi.Util.CompareSemver("0.1.0", "0.0.1"), 1)
  eq("semver v-prefix", Taxi.Util.CompareSemver("v1.0.0", "1.0.0"), 0)
  Taxi.newestPeerVersion = nil
  eq("no update yet", Taxi.Util.UpdateAvailable(), false)
  Taxi.Util.NotePeerVersion("0.0.1")
  eq("older peer no update", Taxi.Util.UpdateAvailable(), false)
  Taxi.Util.NotePeerVersion("9.9.9")
  eq("newer peer update", Taxi.Util.UpdateAvailable(), true)
  eq("newest remembered", Taxi.newestPeerVersion, "9.9.9")
  Taxi.newestPeerVersion = nil
end

-- Hash stability
do
  local a = {
    name = "Foo",
    role = Taxi.ROLES.BUYER,
    price = 5000,
    from = "Undercity",
    dest = "Orgrimmar",
    zone = "Undercity",
    source = Taxi.SOURCES.TRADE,
  }
  local h1 = Taxi.Comms.EntryHash(a)
  local h2 = Taxi.Comms.EntryHash(a)
  eq("hash stable", h1, h2)
  eq("hash length 8", #h1, 8)
  a.price = 6000
  eq("hash changes on price", Taxi.Comms.EntryHash(a) ~= h1, true)
end

-- Encode PUT/DEL round-trip via Receive
do
  sent = {}
  Taxi.Registry.offers = {}
  local entry = {
    name = "Buyer Bob",
    role = Taxi.ROLES.BUYER,
    price = 5000,
    from = "The Crossroads",
    dest = "Orgrimmar",
    zone = "The Crossroads",
    class = "WARRIOR",
    source = Taxi.SOURCES.ADDON,
    hasAddon = true,
    qty = 1,
  }
  entry.hash = Taxi.Comms.EntryHash(entry)
  local body = Taxi.Comms.EncodePut(entry)
  trueish("encode put", body ~= nil)
  trueish("put carries version", body:find(Taxi.VERSION, 1, true) ~= nil)
  Taxi.newestPeerVersion = nil
  -- Peer on a newer build; PUT should flag update available.
  -- Version is field 15; field 16 (summonAssist) may trail it.
  local newer = body:gsub("~" .. Taxi.VERSION:gsub("(%W)", "%%%1") .. "~", "~9.8.7~")
  if newer == body then
    newer = body:gsub("~" .. Taxi.VERSION:gsub("(%W)", "%%%1") .. "$", "~9.8.7")
  end
  Taxi.Comms.Receive(Taxi.PREFIX, newer, "CHANNEL", "Peer One")
  local got = Taxi.Registry.Get(Taxi.ROLES.BUYER, "Buyer Bob")
  eq("put creates buyer", got ~= nil, true)
  eq("put dest Org", got and got.dest, "Orgrimmar")
  eq("put from XR", got and got.from, "The Crossroads")
  eq("put notes newer version", Taxi.newestPeerVersion, "9.8.7")
  eq("put update available", Taxi.Util.UpdateAvailable(), true)
  Taxi.newestPeerVersion = nil

  local del = Taxi.Comms.EncodeDel(Taxi.ROLES.BUYER, "Buyer Bob")
  Taxi.Comms.Receive(Taxi.PREFIX, del, "CHANNEL", "Peer One")
  eq("del removes buyer", Taxi.Registry.Get(Taxi.ROLES.BUYER, "Buyer Bob"), nil)
end

-- Warlock HELLO SameZone catch-up schedules GO+PUT
do
  sent = {}
  Taxi.Comms.queue = {}
  Taxi.Comms.pendingTimers = {}
  Taxi.Comms.seenGo = {}
  Taxi.Registry.offers = {}
  Taxi.Registry.Upsert({
    name = "Need Port",
    role = Taxi.ROLES.BUYER,
    price = 5000,
    from = "The Crossroads",
    dest = "Orgrimmar",
    zone = "The Crossroads",
    source = Taxi.SOURCES.TRADE,
    lastSeen = fakeNow,
  })
  local hello = "2~HELLO~Lock New~WARLOCK~The Barrens~0.1.0"
  Taxi.Comms.Receive(Taxi.PREFIX, hello, "CHANNEL", "Lock New")
  local timerKey
  for k, _ in pairs(Taxi.Comms.pendingTimers) do
    if k:find("catchup:", 1, true) then timerKey = k end
  end
  trueish("catchup timer scheduled", timerKey ~= nil)
  -- Org warlock should also schedule, but SameZone filter on blast
  Taxi.Comms.pendingTimers = {}
  Taxi.Comms.Receive(Taxi.PREFIX, "2~HELLO~Org Lock~WARLOCK~Orgrimmar~0.1.0", "CHANNEL", "Org Lock")
  local orgKey
  for k, _ in pairs(Taxi.Comms.pendingTimers) do
    if k:find("catchup:", 1, true) then orgKey = k end
  end
  trueish("org warlock also schedules timer", orgKey ~= nil)
  -- Fire Org catch-up: Crossroads buyer should NOT match Org
  local timer = Taxi.Comms.pendingTimers[orgKey]
  Taxi.Comms.pendingTimers[orgKey] = nil
  fakeNow = fakeNow + 10
  timer.fn()
  local putCount = 0
  for _, item in ipairs(Taxi.Comms.queue) do
    if item.kind == "PUT" and item.body:find("Need Port", 1, true) then
      putCount = putCount + 1
    end
  end
  eq("org catchup skips barrens buyer", putCount, 0)

  -- Barrens catch-up should include XR buyer (PUTs drain to wire immediately)
  sent = {}
  Taxi.Comms.queue = {}
  Taxi.Comms.pendingTimers = {}
  Taxi.Comms.seenGo = {}
  Taxi.Comms.tokens = 10
  Taxi.Comms.Receive(Taxi.PREFIX, hello, "CHANNEL", "Lock New")
  for k, t in pairs(Taxi.Comms.pendingTimers) do
    if k:find("catchup:", 1, true) then
      Taxi.Comms.pendingTimers[k] = nil
      fakeNow = fakeNow + 10
      t.fn()
    end
  end
  putCount = 0
  for _, s in ipairs(sent) do
    if s.body and s.body:find("~PUT~", 1, true) and s.body:find("Need Port", 1, true) then
      putCount = putCount + 1
    end
  end
  eq("barrens catchup puts buyer", putCount >= 1, true)
end

-- Non-warlock HELLO: no catch-up timer
do
  Taxi.Comms.pendingTimers = {}
  Taxi.Comms.Receive(Taxi.PREFIX, "2~HELLO~Mage New~MAGE~The Barrens~0.1.0", "CHANNEL", "Mage New")
  local any = false
  for k, _ in pairs(Taxi.Comms.pendingTimers) do
    if k:find("catchup:", 1, true) then any = true end
  end
  eq("mage hello no catchup", any, false)
end

-- GO cancels peer catch-up
do
  Taxi.Comms.pendingTimers = {}
  Taxi.Comms.seenGo = {}
  Taxi.Comms.Receive(Taxi.PREFIX, "2~HELLO~Lock A~WARLOCK~The Barrens~0.1.0", "CHANNEL", "Lock A")
  Taxi.Comms.Receive(Taxi.PREFIX, "2~GO~Lock A", "CHANNEL", "Other Peer")
  local still = false
  for k, _ in pairs(Taxi.Comms.pendingTimers) do
    if k:find("catchup:", 1, true) then still = true end
  end
  eq("GO cancels catchup timer", still, false)
end

-- Trade gate: ready mage with portal → no relay unless zone warlock
do
  Taxi.Registry.offers = {}
  Taxi.Registry.Upsert({
    name = "Ready Mage",
    role = Taxi.ROLES.MAGE,
    source = Taxi.SOURCES.ADDON,
    hasAddon = true,
    ready = true,
    portals = { "Orgrimmar" },
    from = "Undercity",
    zone = "Undercity",
    price = 5000,
    lastSeen = fakeNow,
  })
  local buyer = {
    name = "Wants Org",
    role = Taxi.ROLES.BUYER,
    dest = "Orgrimmar",
    from = "Undercity",
    source = Taxi.SOURCES.TRADE,
    price = 5000,
  }
  eq("city mage covers port", Taxi.Comms.CityCanServe(buyer), true)
  eq("no zone lock → skip relay", Taxi.Comms.ShouldRelayTrade(buyer), false)

  Taxi.Registry.Upsert({
    name = "Field Lock",
    role = Taxi.ROLES.WARLOCK,
    source = Taxi.SOURCES.ADDON,
    hasAddon = true,
    ready = true,
    from = "Undercity",
    zone = "Undercity",
    price = 5000,
    lastSeen = fakeNow,
  })
  eq("zone warlock forces relay", Taxi.Comms.ShouldRelayTrade(buyer), true)
end

-- Trade summon + ready lock at dest → skip
do
  Taxi.Registry.offers = {}
  Taxi.Registry.Upsert({
    name = "Dest Lock",
    role = Taxi.ROLES.WARLOCK,
    source = Taxi.SOURCES.ADDON,
    hasAddon = true,
    ready = true,
    from = "Orgrimmar",
    zone = "Orgrimmar",
    price = 5000,
    lastSeen = fakeNow,
  })
  local buyer = {
    name = "Need Summon",
    role = Taxi.ROLES.BUYER,
    dest = "Orgrimmar",
    from = "The Barrens",
    source = Taxi.SOURCES.TRADE,
    price = 5000,
  }
  eq("dest lock covers summon", Taxi.Comms.CityCanServe(buyer), true)
  -- Barrens zone warlock?
  eq("no barrens lock → skip", Taxi.Comms.ShouldRelayTrade(buyer), false)
end

-- Throttle: queue drains at token rate
do
  sent = {}
  Taxi.Comms.queue = {}
  Taxi.Comms.tokens = 10
  Taxi.Comms.lastTokenAt = fakeNow
  for i = 1, 12 do
    Taxi.Comms.EnqueuePut({
      name = "Spam" .. i,
      role = Taxi.ROLES.BUYER,
      price = 1000,
      dest = "Orgrimmar",
      source = Taxi.SOURCES.ADDON,
      hasAddon = true,
    }, 5, 0)
  end
  eq("first drain sends 10", #sent, 10)
  eq("two remain queued", #Taxi.Comms.queue, 2)
  fakeNow = fakeNow + 2
  Taxi.Comms.DrainQueue()
  eq("after regen drains rest", #Taxi.Comms.queue, 0)
  eq("total sent 12", #sent, 12)
end

-- Who arrived → Notify del path schedules timer
do
  Taxi.Comms.pendingTimers = {}
  Taxi.Registry.offers = {}
  Taxi.Registry.Upsert({
    name = "Arriving",
    role = Taxi.ROLES.BUYER,
    dest = "Orgrimmar",
    from = "Undercity",
    source = Taxi.SOURCES.TRADE,
    lastSeen = fakeNow,
  })
  local result = Taxi.Registry.ApplyWhoSighting({
    name = "Arriving",
    zone = "Orgrimmar",
  })
  eq("who arrived", result, "arrived")
  local hasDel = false
  for k, _ in pairs(Taxi.Comms.pendingTimers) do
    if k:find("del:", 1, true) then hasDel = true end
  end
  trueish("arrived schedules del", hasDel)
end

-- Clicker: Notify roster when grouped without summon-assist DELs clicker
do
  sent = {}
  Taxi.Comms.queue = {}
  Taxi.Comms.tokens = 10
  Taxi.Comms.advertised = { [Taxi.ROLES.CLICKER] = true }
  Taxi.Comms.lastClickerGrouped = false
  Taxi.Comms.lastClickerAssist = false
  Taxi.Util.PlayerName = function() return "Test Player" end
  local prevAssist = Taxi.Util.ClickerSummonAssistReady
  Taxi.Util.ClickerSummonAssistReady = function() return false end
  Taxi.Self.DB = function() return { offerClicker = true } end
  Taxi.Self.PublishLocal = function()
    return { name = "Test Player", roles = { { role = Taxi.ROLES.CLICKER, ready = false } } }
  end
  IsInGroup = function() return true end
  IsInRaid = function() return false end
  GetNumGroupMembers = function() return 3 end
  Taxi.Comms.Notify("roster")
  local delClicker = false
  for _, s in ipairs(sent) do
    if s.body and s.body:find("~DEL~clicker~", 1, true) then delClicker = true end
  end
  for _, item in ipairs(Taxi.Comms.queue) do
    if item.body and item.body:find("~DEL~clicker~", 1, true) then delClicker = true end
  end
  trueish("grouped clicker del", delClicker)
  IsInGroup = function() return false end
  Taxi.Util.ClickerSummonAssistReady = prevAssist
end

-- Clicker summon-assist: party of 3 + warlock without addon
do
  local units = {
    party1 = { name = "Naked Lock", class = "WARLOCK", exists = true, same = true },
    party2 = { name = "Click Friend", class = "WARRIOR", exists = true, same = true },
  }
  UnitExists = function(unit) return units[unit] and units[unit].exists end
  UnitName = function(unit) return units[unit] and units[unit].name end
  UnitClass = function(unit)
    local u = units[unit]
    if not u then return nil end
    return u.class, u.class
  end
  UnitIsUnit = function() return false end
  Taxi.Util.SameMap = function(unit) return units[unit] and units[unit].same end
  GetNumGroupMembers = function() return 1 end -- use party-member fallback
  GetNumPartyMembers = function() return 2 end
  IsInRaid = function() return false end
  IsInGroup = function() return true end
  Taxi.Registry.offers = {}
  Taxi.Comms.peers = {}
  eq("party count 3", Taxi.Util.PartySameZoneCount(), 3)
  eq("lock without addon", Taxi.Util.PartyHasWarlockWithoutAddon(), true)
  eq("clicker assist ready", Taxi.Util.ClickerSummonAssistReady(), true)

  -- Lock running Taxi → no longer assist-ready
  Taxi.Registry.Upsert({
    name = "Naked Lock",
    role = Taxi.ROLES.WARLOCK,
    source = Taxi.SOURCES.ADDON,
    hasAddon = true,
    lastSeen = fakeNow,
  })
  eq("lock with addon blocks assist", Taxi.Util.PartyHasWarlockWithoutAddon(), false)
  eq("clicker assist off", Taxi.Util.ClickerSummonAssistReady(), false)
  Taxi.Registry.offers = {}
end

-- PUT carries summonAssist for soft-ready clickers; Dest/Summons list them
do
  Taxi.Registry.offers = {}
  local entry = {
    name = "Portal Click",
    role = Taxi.ROLES.CLICKER,
    price = 1000,
    from = "Orgrimmar",
    zone = "Orgrimmar",
    class = "WARRIOR",
    source = Taxi.SOURCES.ADDON,
    hasAddon = true,
    party = 3,
    shards = 0,
    ready = true,
    summonAssist = true,
    lastSeen = fakeNow,
  }
  local body = Taxi.Comms.EncodePut(entry)
  trueish("assist put encodes", body ~= nil)
  -- Field 16 is last after version: ...~0.0.1~1
  trueish("assist put trailing 1", body:match("~" .. Taxi.VERSION:gsub("(%W)", "%%%1") .. "~1$") ~= nil)

  Taxi.Comms.Receive(Taxi.PREFIX, body, "CHANNEL", "Portal Click")
  local got = Taxi.Registry.Get(Taxi.ROLES.CLICKER, "Portal Click")
  eq("assist put ready", got and got.ready, true)
  eq("assist put flag", got and got.summonAssist, true)
  eq("assist put party", got and got.party, 3)

  local org = Taxi.Destinations.FindByName("Orgrimmar")
  local destList = Taxi.Registry.ListForDestination(org)
  local found = false
  for _, e in ipairs(destList) do
    if e.name == "Portal Click" then found = true end
  end
  trueish("assist on dest", found)

  local summons = Taxi.Registry.ListSummons()
  found = false
  for _, e in ipairs(summons) do
    if e.name == "Portal Click" then found = true end
  end
  trueish("assist on summons", found)

  -- CityCanServe treats assist clicker at dest as capable
  eq(
    "assist city can serve",
    Taxi.Comms.CityCanServe({
      role = Taxi.ROLES.BUYER,
      dest = "Orgrimmar",
    }),
    true
  )
end

-- Logout encodes DELs
do
  sent = {}
  Taxi.Comms.tokens = 10
  Taxi.Comms.channelId = 7
  Taxi.Comms.advertised = { [Taxi.ROLES.WARLOCK] = true }
  Taxi.Util.PlayerName = function() return "Test Player" end
  Taxi.Comms.OnLogout()
  local anyDel = false
  for _, s in ipairs(sent) do
    if s.body and s.body:find("~DEL~", 1, true) then anyDel = true end
  end
  trueish("logout sends del", anyDel)
end

if failed > 0 then
  print(string.format("\n%d failed", failed))
  os.exit(1)
else
  print("\nall passed")
end
