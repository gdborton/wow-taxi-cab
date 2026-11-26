local _, Taxi = ...

local Registry = {
  offers = {}, -- key = role|name -> entry
  -- Rolling demand: placeKey -> { name, slots[1..60] = { minute, from, to }, seen[buyerKey]=minute }
  demand = {},
  demandEpoch = nil, -- GetTime when first demand sample was recorded this session
}
Taxi.Registry = Registry

local DEMAND_SLOTS = 60

local function key(role, name)
  return role .. "|" .. name:lower()
end

local function notify()
  -- Coalesce bursts (trade chat, catch-up PUTs, prune) into one UI rebuild.
  if Taxi.UI and Taxi.UI.MarkDirty then
    Taxi.UI.MarkDirty()
  elseif Taxi.UI and Taxi.UI.Refresh then
    Taxi.UI.Refresh()
  end
end

local function portalsEqual(a, b)
  if a == b then return true end
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  if #a ~= #b then return false end
  for i = 1, #a do
    if a[i] ~= b[i] then return false end
  end
  return true
end

--- True when Upsert did not change anything the UI lists care about.
local function displayUnchanged(prev, entry)
  if not prev then return false end
  return prev.price == entry.price
    and prev.from == entry.from
    and prev.dest == entry.dest
    and prev.zone == entry.zone
    and prev.ready == entry.ready
    and prev.summonAssist == entry.summonAssist
    and prev.party == entry.party
    and prev.shards == entry.shards
    and prev.qty == entry.qty
    and prev.class == entry.class
    and prev.source == entry.source
    and prev.tips == entry.tips
    and portalsEqual(prev.portals, entry.portals)
end

local function staleSeconds(entry)
  if entry.role == Taxi.ROLES.BUYER then
    return Taxi.BUYER_STALE or 120
  end
  if entry.source == Taxi.SOURCES.ADDON then
    return Taxi.STALE_SECONDS
  end
  return Taxi.TRADE_STALE
end

local function isFresh(entry, now)
  now = now or Taxi.Util.Now()
  return (now - (entry.lastSeen or entry.updated or 0)) <= staleSeconds(entry)
end

local function demandLabel(token)
  if type(token) ~= "string" or token == "" then return nil end
  local place = Taxi.Destinations.Resolve(token)
  if place and place.name then return place.name end
  return Taxi.Destinations.FormatLabel(token) or token
end

local function demandPlace(label)
  if not label or label == "" then return nil end
  local k = label:lower()
  local row = Registry.demand[k]
  if not row then
    row = { name = label, slots = {}, seen = {} }
    Registry.demand[k] = row
  end
  return row
end

local function demandSlot(row, absoluteMinute)
  local idx = (absoluteMinute % DEMAND_SLOTS) + 1
  local slot = row.slots[idx]
  if not slot or slot.minute ~= absoluteMinute then
    slot = { minute = absoluteMinute, from = 0, to = 0, fromCount = 0, toCount = 0 }
    row.slots[idx] = slot
  end
  return slot
end

--- Record a buyer shout into the rolling per-minute demand window (once per buyer/route/minute).
function Registry.RecordDemand(entry)
  if not entry or entry.role ~= Taxi.ROLES.BUYER then return end
  local unit = tonumber(entry.price) or Taxi.ASSUMED_PRICE or 5000
  local qty = tonumber(entry.qty) or 1
  if qty < 1 then qty = 1 end
  local price = unit * qty
  if price <= 0 then return end
  local now = entry.lastSeen or Taxi.Util.Now()
  if not Registry.demandEpoch then
    Registry.demandEpoch = now
  end
  local minute = math.floor(now / 60)
  local buyerKey = string.format(
    "%s|%s|%s",
    (entry.name or ""):lower(),
    tostring(entry.dest or ""),
    tostring(entry.from or "")
  )

  local function add(label, dir)
    local place = demandPlace(label)
    if not place then return end
    local seenKey = buyerKey .. "|" .. dir
    if place.seen[seenKey] == minute then return end
    place.seen[seenKey] = minute
    local slot = demandSlot(place, minute)
    if dir == "to" then
      slot.to = slot.to + price
      slot.toCount = slot.toCount + 1
    else
      slot.from = slot.from + price
      slot.fromCount = slot.fromCount + 1
    end
  end

  local destToken = entry.dest or ""
  local anyDest = false
  for piece in (destToken .. "/"):gmatch("([^/]*)/") do
    piece = piece:match("^%s*(.-)%s*$")
    local label = demandLabel(piece)
    if label then
      add(label, "to")
      anyDest = true
    end
  end
  if not anyDest then
    add(demandLabel(destToken) or "unknown", "to")
  end
  local fromLabel = demandLabel(entry.from)
  if fromLabel then
    add(fromLabel, "from")
  end
