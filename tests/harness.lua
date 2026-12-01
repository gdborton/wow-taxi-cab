-- Minimal WoW stubs + addon loader for local Taxi tests.
local ROOT = arg and arg[0] and arg[0]:match("^(.*)[/\\]") or "."
ROOT = ROOT .. "/.."

package.path = ROOT .. "/?.lua;" .. package.path

GetTime = function() return 1000 end
time = os.time
UnitName = function() return "Local", "Player" end
UnitFullName = function() return "Local Player" end
UnitClass = function() return "Mage", "MAGE" end
UnitLevel = function() return 60 end
UnitFactionGroup = function() return "Horde", "Horde" end
GetPlayerInfoByGUID = function(guid)
  if guid == "Player-DRUID" then
    return "Druid", "DRUID", "Night Elf", "NightElf", 2, "Gay Kyle", nil
  end
  if guid == "Player-MAGE" then
    return "Mage", "MAGE", "Human", "Human", 2, "Sofii", nil
  end
  return nil
end
-- Official RAID_CLASS_COLORS values (Classic / retail).
RAID_CLASS_COLORS = {
  WARRIOR     = { r = 0.78, g = 0.61, b = 0.43 },
  PALADIN     = { r = 0.96, g = 0.55, b = 0.73 },
  HUNTER      = { r = 0.67, g = 0.83, b = 0.45 },
  ROGUE       = { r = 1.00, g = 0.96, b = 0.41 },
  PRIEST      = { r = 1.00, g = 1.00, b = 1.00 },
  DEATHKNIGHT = { r = 0.77, g = 0.12, b = 0.23 },
  SHAMAN      = { r = 0.00, g = 0.44, b = 0.87 },
  MAGE        = { r = 0.25, g = 0.78, b = 0.92 },
  WARLOCK     = { r = 0.53, g = 0.53, b = 0.93 },
  MONK        = { r = 0.00, g = 1.00, b = 0.59 },
  DRUID       = { r = 1.00, g = 0.49, b = 0.04 },
  DEMONHUNTER = { r = 0.64, g = 0.19, b = 0.79 },
  EVOKER      = { r = 0.20, g = 0.58, b = 0.50 },
}
GetRealZoneText = function() return "Undercity" end
GetZoneText = function() return "Undercity" end
GetMinimapZoneText = function() return "Undercity" end
GetSubZoneText = function() return "Undercity" end
GetItemCount = function() return 0 end
GetNumGroupMembers = function() return 0 end
GetNumPartyMembers = function() return 0 end
IsInRaid = function() return false end
IsInGroup = function() return false end
IsInGuild = function() return false end
UnitExists = function() return false end
UnitIsUnit = function() return false end

Enum = {
  UIMapType = {
    Cosmic = 0,
    World = 1,
    Continent = 2,
    Zone = 3,
    Dungeon = 4,
    Micro = 5,
    Orphan = 6,
  },
}

-- Compact Forever-style map tree for destination rebuild tests.
local MAPS = {
  [947] = { name = "Azeroth", mapType = 1, parent = 0, children = { 1414, 1415 } },
  [1414] = {
    name = "Kalimdor", mapType = 2, parent = 947,
    children = { 1413, 1454, 1456, 1447, 1411, 1412 },
  },
  [1415] = {
    name = "Eastern Kingdoms", mapType = 2, parent = 947,
    children = { 1453, 1455, 1457, 1458, 1422, 1423, 1434 },
  },
  [1413] = { name = "The Barrens", mapType = 3, parent = 1414, children = {} },
  [1411] = { name = "Durotar", mapType = 3, parent = 1414, children = {} },
  [1412] = { name = "Mulgore", mapType = 3, parent = 1414, children = {} },
  [1454] = { name = "Orgrimmar", mapType = 3, parent = 1414, children = { 1474 } },
  [1474] = { name = "Valley of Strength", mapType = 5, parent = 1454, children = {} },
  [1456] = { name = "Thunder Bluff", mapType = 3, parent = 1414, children = {} },
  [1447] = { name = "Azshara", mapType = 3, parent = 1414, children = {} },
  [1453] = { name = "Stormwind City", mapType = 3, parent = 1415, children = {} },
  [1455] = { name = "Ironforge", mapType = 3, parent = 1415, children = {} },
  [1457] = { name = "Darnassus", mapType = 3, parent = 1415, children = {} },
  [1458] = { name = "Undercity", mapType = 3, parent = 1415, children = {} },
  [1422] = { name = "Western Plaguelands", mapType = 3, parent = 1415, children = {} },
  [1423] = { name = "Eastern Plaguelands", mapType = 3, parent = 1415, children = {} },
  [1434] = { name = "Stranglethorn Vale", mapType = 3, parent = 1415, children = {} },
}

