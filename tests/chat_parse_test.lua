#!/usr/bin/env lua
-- Run: lua tests/chat_parse_test.lua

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

local function portalsKey(entry)
  if not entry or not entry.portals then return nil end
  return table.concat(entry.portals, ",")
end

local function hasPortal(entry, placeName)
  if not entry or not entry.portals then return false end
  for _, name in ipairs(entry.portals) do
    if name == placeName then return true end
  end
  return false
end

-- Portal seller
do
  local LINE =
    "WTS Ports in UC to TB/ORG! 50s each! Also selling level 55 mage water! 1g for 6 stacks - lower level water for tips! PST!"
  local entry = Taxi.ChatWatch.Parse(LINE, "Sofii Gravespark", "Trade - City")
  eq("seller creates entry", entry ~= nil, true)
  eq("seller name", entry and entry.name, "Sofii Gravespark")
  eq("seller role mage", entry and entry.role, Taxi.ROLES.MAGE)
  eq("seller price 50s", entry and entry.price, 5000)
  eq("seller from uc", entry and entry.from, "uc")
  eq("seller Location UC", Taxi.Util.EntryLocation(entry), "Undercity")
  eq("seller raw kept", entry and entry.raw, LINE)
  eq("seller has TB portal", hasPortal(entry, "Thunder Bluff"), true)
  eq("seller has Org portal", hasPortal(entry, "Orgrimmar"), true)
  eq("seller no UC portal", hasPortal(entry, "Undercity"), false)
  eq("seller two portals", entry and #entry.portals, 2)
  local tb = Taxi.Destinations.FindByName("Thunder Bluff")
  local org = Taxi.Destinations.FindByName("Orgrimmar")
  local uc = Taxi.Destinations.FindByName("Undercity")
  eq("seller matches TB dest", tb and Taxi.Destinations.EntryMatches(entry, tb), true)
  eq("seller matches Org dest", org and Taxi.Destinations.EntryMatches(entry, org), true)
  eq("seller not UC dest", uc and Taxi.Destinations.EntryMatches(entry, uc), false)
end

-- "Selling UC ports in org" — only UC portal; Location Org
do
  local LINE = "Selling UC ports in org 50s. PST for [inv]"
  local entry = Taxi.ChatWatch.Parse(LINE, "Loosh Boneman", "Trade - City")
  eq("loosh creates", entry ~= nil, true)
  eq("loosh mage", entry and entry.role, Taxi.ROLES.MAGE)
  eq("loosh from org", entry and entry.from, "org")
  eq("loosh Location Org", Taxi.Util.EntryLocation(entry), "Orgrimmar")
  eq("loosh only UC", portalsKey(entry), "Undercity")
  eq("loosh price 50s", entry and entry.price, 5000)
  local uc = Taxi.Destinations.FindByName("Undercity")
  local org = Taxi.Destinations.FindByName("Orgrimmar")
  eq("loosh matches UC", uc and Taxi.Destinations.EntryMatches(entry, uc), true)
  eq("loosh not Org dest", org and Taxi.Destinations.EntryMatches(entry, org), false)
end

-- "WTS ports uc/tb/org - any city" — three horde capitals
do
  local LINE = "WTS ports uc/tb/org - 60s - any city"
  local entry = Taxi.ChatWatch.Parse(LINE, "Smokin Zaza", "Trade - City")
  eq("zaza creates", entry ~= nil, true)
  eq("zaza mage", entry and entry.role, Taxi.ROLES.MAGE)
  eq("zaza price 60s", entry and entry.price, 6000)
  eq("zaza from nil", entry and entry.from, nil)
  eq(
    "zaza horde three",
    portalsKey(entry),
    "Orgrimmar,Undercity,Thunder Bluff"
  )
  eq("zaza no SW", hasPortal(entry, "Stormwind City"), false)
end

-- "PORTS ORG ---> TB OR UC" — Org is Location; TB+UC are destinations; tips
do
  local LINE = "PORTS ORG ---> TB OR UC PAY WHAT YOU LIKE! PST!"
  local entry = Taxi.ChatWatch.Parse(LINE, "Let Ni", "Trade - City")
  eq("letni creates", entry ~= nil, true)
  eq("letni mage", entry and entry.role, Taxi.ROLES.MAGE)
  eq("letni from org", entry and entry.from, "org")
  eq("letni Location Org", Taxi.Util.EntryLocation(entry), "Orgrimmar")
  eq("letni portals TB+UC", portalsKey(entry), "Undercity,Thunder Bluff")
  eq("letni no Org portal", hasPortal(entry, "Orgrimmar"), false)
  eq("letni tips", entry and entry.tips, true)
  eq("letni price 0", entry and entry.price, 0)
  eq("letni not assumed", entry and entry.assumedPrice, nil)
end

-- Spaced arrow: "PORTS TB ------ > UC OR ORG" — Location TB; destinations UC+Org
do
  local LINE = "PORTS TB ------ > UC OR ORG PAY WHAT YOU LIKE! PST!"
  local entry = Taxi.ChatWatch.Parse(LINE, "Let Ni", "Trade - City")
  eq("letni2 creates", entry ~= nil, true)
  eq("letni2 mage", entry and entry.role, Taxi.ROLES.MAGE)
  eq("letni2 from tb", entry and entry.from, "tb")
  eq("letni2 Location TB", Taxi.Util.EntryLocation(entry), "Thunder Bluff")
  eq("letni2 portals UC+Org", portalsKey(entry), "Orgrimmar,Undercity")
  eq("letni2 has UC", hasPortal(entry, "Undercity"), true)
  eq("letni2 has Org", hasPortal(entry, "Orgrimmar"), true)
  eq("letni2 no TB portal", hasPortal(entry, "Thunder Bluff"), false)
  eq("letni2 FormatPortals", Taxi.Destinations.FormatPortals(entry.portals), "Orgrimmar / Undercity")
  eq("letni2 tips", entry and entry.tips, true)
  eq("letni2 price 0", entry and entry.price, 0)
end

-- "WTS port" with no cities → all capitals
do
  local LINE = "WTS port 50s"
  local entry = Taxi.ChatWatch.Parse(LINE, "All Ports Mage", "Trade - City")
  eq("allports creates", entry ~= nil, true)
  eq("allports count", entry and #entry.portals, #Taxi.Destinations.AllCapitals())
  eq("allports has Org", hasPortal(entry, "Orgrimmar"), true)
  eq("allports has SW", hasPortal(entry, "Stormwind City"), true)
end

-- Portal buyer (WTB PORT) — assumed price when none stated
do
  local LINE = "WTB PORT TO OGR AND 55 WATER"
  local entry = Taxi.ChatWatch.Parse(LINE, "Don Presto", "Trade - City")
  eq("buyer creates entry", entry ~= nil, true)
  eq("buyer name", entry and entry.name, "Don Presto")
  eq("buyer role", entry and entry.role, Taxi.ROLES.BUYER)
  eq("buyer dest ogr", entry and entry.dest, "ogr")
  eq("buyer assumed 50s", entry and entry.price, 5000)
  eq("buyer assumed flag", entry and entry.assumedPrice, true)
  eq("buyer from unknown", entry and entry.from, nil)
  eq("buyer raw kept", entry and entry.raw, LINE)
  eq("buyers tab has don", Taxi.Registry.Get(Taxi.ROLES.BUYER, "Don Presto") ~= nil, true)

  local org = Taxi.Destinations.FindByName("Orgrimmar")
  eq("ogr matches orgrimmar", org and Taxi.Destinations.EntryMatches(entry, org), true)
  eq("ogr formats to Orgrimmar", Taxi.Destinations.FormatLabel(entry.dest), "Orgrimmar")
  eq("tb/org formats", Taxi.Destinations.FormatLabel("tb/org"), "Thunder Bluff / Orgrimmar")

  local demand = Taxi.Registry.ListDemand()
  local orgDemand, ucDemand
  for _, row in ipairs(demand) do
    if row.name == "Orgrimmar" then orgDemand = row end
    if row.name == "Undercity" then ucDemand = row end
  end
  eq("demand has orgrimmar", orgDemand ~= nil, true)
  eq("demand org to count", orgDemand and orgDemand.toCount, 1)
  eq("demand org to total 50s", orgDemand and orgDemand.toTotal, 5000)
  eq("demand org from empty", orgDemand and (orgDemand.fromCount or 0), 0)
  -- No From when the shout doesn't say where they are.
  eq("demand no undercity from", ucDemand == nil or (ucDemand.fromCount or 0) == 0, true)
end

-- Summon seller with dest before "summon": WTS TB summon 70s
do
  local LINE = "WTS TB summon 70s"
  local entry = Taxi.ChatWatch.Parse(LINE, "Lock Example", "Trade - City")
  eq("summon creates entry", entry ~= nil, true)
  eq("summon name", entry and entry.name, "Lock Example")
  eq("summon role warlock", entry and entry.role, Taxi.ROLES.WARLOCK)
  eq("summon class fallback warlock", entry and entry.class, "WARLOCK")
  eq("summon price 70s", entry and entry.price, 7000)
  eq("summon dest tb", entry and entry.dest, "tb")
  eq("summon raw kept", entry and entry.raw, LINE)
  eq("summons tab has lock", Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "Lock Example") ~= nil, true)

  local tb = Taxi.Destinations.FindByName("Thunder Bluff")
  eq("tb matches thunder bluff", tb and Taxi.Destinations.EntryMatches(entry, tb), true)
end

-- Guild hiring / summoner-network recruit is not a summons seller
do
  local LINE =
    "<Azeroth Transport Co.> is HIRING! Recruiting Real Player Warlocks and Portal Clickers for our growing summoner network! Join Warlock Summon Robins! All clickers receive a split of summon fares! PST to join!"
  local entry = Taxi.ChatWatch.Parse(LINE, "Infernus Maledictus", "Trade - City")
  eq("hiring ad ignored", entry, nil)
  eq(
    "hiring not on summons",
    Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "Infernus Maledictus") == nil,
    true
  )