end

function Registry.Upsert(entry)
  if type(entry) ~= "table" or not entry.name or not entry.role then return end
  local k = key(entry.role, entry.name)
  local prev = Registry.offers[k]
  -- Prefer addon data over trade chat for the same person/role.
  if prev and prev.source == Taxi.SOURCES.ADDON and entry.source == Taxi.SOURCES.TRADE then
    local zoneChanged = entry.zone and entry.zone ~= prev.zone
    prev.lastSeen = entry.lastSeen or prev.lastSeen
    prev.zone = entry.zone or prev.zone
    prev.raw = entry.raw or prev.raw
    if zoneChanged then notify() end
    return prev
  end
  local before = prev and {
    price = prev.price,
    from = prev.from,
    dest = prev.dest,
    zone = prev.zone,
    ready = prev.ready,
    party = prev.party,
    shards = prev.shards,
    qty = prev.qty,
    class = prev.class,
    source = prev.source,
    portals = prev.portals,
  }
  local merged = prev or {}
  for field, value in pairs(entry) do
    merged[field] = value
  end
  -- Trade re-parses always own dest/from — nil must clear a prior wrong guess
  -- (pairs() skips nils, so without this "now ---> whisper" could stick).
  if entry.source == Taxi.SOURCES.TRADE then
    merged.dest = entry.dest
    merged.from = entry.from
    merged.portals = entry.portals
    merged.tips = entry.tips
  end
  merged.updated = Taxi.Util.Now()
  Registry.offers[k] = merged
  if merged.role == Taxi.ROLES.BUYER then
    Registry.RecordDemand(merged)
  end
  if not (before and displayUnchanged(before, merged)) then
    notify()
  end
  return merged
end

function Registry.Remove(role, name)
  Registry.offers[key(role, name)] = nil
  notify()
end

function Registry.Get(role, name)
  return Registry.offers[key(role, name)]
end

local function applyWhoFields(entry, zone, level, class)
  local changed = false
  if entry.from ~= zone then
    entry.from = zone
    changed = true
  end
  if entry.zone ~= zone then
    entry.zone = zone
    changed = true
  end
  if level and entry.level ~= level then
    entry.level = level
    changed = true
  end
  if class and entry.class ~= class then
    entry.class = class
    changed = true
  end
  entry.lastSeen = Taxi.Util.Now()
  entry.updated = entry.lastSeen
  return changed
end

