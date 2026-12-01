local _, Taxi = ...

local Destinations = {}
Taxi.Destinations = Destinations

local PLACES = {}
local BY_NAME = {}
-- Hot-path memoization (cleared on Rebuild). Avoids re-running fuzzy Search
-- hundreds of times during Dest list sort / EntryMatches.
local RESOLVE_CACHE = {}
local LABEL_CACHE = {}
local WHOZONE_CACHE = {}

local MAP_TYPE = {
  Cosmic = 0,
  World = 1,
  Continent = 2,
  Zone = 3,
  Dungeon = 4,
  Micro = 5,
  Orphan = 6,
}

local function mapTypeEnum()
  if Enum and Enum.UIMapType then return Enum.UIMapType end
  return MAP_TYPE
end

local function kindForMapType(mapType)
  local T = mapTypeEnum()
  if mapType == T.Zone then return "zone" end
  if mapType == T.Dungeon then return "dungeon" end
  if mapType == T.Micro then return "micro" end
  if mapType == T.Continent then return "continent" end
  return "map"
end

local function normalizeKey(name)
  return tostring(name or ""):lower():match("^%s*(.-)%s*$")
end

local function sortAliases(place)
  table.sort(place.aliases, function(a, b)
    if #a ~= #b then return #a > #b end
    return a < b
  end)
end