end

-- Summon offer with no known place is ignored
do
  local LINE = "offering summons pst"
  local entry = Taxi.ChatWatch.Parse(LINE, "Vague Lock", "Trade - City")
  eq("vague summon ignored", entry, nil)
  eq("vague not on summons", Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "Vague Lock") == nil, true)
end

-- Chat GUID supplies real class (druid advertising summons ≠ warlock color)
do
  local LINE = "WTS TB summon 70s"
  local entry = Taxi.ChatWatch.Parse(LINE, "Gay Kyle", "Trade - City", "Player-DRUID")
  eq("guid summon role still warlock service", entry and entry.role, Taxi.ROLES.WARLOCK)
  eq("guid summon class is druid", entry and entry.class, "DRUID")
end

-- Yell (not a Trade channel) should still be watched
do
  local LINE = "WTS TB summon 70s"
  local entry = Taxi.ChatWatch.Parse(LINE, "Yell Lock", "YELL")
  eq("yell summon creates entry", entry ~= nil, true)
  eq("yell summon role", entry and entry.role, Taxi.ROLES.WARLOCK)
  eq("yell channel tagged", entry and entry.channel, "YELL")
  eq("yell dest tb", entry and entry.dest, "tb")
  eq("yell summon Location is our zone", Taxi.Util.EntryLocation(entry), "Undercity")