--- Apply a /who sighting to a known listing:
--- - Buyers: set From/location, or drop if already at their To zone.
--- - Summons/portals/clickers: set From/location from the who zone.
--- sighting: { name, zone, level?, class? }
--- -> "arrived" | "updated" | nil
function Registry.ApplyWhoSighting(sighting)
  if type(sighting) ~= "table" then return nil end
  local name = Taxi.Util.NormalizeName(sighting.name)
  local zone = type(sighting.zone) == "string" and sighting.zone:match("^%s*(.-)%s*$") or nil
  if not name or not zone or zone == "" then return nil end
  local level = tonumber(sighting.level)
  local class = Taxi.Util.ClassFile(sighting.class)

  local buyer = Registry.Get(Taxi.ROLES.BUYER, name)
  if buyer then
    -- Same parent zone counts as arrived (Barrens clears a Crossroads request).
    if buyer.dest and Taxi.Destinations.SameZone(buyer.dest, zone) then
      Registry.Remove(Taxi.ROLES.BUYER, name)
      if Taxi.Comms and Taxi.Comms.Notify then
        Taxi.Comms.Notify("arrived", { role = Taxi.ROLES.BUYER, name = name })
      end
      return "arrived"
    end
    local changed = applyWhoFields(buyer, zone, level, class)
    if changed then
      notify()
      if Taxi.Comms and Taxi.Comms.Notify then
        Taxi.Comms.Notify("who", buyer)
      end
    end
    return "updated"
  end

  local changedAny = false
  local updatedEntry = nil
  for _, role in ipairs({ Taxi.ROLES.WARLOCK, Taxi.ROLES.MAGE, Taxi.ROLES.CLICKER }) do
    local entry = Registry.Get(role, name)
    if entry and applyWhoFields(entry, zone, level, class) then
      changedAny = true
      updatedEntry = entry
    end
  end
  if changedAny then
    notify()
    if updatedEntry and Taxi.Comms and Taxi.Comms.Notify then
      Taxi.Comms.Notify("who", updatedEntry)
    end
    return "updated"
  end
  return nil
end

