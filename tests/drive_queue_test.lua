#!/usr/bin/env lua
-- Run: lua tests/drive_queue_test.lua

local harnessPath = (arg[0]:match("^(.*)[/\\]") or ".")
local Taxi = assert(loadfile(harnessPath .. "/harness.lua"))()
assert(loadfile(harnessPath .. "/../SelfService.lua"))("Taxi", Taxi)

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
Taxi.Util.Now = function() return fakeNow end
Taxi.Util.ZoneText = function() return "The Barrens" end
Taxi.Util.RegionText = function() return "The Crossroads" end
Taxi.Util.PlayerName = function() return "Local Driver" end
Taxi.Self.CanSummon = function() return true end
Taxi.Self.CanPortal = function() return false end
Taxi.Self.IsPausedInDungeon = function() return false end
Taxi.Self.EnabledPortals = function() return Taxi.Destinations.AllCapitals() end
Taxi.Util.SoulShards = function() return 5 end
Taxi.Util.PartySameZoneCount = function() return 3 end
Taxi.Self.DB = function()
  return {
    offerSummon = true,
    offerPortal = false,
    offerClicker = false,
    summonPrice = 5000,
    clickerMinPrice = 1000,
    pauseInDungeon = true,
    portalCities = {},
  }
end

Taxi.Registry.offers = {}
Taxi.Registry.demand = {}

-- Matching buyer: dest SameZone as driver (Crossroads ≡ Barrens).
Taxi.Registry.Upsert({
  name = "Rider XR",
  role = Taxi.ROLES.BUYER,
  source = Taxi.SOURCES.TRADE,
  dest = "The Crossroads",
  from = "Orgrimmar",
  price = 5000,
  lastSeen = fakeNow,
  hasAddon = true,
})
-- Non-matching: Org dest while we are in Barrens.
Taxi.Registry.Upsert({
  name = "Rider Org",
  role = Taxi.ROLES.BUYER,
  source = Taxi.SOURCES.TRADE,
  dest = "Orgrimmar",
  from = "Thunder Bluff",
  price = 5000,
  lastSeen = fakeNow,
})