end

-- Yell portal with no From uses our zone as Location (not the port dest)
do
  local LINE = "WTS PORT TO ORG 50S"
  local entry = Taxi.ChatWatch.Parse(LINE, "Hulman Longseed", "YELL")
  eq("yell port creates", entry ~= nil, true)
  eq("yell port mage", entry and entry.role, Taxi.ROLES.MAGE)
  eq("yell port dest Org", entry and entry.dest, "Orgrimmar")
  eq("yell port only Org", portalsKey(entry), "Orgrimmar")
  eq("yell port price 50s", entry and entry.price, 5000)
  eq("yell port from our zone", entry and entry.from, "Undercity")
  eq("yell port Location UC", Taxi.Util.EntryLocation(entry), "Undercity")
  eq("yell port Location not Org", Taxi.Util.EntryLocation(entry) ~= "Orgrimmar", true)
end

-- Same portal ad in Trade without From stays Location-less (trade ≠ same zone)
do
  local LINE = "WTS PORT TO ORG 50S"
  local entry = Taxi.ChatWatch.Parse(LINE, "Trade Porter", "Trade - City")
  eq("trade port creates", entry ~= nil, true)
  eq("trade port from nil", entry and entry.from, nil)
  eq("trade port Location nil", Taxi.Util.EntryLocation(entry), nil)
end

-- Buyer with dest before port: wtb tb port
do
  local LINE = "wtb tb port"
  local entry = Taxi.ChatWatch.Parse(LINE, "Port Seeker", "YELL")
  eq("wtb tb port creates entry", entry ~= nil, true)
  eq("wtb tb port role buyer", entry and entry.role, Taxi.ROLES.BUYER)
  eq("wtb tb port dest", entry and entry.dest, "tb")
  eq("wtb tb port assumed", entry and entry.price, 5000)
  eq("wtb tb port raw", entry and entry.raw, LINE)
  eq("buyers tab has seeker", Taxi.Registry.Get(Taxi.ROLES.BUYER, "Port Seeker") ~= nil, true)

  local tb = Taxi.Destinations.FindByName("Thunder Bluff")
  eq("wtb tb port matches thunder bluff", tb and Taxi.Destinations.EntryMatches(entry, tb), true)
end

-- Buyer with explicit price keeps it
do
  local LINE = "wtb tb port 80s"
  local entry = Taxi.ChatWatch.Parse(LINE, "Paid Seeker", "Trade - City")
  eq("priced buyer price 80s", entry and entry.price, 8000)
  eq("priced buyer not assumed", entry and entry.assumedPrice, nil)
end

-- LFW craftsman ad offering portals is a seller, not a buyer (lf≠lfw)
do
  local LINE =
    "LFW [Enchanting] Revelation, Fiery, Neck str,agi,SP  & more. [Tailoring] & PORTALS / 55 WATER for tips"
  local entry = Taxi.ChatWatch.Parse(LINE, "Duder Abides", "Trade - City")
  eq("lfw portals creates entry", entry ~= nil, true)
  eq("lfw portals is mage seller", entry and entry.role, Taxi.ROLES.MAGE)
  eq("lfw portals not buyer", entry and entry.role ~= Taxi.ROLES.BUYER, true)
  eq("lfw portals name", entry and entry.name, "Duder Abides")
  eq("lfw portals tips", entry and entry.tips, true)
  eq("lfw portals price 0", entry and entry.price, 0)
  eq("lfw portals not assumed", entry and entry.assumedPrice, nil)
  eq("lfw portals raw", entry and entry.raw, LINE)
  eq("portals tab has duder", Taxi.Registry.Get(Taxi.ROLES.MAGE, "Duder Abides") ~= nil, true)
  eq("buyers tab lacks duder", Taxi.Registry.Get(Taxi.ROLES.BUYER, "Duder Abides") == nil, true)
end

-- "wtb port to org from tb" — dest stops before from
do
  local LINE = "wtb port to org from tb"
  local entry = Taxi.ChatWatch.Parse(LINE, "Toronto Realtor", "Trade - City")
  eq("to/from creates entry", entry ~= nil, true)
  eq("to/from is buyer", entry and entry.role, Taxi.ROLES.BUYER)
  eq("to/from dest org", entry and entry.dest, "org")
  eq("to/from from tb", entry and entry.from, "tb")
  eq("to/from To label", Taxi.Destinations.FormatLabel(entry and entry.dest), "Orgrimmar")
  eq("to/from From label", Taxi.Destinations.FormatLabel(entry and entry.from), "Thunder Bluff")
  eq("to/from raw", entry and entry.raw, LINE)
end

-- "WTB Port Org -> UC" — arrow route From Org / To Undercity
do
  local LINE = "WTB Port Org -> UC"
  local entry = Taxi.ChatWatch.Parse(LINE, "Tig Buna", "Trade - City")
  eq("arrow buyer creates entry", entry ~= nil, true)
  eq("arrow buyer role", entry and entry.role, Taxi.ROLES.BUYER)
  eq("arrow buyer dest uc", entry and entry.dest, "uc")
  eq("arrow buyer from org", entry and entry.from, "org")
  eq("arrow buyer To label", Taxi.Destinations.FormatLabel(entry and entry.dest), "Undercity")
  eq("arrow buyer From label", Taxi.Destinations.FormatLabel(entry and entry.from), "Orgrimmar")
  eq("arrow buyer raw", entry and entry.raw, LINE)
end

