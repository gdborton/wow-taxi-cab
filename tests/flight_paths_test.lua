#!/usr/bin/env lua
-- Run: lua tests/flight_paths_test.lua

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

local function approx(name, got, want, tol)
  tol = tol or 0.01
  if type(got) ~= "number" or math.abs(got - want) > tol then
    failed = failed + 1
    print(string.format("FAIL  %s\n  got:  %s\n  want: %s ±%s", name, tostring(got), tostring(want), tostring(tol)))
  else
    print("ok    " .. name)
  end
end

TaxiCharDB = TaxiCharDB or {}
Taxi.FlightPaths.DebugResetKnown()

eq("taxi speed 30", Taxi.FlightPaths.TaxiSpeed(), 30)
eq("flight overhead 20", Taxi.FlightPaths.FlightOverhead(), 20)

-- Polestar Forever: seconds = yards/30 + 20. Real nodes: Ratchet=80, XR=25, Org=23.
Taxi.FlightPaths.Rebuild()
approx("polestar ratchet→xr", Taxi.FlightPaths.HopSeconds(80, 25), 2041 / 30 + 20)
approx("polestar xr→ratchet", Taxi.FlightPaths.HopSeconds(25, 80), 1545 / 30 + 20)
approx("polestar xr→org", Taxi.FlightPaths.HopSeconds(25, 23), 4252 / 30 + 20)
approx("polestar org→xr", Taxi.FlightPaths.HopSeconds(23, 25), 3304 / 30 + 20)
eq("polestar ratchet closer than org", Taxi.FlightPaths.FlightSeconds(80, 25) < Taxi.FlightPaths.FlightSeconds(23, 25), true)

-- Synthetic graph for DestHubDistance name resolution.
Taxi.FlightPaths.DebugSetGraph({
  { id = 1, name = "The Crossroads, The Barrens", x = 100, y = 100, z = 0, mapID = 1 },
  { id = 2, name = "Ratchet, The Barrens", x = 130, y = 105, z = 0, mapID = 1 },
  { id = 3, name = "Orgrimmar, Durotar", x = 200, y = 40, z = 0, mapID = 1 },
  { id = 4, name = "Thunder Bluff, Mulgore", x = 40, y = 160, z = 0, mapID = 1 },
}, {
  { from = 2, to = 1, seconds = 40 },
  { from = 1, to = 2, seconds = 40 },
  { from = 3, to = 1, seconds = 180 },
  { from = 1, to = 3, seconds = 180 },
  { from = 4, to = 1, seconds = 220 },
  { from = 1, to = 4, seconds = 220 },
  { from = 3, to = 2, seconds = 150 },
  { from = 2, to = 3, seconds = 150 },
})

eq("never visited", Taxi.FlightPaths.HasVisitedFlightMaster(), false)
eq("node xr", Taxi.FlightPaths.NodeForPlace("The Crossroads") and Taxi.FlightPaths.NodeForPlace("The Crossroads").id, 1)

approx("hop ratchet→xr 40s", Taxi.FlightPaths.HopSeconds(2, 1), 40)
approx("flight ratchet→xr", Taxi.FlightPaths.FlightSeconds(2, 1), 40)
approx("flight org→xr", Taxi.FlightPaths.FlightSeconds(3, 1), 180)
approx("flight org prefers direct", Taxi.FlightPaths.FlightSeconds(3, 1), 180)

local hubR = Taxi.FlightPaths.DestHubDistance("Ratchet", "The Crossroads")
local hubO = Taxi.FlightPaths.DestHubDistance("Orgrimmar", "The Crossroads")
local hubTB = Taxi.FlightPaths.DestHubDistance("Thunder Bluff", "The Crossroads")
eq("dest hub ratchet before org", hubR < hubO, true)
eq("dest hub org before tb", hubO < hubTB, true)

Taxi.FlightPaths.DebugSetKnown({ 3 }, true)
eq("ratchet still useful for xr", Taxi.FlightPaths.HubUsefulForDest("Ratchet", "The Crossroads"), true)

-- Waypoint fallback for edges missing from Polestar (use fake node IDs).
C_TaxiMap = C_TaxiMap or {}
C_TaxiMap.GetTaxiNodesForMap = function()
  return {
    { nodeID = 9001, name = "Alpha, Zone", x = 0, y = 0, z = 0, mapID = 1 },
    { nodeID = 9002, name = "Beta, Zone", x = 320, y = 0, z = 0, mapID = 1 },
  }
end
C_TaxiMap.GetTaxiPaths = function()
  return {
    { pathID = 99, fromNodeID = 9001, toNodeID = 9002, cost = 100 },
  }
end
-- 320 yards → 320/30 + 20 boarding ≈ 30.667s.
C_TaxiMap.GetTaxiPathWaypoints = function(pathID)
  if pathID ~= 99 then return nil end
  return {
    { x = 0, y = 0, z = 0, mapID = 1 },
    { x = 160, y = 0, z = 0, mapID = 1 },
    { x = 320, y = 0, z = 0, mapID = 1 },
  }
end
Taxi.FlightPaths.Rebuild()
approx("waypoint hop 30.67s", Taxi.FlightPaths.HopSeconds(9001, 9002), 320 / 30 + 20)
approx("waypoint flight 30.67s", Taxi.FlightPaths.FlightSeconds(9001, 9002), 320 / 30 + 20)
-- Polestar edge still present after Rebuild.
approx("polestar survives rebuild", Taxi.FlightPaths.HopSeconds(80, 25), 2041 / 30 + 20)

-- RecordTaxiMapVisit
C_TaxiMap.GetAllTaxiNodes = function()
  return {
    { nodeID = 2, state = 0 },
    { nodeID = 1, state = 1 },
    { nodeID = 99, state = 2 },
  }
end
Enum = Enum or {}
Enum.FlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 }
Taxi.FlightPaths.DebugResetKnown()
local added = Taxi.FlightPaths.RecordTaxiMapVisit()
eq("recorded visit", Taxi.FlightPaths.HasVisitedFlightMaster(), true)
eq("recorded 2 nodes", Taxi.FlightPaths.KnownCount(), 2)
eq("skipped unreachable", Taxi.FlightPaths.KnowsNode(99), false)
eq("added count", added, 2)

Taxi.FlightPaths.DebugResetKnown()

if failed > 0 then
  print(string.format("\n%d failure(s)", failed))
  os.exit(1)
end
print("\nall passed")
