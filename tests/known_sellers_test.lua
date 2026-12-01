#!/usr/bin/env lua
-- Run: lua tests/known_sellers_test.lua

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

local fakeNow = 1000
local fakeWall = 1700000000
Taxi.Util.Now = function() return fakeNow end
Taxi.Util.WallClock = function() return fakeWall end

TaxiDB = {}
Taxi.Registry.offers = {}
Taxi.Registry.demand = {}
Taxi.Registry.demandEpoch = nil

-- Trade warlock persists to TaxiDB.knownSellers.
local entry = Taxi.ChatWatch.Parse("WTS TB summon 70s", "Locky", "Trade - City")
eq("parsed lock", entry ~= nil, true)
eq("is known seller", Taxi.Registry.IsKnownChatSeller(entry), true)
eq("has wallTime", type(entry.wallTime) == "number", true)
eq("persisted key", TaxiDB.knownSellers["warlock|locky"] ~= nil, true)
eq("persisted name", TaxiDB.knownSellers["warlock|locky"].name, "Locky")
eq("not stale yet", Taxi.Registry.IsKnownSellerStale(entry), false)

-- Yellow after >5m wall-clock without hearing.
fakeWall = fakeWall + 301
eq("stale after 5m", Taxi.Registry.IsKnownSellerStale(entry), true)
eq("still listed after 5m", #Taxi.Registry.List(Taxi.ROLES.WARLOCK) >= 1, true)

-- Survive reload: clear memory, reload from TaxiDB.
Taxi.Registry.offers = {}
eq("gone before load", Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "Locky"), nil)
Taxi.Registry.LoadKnownSellers()
local restored = Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "Locky")
eq("restored after load", restored ~= nil, true)
eq("restored dest", restored and restored.dest, "tb")
eq("restored still stale", Taxi.Registry.IsKnownSellerStale(restored), true)
eq("restored listed", #Taxi.Registry.List(Taxi.ROLES.WARLOCK) >= 1, true)

-- Expired keep window drops on load.
fakeWall = fakeWall + (Taxi.KNOWN_SELLER_KEEP or 86400)
Taxi.Registry.offers = {}
Taxi.Registry.LoadKnownSellers()
eq("expired not restored", Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "Locky"), nil)
eq("expired pruned from db", TaxiDB.knownSellers["warlock|locky"], nil)

-- /who must not refresh wallTime (stale yellow must stay yellow).
fakeWall = 1700000000
fakeNow = 2000
local staleMage = Taxi.ChatWatch.Parse("WTS Org port 50s", "Stale Mage", "Trade - City")
eq("stale-mage known", Taxi.Registry.IsKnownChatSeller(staleMage), true)
local heardAt = staleMage.wallTime
fakeWall = fakeWall + 301
eq("stale-mage yellow", Taxi.Registry.IsKnownSellerStale(staleMage), true)
-- Mage portals have no standing spot yet — first /who only stamps location.
local whoResult = Taxi.Registry.ApplyWhoSighting({
  name = "Stale Mage",
  zone = "Thunder Bluff",
  level = 60,
  class = "MAGE",
})
eq("stale-mage who updated", whoResult, "updated")
eq("stale-mage loc TB", staleMage.zone, "Thunder Bluff")
eq("stale-mage wallTime unchanged", staleMage.wallTime, heardAt)
eq("stale-mage still yellow", Taxi.Registry.IsKnownSellerStale(staleMage), true)
-- Later /who elsewhere → drop known seller (older shouter moved on).
whoResult = Taxi.Registry.ApplyWhoSighting({
  name = "Stale Mage",
  zone = "Orgrimmar",
  level = 60,
  class = "MAGE",
})
eq("stale-mage moved dropped", whoResult, "dropped")
eq("stale-mage removed", Taxi.Registry.Get(Taxi.ROLES.MAGE, "Stale Mage"), nil)
eq("stale-mage unpersisted", TaxiDB.knownSellers["mage|stale mage"], nil)

-- Stale warlock: dest is standing spot; /who elsewhere drops.
fakeWall = 1700000000
fakeNow = 2100
local staleLock = Taxi.ChatWatch.Parse("WTS TB summon 70s", "Stale Lock", "Trade - City")
fakeWall = fakeWall + 301
eq("stale-lock yellow", Taxi.Registry.IsKnownSellerStale(staleLock), true)
whoResult = Taxi.Registry.ApplyWhoSighting({
  name = "Stale Lock",
  zone = "Orgrimmar",
  level = 60,
  class = "WARLOCK",
})
eq("stale-lock moved dropped", whoResult, "dropped")
eq("stale-lock removed", Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "Stale Lock"), nil)

-- Stale warlock still at dest → keep + update.
fakeWall = 1700000000
fakeNow = 2200
staleLock = Taxi.ChatWatch.Parse("WTS TB summon 70s", "Stay Lock", "Trade - City")
fakeWall = fakeWall + 301
whoResult = Taxi.Registry.ApplyWhoSighting({
  name = "Stay Lock",
  zone = "Thunder Bluff",
  level = 60,
  class = "WARLOCK",
})
eq("stale-lock same zone kept", whoResult, "updated")
eq("stale-lock still listed", Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "Stay Lock") ~= nil, true)

-- Fresh (not stale) seller who'd elsewhere keeps known status.
fakeWall = 1700000400
fakeNow = 2300
local freshLock = Taxi.ChatWatch.Parse("WTS TB summon 50s", "Fresh Lock", "Trade - City")
eq("fresh-lock not stale", Taxi.Registry.IsKnownSellerStale(freshLock), false)
whoResult = Taxi.Registry.ApplyWhoSighting({
  name = "Fresh Lock",
  zone = "Orgrimmar",
  level = 60,
  class = "WARLOCK",
})
eq("fresh-lock moved kept", whoResult, "updated")
eq("fresh-lock still known", Taxi.Registry.IsKnownChatSeller(
  Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "Fresh Lock")), true)