-- "WTB PORT TB TO UC" — From Thunder Bluff / To Undercity (not zone→UC)
do
  local LINE = "WTB PORT TB TO UC"
  local entry = Taxi.ChatWatch.Parse(LINE, "Nobuns Bobby", "Trade - City")
  eq("port-x-to-y creates", entry ~= nil, true)
  eq("port-x-to-y buyer", entry and entry.role, Taxi.ROLES.BUYER)
  eq("port-x-to-y dest uc", entry and entry.dest, "uc")
  eq("port-x-to-y from tb", entry and entry.from, "tb")
  eq("port-x-to-y To Undercity", Taxi.Destinations.FormatLabel(entry and entry.dest), "Undercity")
  eq("port-x-to-y From TB", Taxi.Destinations.FormatLabel(entry and entry.from), "Thunder Bluff")
  eq("port-x-to-y raw", entry and entry.raw, LINE)
end

-- /who rate-limit system message → seconds (+ UI adds 0.5s buffer)
do
  local msg = "You must wait 2 seconds before using /who again."
  eq("who rate parse 2s", Taxi.Prospects.ParseWhoRateLimit(msg), 2)
  eq("who rate ignore chat", Taxi.Prospects.ParseWhoRateLimit("WTB port org"), nil)
  Taxi.Prospects.cache["Orgrimmar"] = { entries = {}, at = 0, scanning = false }
  Taxi.Prospects.MarkRateLimited("Orgrimmar", 2)
  local rem = Taxi.Prospects.RateLimitRemaining({ name = "Orgrimmar" })
  eq("who rate remaining ~2.5", rem >= 2.4 and rem <= 2.6, true)
end

-- "LF Port to ORG in UC" — To Orgrimmar, From Undercity (not "org in uc")
do
  local LINE = "LF Port to ORG in UC"
  local entry = Taxi.ChatWatch.Parse(LINE, "Seemore Butt", "Trade - City")
  eq("in-uc buyer creates", entry ~= nil, true)
  eq("in-uc buyer role", entry and entry.role, Taxi.ROLES.BUYER)
  eq("in-uc dest org", entry and entry.dest, "org")
  eq("in-uc from uc", entry and entry.from, "uc")
  eq("in-uc To Orgrimmar", Taxi.Destinations.FormatLabel(entry and entry.dest), "Orgrimmar")
  eq("in-uc From Undercity", Taxi.Destinations.FormatLabel(entry and entry.from), "Undercity")
  eq("in-uc raw", entry and entry.raw, LINE)
end

-- "tb pst" fluff stripped from dest
do
  local LINE = "wtb tb port pst"
  local entry = Taxi.ChatWatch.Parse(LINE, "Pst Buyer", "Trade - City")
  eq("pst dest is tb", entry and entry.dest, "tb")
  eq("pst To Thunder Bluff", Taxi.Destinations.FormatLabel(entry and entry.dest), "Thunder Bluff")
end

-- Demand: one shout right after epoch → extrapolate to full hour (50s * 3600)
do
  Taxi.Registry.demand = {}
  Taxi.Registry.demandEpoch = nil
  local entry = Taxi.ChatWatch.Parse("wtb port to org from tb", "Demand Roller", "Trade - City")
  local demand = Taxi.Registry.ListDemand()
  local orgDemand, tbDemand
  for _, row in ipairs(demand) do
    if row.name == "Orgrimmar" then orgDemand = row end
    if row.name == "Thunder Bluff" then tbDemand = row end
  end
  -- Harness GetTime is fixed, so elapsed floors to 1s → ×3600.
  eq("roll demand org to gph high", orgDemand and orgDemand.toGph, 5000 * 3600)
  eq("roll demand tb from gph high", tbDemand and tbDemand.fromGph, 5000 * 3600)
  eq("roll demand has entry", entry ~= nil, true)

  -- Same volume after 10 simulated minutes → rate drops by 600×.
  Taxi.Registry.demandEpoch = Taxi.Util.Now() - 600
  demand = Taxi.Registry.ListDemand()
  orgDemand, tbDemand = nil, nil
  for _, row in ipairs(demand) do
    if row.name == "Orgrimmar" then orgDemand = row end
    if row.name == "Thunder Bluff" then tbDemand = row end
  end
  eq("roll demand org cools to 50s*6", orgDemand and orgDemand.toGph, 5000 * 6)
  eq("roll demand tb cools to 50s*6", tbDemand and tbDemand.fromGph, 5000 * 6)
end

-- Yell: "looking for org tp please" while in Undercity → From UC / To Org
do
  local LINE = "looking for org tp please"
  local entry = Taxi.ChatWatch.Parse(LINE, "End Ers", "YELL")
  eq("tp yell creates", entry ~= nil, true)
  eq("tp yell buyer", entry and entry.role, Taxi.ROLES.BUYER)
  eq("tp yell dest org", entry and entry.dest, "org")
  eq("tp yell from our zone", entry and entry.from, "Undercity")
  eq("tp yell Location UC", Taxi.Util.EntryLocation(entry), "Undercity")
  eq("tp yell To Orgrimmar", Taxi.Destinations.FormatLabel(entry and entry.dest), "Orgrimmar")
  eq("tp yell raw", entry and entry.raw, LINE)
end

-- Yell: "wtb port to org" → buyer From = our zone
do
  local LINE = "wtb port to org"
  local entry = Taxi.ChatWatch.Parse(LINE, "Tuffnutt Rok", "YELL")
  eq("tuffnutt creates", entry ~= nil, true)
  eq("tuffnutt buyer", entry and entry.role, Taxi.ROLES.BUYER)
  eq("tuffnutt dest org", entry and entry.dest, "org")
  eq("tuffnutt from our zone", entry and entry.from, "Undercity")
  eq("tuffnutt Location UC", Taxi.Util.EntryLocation(entry), "Undercity")
  eq("tuffnutt To Orgrimmar", Taxi.Destinations.FormatLabel(entry and entry.dest), "Orgrimmar")