local function ensurePlace(name, kind, mapID)
  local key = normalizeKey(name)
  if not key or key == "" then return nil end
  local place = BY_NAME[key]
  if place then
    if mapID and not place.mapID then place.mapID = mapID end
    if kind and place.kind == "map" then place.kind = kind end
    return place
  end
  place = {
    name = name,
    kind = kind or "map",
    mapID = mapID,
    aliases = { key },
  }
  PLACES[#PLACES + 1] = place
  BY_NAME[key] = place
  return place
end

local function addAlias(place, alias)
  if not place or type(alias) ~= "string" then return end
  local a = normalizeKey(alias)
  if not a or a == "" then return end
  for _, existing in ipairs(place.aliases) do
    if existing == a then return end
  end
  place.aliases[#place.aliases + 1] = a
end

local function lookupPlace(name)
  local key = normalizeKey(name)
  if not key then return nil end
  return BY_NAME[key]
    or BY_NAME["the " .. key]
    or (key:match("^the%s+") and BY_NAME[key:gsub("^the%s+", "")])
end

local function walkMap(mapID, seen, depth)
  if not mapID or seen[mapID] or depth > 10 then return end
  seen[mapID] = true
  if not (C_Map and C_Map.GetMapInfo) then return end

  local info = C_Map.GetMapInfo(mapID)
  if info and info.name then
    local T = mapTypeEnum()
    if info.mapType == T.Zone or info.mapType == T.Dungeon or info.mapType == T.Micro then
      ensurePlace(info.name, kindForMapType(info.mapType), mapID)
    end
  end

  local children = C_Map.GetMapChildrenInfo and C_Map.GetMapChildrenInfo(mapID)
  if type(children) ~= "table" then return end
  for i = 1, #children do
    local child = children[i]
    if child and child.mapID then
      walkMap(child.mapID, seen, depth + 1)
    end
  end
end

function Destinations.Rebuild()
  PLACES = {}
  BY_NAME = {}
  RESOLVE_CACHE = {}
  LABEL_CACHE = {}
  WHOZONE_CACHE = {}

  local seen = {}
  -- Same roots Spoken Places uses for Forever/Classic Azeroth.
  for _, root in ipairs({ 947, 1414, 1415, 1945, 113 }) do
    walkMap(root, seen, 0)
  end

  for _, extra in ipairs(Taxi.DestinationExtras or {}) do
    ensurePlace(extra.name, extra.kind or "town", extra.mapID)
  end

  for alias, canonical in pairs(Taxi.DestinationAliases or {}) do
    local place = lookupPlace(canonical)
    if not place then
      -- Alias target missing from map tree — keep it searchable anyway.
      place = ensurePlace(canonical, "town")
    end
    addAlias(place, alias)
    addAlias(place, canonical)
  end

  for _, place in ipairs(PLACES) do
    sortAliases(place)
  end

  table.sort(PLACES, function(a, b)
    return a.name < b.name
  end)

  return PLACES
end

function Destinations.All()
  if #PLACES == 0 then Destinations.Rebuild() end
  return PLACES
end

function Destinations.IsCapital(place)
  local name = Destinations.CapitalName(place)
  return name ~= nil
end

--- Canonical capital name, or nil if not one of the six portal cities.
function Destinations.CapitalName(place)
  local name = type(place) == "table" and place.name or place
  if type(name) ~= "string" or name == "" then return nil end
  if Taxi.CAPITALS[name] then return name end
  local resolved = lookupPlace(name) or Destinations.Resolve(name)
  if resolved and Taxi.CAPITALS[resolved.name] then return resolved.name end
  return nil
end

--- Min character level for a mage portal *to* this capital.
function Destinations.PortalLevel(place)
  local name = Destinations.CapitalName(place)
  local levels = Taxi.MAGE_PORTAL_LEVELS or {}
  if name and levels[name] then return levels[name] end
  return Taxi.MAGE_PORTAL_LEVEL or 40
end

--- Ordered list of vanilla mage portal capitals.
function Destinations.AllCapitals()
  local out = {}
  for _, name in ipairs(Taxi.CAPITAL_ORDER or {}) do
    if Taxi.CAPITALS[name] then out[#out + 1] = name end
  end
  if #out == 0 then
    for name in pairs(Taxi.CAPITALS or {}) do
      out[#out + 1] = name
    end
    table.sort(out)
  end
  return out
end

local function portalsCover(portals, list)
  if type(portals) ~= "table" or type(list) ~= "table" or #list == 0 then
    return false
  end
  local have = {}
  for _, name in ipairs(portals) do
    have[name] = true
  end
  for _, name in ipairs(list) do
    if not have[name] then return false end
  end
  return true
end

--- Display label for a mage's portal city set (column + tooltip).
--- Full faction set (Horde or Alliance) or all six → "All capitals".
function Destinations.FormatPortals(portals)
  if type(portals) ~= "table" or #portals == 0 then return nil end
  if portalsCover(portals, Destinations.AllCapitals()) then
    return "All capitals"
  end
  if portalsCover(portals, Taxi.HORDE_CAPITALS)
      or portalsCover(portals, Taxi.ALLIANCE_CAPITALS) then
    return "All capitals"
  end
  return table.concat(portals, " / ")
end

local function placeFrom(token)
  if type(token) == "table" and token.name then return token end
  if type(token) ~= "string" or token == "" then return nil end
  -- Prefer exact lookup before fuzzy Resolve (UI sort calls this a lot).
  return lookupPlace(token) or Destinations.Resolve(token)
end

--- Town / capital / flight-hub style settlement (not open zone or dungeon).
function Destinations.IsSettlement(token)
  local place = placeFrom(token)
  local name = (place and place.name) or (type(token) == "string" and token) or nil
  if not name or name == "" then return false end
  if Taxi.CAPITALS[name] or (Taxi.TRADE_ZONES and Taxi.TRADE_ZONES[name]) then return true end
  if place and place.kind == "town" then return true end
  if Taxi.DestinationZones and Taxi.DestinationZones[name] then return true end
  return false
end

function Destinations.IsDungeon(token)
  local place = placeFrom(token)
  return place ~= nil and place.kind == "dungeon"
end

--- Parent / who zone name suitable for /who z-"…".
function Destinations.WhoZone(place)
  if not place then return nil end
  local name = place.name
  if not name then return nil end
  local cached = WHOZONE_CACHE[name]
  if cached ~= nil then
    return cached ~= false and cached or nil
  end
  local result = name
  if Taxi.CAPITALS[name] or place.kind == "zone" then
    result = name
  else
    local mapped = Taxi.DestinationZones and Taxi.DestinationZones[name]
    if mapped then
      result = mapped
    elseif place.mapID and C_Map and C_Map.GetMapInfo then
      local id = place.mapID
      local T = mapTypeEnum()
      result = name
      for _ = 1, 10 do
        local info = C_Map.GetMapInfo(id)
        if not info then break end
        if info.mapType == T.Zone or Taxi.CAPITALS[info.name] then
          result = info.name
          break
        end
        if not info.parentMapID or info.parentMapID == 0 or info.parentMapID == id then
          break
        end
        id = info.parentMapID
      end
    end
  end
  WHOZONE_CACHE[name] = result or false
  return result
end

--- Who targets: city/town itself, plus parent zone when different.
function Destinations.WhoZones(place)
  if not place or not place.name or place.name == "" then return {} end
  local zones = { place.name }
  local parent = Destinations.WhoZone(place)
  if parent and parent:lower() ~= place.name:lower() then
    zones[#zones + 1] = parent
  end
  return zones
end

--- True when two places share the same who/parent zone.
function Destinations.SameZone(a, b)
  local pa, pb = placeFrom(a), placeFrom(b)
  local za = Destinations.WhoZone(pa) or (type(a) == "string" and a) or (pa and pa.name)
  local zb = Destinations.WhoZone(pb) or (type(b) == "string" and b) or (pb and pb.name)
  if not za or not zb then return false end
  return Destinations.SamePlace(za, zb)
end

--- Dest-tab geo score for one entry (lower = better).
--- Warlocks/clickers: proximity to the searched destination (summon there).
--- Mages: proximity to the player (portal from here) — not the Dest search.
--- 0 exact, 1 same-zone settlement, 2 other, 3 dungeon.
function Destinations.DestLocationScore(entry, place, playerZone)
  if not entry then return 2 end
  local loc = Taxi.Util.EntryLocation(entry) or entry.zone or entry.from
  if type(loc) ~= "string" or loc == "" then return 2 end

  local function scoreAgainst(anchor)
    if not anchor or anchor == "" then return 2 end
    if Destinations.SamePlace(anchor, loc) then return 0 end
    if Destinations.IsDungeon(loc) then return 3 end
    if Destinations.SameZone(anchor, loc) and Destinations.IsSettlement(loc) then
      return 1
    end
    return 2
  end

  if entry.role == Taxi.ROLES.MAGE then
    return scoreAgainst(playerZone or Taxi.Util.ZoneText())
  end
  if not place or not place.name then return 2 end
  return scoreAgainst(place.name)
end

--- True when two tokens/names refer to the same place (aliases ok).
function Destinations.SamePlace(a, b)
  if type(a) ~= "string" or type(b) ~= "string" then return false end
  local la, lb = a:lower(), b:lower()
  if la == lb then return true end
  -- Exact BY_NAME first (no fuzzy).
  local ea, eb = lookupPlace(a), lookupPlace(b)
  if ea and eb then return ea.name == eb.name end
  local pa, pb = Destinations.Resolve(a), Destinations.Resolve(b)
  if pa and pb then return pa.name == pb.name end
  -- Multi-token labels ("tb/org") only — FormatLabel is expensive.
  if a:find("/", 1, true) or b:find("/", 1, true) then
    local fa = Destinations.FormatLabel(a)
    local fb = Destinations.FormatLabel(b)
    if fa and fb and fa:lower() == fb:lower() then return true end
  end
  return false
end

-- Fuzzy Search scores below this are too weak for Resolve/FormatLabel
-- (e.g. subsequence "now" → Razorfen Downs scored ~650).
local RESOLVE_MIN_SCORE = 780

--- Resolve a chat token / alias to a place when possible.
function Destinations.Resolve(token)
  if type(token) ~= "string" or token == "" then return nil end
  if #PLACES == 0 then Destinations.Rebuild() end
  local cacheKey = token:lower()
  local cached = RESOLVE_CACHE[cacheKey]
  if cached ~= nil then
    return cached ~= false and cached or nil
  end
  local result = nil
  local exact = lookupPlace(token)
  if exact then
    result = exact
  else
    -- Multi-dest "tb/org" — take first token.
    local first = token:match("^([^/]+)")
    if first and first ~= token then
      exact = lookupPlace(first)
      if exact then result = exact end
    end
    if not result then
      -- Compact form: "under city" → undercity.
      local compact = token:lower():gsub("[^%w]", "")
      if compact ~= "" and compact ~= normalizeKey(token) then
        exact = lookupPlace(compact)
        if exact then result = exact end
      end
    end
    if not result then
      local hits = Destinations.Search(token, 1)
      local hit = hits and hits[1]
      if hit then
        local score = Destinations.Score(token, hit)
        if score and score >= RESOLVE_MIN_SCORE then result = hit end
      end
    end
  end
  RESOLVE_CACHE[cacheKey] = result or false
  return result
end

--- Turn chat tokens ("tb", "tb/org", "uc") into full place names for display.
function Destinations.FormatLabel(token)
  if type(token) ~= "string" or token == "" then return nil end
  if #PLACES == 0 then Destinations.Rebuild() end
  local cached = LABEL_CACHE[token]
  if cached ~= nil then
    return cached ~= false and cached or nil
  end
  local parts = {}
  for piece in (token .. "/"):gmatch("([^/]*)/") do
    piece = piece:match("^%s*(.-)%s*$")
    if piece and piece ~= "" then
      local place = Destinations.Resolve(piece)
      parts[#parts + 1] = (place and place.name) or piece
    end
  end
  local result = (#parts == 0) and token or table.concat(parts, " / ")
  LABEL_CACHE[token] = result or false
  return result
end

local function escapePattern(s)
  return (s:gsub("(%W)", "%%%1"))
end

local function containsToken(hay, alias)
  alias = alias:lower()
  if #alias <= 3 then
    return hay:find("%f[%w_]" .. escapePattern(alias) .. "%f[^%w_]") ~= nil
  end
  return hay:find(alias, 1, true) ~= nil
end

local function alnum(s)
  return (s:lower():gsub("[^%w]", ""))
end

local function fuzzyScore(query, candidate)
  if type(candidate) ~= "string" or candidate == "" then return nil end
  query = query:lower()
  candidate = candidate:lower()

  if candidate == query then return 1000 end
  if #query == 0 then return 0 end

  if candidate:sub(1, #query) == query then
    return 900 - math.min(80, #candidate - #query)
  end

  local at = candidate:find(query, 1, true)
  if at then
    return 800 - math.min(100, at - 1)
  end

  local qn, cn = alnum(query), alnum(candidate)
  if #qn == 0 or #cn == 0 then return nil end
  if cn == qn then return 950 end
  if cn:sub(1, #qn) == qn then return 880 - math.min(60, #cn - #qn) end
  at = cn:find(qn, 1, true)
  if at then return 780 - math.min(80, at - 1) end

  if #qn >= 2 then
    local ti, gaps, consec, first, last = 1, 0, 0, nil, nil
    for i = 1, #qn do
      local ch = qn:sub(i, i)
      local found = false
      for j = ti, #cn do
        if cn:sub(j, j) == ch then
          if not first then first = j end
          if last and j == last + 1 then consec = consec + 1 end
          if last then gaps = gaps + (j - last - 1) end
          last, ti, found = j, j + 1, true
          break
        end
      end
      if not found then
        gaps = nil
        break
      end
    end
    if gaps and last and first then
      local span = last - first + 1
      if span <= #qn * 4 + 6 then
        return 650 + consec * 8 - gaps * 4 - (span - #qn)
      end
    end
  end

  if #qn >= 3 and #qn <= 10 and math.abs(#cn - #qn) <= 2 then
    local function edits(a, b)
      if a == b then return 0 end
      local la, lb = #a, #b
      if math.abs(la - lb) > 2 then return 99 end
      local prev = {}
      for j = 0, lb do prev[j] = j end
      for i = 1, la do
        local cur = { [0] = i }
        local ca = a:sub(i, i)
        for j = 1, lb do
          local cost = ca == b:sub(j, j) and 0 or 1
          cur[j] = math.min(cur[j - 1] + 1, prev[j] + 1, prev[j - 1] + cost)
        end
        prev = cur
      end
      return prev[lb]
    end
    local d = edits(qn, cn)
    if d == 1 then return 520 end
    if d == 2 and #qn >= 5 then return 480 end
  end

  return nil
end

function Destinations.Score(query, place)
  if not place then return nil end
  local best = fuzzyScore(query, place.name)
  for _, alias in ipairs(place.aliases or {}) do
    local s = fuzzyScore(query, alias)
    if s and (not best or s > best) then best = s end
  end
  return best
end

function Destinations.Search(query, limit)
  if #PLACES == 0 then Destinations.Rebuild() end
  limit = limit or 12
  query = tostring(query or ""):lower():match("^%s*(.-)%s*$") or ""
  local out = {}
  if query == "" then
    for _, place in ipairs(PLACES) do
      out[#out + 1] = place
      if #out >= limit then break end
    end
    return out
  end

  local scored = {}
  for _, place in ipairs(PLACES) do
    local score = Destinations.Score(query, place)
    if score then
      scored[#scored + 1] = { place = place, score = score }
    end
  end
  table.sort(scored, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return a.place.name < b.place.name
  end)
  for i = 1, math.min(limit, #scored) do
    out[i] = scored[i].place
  end
  return out
end

function Destinations.FindByName(name)
  if #PLACES == 0 then Destinations.Rebuild() end
  return lookupPlace(name)
end

function Destinations.EntryMatches(entry, place)
  if not entry or not place then return false end
  if #PLACES == 0 then Destinations.Rebuild() end
  local want = place.name
  -- Mage portal set is authoritative for Dest matches (where they can take you).
  if entry.portals and #entry.portals > 0 then
    for _, name in ipairs(entry.portals) do
      if Destinations.SamePlace(name, want) then return true end
    end
    return false
  end
  -- Fast path: resolve dest / from / zone against the place (no raw haystack).
  -- Key loop (not array ipairs): nil dest must not skip from/zone (clicker soft-summons).
  -- SameZone / DestinationZones so capital districts still match the city Dest.
  local function fieldMatches(field)
    if Destinations.SamePlace(field, want) then return true end
    if Destinations.SameZone(field, want) then return true end
    local mapped = Taxi.DestinationZones and Taxi.DestinationZones[field]
    if mapped and Destinations.SamePlace(mapped, want) then return true end
    return false
  end
  for _, key in ipairs({ "dest", "from", "zone" }) do
    local field = entry[key]
    if type(field) == "string" and field ~= "" then
      if fieldMatches(field) then return true end
      if field:find("/", 1, true) then
        for token in field:gmatch("[^/%s]+") do
          if fieldMatches(token) then return true end
        end
      end
    end
  end
  -- Fallback: alias scan of note/raw (trade free-text).
  local note = entry.note or ""
  local raw = entry.raw or ""
  if note == "" and raw == "" then return false end
  local hay = (" " .. (note .. " " .. raw):lower():gsub("[%p]", " ") .. " ")
  for _, alias in ipairs(place.aliases) do
    if containsToken(hay, alias) then
      return true
    end
  end
  return false
end

-- Build once on load (extras + aliases always; C_Map when available).
Destinations.Rebuild()
