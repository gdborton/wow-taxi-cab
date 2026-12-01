local _, Taxi = ...

--- Flight-master graph + per-character known nodes (recorded when the taxi UI opens).
---
--- Point-to-point air times prefer Polestar's Forever travel table
--- (`Taxi.FLIGHT_LEG_YARDS` from TravelData flights: from, to, yards).
--- Polestar model (polestar.guide forge/model, Forever-calibrated):
---   seconds = yards / 30 + 20 boarding overhead per hop
--- Checked against player recordings (~29.9 yd/s air; median within 0.1s of yards/30).
--- Missing legs fall back to C_TaxiMap waypoint polylines at the same 30 yd/s + 20s.
local FlightPaths = {}
Taxi.FlightPaths = FlightPaths

-- Polestar Forever calibration (not ClassicAPI's unverified 32).
local TAXI_SPEED_YDS = 30
local FLIGHT_OVERHEAD_SEC = 20

local function hopSecondsFromYards(yards)
  if not yards or yards <= 0 then return nil end
  return yards / TAXI_SPEED_YDS + FLIGHT_OVERHEAD_SEC
end

local nodesByID = {} -- [nodeID] = node
local nodesByShort = {} -- [lower short name] = node
-- [fromID] = { { to=id, seconds=n, yards=n, pathID=id }, ... }
local edgesFrom = {}
local rebuilt = false
local timeCache = {} -- ["from:to"] = seconds

local function db()
  TaxiCharDB = TaxiCharDB or {}
  if type(TaxiCharDB.flightNodes) ~= "table" then
    TaxiCharDB.flightNodes = {}
  end
  return TaxiCharDB
end

local function shortName(name)
  if type(name) ~= "string" or name == "" then return nil end
  local head = name:match("^([^,]+)") or name
  return head:match("^%s*(.-)%s*$")
end

local function nodeKnown(nodeID)
  if not FlightPaths.HasVisitedFlightMaster() then return false end
  return db().flightNodes[tostring(nodeID)] and true or false
end

local function ensureRebuilt()
  if not rebuilt then FlightPaths.Rebuild() end
end

local function clearTimeCache()
  timeCache = {}
end

local function waypointYards(pathID)
  local api = C_TaxiMap
  if not api or not api.GetTaxiPathWaypoints or not pathID then return nil end
  local wp = Taxi.Util.SafeCall(api.GetTaxiPathWaypoints, pathID)
  if type(wp) ~= "table" or #wp < 2 then return nil end
  local yards = 0
  for i = 2, #wp do
    local a, b = wp[i - 1], wp[i]
    if type(a) == "table" and type(b) == "table" then
      local ax, ay, az = tonumber(a.x), tonumber(a.y), tonumber(a.z) or 0
      local bx, by, bz = tonumber(b.x), tonumber(b.y), tonumber(b.z) or 0
      if ax and ay and bx and by then
        local dx, dy, dz = ax - bx, ay - by, az - bz
        yards = yards + math.sqrt(dx * dx + dy * dy + dz * dz)
      end
    end
  end
  if yards <= 0 then return nil end
  return yards
end

local function crowYards(a, b)
  if not a or not b then return nil end
  if a.mapID and b.mapID and a.mapID ~= b.mapID then return nil end
  local ax, ay, az = tonumber(a.x), tonumber(a.y), tonumber(a.z) or 0
  local bx, by, bz = tonumber(b.x), tonumber(b.y), tonumber(b.z) or 0
  if not ax or not ay or not bx or not by then return nil end
  local dx, dy, dz = ax - bx, ay - by, az - bz
  return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function addEdge(fromID, toID, seconds, yards, pathID)
  if not fromID or not toID then return end
  local list = edgesFrom[fromID]
  if not list then
    list = {}
    edgesFrom[fromID] = list
  end
  -- Keep the faster edge if duplicates exist.
  for i = 1, #list do
    if list[i].to == toID then
      if seconds and (not list[i].seconds or seconds < list[i].seconds) then
        list[i].seconds = seconds
        list[i].yards = yards
        list[i].pathID = pathID
      end
      return
    end
  end
  list[#list + 1] = {
    to = toID,
    seconds = seconds,
    yards = yards,
    pathID = pathID,
  }
end

function FlightPaths.HasVisitedFlightMaster()
  return db().flightMasterVisited and true or false
end

function FlightPaths.KnowsNode(nodeID)
  if nodeID == nil then return false end
  return nodeKnown(nodeID)
end

function FlightPaths.KnownCount()
  if not FlightPaths.HasVisitedFlightMaster() then return 0 end
  local n = 0
  for _ in pairs(db().flightNodes) do n = n + 1 end
  return n
end

function FlightPaths.TaxiSpeed()
  return TAXI_SPEED_YDS
end

function FlightPaths.FlightOverhead()
  return FLIGHT_OVERHEAD_SEC
end

--- Mark nodes seen at an open flight master as known for this character.
function FlightPaths.RecordTaxiMapVisit()
  local char = db()
  char.flightMasterVisited = true
  local api = C_TaxiMap
  if not api or not api.GetAllTaxiNodes then return 0 end
  local list = Taxi.Util.SafeCall(api.GetAllTaxiNodes, 0) or Taxi.Util.SafeCall(api.GetAllTaxiNodes)
  if type(list) ~= "table" then return 0 end
  local added = 0
  local Current = Enum and Enum.FlightPathState and Enum.FlightPathState.Current
  local Reachable = Enum and Enum.FlightPathState and Enum.FlightPathState.Reachable
  for _, info in pairs(list) do
    if type(info) == "table" and info.nodeID then
      local state = info.state
      local ok = state == nil
        or state == Current or state == Reachable
        or state == 0 or state == 1
      if ok then
        local key = tostring(info.nodeID)
        if not char.flightNodes[key] then
          char.flightNodes[key] = true
          added = added + 1
        else
          char.flightNodes[key] = true
        end
      end
    end
  end
  return added
end

function FlightPaths.Rebuild()
  nodesByID = {}
  nodesByShort = {}
  edgesFrom = {}
  clearTimeCache()
  rebuilt = true

  local api = C_TaxiMap
  if api and api.GetTaxiNodesForMap then
    local list = Taxi.Util.SafeCall(api.GetTaxiNodesForMap)
    if type(list) ~= "table" then
      list = Taxi.Util.SafeCall(api.GetTaxiNodesForMap, 1)
        or Taxi.Util.SafeCall(api.GetTaxiNodesForMap, 0)
    end
    if type(list) == "table" then
      for _, info in pairs(list) do
        if type(info) == "table" and info.nodeID and info.name then
          local id = info.nodeID
          local sn = shortName(info.name)
          local x = tonumber(info.x)
          local y = tonumber(info.y)
          local z = tonumber(info.z)
          if (not x or not y) and type(info.position) == "table" then
            x = tonumber(info.position.x) or x
            y = tonumber(info.position.y) or y
          end
          local node = {
            id = id,
            name = info.name,
            shortName = sn,
            x = x,
            y = y,
            z = z or 0,
            mapID = info.mapID,
            faction = info.faction,
            areaID = info.areaID,
          }
          nodesByID[id] = node
          if sn then
            nodesByShort[sn:lower()] = node
          end
        end
      end
    end
  end

  -- Authoritative hop yards from Polestar TravelData (when shipped).
  local flat = Taxi.FLIGHT_LEG_YARDS
  if type(flat) == "table" then
    for i = 1, #flat, 3 do
      local fromID, toID, yards = flat[i], flat[i + 1], flat[i + 2]
      if fromID and toID and yards then
        addEdge(fromID, toID, hopSecondsFromYards(yards), yards, nil)
      end
    end
  end

  -- Fill any gaps from live client paths (Forever-only nodes, etc.).
  if api and api.GetTaxiPaths then
    local paths = Taxi.Util.SafeCall(api.GetTaxiPaths)
    if type(paths) == "table" then
      for _, edge in pairs(paths) do
        if type(edge) == "table" and edge.fromNodeID and edge.toNodeID then
          local fromID, toID = edge.fromNodeID, edge.toNodeID
          local existing = edgesFrom[fromID]
          local have = false
          if existing then
            for i = 1, #existing do
              if existing[i].to == toID and existing[i].seconds then
                have = true
                break
              end
            end
          end
          if not have then
            local yards = waypointYards(edge.pathID)
            if not yards then
              yards = crowYards(nodesByID[fromID], nodesByID[toID])
            end
            addEdge(fromID, toID, hopSecondsFromYards(yards), yards, edge.pathID)
          end
        end
      end
    end
  end
end

function FlightPaths.GetNode(nodeID)
  ensureRebuilt()
  return nodesByID[nodeID]
end

function FlightPaths.FindNodeByName(name)
  ensureRebuilt()
  if type(name) ~= "string" or name == "" then return nil end
  local sn = shortName(name)
  if not sn then return nil end
  local hit = nodesByShort[sn:lower()]
  if hit then return hit end
  if Taxi.Destinations and Taxi.Destinations.Resolve then
    local place = Taxi.Destinations.Resolve(sn)
    if place and place.name then
      hit = nodesByShort[place.name:lower()]
      if hit then return hit end
    end
  end
  return nil
end

function FlightPaths.NodeForPlace(token)
  ensureRebuilt()
  if not token then return nil end
  local name = token
  if type(token) == "table" and token.name then name = token.name end
  if type(name) ~= "string" then return nil end
  local direct = FlightPaths.FindNodeByName(name)
  if direct then return direct end
  if Taxi.Destinations and Taxi.Destinations.Resolve then
    local place = Taxi.Destinations.Resolve(name)
    if place and place.name and place.name:lower() ~= name:lower() then
      return FlightPaths.FindNodeByName(place.name)
    end
  end
  return nil
end

function FlightPaths.CrowDistanceNodes(a, b)
  local yards = crowYards(a, b)
  if yards then return yards end
  if a and b and a.mapID and b.mapID and a.mapID ~= b.mapID then
    return 1e9
  end
  return nil
end

function FlightPaths.CrowDistance(fromToken, toToken)
  return FlightPaths.CrowDistanceNodes(
    FlightPaths.NodeForPlace(fromToken),
    FlightPaths.NodeForPlace(toToken)
  )
end

function FlightPaths.Connected(fromID, toID)
  ensureRebuilt()
  local list = edgesFrom[fromID]
  if not list then return false end
  for i = 1, #list do
    if list[i].to == toID then return true end
  end
  return false
end

--- Direct-hop flight seconds (Polestar yards/30+20, or crow fallback).
function FlightPaths.HopSeconds(fromID, toID)
  ensureRebuilt()
  local list = edgesFrom[fromID]
  if list then
    for i = 1, #list do
      if list[i].to == toID and list[i].seconds then
        return list[i].seconds
      end
    end
  end
  return hopSecondsFromYards(crowYards(nodesByID[fromID], nodesByID[toID]))
end

--- Shortest flight time (seconds) along taxi edges. Dijkstra.
--- Falls back to crow-flies/30+overhead when no path exists.
function FlightPaths.FlightSeconds(fromID, toID)
  ensureRebuilt()
  if not fromID or not toID then return nil end
  if fromID == toID then return 0 end
  local key = tostring(fromID) .. ":" .. tostring(toID)
  local cached = timeCache[key]
  if cached ~= nil then
    return cached ~= false and cached or nil
  end

  local dist = { [fromID] = 0 }
  local seen = {}
  while true do
    local bestID, bestD
    for id, d in pairs(dist) do
      if not seen[id] and (not bestD or d < bestD) then
        bestID, bestD = id, d
      end
    end
    if not bestID then break end
    if bestID == toID then
      timeCache[key] = bestD
      return bestD
    end
    seen[bestID] = true
    local outs = edgesFrom[bestID]
    if outs then
      for i = 1, #outs do
        local e = outs[i]
        local hop = e.seconds or hopSecondsFromYards(crowYards(nodesByID[bestID], nodesByID[e.to]))
        if hop then
          local nd = bestD + hop
          if not dist[e.to] or nd < dist[e.to] then
            dist[e.to] = nd
          end
        end
      end
    end
  end

  local fallback = hopSecondsFromYards(crowYards(nodesByID[fromID], nodesByID[toID])) or false
  timeCache[key] = fallback
  return fallback ~= false and fallback or nil
end

function FlightPaths.HubUsefulForDest(hubToken, destToken)
  local hub = FlightPaths.NodeForPlace(hubToken)
  local dest = FlightPaths.NodeForPlace(destToken)
  if not hub or not dest then return true end
  if hub.id == dest.id then return true end
  if not FlightPaths.HasVisitedFlightMaster() then return true end
  return true
end

--- Dest-tab distance key (lower = better). Flight seconds via taxi graph.
function FlightPaths.DestHubDistance(fromToken, destPlace)
  local destName = destPlace
  if type(destPlace) == "table" then destName = destPlace.name end
  local hub = FlightPaths.NodeForPlace(fromToken)
  local dest = FlightPaths.NodeForPlace(destName)
  if not hub or not dest then return nil end
  local seconds = FlightPaths.FlightSeconds(hub.id, dest.id)
  if not seconds then return nil end
  if not FlightPaths.HubUsefulForDest(fromToken, destName) then
    seconds = seconds + 50000
  end
  if FlightPaths.HasVisitedFlightMaster()
      and nodeKnown(dest.id)
      and not nodeKnown(hub.id)
      and hub.id ~= dest.id
      and seconds > 60 then
    seconds = seconds + 45
  end
  return seconds
end

--- Inject test graph. edges: { from, to, seconds? , yards? }
function FlightPaths.DebugSetGraph(nodes, edges)
  nodesByID = {}
  nodesByShort = {}
  edgesFrom = {}
  clearTimeCache()
  rebuilt = true
  for _, n in ipairs(nodes or {}) do
    local sn = shortName(n.name) or n.shortName
    local node = {
      id = n.id,
      name = n.name or sn,
      shortName = sn,
      x = n.x,
      y = n.y,
      z = n.z or 0,
      mapID = n.mapID or 1,
    }
    nodesByID[node.id] = node
    if sn then nodesByShort[sn:lower()] = node end
  end
  for _, e in ipairs(edges or {}) do
    local yards = e.yards
    local seconds = e.seconds
    if not seconds then
      if not yards then
        yards = crowYards(nodesByID[e.from], nodesByID[e.to])
      end
      seconds = hopSecondsFromYards(yards)
    end
    addEdge(e.from, e.to, seconds, yards, e.pathID)
  end
end

function FlightPaths.DebugResetKnown()
  local char = db()
  char.flightNodes = {}
  char.flightMasterVisited = false
end

function FlightPaths.DebugSetKnown(nodeIDs, visited)
  local char = db()
  char.flightMasterVisited = visited ~= false
  char.flightNodes = {}
  for _, id in ipairs(nodeIDs or {}) do
    char.flightNodes[tostring(id)] = true
  end
end