end

-- "WTB UC PORT" → To Undercity, From unknown (not our zone)
do
  local LINE = "WTB  UC  PORT"
  local entry = Taxi.ChatWatch.Parse(LINE, "Yuraq Uchpa", "Trade - City")
  eq("wtb-uc creates", entry ~= nil, true)
  eq("wtb-uc buyer", entry and entry.role, Taxi.ROLES.BUYER)
  eq("wtb-uc dest uc", entry and entry.dest, "uc")
  eq("wtb-uc from nil", entry and entry.from, nil)
  eq("wtb-uc To Undercity", Taxi.Destinations.FormatLabel(entry and entry.dest), "Undercity")
  eq("wtb-uc raw", entry and entry.raw, LINE)
end

-- LFW ports with |c color link must not parse hex as copper (e.g. 6c)
do
  local LINE = "lfw |cff6ca2c0|Hspell:7411|h[Enchanting]|h|r, ports, 55 water in Org"
  local entry = Taxi.ChatWatch.Parse(LINE, "Wings Jonez", "Trade - City")
  eq("lfw-color creates", entry ~= nil, true)
  eq("lfw-color mage", entry and entry.role, Taxi.ROLES.MAGE)
  eq("lfw-color assumed 50s", entry and entry.price, 5000)
  eq("lfw-color assumed flag", entry and entry.assumedPrice, true)
  eq("lfw-color not 6c", entry and entry.price ~= 6, true)
end

-- Whisper: "Summoning? Will pay 1g." → buyer To = my zone, price 1g
do
  local LINE = "Summoning? Will pay 1g."
  local entry = Taxi.ChatWatch.Parse(LINE, "Mits Suo", "WHISPER")
  eq("whisp summon creates", entry ~= nil, true)
  eq("whisp summon buyer", entry and entry.role, Taxi.ROLES.BUYER)
  eq("whisp summon price 1g", entry and entry.price, 10000)
  eq("whisp summon not assumed", entry and entry.assumedPrice, nil)
  eq("whisp summon To my zone", entry and entry.dest, "Undercity")
  eq("whisp summon To label", Taxi.Destinations.FormatLabel(entry and entry.dest), "Undercity")
  eq("whisp summon channel", entry and entry.channel, "WHISPER")
  eq("whisp summon raw", entry and entry.raw, LINE)
end

-- "i need a uc port whisper me" → To Undercity
do
  local LINE = "i need a uc port whisper me"
  local entry = Taxi.ChatWatch.Parse(LINE, "Daemon Targaryenn", "Trade - City")
  eq("need-uc creates", entry ~= nil, true)
  eq("need-uc buyer", entry and entry.role, Taxi.ROLES.BUYER)
  eq("need-uc dest uc", entry and entry.dest, "uc")
  eq("need-uc To Undercity", Taxi.Destinations.FormatLabel(entry and entry.dest), "Undercity")
  eq("need-uc qty 1", entry and (entry.qty or 1), 1)
  eq("need-uc raw", entry and entry.raw, LINE)
end

-- "looking for port to UC from TB - 2 of us" → qty 2, From TB / To UC
do
  local LINE = "looking for port to UC from TB - 2 of us"
  local entry = Taxi.ChatWatch.Parse(LINE, "Devious Highfury", "Trade - City")
  eq("2ofus creates", entry ~= nil, true)
  eq("2ofus buyer", entry and entry.role, Taxi.ROLES.BUYER)
  eq("2ofus dest uc", entry and entry.dest, "uc")
  eq("2ofus from tb", entry and entry.from, "tb")
  eq("2ofus qty 2", entry and entry.qty, 2)
  eq("2ofus To Undercity", Taxi.Destinations.FormatLabel(entry and entry.dest), "Undercity")
  eq("2ofus From TB", Taxi.Destinations.FormatLabel(entry and entry.from), "Thunder Bluff")
  eq("2ofus raw", entry and entry.raw, LINE)
end

-- "only have 20s can i get a port to UC" → buyer 20s to Undercity (not mage seller)
do
  local LINE = "Im a noob and only have 20s can i get a port to UC"
  local entry = Taxi.ChatWatch.Parse(LINE, "Dandii Lionn", "Trade - City")
  eq("noob-port creates", entry ~= nil, true)
  eq("noob-port buyer", entry and entry.role, Taxi.ROLES.BUYER)
  eq("noob-port not mage", entry and entry.role ~= Taxi.ROLES.MAGE, true)
  eq("noob-port price 20s", entry and entry.price, 2000)
  eq("noob-port not assumed", entry and entry.assumedPrice, nil)
  eq("noob-port dest uc", entry and entry.dest, "uc")
  eq("noob-port To Undercity", Taxi.Destinations.FormatLabel(entry and entry.dest), "Undercity")
  eq("noob-port raw", entry and entry.raw, LINE)
end

-- "WTS PORT TO ORG FROM UC 45s" — seller is in UC; Org is the portal dest, not Location
do
  local LINE = "WTS PORT TO ORG FROM UC 45s"
  local entry = Taxi.ChatWatch.Parse(LINE, "Mych Mcconnell", "Trade - City")
  eq("port-from-uc creates", entry ~= nil, true)
  eq("port-from-uc mage", entry and entry.role, Taxi.ROLES.MAGE)
  eq("port-from-uc dest Org", entry and entry.dest, "Orgrimmar")
  eq("port-from-uc only Org", portalsKey(entry), "Orgrimmar")
  eq("port-from-uc from uc", entry and entry.from, "uc")
  eq("port-from-uc price 45s", entry and entry.price, 4500)
  eq("port-from-uc To Orgrimmar", Taxi.Destinations.FormatLabel(entry and entry.dest), "Orgrimmar")
  eq("port-from-uc From Undercity", Taxi.Destinations.FormatLabel(entry and entry.from), "Undercity")
  eq("port-from-uc Location is UC", Taxi.Util.EntryLocation(entry), "Undercity")
  eq("port-from-uc Location not Org", Taxi.Util.EntryLocation(entry) ~= "Orgrimmar", true)
  eq("port-from-uc raw", entry and entry.raw, LINE)