local ctx = {
  zone = "The Barrens",
  canSummon = true,
  canPortal = false,
}
local matched = Taxi.Registry.ListMatchingBuyers(ctx)
eq("queue has one", #matched, 1)
eq("queue is XR rider", matched[1] and matched[1].name, "Rider XR")

-- Org warlock: Rider Org (dest Org) + Rider XR (from Org) both match.
local orgCtx = { zone = "Orgrimmar", canSummon = true, canPortal = false }
local orgMatch = Taxi.Registry.ListMatchingBuyers(orgCtx)
eq("org lock sees both", #orgMatch, 2)
-- Ironforge lock: neither buyer's dest/from is IF.
local ifCtx = { zone = "Ironforge", canSummon = true, canPortal = false }
eq("if lock sees none", #Taxi.Registry.ListMatchingBuyers(ifCtx), 0)

-- Warlocks/Mages: green Ready → yellow stale → blocked.
-- Clickers: green Available (solo) first.
local fakeWall = 1e9
Taxi.Util.WallClock = function() return fakeWall end

Taxi.Registry.Upsert({
  name = "Locky",
  role = Taxi.ROLES.WARLOCK,
  source = Taxi.SOURCES.TRADE,
  dest = "Ratchet",
  price = 5000,
  lastSeen = fakeNow,
  wallTime = fakeWall, -- fresh known → green
})
Taxi.Registry.Upsert({
  name = "Porty",
  role = Taxi.ROLES.MAGE,
  source = Taxi.SOURCES.TRADE,
  dest = "Orgrimmar",
  portals = { "Orgrimmar", "Undercity" },
  price = 100, -- cheap but stale yellow must lose to green ready
  lastSeen = fakeNow,
  wallTime = fakeWall - 600,
})
Taxi.Registry.Upsert({
  name = "FreshPort",
  role = Taxi.ROLES.MAGE,
  source = Taxi.SOURCES.TRADE,
  dest = "Undercity",
  portals = { "Undercity" },
  price = 8000,
  lastSeen = fakeNow,
  wallTime = fakeWall, -- fresh known → green
})
Taxi.Registry.Upsert({
  name = "Clicky",
  role = Taxi.ROLES.CLICKER,
  source = Taxi.SOURCES.ADDON,
  hasAddon = true,
  zone = "The Barrens",
  party = 1,
  price = 1000,
  lastSeen = fakeNow,
})
Taxi.Registry.Upsert({
  name = "AssistClick",
  role = Taxi.ROLES.CLICKER,
  source = Taxi.SOURCES.ADDON,
  hasAddon = true,
  zone = "The Barrens",
  party = 3,
  summonAssist = true,
  ready = true,
  price = 900,
  lastSeen = fakeNow,
})
Taxi.Registry.Upsert({
  name = "ReadyLock",
  role = Taxi.ROLES.WARLOCK,
  source = Taxi.SOURCES.ADDON,
  hasAddon = true,
  ready = true,
  party = 3,
  shards = 5,
  price = 4000,
  lastSeen = fakeNow - 10,
})
Taxi.Registry.Upsert({
  name = "ReadyMage",
  role = Taxi.ROLES.MAGE,
  source = Taxi.SOURCES.ADDON,
  hasAddon = true,
  ready = true,
  party = 1,
  shards = 3,
  price = 5000,
  lastSeen = fakeNow,
})
Taxi.Registry.Upsert({
  name = "CheapNotReady",
  role = Taxi.ROLES.WARLOCK,
  source = Taxi.SOURCES.ADDON,
  hasAddon = true,
  ready = false,
  party = 1,
  shards = 0,
  price = 100,
  lastSeen = fakeNow,
})

local locks = Taxi.Registry.ListOnTheRoad(Taxi.ROLES.WARLOCK)
eq("warlock green first", locks[1] and locks[1].name, "ReadyLock")
local lockyIdx, cheapIdx
for i, e in ipairs(locks) do
  if e.name == "Locky" then lockyIdx = i end
  if e.name == "CheapNotReady" then cheapIdx = i end
end
eq("fresh known before blocked", (lockyIdx or 99) < (cheapIdx or 0), true)

local mages = Taxi.Registry.ListOnTheRoad(Taxi.ROLES.MAGE)
eq("mage green addon first", mages[1] and mages[1].name, "ReadyMage")
local portyIdx, freshIdx
for i, e in ipairs(mages) do
  if e.name == "Porty" then portyIdx = i end
  if e.name == "FreshPort" then freshIdx = i end
end
eq("green known before yellow stale", (freshIdx or 99) < (portyIdx or 0), true)
eq("addon green before yellow stale", 1 < (portyIdx or 0), true)

local clicks = Taxi.Registry.ListOnTheRoad(Taxi.ROLES.CLICKER)
eq("available solo first", clicks[1] and clicks[1].name, "Clicky")
local assistIdx
for i, e in ipairs(clicks) do
  if e.name == "AssistClick" then assistIdx = i end
end
eq("available before in-party", 1 < (assistIdx or 0), true)

eq("warlocks only", #locks >= 2, true)
eq("mages only", #mages >= 2, true)
eq("clickers only", #clicks >= 2, true)
for _, e in ipairs(locks) do
  eq("lock role", e.role, Taxi.ROLES.WARLOCK)
end
for _, e in ipairs(mages) do
  eq("mage role", e.role, Taxi.ROLES.MAGE)
end
for _, e in ipairs(clicks) do
  eq("clicker role", e.role, Taxi.ROLES.CLICKER)
end
eq("warlock count", Taxi.Registry.Count(Taxi.ROLES.WARLOCK) >= 2, true)

local riders = Taxi.Registry.List(Taxi.ROLES.BUYER) or {}
eq("riders lists buyers", #riders >= 2, true)

-- Nearby clickers for Find clickers (region Crossroads prio over zone-only).
Taxi.Registry.Upsert({
  name = "ZoneOnly",
  role = Taxi.ROLES.CLICKER,
  source = Taxi.SOURCES.ADDON,
  hasAddon = true,
  zone = "The Barrens",
  party = 1,
  price = 1000,
  lastSeen = fakeNow,
})
Taxi.Registry.Upsert({
  name = "RegionClick",
  role = Taxi.ROLES.CLICKER,
  source = Taxi.SOURCES.ADDON,
  hasAddon = true,
  zone = "The Crossroads",
  party = 1,
  price = 1000,
  lastSeen = fakeNow,
})
local near = Taxi.Registry.ListNearbyClickers("The Barrens")
eq("nearby clickers found", #near >= 2, true)
eq("region clicker first", near[1] and near[1].name, "RegionClick")

-- Invite tell formatting.
local clickerTell = Taxi.Util.FormatClickerInviteTell("The Barrens")
eq("clicker tell has Barrens", clickerTell:find("Barrens", 1, true) ~= nil, true)
eq("clicker tell suffix", clickerTell:find("Taxi Cab addon", 1, true) ~= nil, true)

eq("clickers needed solo", (function()
  Taxi.Util.PartySameZoneCount = function() return 1 end
  local n = Taxi.Util.ClickersNeeded()
  Taxi.Util.PartySameZoneCount = function() return 3 end
  return n
end)(), 2)
eq("clicker share 20pct", Taxi.Util.ClickerShareGph(5000 * 6, 5000, 1000), 6000)
eq(
  "clicker need ask with est",
  Taxi.Util.FormatClickerNeedAsk(1000, 6000, 2),
  "Need Clickers for summons 10s each. est 60s gold/hour"
)
eq(
  "clicker need ask singular",
  Taxi.Util.FormatClickerNeedAsk(1000, 0, 1),
  "Need Clicker for summons 10s each."
)
eq(
  "warlock need ask",
  Taxi.Util.FormatWarlockNeedAsk("The Barrens"),
  "Need Warlock for summons in The Barrens."
)
eq(
  "barker summon zone",
  Taxi.Util.FormatBarkerAsk("summon", "The Barrens", 5000),
  "WTS summon to The Barrens 50s"
)
eq(
  "barker port list",
  Taxi.Util.FormatBarkerAsk("port", { "Orgrimmar", "Undercity", "Thunder Bluff" }, 5000),
  "WTS port to Orgrimmar, Undercity, Thunder Bluff 50s"
)
eq("barker empty dests", Taxi.Util.FormatBarkerAsk("port", {}, 5000), nil)

local buyerTell = Taxi.Util.FormatBuyerInviteTell({ dest = "The Crossroads" }, "summon", 5000)
eq(
  "buyer tell format",
  buyerTell,
  "inviting for summon to The Crossroads 50s - Taxi Cab addon"
)
eq(
  "whisper suffix helper",
  Taxi.Util.EnsureWhisperSuffix("hello"),
  "hello - Taxi Cab addon"
)
eq(
  "whisper suffix idempotent",
  Taxi.Util.EnsureWhisperSuffix("hi - Taxi Cab addon"),
  "hi - Taxi Cab addon"
)

-- InvitePlayer mocks while debug mock active, else needs InviteUnit.
local invited = {}
InviteUnit = function(name) invited[#invited + 1] = name end
SendChatMessage = function(msg, chatType, _, target)
  invited[#invited + 1] = { msg = msg, chatType = chatType, target = target }
end
Taxi.Util.DebugMockActive = function() return false end
local ok = Taxi.Util.InvitePlayer("Clicky", "Taxi Cab: test tell")
eq("invite ok", ok, true)
eq("whisper then invite", type(invited[1]) == "table" and invited[1].target, "Clicky")
eq("InviteUnit called", invited[2], "Clicky")

-- DriveReadyStatus + CanInviteBuyer
do
  Taxi.Util.SoulShards = function() return 5 end
  Taxi.Util.PartySameZoneCount = function() return 3 end
  Taxi.Self.IsPausedInDungeon = function() return false end
  local ready, reasons = Taxi.Self.DriveReadyStatus()
  eq("drive ready", ready, true)
  eq("drive ready no reasons", #reasons, 0)

  Taxi.Util.SoulShards = function() return 0 end
  ready, reasons = Taxi.Self.DriveReadyStatus()
  eq("drive not ready mats", ready, false)
  eq("drive missing mats", reasons[1], "missing mats")

  Taxi.Util.SoulShards = function() return 5 end
  Taxi.Util.PartySameZoneCount = function() return 1 end
  ready, reasons = Taxi.Self.DriveReadyStatus()
  eq("drive not ready clickers", ready, false)
  eq("drive missing clickers", reasons[1], "missing clickers")
  Taxi.Util.PartySameZoneCount = function() return 3 end

  local buyer = { dest = "The Crossroads", from = "Orgrimmar", name = "R" }
  local ok, service, reason = Taxi.Self.CanInviteBuyer(buyer)
  eq("can invite barrens summon", ok, true)
  eq("invite service summon", service, "summon")

  Taxi.Util.SoulShards = function() return 0 end
  ok, service, reason = Taxi.Self.CanInviteBuyer(buyer)
  eq("no mats blocks", ok, false)
  eq("no mats reason", reason, "no mats")
  Taxi.Util.SoulShards = function() return 5 end

  Taxi.Util.PartySameZoneCount = function() return 1 end
  ok, _, reason = Taxi.Self.CanInviteBuyer(buyer)
  eq("no party blocks", ok, false)
  eq("no party reason", reason, "party not nearby")
  Taxi.Util.PartySameZoneCount = function() return 3 end

  Taxi.Util.ZoneText = function() return "Ironforge" end
  ok, _, reason = Taxi.Self.CanInviteBuyer(buyer)
  eq("wrong zone blocks", ok, false)
  eq("wrong zone reason", reason, "wrong zone")
  Taxi.Util.ZoneText = function() return "The Barrens" end

  Taxi.Self.IsPausedInDungeon = function() return true end
  ok, _, reason = Taxi.Self.CanInviteBuyer(buyer)
  eq("dungeon pause blocks", ok, false)
  eq("dungeon reason", reason, "in dungeon")
  Taxi.Self.IsPausedInDungeon = function() return false end
end

-- Clicker DriveReadyStatus: clear gaps (no warlock / not nearby / missing clicker).
do
  Taxi.Self.CanSummon = function() return false end
  Taxi.Self.CanPortal = function() return false end
  Taxi.Self.DB = function()
    return { offerSummon = false, offerPortal = false, offerClicker = true, pauseInDungeon = false }
  end
  Taxi.Self.IsPausedInDungeon = function() return false end

  local units = {}
  UnitExists = function(unit) return units[unit] and units[unit].exists end
  UnitName = function(unit) return units[unit] and units[unit].name end
  UnitClass = function(unit)
    local u = units[unit]
    if not u then return nil end
    return u.class, u.class
  end
  UnitIsUnit = function() return false end
  Taxi.Util.SameMap = function(unit) return units[unit] and units[unit].same end
  GetNumGroupMembers = function() return 1 end
  GetNumPartyMembers = function() return 0 end
  IsInRaid = function() return false end
  IsInGroup = function() return false end
  Taxi.Registry.offers = {}
  Taxi.Comms.peers = Taxi.Comms.peers or {}

  -- Restore real party count for clicker gap tests.
  local realPartyCount = Taxi.Util.PartySameZoneCountReal
  Taxi.Util.PartySameZoneCount = function()
    return realPartyCount and realPartyCount() or 1
  end

  local ready, reasons = Taxi.Self.DriveReadyStatus()
  eq("clicker solo not ready", ready, false)
  eq("clicker solo no warlock", reasons[1], "no warlock")

  units.party1 = { name = "Far Lock", class = "WARLOCK", exists = true, same = false }
  GetNumPartyMembers = function() return 1 end
  IsInGroup = function() return true end
  ready, reasons = Taxi.Self.DriveReadyStatus()
  eq("clicker far lock not ready", ready, false)
  eq("clicker far lock reason", reasons[1], "warlock not nearby")

  units.party1.same = true
  units.party2 = { name = nil, class = "WARRIOR", exists = false, same = false }
  ready, reasons = Taxi.Self.DriveReadyStatus()
  eq("clicker lock only not ready", ready, false)
  eq("clicker lock only missing clicker", reasons[1], "missing clicker")

  units.party2 = { name = "Other Click", class = "WARRIOR", exists = true, same = true }
  GetNumPartyMembers = function() return 2 end
  ready, reasons = Taxi.Self.DriveReadyStatus()
  eq("clicker full assist ready", ready, true)
  eq("clicker full assist no reasons", #reasons, 0)

  Taxi.Registry.Upsert({
    name = "Far Lock",
    role = Taxi.ROLES.WARLOCK,
    source = Taxi.SOURCES.ADDON,
    hasAddon = true,
    lastSeen = fakeNow,
  })
  ready, reasons = Taxi.Self.DriveReadyStatus()
  eq("clicker taxi lock not ready", ready, false)
  eq("clicker taxi lock reason", reasons[1], "warlock has Taxi")
end

if failed > 0 then
  print(string.format("\n%d failure(s)", failed))
  os.exit(1)
end
print("\nall passed")