-- Attach dungeon maps under EK for the stub walk
local dungeons = {
  [2257] = { name = "Ragefire Chasm", mapType = 4, parent = 1454 },
  [2260] = { name = "Wailing Caverns", mapType = 4, parent = 1413 },
  [2261] = { name = "The Deadmines", mapType = 4, parent = 1434 },
  [2262] = { name = "Shadowfang Keep", mapType = 4, parent = 1415 },
  [2263] = { name = "Blackfathom Deeps", mapType = 4, parent = 1414 },
  [2264] = { name = "The Stockade", mapType = 4, parent = 1453 },
  [2265] = { name = "Gnomeregan", mapType = 4, parent = 1455 },
  [2266] = { name = "Razorfen Kraul", mapType = 4, parent = 1413 },
  [2267] = { name = "Scarlet Monastery", mapType = 4, parent = 1415 },
  [2268] = { name = "Razorfen Downs", mapType = 4, parent = 1413 },
  [2269] = { name = "Uldaman", mapType = 4, parent = 1415 },
  [2270] = { name = "Zul'Farrak", mapType = 4, parent = 1414 },
  [2271] = { name = "Maraudon", mapType = 4, parent = 1414 },
  [2272] = { name = "The Temple of Atal'Hakkar", mapType = 4, parent = 1415 },
  [2273] = { name = "Blackrock Depths", mapType = 4, parent = 1415 },
  [2274] = { name = "Blackrock Spire", mapType = 4, parent = 1415 },
  [2275] = { name = "Dire Maul", mapType = 4, parent = 1414 },
  [2276] = { name = "Scholomance", mapType = 4, parent = 1422 },
  [2277] = { name = "Stratholme", mapType = 4, parent = 1423 },
  [2278] = { name = "Molten Core", mapType = 4, parent = 1415 },
  [2279] = { name = "Onyxia's Lair", mapType = 4, parent = 1414 },
  [2280] = { name = "Blackwing Lair", mapType = 4, parent = 1415 },
  [2281] = { name = "Zul'Gurub", mapType = 4, parent = 1434 },
  [2282] = { name = "Ruins of Ahn'Qiraj", mapType = 4, parent = 1414 },
  [2283] = { name = "Temple of Ahn'Qiraj", mapType = 4, parent = 1414 },
  [2284] = { name = "Naxxramas", mapType = 4, parent = 1423 },
  [2285] = { name = "Blackrock Mountain", mapType = 3, parent = 1415 },
  [2286] = { name = "Westfall", mapType = 3, parent = 1415 },
  [2287] = { name = "Redridge Mountains", mapType = 3, parent = 1415 },
  [2288] = { name = "Duskwood", mapType = 3, parent = 1415 },
  [2289] = { name = "Elwynn Forest", mapType = 3, parent = 1415 },
  [2290] = { name = "Winterspring", mapType = 3, parent = 1414 },
  [2291] = { name = "Un'Goro Crater", mapType = 3, parent = 1414 },
  [2292] = { name = "Dustwallow Marsh", mapType = 3, parent = 1414 },
  [2293] = { name = "Stonetalon Mountains", mapType = 3, parent = 1414 },
  [2294] = { name = "Arathi Highlands", mapType = 3, parent = 1415 },
  [2295] = { name = "Hillsbrad Foothills", mapType = 3, parent = 1415 },
  [2296] = { name = "Alterac Mountains", mapType = 3, parent = 1415 },
  [2297] = { name = "The Hinterlands", mapType = 3, parent = 1415 },
}

for id, row in pairs(dungeons) do
  MAPS[id] = { name = row.name, mapType = row.mapType, parent = row.parent, children = {} }
  local parent = MAPS[row.parent]
  if parent then
    parent.children[#parent.children + 1] = id
  end
end

C_Map = {
  GetBestMapForUnit = function() return 1458 end,
  GetMapInfo = function(id)
    local m = MAPS[id]
    if not m then return nil end
    return {
      mapID = id,
      name = m.name,
      mapType = m.mapType,
      parentMapID = m.parent or 0,
    }
  end,
  GetMapChildrenInfo = function(id)
    local m = MAPS[id]
    if not m then return nil end
    local out = {}
    for _, childID in ipairs(m.children or {}) do
      local c = MAPS[childID]
      if c then
        out[#out + 1] = {
          mapID = childID,
          name = c.name,
          mapType = c.mapType,
          parentMapID = id,
        }
      end
    end
    return out
  end,
}

local Taxi = {}
local function loadmod(name)
  local chunk = assert(loadfile(ROOT .. "/" .. name .. ".lua"))
  chunk("Taxi", Taxi)
end

-- Minimal Self stub so Comms can PublishLocal in tests when needed.
Taxi.Self = Taxi.Self or {}
function Taxi.Self.Init() end
function Taxi.Self.DB() return {} end
function Taxi.Self.Snapshot()
  return {
    name = "Test Player",
    class = "WARLOCK",
    zone = GetRealZoneText and GetRealZoneText() or "Undercity",
    map = 0,
    roles = {},
  }
end
function Taxi.Self.PublishLocal()
  return Taxi.Self.Snapshot()
end

loadmod("Constants")
loadmod("Util")
loadmod("Debug")
loadmod("Aliases")
loadmod("Destinations")
loadmod("FlightTimes")
loadmod("FlightPaths")
loadmod("Registry")
loadmod("ChatWatch")
loadmod("Prospects")
loadmod("Comms")

return Taxi, ROOT