end

-- "WTB Summon to Moonglade" — To Moonglade; From/Location unknown (not dest)
do
  local LINE = "WTB Summon to Moonglade"
  local entry = Taxi.ChatWatch.Parse(LINE, "Triti Manascar", "Trade - City")
  eq("wtb-moonglade creates", entry ~= nil, true)
  eq("wtb-moonglade buyer", entry and entry.role, Taxi.ROLES.BUYER)
  eq("wtb-moonglade dest", entry and entry.dest, "moonglade")
  eq("wtb-moonglade from nil", entry and entry.from, nil)
  eq("wtb-moonglade To Moonglade", Taxi.Destinations.FormatLabel(entry and entry.dest), "Moonglade")
  eq("wtb-moonglade Location nil", Taxi.Util.EntryLocation(entry), nil)
  eq("wtb-moonglade not seller", Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "Triti Manascar") == nil, true)
  eq("wtb-moonglade raw", entry and entry.raw, LINE)
end

-- "WTS Under City SUMMONS 70s, now ---> whisper …" — Undercity, not RFD via "now"
do
  local LINE = "WTS Under City SUMMONS 70s, now ---> whisper me the word [inv]"
  -- Seed a stale wrong dest like a prior bad parse would leave.
  Taxi.Registry.Upsert({
    name = "Dakodi Forever",
    role = Taxi.ROLES.WARLOCK,
    source = Taxi.SOURCES.TRADE,
    dest = "rfd",
    from = nil,
    price = 1000,
    lastSeen = Taxi.Util.Now(),
  })
  eq("dakodi stale loc was RFD", Taxi.Util.EntryLocation(
    Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "Dakodi Forever")
  ), "Razorfen Downs")

  local entry = Taxi.ChatWatch.Parse(LINE, "Dakodi Forever", "Trade - City")
  eq("dakodi creates", entry ~= nil, true)
  eq("dakodi warlock", entry and entry.role, Taxi.ROLES.WARLOCK)
  eq("dakodi dest under city", entry and entry.dest, "under city")
  eq("dakodi from cleared", entry and entry.from, nil)
  eq("dakodi price 70s", entry and entry.price, 7000)
  eq("dakodi Location Undercity", Taxi.Util.EntryLocation(entry), "Undercity")
  eq("dakodi not RFD", Taxi.Util.EntryLocation(entry) ~= "Razorfen Downs", true)
  eq("dakodi FormatLabel under city", Taxi.Destinations.FormatLabel("under city"), "Undercity")
  eq("dakodi now not RFD", Taxi.Destinations.Resolve("now"), nil)

  local who = Taxi.Prospects.ParseWhoChatLine(
    "[48:Dakodi Forever]: Level 48 Undead Warlock - Undercity"
  )
  eq("dakodi who parses", who ~= nil, true)
  eq("dakodi who zone", who and who.zone, "Undercity")
  local whoResult = Taxi.Registry.ApplyWhoSighting(who)
  eq("dakodi who updates seller", whoResult, "updated")
  local after = Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "Dakodi Forever")
  eq("dakodi who from UC", after and after.from, "Undercity")
  eq("dakodi who Location UC", Taxi.Util.EntryLocation(after), "Undercity")
end

-- Addon summon offer uses the player's zone as Location (not "-")
do
  local entry = Taxi.Registry.Upsert({
    name = "Local Lock",
    role = Taxi.ROLES.WARLOCK,
    source = Taxi.SOURCES.ADDON,
    hasAddon = true,
    self = true,
    price = 5000,
    from = "Undercity",
    zone = "Undercity",
    ready = false,
    lastSeen = Taxi.Util.Now(),
  })
  eq("addon-lock Location UC", Taxi.Util.EntryLocation(entry), "Undercity")
  eq(
    "addon-lock zone-only Location Org",
    Taxi.Util.EntryLocation({
      role = Taxi.ROLES.WARLOCK,
      source = Taxi.SOURCES.ADDON,
      hasAddon = true,
      zone = "Orgrimmar",
    }),
    "Orgrimmar"
  )
end

