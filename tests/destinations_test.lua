#!/usr/bin/env lua
-- Run: lua tests/destinations_test.lua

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

local function topName(query)
  local hits = Taxi.Destinations.Search(query, 5)
  return hits[1] and hits[1].name
end

local function includes(query, name)
  for _, place in ipairs(Taxi.Destinations.Search(query, 12)) do
    if place.name == name then return true end
  end
  return false
end

eq("cmap has orgrimmar", Taxi.Destinations.FindByName("Orgrimmar") ~= nil, true)
eq("cmap has scholomance", Taxi.Destinations.FindByName("Scholomance") ~= nil, true)
eq("prefix storm → Stormwind", topName("storm"), "Stormwind City")
eq("alias org → Orgrimmar", topName("org"), "Orgrimmar")
eq("fuzzy thbl → Thunder Bluff", includes("thbl", "Thunder Bluff"), true)
eq("fuzzy orgrm → Orgrimmar", includes("orgrm", "Orgrimmar"), true)
eq("fuzzy schlo → Scholomance", includes("schlo", "Scholomance"), true)
eq("fuzzy blckrock → Blackrock Mountain or Depths", includes("blckrock", "Blackrock Mountain") or includes("blckrock", "Blackrock Depths"), true)
eq("typo orgrimnar → Orgrimmar", includes("orgrimnar", "Orgrimmar"), true)
eq("crossroads → The Crossroads", topName("crossroads"), "The Crossroads")
eq("xr → The Crossroads", includes("xr", "The Crossroads"), true)
eq("empty returns some results", #Taxi.Destinations.Search("", 5) > 0, true)
eq("rebuild keeps aliases", (function()
  Taxi.Destinations.Rebuild()
  return includes("xr", "The Crossroads")
end)(), true)

-- Who-zone / prospect query planning
do
  local prevZone = Taxi.Util.ZoneText
  Taxi.Util.ZoneText = function() return "Undercity" end

  local xr = Taxi.Destinations.FindByName("The Crossroads")
  eq("crossroads not capital", Taxi.Destinations.IsCapital(xr), false)
  local zones = Taxi.Destinations.WhoZones(xr)
  eq("crossroads who city", zones[1], "The Crossroads")
  eq("crossroads who zone", zones[2], "The Barrens")
  local qs = Taxi.Prospects.QueriesFor(xr)
  eq("crossroads one who query", #qs, 1)
  eq("crossroads warlock class", qs[1] and qs[1].class, "Warlock")
  eq("crossroads who uses parent zone", qs[1] and qs[1].zone, "The Barrens")
  eq("crossroads who min 20", qs[1] and qs[1].minLevel, 20)
  eq(
    "crossroads who filter",
    Taxi.Prospects.BuildWhoFilter("Warlock", "The Barrens", 20),
    'c-"Warlock" 20-60 z-"The Barrens"'
  )

  local org = Taxi.Destinations.FindByName("Orgrimmar")
  eq("org is capital", Taxi.Destinations.IsCapital(org), true)
  eq("org who zones single", #Taxi.Destinations.WhoZones(org), 1)
  -- In Undercity → Orgrimmar: mage who here, portal level 40 for Org.
  local oq = Taxi.Prospects.QueriesFor(org)
  eq("uc→org one mage query", #oq, 1)
  eq("uc→org mage class", oq[1] and oq[1].class, "Mage")
  eq("uc→org who zone is here", oq[1] and oq[1].zone, "Undercity")
  eq("uc→org mage min 40", oq[1] and oq[1].minLevel, 40)
  eq("uc→org portals dest", oq[1] and oq[1].portals and oq[1].portals[1], "Orgrimmar")
  eq("org portal level", Taxi.Destinations.PortalLevel(org), 40)
  eq("tb portal level", Taxi.Destinations.PortalLevel("Thunder Bluff"), 50)
  eq("darn portal level", Taxi.Destinations.PortalLevel("Darnassus"), 50)
  local tbq = Taxi.Prospects.QueriesFor(Taxi.Destinations.FindByName("Thunder Bluff"))
  eq("uc→tb mage min 50", tbq[1] and tbq[1].minLevel, 50)

  -- Outside a capital → capital target is still warlocks at the dest.
  Taxi.Util.ZoneText = function() return "The Barrens" end
  local barrensOrg = Taxi.Prospects.QueriesFor(org)
  eq("barrens→org warlock", barrensOrg[1] and barrensOrg[1].class, "Warlock")
  eq("barrens→org zone Org", barrensOrg[1] and barrensOrg[1].zone, "Orgrimmar")

  Taxi.Util.ZoneText = prevZone
  eq(
    "org who filter",
    Taxi.Prospects.BuildWhoFilter("Mage", "Undercity", 40),
    'c-"Mage" 40-60 z-"Undercity"'
  )

  eq("crossroads is settlement", Taxi.Destinations.IsSettlement("The Crossroads"), true)
  eq("ratchet is settlement", Taxi.Destinations.IsSettlement("Ratchet"), true)
  eq("barrens not settlement", Taxi.Destinations.IsSettlement("The Barrens"), false)
  eq("wc is dungeon", Taxi.Destinations.IsDungeon("Wailing Caverns"), true)
  eq("crossroads not dungeon", Taxi.Destinations.IsDungeon("The Crossroads"), false)
  eq("xr same zone as barrens", Taxi.Destinations.SameZone("The Crossroads", "The Barrens"), true)
  eq("ratchet same zone as xr", Taxi.Destinations.SameZone("Ratchet", "The Crossroads"), true)
  eq("wc same zone as barrens", Taxi.Destinations.SameZone("Wailing Caverns", "The Barrens"), true)
  eq("org not same zone as barrens", Taxi.Destinations.SameZone("Orgrimmar", "The Barrens"), false)

  -- Dest sort geo: mages prefer player's city; locks prefer the Dest search.
  local tb = Taxi.Destinations.FindByName("Thunder Bluff")
  local mageHere = {
    role = Taxi.ROLES.MAGE,
    name = "Local Port",
    from = "Undercity",
    portals = { "Thunder Bluff", "Orgrimmar" },
    price = 6000,
  }
  local mageThere = {
    role = Taxi.ROLES.MAGE,
    name = "Remote Port",
    from = "Orgrimmar",
    portals = { "Thunder Bluff", "Undercity" },
    price = 4000,
  }
  local lockAtDest = {
    role = Taxi.ROLES.WARLOCK,
    name = "Dest Lock",
    dest = "Thunder Bluff",
    from = "Thunder Bluff",
    price = 7000,
  }
  Taxi.Util.ZoneText = function() return "Undercity" end
  eq("mage here locScore 0", Taxi.Destinations.DestLocationScore(mageHere, tb, "Undercity"), 0)
  eq("mage remote locScore 2", Taxi.Destinations.DestLocationScore(mageThere, tb, "Undercity"), 2)
  eq("mage here beats remote", 
    Taxi.Destinations.DestLocationScore(mageHere, tb, "Undercity")
      < Taxi.Destinations.DestLocationScore(mageThere, tb, "Undercity"), true)
  -- Cheaper remote mage must not win on geo when player is in UC.
  eq(
    "mage not scored vs Dest search",
    Taxi.Destinations.DestLocationScore(mageThere, org, "Undercity"),
    2
  )
  eq("lock at dest locScore 0", Taxi.Destinations.DestLocationScore(lockAtDest, tb, "Undercity"), 0)
  eq("lock elsewhere locScore 2", Taxi.Destinations.DestLocationScore({
    role = Taxi.ROLES.WARLOCK,
    dest = "Orgrimmar",
    from = "Orgrimmar",
  }, tb, "Undercity"), 2)

  -- Soft-summon clicker location: settlement matches parent-zone Dest via SameZone.
  local barrens = Taxi.Destinations.FindByName("The Barrens")
  eq(
    "clicker at XR matches Barrens Dest",
    Taxi.Destinations.EntryMatches({
      role = Taxi.ROLES.CLICKER,
      from = "The Crossroads",
      zone = "The Crossroads",
    }, barrens),
    true
  )
  eq(
    "clicker VoS matches Org Dest",
    Taxi.Destinations.EntryMatches({
      role = Taxi.ROLES.CLICKER,
      from = "Valley of Strength",
      zone = "Valley of Strength",
    }, org),
    true
  )

  eq("FormatPortals nil", Taxi.Destinations.FormatPortals(nil), nil)
  eq("FormatPortals empty", Taxi.Destinations.FormatPortals({}), nil)
  eq(
    "FormatPortals all capitals",
    Taxi.Destinations.FormatPortals(Taxi.Destinations.AllCapitals()),
    "All capitals"
  )
  eq(
    "FormatPortals horde set",
    Taxi.Destinations.FormatPortals({ "Orgrimmar", "Undercity", "Thunder Bluff" }),
    "All capitals"
  )
  eq(
    "FormatPortals alliance set",
    Taxi.Destinations.FormatPortals({ "Stormwind City", "Ironforge", "Darnassus" }),
    "All capitals"
  )
  eq(
    "FormatPortals partial",
    Taxi.Destinations.FormatPortals({ "Orgrimmar", "Undercity" }),
    "Orgrimmar / Undercity"
  )
end

-- Dest Request whisper: tip price only for tips sellers; else listed fare.
do
  eq("chat money 50s", Taxi.Util.FormatChatMoney(5000), "50s")
  eq("chat money 1g", Taxi.Util.FormatChatMoney(10000), "1g")
  eq("chat money 1g50s", Taxi.Util.FormatChatMoney(15000), "1g50s")
  eq("tip default 30s", Taxi.Util.TipPriceCopper(), 3000)
  eq(
    "dest tell summon listed",
    Taxi.Util.FormatDestRequestTell({
      role = Taxi.ROLES.WARLOCK,
      price = 2000,
    }, "uc"),
    "inv for summon to Undercity 20s - Taxi Cab addon"
  )
  eq(
    "dest tell port listed",
    Taxi.Util.FormatDestRequestTell({
      role = Taxi.ROLES.MAGE,
      price = 5000,
    }, "Orgrimmar"),
    "inv for port to Orgrimmar 50s - Taxi Cab addon"
  )
  eq(
    "dest tell tips uses tip price",
    Taxi.Util.FormatDestRequestTell({
      role = Taxi.ROLES.MAGE,
      tips = true,
      price = 0,
    }, "Thunder Bluff"),
    "inv for port to Thunder Bluff 30s - Taxi Cab addon"
  )
  eq(
    "dest tell tips custom tip",
    Taxi.Util.FormatDestRequestTell({
      role = Taxi.ROLES.MAGE,
      tips = true,
      price = 0,
    }, "Thunder Bluff", 5500),
    "inv for port to Thunder Bluff 55s - Taxi Cab addon"
  )
  eq(
    "dest tell clicker assumed",
    Taxi.Util.FormatDestRequestTell({
      role = Taxi.ROLES.CLICKER,
      price = 100,
    }, "Undercity"),
    "inv for summon to Undercity 50s - Taxi Cab addon"
  )
  eq(
    "dest trade ask",
    Taxi.Util.FormatDestTradeAsk("Orgrimmar"),
    "WTB port/summon Orgrimmar 50s - Taxi Cab addon"
  )
  eq(
    "dest trade ask uc",
    Taxi.Util.FormatDestTradeAsk("uc", 5000),
    "WTB port/summon Undercity 50s - Taxi Cab addon"
  )
end

if failed > 0 then
  print(string.format("\n%d failure(s)", failed))
  os.exit(1)
end
print("\nall passed")