-- Fresh seller again for offline who.
fakeWall = 1700000500
fakeNow = 3000
entry = Taxi.ChatWatch.Parse("WTS Org port 50s", "Porty", "Trade - City")
eq("mage known", Taxi.Registry.IsKnownChatSeller(entry), true)
eq("mage persisted", TaxiDB.knownSellers["mage|porty"] ~= nil, true)

eq("0 players total", Taxi.Prospects.ParseWhoTotal("0 players total"), 0)
eq("1 player total", Taxi.Prospects.ParseWhoTotal("1 player total"), 1)
eq("pluralized total", Taxi.Prospects.ParseWhoTotal("0 |4player:players; total"), 0)
eq("not a total", Taxi.Prospects.ParseWhoTotal("You must wait 2 seconds before using /who again."), nil)

-- Manual who offline removes + unpersists.
Taxi.Prospects.manualWho = true
Taxi.Prospects.manualWhoName = "Porty"
Taxi.Prospects.OnSystemMessage("0 players total")
eq("offline removed", Taxi.Registry.Get(Taxi.ROLES.MAGE, "Porty"), nil)
eq("offline unpersisted", TaxiDB.knownSellers["mage|porty"], nil)
eq("manual who cleared", Taxi.Prospects.manualWhoName, nil)

-- Addon peer replaces known seller → drop from persist store.
fakeWall = 1700000100
local trade = Taxi.ChatWatch.Parse("WTS TB summon 50s", "Addy", "Trade - City")
eq("trade then persist", trade ~= nil and TaxiDB.knownSellers["warlock|addy"] ~= nil, true)
Taxi.Registry.Upsert({
  name = "Addy",
  role = Taxi.ROLES.WARLOCK,
  source = Taxi.SOURCES.ADDON,
  hasAddon = true,
  price = 5000,
  zone = "Orgrimmar",
  dest = "Orgrimmar",
  lastSeen = fakeNow,
  ready = true,
  party = 3,
  shards = 1,
})
eq("addon unpersists known", TaxiDB.knownSellers["warlock|addy"], nil)
eq("addon not known chat", Taxi.Registry.IsKnownChatSeller(
  Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "Addy")), false)

-- LRU cap drops oldest non-self offers.
do
  Taxi.Registry.offers = {}
  TaxiDB.knownSellers = {}
  local prevMax = Taxi.MAX_REGISTRY
  Taxi.MAX_REGISTRY = 3
  for i = 1, 5 do
    fakeNow = 2000 + i
    Taxi.Registry.Upsert({
      name = "Buyer" .. i,
      role = Taxi.ROLES.BUYER,
      source = Taxi.SOURCES.TRADE,
      dest = "Orgrimmar",
      price = 5000,
      lastSeen = fakeNow,
      parseVersion = Taxi.PARSE_VERSION,
    })
  end
  local n = 0
  for _ in pairs(Taxi.Registry.offers) do n = n + 1 end
  eq("lru capped at 3", n, 3)
  eq("lru dropped oldest", Taxi.Registry.Get(Taxi.ROLES.BUYER, "Buyer1"), nil)
  eq("lru kept newest", Taxi.Registry.Get(Taxi.ROLES.BUYER, "Buyer5") ~= nil, true)
  Taxi.MAX_REGISTRY = prevMax
end

-- Old parseVersion known sellers are dropped (and reparsed from raw).
do
  Taxi.Registry.offers = {}
  local heardAt = fakeWall - 600 -- shouted 10m ago (stale for Ready)
  TaxiDB.knownSellers = {
    ["mage|oldport"] = {
      name = "Oldport",
      role = Taxi.ROLES.MAGE,
      source = Taxi.SOURCES.TRADE,
      dest = "uc",
      raw = "bying port to UC",
      channel = "Trade - City",
      wallTime = heardAt,
      parseVersion = 1, -- older than Taxi.PARSE_VERSION
    },
    ["warlock|oldlock"] = {
      name = "Oldlock",
      role = Taxi.ROLES.WARLOCK,
      source = Taxi.SOURCES.TRADE,
      dest = "tb",
      raw = "WTS TB summon 70s",
      channel = "Trade - City",
      wallTime = heardAt,
      parseVersion = 1,
    },
  }
  Taxi.Registry.LoadKnownSellers()
  eq("old parse not restored as mage", Taxi.Registry.Get(Taxi.ROLES.MAGE, "Oldport"), nil)
  local buyer = Taxi.Registry.Get(Taxi.ROLES.BUYER, "Oldport")
  eq("old parse reparsed as buyer", buyer ~= nil, true)
  eq("reparsed parseVersion", buyer and buyer.parseVersion, Taxi.PARSE_VERSION)
  local lock = Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "Oldlock")
  eq("old lock reparsed", lock ~= nil, true)
  eq("reparse keeps wallTime", lock and lock.wallTime, heardAt)
  eq("reparse still stale ready", Taxi.Registry.IsKnownSellerStale(lock), true)
  eq("reparse persisted wallTime", TaxiDB.knownSellers["warlock|oldlock"]
    and TaxiDB.knownSellers["warlock|oldlock"].wallTime, heardAt)
end

if failed > 0 then
  print(string.format("\n%d failure(s)", failed))
  os.exit(1)
end
print("\nall passed")