-- /who chat line updates buyer From; arriving at dest removes them
do
  local WHO_LINE = "[52:Triti Manascar]: Level 52 Undead Mage <Living Flamers> - Orgrimmar"
  local TOTAL_LINE = "1 |4player:players; total"
  local sighting = Taxi.Prospects.ParseWhoChatLine(WHO_LINE)
  eq("who-chat parses", sighting ~= nil, true)
  eq("who-chat name", sighting and sighting.name, "Triti Manascar")
  eq("who-chat level", sighting and sighting.level, 52)
  eq("who-chat zone", sighting and sighting.zone, "Orgrimmar")
  eq("who-chat class", sighting and sighting.class, "Mage")
  eq("who-total ignored", Taxi.Prospects.ParseWhoChatLine(TOTAL_LINE), nil)

  -- Stripped Forever link form
  local LINK =
    "|Hplayer:Triti Manascar:52:MAGE|h[52:Triti Manascar]|h|r: Level 52 Undead Mage <Living Flamers> - Orgrimmar"
  local fromLink = Taxi.Prospects.ParseWhoChatLine(LINK)
  eq("who-link name", fromLink and fromLink.name, "Triti Manascar")
  eq("who-link zone", fromLink and fromLink.zone, "Orgrimmar")

  local classic = Taxi.Prospects.ParseWhoChatLine(
    "Triti Manascar : Level 52 Undead Mage <Living Flamers> - Orgrimmar"
  )
  eq("who-classic name", classic and classic.name, "Triti Manascar")
  eq("who-classic zone", classic and classic.zone, "Orgrimmar")

  local result = Taxi.Registry.ApplyWhoSighting(sighting)
  eq("who-update result", result, "updated")
  local buyer = Taxi.Registry.Get(Taxi.ROLES.BUYER, "Triti Manascar")
  eq("who-update still buyer", buyer ~= nil, true)
  eq("who-update from Org", buyer and buyer.from, "Orgrimmar")
  eq("who-update Location Org", Taxi.Util.EntryLocation(buyer), "Orgrimmar")
  eq("who-update level", buyer and buyer.level, 52)
  eq("who-update class MAGE", buyer and buyer.class, "MAGE")
  eq("who-update To still Moonglade", Taxi.Destinations.FormatLabel(buyer and buyer.dest), "Moonglade")

  -- Seen in Moonglade → already arrived → drop from buyers
  local arrived = Taxi.Registry.ApplyWhoSighting({
    name = "Triti Manascar",
    zone = "Moonglade",
    level = 52,
    class = "Mage",
  })
  eq("who-arrived result", arrived, "arrived")
  eq("who-arrived removed", Taxi.Registry.Get(Taxi.ROLES.BUYER, "Triti Manascar"), nil)
end

-- Parent-zone arrival: Barrens clears a Crossroads Dest request.
do
  Taxi.Registry.Upsert({
    name = "Zone Hopper",
    role = Taxi.ROLES.BUYER,
    source = Taxi.SOURCES.ADDON,
    hasAddon = true,
    self = true,
    dest = "The Crossroads",
    from = "Orgrimmar",
    price = 5000,
    lastSeen = Taxi.Util.Now(),
  })
  local arrived = Taxi.Registry.ApplyWhoSighting({
    name = "Zone Hopper",
    zone = "The Barrens",
  })
  eq("barrens clears xr request", arrived, "arrived")
  eq("barrens clears xr removed", Taxi.Registry.Get(Taxi.ROLES.BUYER, "Zone Hopper"), nil)
end

-- "WTS Ogr Portal 50s" — place before portal word
do
  local LINE = "WTS Ogr Portal 50s"
  local entry = Taxi.ChatWatch.Parse(LINE, "Kavsa Frost", "Trade - City")
  eq("ogr-portal creates", entry ~= nil, true)
  eq("ogr-portal mage", entry and entry.role, Taxi.ROLES.MAGE)
  eq("ogr-portal only Org", portalsKey(entry), "Orgrimmar")
  eq("ogr-portal has Org", hasPortal(entry, "Orgrimmar"), true)
  eq("ogr-portal price 50s", entry and entry.price, 5000)
  eq("ogr-portal raw", entry and entry.raw, LINE)
end

-- "49.9 silver" rounds to 50s (do not read ".9 silver" as 9s).
do
  local LINE = "selling portals for 49.9 silver i was informed 50s is a scam"
  eq("49.9 silver → 50s", Taxi.Util.ParseMoney(LINE), 5000)
  local entry = Taxi.ChatWatch.Parse(LINE, "Ash Mclea", "Trade - City")
  eq("ash-499 creates", entry ~= nil, true)
  eq("ash-499 mage", entry and entry.role, Taxi.ROLES.MAGE)
  eq("ash-499 price 50s", entry and entry.price, 5000)
  eq("ash-499 raw", entry and entry.raw, LINE)
end

-- "wtb kargath sum 1g" — sum abbreviates summon; To = Kargath
do
  local LINE = "wtb kargath sum 1g"
  local entry = Taxi.ChatWatch.Parse(LINE, "Braindead Firesworn", "Trade - City")
  eq("kargath-sum creates", entry ~= nil, true)
  eq("kargath-sum buyer", entry and entry.role, Taxi.ROLES.BUYER)
  eq("kargath-sum dest", entry and entry.dest, "kargath")
  eq("kargath-sum To", Taxi.Destinations.FormatLabel(entry and entry.dest), "Kargath")
  eq("kargath-sum price 1g", entry and entry.price, 10000)
  eq("kargath-sum not assumed", entry and entry.assumedPrice, nil)
  eq("kargath-sum raw", entry and entry.raw, LINE)
end

-- "Ports to Org and UC" must capture both capitals (not only the first).
do
  local LINE =
    "Thanks for choosing Mage Donalds, get your  level 35 big macs and coke zeros + Ports to Org and UC!!!!"
  local entry = Taxi.ChatWatch.Parse(LINE, "Mage Donalds", "Trade - City")
  eq("donalds creates", entry ~= nil, true)
  eq("donalds mage", entry and entry.role, Taxi.ROLES.MAGE)
  eq("donalds portals", portalsKey(entry), "Orgrimmar,Undercity")
  eq("donalds has Org", hasPortal(entry, "Orgrimmar"), true)
  eq("donalds has UC", hasPortal(entry, "Undercity"), true)
  eq(
    "donalds FormatPortals",
    Taxi.Destinations.FormatPortals(entry and entry.portals),
    "Orgrimmar / Undercity"
  )
  eq("donalds raw", entry and entry.raw, LINE)
end