function Registry.List(roleFilter, placeFilter)
  local out = {}
  local now = Taxi.Util.Now()
  for _, entry in pairs(Registry.offers) do
    if isFresh(entry, now) then
      if not roleFilter or entry.role == roleFilter then
        if not placeFilter or Taxi.Destinations.EntryMatches(entry, placeFilter) then
          out[#out + 1] = entry
        end
      end
    end
  end
  table.sort(out, function(a, b)
    local ap = a.price or math.huge
    local bp = b.price or math.huge
    if ap ~= bp then return ap < bp end
    return (a.name or "") < (b.name or "")
  end)
  return out
end

--- Cheap badge counts (no sort).
function Registry.Count(roleFilter)
  local n = 0
  local now = Taxi.Util.Now()
  for _, entry in pairs(Registry.offers) do
    if isFresh(entry, now) and (not roleFilter or entry.role == roleFilter) then
      n = n + 1
    end
  end
  return n
end

function Registry.CountDemand()
  local n = 0
  for _ in pairs(Registry.demand) do
    n = n + 1
  end
  return n
end

local function isDestSummoner(entry)
  if not entry then return false end
  if entry.role == Taxi.ROLES.WARLOCK or entry.role == Taxi.ROLES.MAGE then
    return true
  end
  -- Soft summoner: Taxi clicker with a lock-without-addon party.
  if entry.role == Taxi.ROLES.CLICKER then
    return (entry.hasAddon or entry.source == Taxi.SOURCES.ADDON)
      and (entry.summonAssist or entry.ready)
      and true or false
  end
  return false
end

--- Summons + portals (+ soft-ready clickers) matching a destination (Dest tab).
function Registry.ListForDestination(place)
  local out = {}
  local now = Taxi.Util.Now()
  for _, entry in pairs(Registry.offers) do
    if isFresh(entry, now)
        and isDestSummoner(entry)
        and Taxi.Destinations.EntryMatches(entry, place) then
      out[#out + 1] = entry
    end
  end
  table.sort(out, function(a, b)
    local ap = a.price or math.huge
    local bp = b.price or math.huge
    if ap ~= bp then return ap < bp end
    return (a.name or "") < (b.name or "")
  end)
  return out
end

function Registry.CountForDestination(place)
  if not place then return 0 end
  local n = 0
  local now = Taxi.Util.Now()
  for _, entry in pairs(Registry.offers) do
    if isFresh(entry, now)
        and isDestSummoner(entry)
        and Taxi.Destinations.EntryMatches(entry, place) then
      n = n + 1
    end
  end
  return n
end

--- Warlocks plus soft-ready summon-assist clickers (Summons tab).
function Registry.ListSummons()
  local out = Registry.List(Taxi.ROLES.WARLOCK) or {}
  local now = Taxi.Util.Now()
  for _, entry in pairs(Registry.offers) do
    if isFresh(entry, now)
        and entry.role == Taxi.ROLES.CLICKER
        and (entry.hasAddon or entry.source == Taxi.SOURCES.ADDON)
        and (entry.summonAssist or entry.ready) then
      out[#out + 1] = entry
    end
  end
  table.sort(out, function(a, b)
    local ap = a.price or math.huge
    local bp = b.price or math.huge
    if ap ~= bp then return ap < bp end
    return (a.name or "") < (b.name or "")
  end)
  return out
end

--- Rolling 60×1min observed copper, extrapolated to gold/hr by session elapsed time.
--- Right after reload/first sample, elapsed is tiny → gph is very high; as time passes
--- with the same volume, gph falls; more requests raise the totals and the rate.
function Registry.ListDemand()
  local now = Taxi.Util.Now()
  local curMinute = math.floor(now / 60)
  local window = Taxi.DEMAND_WINDOW or 3600
  local bucketSec = Taxi.DEMAND_BUCKET or 60
  local slots = math.floor(window / bucketSec)
  if slots < 1 then slots = DEMAND_SLOTS end
  -- Fade the oldest minute across the current minute so totals count down gradually.
  local frac = (now % bucketSec) / bucketSec
  local oldestWeight = 1 - frac

  local epoch = Registry.demandEpoch or now
  local elapsed = now - epoch
  if elapsed < 1 then elapsed = 1 end
  if elapsed > window then elapsed = window end
  local scale = 3600 / elapsed

  local out = {}
  for _, row in pairs(Registry.demand) do
    local fromTotal, toTotal = 0, 0
    local fromCount, toCount = 0, 0
    for age = 0, slots - 1 do
      local minute = curMinute - age
      local idx = (minute % DEMAND_SLOTS) + 1
      local slot = row.slots[idx]
      if slot and slot.minute == minute then
        local w = (age == slots - 1) and oldestWeight or 1
        fromTotal = fromTotal + slot.from * w
        toTotal = toTotal + slot.to * w
        fromCount = fromCount + (slot.fromCount or 0)
        toCount = toCount + (slot.toCount or 0)
      end
    end
    fromTotal = math.floor(fromTotal + 0.5)
    toTotal = math.floor(toTotal + 0.5)
    if fromTotal > 0 or toTotal > 0 or fromCount > 0 or toCount > 0 then
      local fromGph = math.floor(fromTotal * scale + 0.5)
      local toGph = math.floor(toTotal * scale + 0.5)
      out[#out + 1] = {
        name = row.name,
        role = "demand",
        source = Taxi.SOURCES.TRADE,
        demand = true,
        fromTotal = fromTotal,
        toTotal = toTotal,
        fromCount = fromCount,
        toCount = toCount,
        fromGph = fromGph,
        toGph = toGph,
        gph = fromGph + toGph,
        price = fromGph + toGph,
        count = fromCount + toCount,
        total = fromTotal + toTotal,
        elapsed = elapsed,
      }
    end
  end
  table.sort(out, function(a, b)
    return (a.name or ""):lower() < (b.name or ""):lower()
  end)
  return out
end

function Registry.Prune()
  local now = Taxi.Util.Now()
  local changed = false
  for k, entry in pairs(Registry.offers) do
    if not isFresh(entry, now) then
      Registry.offers[k] = nil
      changed = true
    end
  end
  -- Drop demand seen-keys older than the window; slots expire via minute stamp.
  local curMinute = math.floor(now / 60)
  local windowMins = math.floor((Taxi.DEMAND_WINDOW or 3600) / (Taxi.DEMAND_BUCKET or 60))
  for _, row in pairs(Registry.demand) do
    for sk, minute in pairs(row.seen) do
      if curMinute - minute >= windowMins then
        row.seen[sk] = nil
      end
    end
  end
  if changed then notify() end
end

function Registry.ClearTrade()
  for k, entry in pairs(Registry.offers) do
    if entry.source == Taxi.SOURCES.TRADE then
      Registry.offers[k] = nil
    end
  end
  Registry.demand = {}
  Registry.demandEpoch = nil
  notify()
end