-- Chat junk: "to full of yourselfs" must not become a buyer To=full.
do
  local LINE =
    "tauren will be come extinct as soon as they open a mc donalds in azeroth so dont get to full of yourselfs"
  local entry = Taxi.ChatWatch.Parse(LINE, "Ash Mclea", "Trade - City")
  eq("ash-full no entry", entry, nil)
  eq("ash-full not buyer", Taxi.Registry.Get(Taxi.ROLES.BUYER, "Ash Mclea"), nil)
end

-- Even with buy wording, "to full" is not a destination.
do
  local LINE = "wtb port to full of yourselfs"
  local entry = Taxi.ChatWatch.Parse(LINE, "Full Trap", "Trade - City")
  eq("full-trap no entry", entry, nil)
  eq("full-trap not buyer", Taxi.Registry.Get(Taxi.ROLES.BUYER, "Full Trap"), nil)
end

-- "WTB PORT / SUM TO TB FROM ORG" is a buyer (not a summon/portal seller).
do
  local LINE = "WTB PORT / SUM TO TB FROM ORG"
  local entry = Taxi.ChatWatch.Parse(LINE, "Hemorrhoid Man", "Trade - City")
  eq("hemorrhoid creates", entry ~= nil, true)
  eq("hemorrhoid buyer", entry and entry.role, Taxi.ROLES.BUYER)
  eq("hemorrhoid not lock", entry and entry.role ~= Taxi.ROLES.WARLOCK, true)
  eq("hemorrhoid not mage", entry and entry.role ~= Taxi.ROLES.MAGE, true)
  eq("hemorrhoid dest tb", entry and entry.dest, "tb")
  eq("hemorrhoid from org", entry and entry.from, "org")
  eq("hemorrhoid To TB", Taxi.Destinations.FormatLabel(entry and entry.dest), "Thunder Bluff")
  eq("hemorrhoid From Org", Taxi.Destinations.FormatLabel(entry and entry.from), "Orgrimmar")
  eq("hemorrhoid raw", entry and entry.raw, LINE)
  eq("hemorrhoid on buyers", Taxi.Registry.Get(Taxi.ROLES.BUYER, "Hemorrhoid Man") ~= nil, true)
  eq("hemorrhoid not on summons", Taxi.Registry.Get(Taxi.ROLES.WARLOCK, "Hemorrhoid Man"), nil)
end

-- "WTB PORT UC>TB" → buyer From Undercity / To Thunder Bluff (bare > arrow).
do
  local LINE = "WTB PORT UC>TB"
  local entry = Taxi.ChatWatch.Parse(LINE, "Thrift Frost", "Trade - City")
  eq("thrift creates", entry ~= nil, true)
  eq("thrift buyer", entry and entry.role, Taxi.ROLES.BUYER)
  eq("thrift dest tb", entry and entry.dest, "tb")
  eq("thrift from uc", entry and entry.from, "uc")
  eq("thrift To TB", Taxi.Destinations.FormatLabel(entry and entry.dest), "Thunder Bluff")
  eq("thrift From UC", Taxi.Destinations.FormatLabel(entry and entry.from), "Undercity")
  eq("thrift raw", entry and entry.raw, LINE)
end

-- "Portal to UC / TB …" → mage seller offering both Undercity and Thunder Bluff.
do
  local LINE = "Mage LFW Portal to UC / TB and Lvl 55 water tip appreciated"
  local entry = Taxi.ChatWatch.Parse(LINE, "Hijo Mage", "Yell")
  eq("hijo creates", entry ~= nil, true)
  eq("hijo mage", entry and entry.role, Taxi.ROLES.MAGE)
  eq("hijo portals n", entry and entry.portals and #entry.portals, 2)
  eq("hijo has UC", entry and entry.portals and entry.portals[1], "Undercity")
  eq("hijo has TB", entry and entry.portals and entry.portals[2], "Thunder Bluff")
  eq(
    "hijo FormatPortals",
    Taxi.Destinations.FormatPortals(entry and entry.portals),
    "Undercity / Thunder Bluff"
  )
  eq("hijo tips", entry and entry.tips, true)
  eq("hijo raw", entry and entry.raw, LINE)
end

-- Horde trio portals + bare "TIPs" → mage seller, All capitals label.
do
  local LINE = "PORTS TB/UC/ORG pst [inv] TIPs :)"
  local entry = Taxi.ChatWatch.Parse(LINE, "Oby One", "Trade - City")
  eq("oby creates", entry ~= nil, true)
  eq("oby mage", entry and entry.role, Taxi.ROLES.MAGE)
  eq("oby not buyer", entry and entry.role ~= Taxi.ROLES.BUYER, true)
  eq("oby tips", entry and entry.tips, true)
  eq("oby price 0", entry and entry.price, 0)
  eq("oby three portals", entry and #entry.portals, 3)
  eq("oby has Org", hasPortal(entry, "Orgrimmar"), true)
  eq("oby has UC", hasPortal(entry, "Undercity"), true)
  eq("oby has TB", hasPortal(entry, "Thunder Bluff"), true)
  eq(
    "oby FormatPortals All capitals",
    Taxi.Destinations.FormatPortals(entry and entry.portals),
    "All capitals"
  )
  eq("oby raw", entry and entry.raw, LINE)
  local dump = Taxi.Util.FormatParseDump(entry)
  eq("oby dump has raw", dump:find(LINE, 1, true) ~= nil, true)
  eq("oby dump has channel", dump:find("Trade - City", 1, true) ~= nil, true)
  eq("oby dump has class", dump:find("class:", 1, true) ~= nil, true)
end

if failed > 0 then
  print(string.format("\n%d failure(s)", failed))
  os.exit(1)
end
print("\nall passed")
