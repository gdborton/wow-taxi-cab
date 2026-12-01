local _, Taxi = ...

local Registry = {
  offers = {}, -- key = role|name -> entry
  -- Rolling demand: placeKey -> { name, slots[1..60] = { minute, from, to }, seen[buyerKey]=minute }
  demand = {},
  demandEpoch = nil, -- GetTime when first demand sample was recorded this session
}
Taxi.Registry = Registry

local DEMAND_SLOTS = 60

-- Fields written to TaxiDB.knownSellers (account-wide, survives reload).
local KNOWN_SAVE_FIELDS = {
  "name", "role", "class", "price", "dest", "from", "portals", "tips",
  "zone", "channel", "raw", "wallTime", "assumedPrice", "qty", "level",
  "parseVersion",
}

local function key(role, name)
  return role .. "|" .. name:lower()
end

local function knownStore()
  TaxiDB = TaxiDB or {}
  if type(TaxiDB.knownSellers) ~= "table" then
    TaxiDB.knownSellers = {}
  end
  return TaxiDB.knownSellers
end

--- Trade/chat seller without Taxi (not a /who prospect).
local function isKnownChatSeller(entry)
  if not entry or entry.self then return false end
  if entry.hasAddon or entry.source == Taxi.SOURCES.ADDON then return false end
  if entry.prospect or entry.source == Taxi.SOURCES.PROSPECT then return false end
  return entry.role == Taxi.ROLES.WARLOCK
    or entry.role == Taxi.ROLES.MAGE
    or entry.role == Taxi.ROLES.CLICKER
end

local function persistKnownSeller(entry)
  if not isKnownChatSeller(entry) or not entry.name or not entry.role then return end
  local snap = {
    source = Taxi.SOURCES.TRADE,
    hasAddon = false,
  }
  for i = 1, #KNOWN_SAVE_FIELDS do
    local f = KNOWN_SAVE_FIELDS[i]
    snap[f] = entry[f]
  end
  if not snap.wallTime then
    snap.wallTime = Taxi.Util.WallClock and Taxi.Util.WallClock() or nil
  end
  knownStore()[key(entry.role, entry.name)] = snap
end

local function unpersistKnownSeller(role, name)
  if not role or not name then return end
  local store = TaxiDB and TaxiDB.knownSellers
  if type(store) ~= "table" then return end
  store[key(role, name)] = nil
end

function Registry.IsKnownChatSeller(entry)
  return isKnownChatSeller(entry)
end

--- True when a known chat seller was last heard > KNOWN_SELLER_YELLOW ago (wall clock).
function Registry.IsKnownSellerStale(entry)
  if not isKnownChatSeller(entry) then return false end
  local heard = tonumber(entry.wallTime)
  if not heard or heard <= 0 then return false end
  local wall = Taxi.Util.WallClock and Taxi.Util.WallClock() or 0
  return (wall - heard) > (Taxi.KNOWN_SELLER_YELLOW or 300)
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
  -- Our own offers stay listed while the addon runs (no lastSeen heartbeat).
  if entry and entry.self then return true end
  -- Known chat sellers use wall-clock so listings survive reload (GetTime resets).
  if isKnownChatSeller(entry) then
    local heard = tonumber(entry.wallTime)
    if heard and heard > 0 then
      local wall = Taxi.Util.WallClock and Taxi.Util.WallClock() or 0
      return (wall - heard) <= (Taxi.KNOWN_SELLER_KEEP or 86400)
    end
  end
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
    local changed = false
    prev.lastSeen = entry.lastSeen or prev.lastSeen
    if entry.zone and entry.zone ~= prev.zone then
      prev.zone = entry.zone
      changed = true
    end
    prev.raw = entry.raw or prev.raw
    -- Addon warlock/clicker: chat dest overrides summoning-to (brokers).
    if (prev.role == Taxi.ROLES.WARLOCK or prev.role == Taxi.ROLES.CLICKER)
        and type(entry.dest) == "string" and entry.dest ~= "" then
      if prev.dest ~= entry.dest or not prev.destFromChat then
        prev.dest = entry.dest
        prev.destFromChat = true
        changed = true
      end
    end
    if entry.price and entry.price ~= prev.price then
      prev.price = entry.price
      prev.assumedPrice = entry.assumedPrice
      prev.tips = entry.tips
      changed = true
    end
    if changed then notify() end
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
    merged.parseVersion = entry.parseVersion or Taxi.PARSE_VERSION or 1
  end
  merged.updated = Taxi.Util.Now()
  if isKnownChatSeller(merged) and not merged.wallTime then
    merged.wallTime = Taxi.Util.WallClock and Taxi.Util.WallClock() or nil
  end
  Registry.offers[k] = merged
  if merged.role == Taxi.ROLES.BUYER then
    Registry.RecordDemand(merged)
  end
  if isKnownChatSeller(merged) then
    persistKnownSeller(merged)
  else
    -- Addon/buyer/prospect must not linger in the known-seller SavedVariables.
    unpersistKnownSeller(merged.role, merged.name)
  end
  local limited = Registry.EnforceLimit()
  if limited or not (before and displayUnchanged(before, merged)) then
    notify()
  end
  return merged
end

function Registry.Remove(role, name)
  Registry.offers[key(role, name)] = nil
  unpersistKnownSeller(role, name)
  notify()
end

--- Drop all listings for a player (offline /who → "0 players total").
function Registry.MarkOffline(name)
  name = Taxi.Util.NormalizeName(name)
  if not name then return false end
  local removed = false
  for _, role in ipairs({
    Taxi.ROLES.WARLOCK,
    Taxi.ROLES.MAGE,
    Taxi.ROLES.CLICKER,
    Taxi.ROLES.BUYER,
  }) do
    local k = key(role, name)
    if Registry.offers[k] then
      Registry.offers[k] = nil
      unpersistKnownSeller(role, name)
      removed = true
    end
  end
  if removed then notify() end
  return removed
end

--- Drop oldest non-self offers when over MAX_REGISTRY (LRU by lastSeen/wallTime).
function Registry.EnforceLimit()
  local maxN = Taxi.MAX_REGISTRY or 1000
  if maxN < 1 then return false end
  local list = {}
  for k, entry in pairs(Registry.offers) do
    if entry and not entry.self then
      local touch = tonumber(entry.lastSeen) or tonumber(entry.updated) or 0
      local wall = tonumber(entry.wallTime) or 0
      -- Prefer session touch; fall back to wall clock for restored known sellers.
      if touch <= 0 then touch = wall end
      list[#list + 1] = { k = k, entry = entry, touch = touch }
    end
  end
  if #list <= maxN then return false end
  table.sort(list, function(a, b)
    if a.touch ~= b.touch then return a.touch < b.touch end
    return a.k < b.k
  end)
  local drop = #list - maxN
  for i = 1, drop do
    local row = list[i]
    local e = row.entry
    if e.name and e.role then
      unpersistKnownSeller(e.role, e.name)
    end
    Registry.offers[row.k] = nil
  end
  return true
end

--- Restore persisted known sellers after ADDON_LOADED (TaxiDB ready).
--- Entries stamped with an older PARSE_VERSION are discarded; if raw text is
--- still stored, ChatWatch re-parses once (no periodic reparse), keeping the
--- original wallTime so Ready freshness is not reset.
function Registry.LoadKnownSellers()
  local store = knownStore()
  local now = Taxi.Util.Now()
  local wall = Taxi.Util.WallClock and Taxi.Util.WallClock() or 0
  local keep = Taxi.KNOWN_SELLER_KEEP or 86400
  local parseVer = Taxi.PARSE_VERSION or 1
  local changed = false
  local reparse = {}
  for k, snap in pairs(store) do
    if type(snap) ~= "table" or not snap.name or not snap.role then
      store[k] = nil
      changed = true
    else
      local heard = tonumber(snap.wallTime) or 0
      local snapVer = tonumber(snap.parseVersion) or 0
      if heard <= 0 or (wall - heard) > keep then
        store[k] = nil
        changed = true
      elseif snapVer ~= parseVer then
        -- Parser rules changed — drop stale role; optional one-shot reparse.
        store[k] = nil
        changed = true
        if type(snap.raw) == "string" and snap.raw ~= "" then
          reparse[#reparse + 1] = snap
        end
      else
        local entry = {
          source = Taxi.SOURCES.TRADE,
          hasAddon = false,
          lastSeen = now,
          updated = now,
        }
        for i = 1, #KNOWN_SAVE_FIELDS do
          local f = KNOWN_SAVE_FIELDS[i]
          entry[f] = snap[f]
        end
        entry.wallTime = heard
        entry.parseVersion = parseVer
        Registry.offers[key(entry.role, entry.name)] = entry
      end
    end
  end
  for i = 1, #reparse do
    local snap = reparse[i]
    if Taxi.ChatWatch and Taxi.ChatWatch.Parse then
      -- Keep original shout time so Ready (green/yellow) is unchanged by reparse.
      Taxi.ChatWatch.Parse(snap.raw, snap.name, snap.channel or "Trade - City", nil, {
        wallTime = snap.wallTime,
        silent = true,
      })
    end
  end
  Registry.EnforceLimit()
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
  -- Do NOT refresh wallTime on /who. Known-seller "ready" (green vs yellow)
  -- is last trade-ad heard time; who only confirms location/class.
  if isKnownChatSeller(entry) then
    persistKnownSeller(entry)
  end
  return changed
end

--- Standing spot we last knew for a chat seller.
--- Prefer `from` (explicit ad / prior /who). Do not use `zone` alone — trade
--- parse often stamps the listener's zone there, not the seller's.
--- Warlocks: summoning-to dest is where they stand.
local function knownSellerStandingZone(entry)
  if not entry then return nil end
  if type(entry.from) == "string" and entry.from ~= "" then
    return entry.from
  end
  if entry.role == Taxi.ROLES.WARLOCK and type(entry.dest) == "string" and entry.dest ~= "" then
    return entry.dest
  end
  return nil
end

--- Stale known seller who'd away from their ad/last spot → drop the listing.
local function dropStaleKnownSellerIfMoved(entry, zone)
  if not entry or not isKnownChatSeller(entry) then return false end
  if not Registry.IsKnownSellerStale(entry) then return false end
  local expected = knownSellerStandingZone(entry)
  if not expected then return false end
  local same = false
  if Taxi.Destinations and Taxi.Destinations.SameZone then
    same = Taxi.Destinations.SameZone(expected, zone)
  else
    same = expected:lower() == zone:lower()
  end
  if same then return false end
  Registry.Remove(entry.role, entry.name)
  return true
end

--- Apply a /who sighting to a known listing:
--- - Buyers: set From/location, or drop if already at their To zone.
--- - Summons/portals/clickers: set From/location from the who zone.
--- - Stale known sellers who'd elsewhere than their ad/last spot: drop (no longer selling).
--- sighting: { name, zone, level?, class? }
--- -> "arrived" | "updated" | "dropped" | nil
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
  local droppedAny = false
  local updatedEntry = nil
  for _, role in ipairs({ Taxi.ROLES.WARLOCK, Taxi.ROLES.MAGE, Taxi.ROLES.CLICKER }) do
    local entry = Registry.Get(role, name)
    if entry then
      if dropStaleKnownSellerIfMoved(entry, zone) then
        droppedAny = true
      elseif applyWhoFields(entry, zone, level, class) then
        changedAny = true
        updatedEntry = entry
      end
    end
  end
  if droppedAny then
    return "dropped"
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

--- Warlocks plus soft-ready summon-assist clickers (Summons tab / On the road).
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

local function driverHasAddon(entry)
  return entry and (entry.hasAddon or entry.source == Taxi.SOURCES.ADDON) and true or false
end

local function driverServiceReady(entry)
  if not entry or not driverHasAddon(entry) then return false end
  local party = tonumber(entry.party) or 0
  if party >= 5 then return false end
  if entry.role == Taxi.ROLES.CLICKER then
    if entry.summonAssist ~= nil then return entry.summonAssist and true or false end
    return entry.ready and true or false
  end
  if entry.role == Taxi.ROLES.MAGE then
    return (tonumber(entry.shards) or 0) >= 1
  end
  if entry.role == Taxi.ROLES.WARLOCK then
    if entry.ready ~= nil then return entry.ready and true or false end
    return party >= 3 and (tonumber(entry.shards) or 0) >= 1
  end
  return false
end

--- Warlocks/Mages Ready column rank (lower = higher). Matches UI colors:
--- 0 green ✓, 1 yellow ✓ (stale known), 2 yellow ?, 3 red x.
local function sellerReadyRank(entry)
  if not entry then return 3 end
  if driverHasAddon(entry) then
    return driverServiceReady(entry) and 0 or 3
  end
  if entry.prospect or entry.source == Taxi.SOURCES.PROSPECT then
    return 2
  end
  if isKnownChatSeller(entry) then
    return Registry.IsKnownSellerStale(entry) and 1 or 0
  end
  return 2
end

--- Clickers Available column rank: 0 green (solo), 1 unknown, 2 in party.
local function clickerAvailableRank(entry)
  if not entry then return 2 end
  local party = tonumber(entry.party)
  if party == nil then return 1 end
  if party < 2 then return 0 end
  return 2
end

local function driverSortRank(entry, roleFilter)
  if roleFilter == Taxi.ROLES.CLICKER then
    return clickerAvailableRank(entry)
  end
  -- Mixed list: clickers by Available; locks/mages by Ready.
  if not roleFilter and entry.role == Taxi.ROLES.CLICKER then
    return clickerAvailableRank(entry)
  end
  return sellerReadyRank(entry)
end

--- Drive Warlocks / Mages / Clickers (optional roleFilter).
--- Warlocks/Mages: green Ready → yellow stale → ? → blocked, then addon → price → lastSeen.
--- Clickers: green Available → ? → in-party, then addon → price → lastSeen.
function Registry.ListOnTheRoad(roleFilter)
  local out = {}
  local now = Taxi.Util.Now()
  for _, entry in pairs(Registry.offers) do
    if isFresh(entry, now)
        and (entry.role == Taxi.ROLES.WARLOCK
          or entry.role == Taxi.ROLES.MAGE
          or entry.role == Taxi.ROLES.CLICKER)
        and (not roleFilter or entry.role == roleFilter) then
      out[#out + 1] = entry
    end
  end
  table.sort(out, function(a, b)
    local ar = driverSortRank(a, roleFilter)
    local br = driverSortRank(b, roleFilter)
    if ar ~= br then return ar < br end
    local aa = driverHasAddon(a) and 0 or 1
    local ba = driverHasAddon(b) and 0 or 1
    if aa ~= ba then return aa < ba end
    local ap = a.price or math.huge
    local bp = b.price or math.huge
    if ap ~= bp then return ap < bp end
    local as = a.lastSeen or a.updated or 0
    local bs = b.lastSeen or b.updated or 0
    if as ~= bs then return as > bs end
    return (a.name or "") < (b.name or "")
  end)
  return out
end

local function buyerMatchesDriver(buyer, ctx)
  if not buyer or buyer.role ~= Taxi.ROLES.BUYER then return false end
  if buyer.self then return false end
  local zone = ctx and ctx.zone
  local dest = buyer.dest
  local from = buyer.from
  -- Summon: rider wants to arrive where we are (dest ≈ our zone), or is leaving from here.
  if ctx and ctx.canSummon and zone and zone ~= "" then
    if dest and Taxi.Destinations.SameZone(dest, zone) then return true end
    if from and Taxi.Destinations.SameZone(from, zone) then return true end
  end
  -- Portal: we can port them to their dest (capital portals).
  if ctx and ctx.canPortal and dest then
    local portals = ctx.portals
    if type(portals) == "table" then
      for _, p in ipairs(portals) do
        if Taxi.Destinations.SamePlace(p, dest) then return true end
      end
    else
      -- No portal list → any dest is a candidate when offering portals.
      return true
    end
  end
  return false
end

--- Drive queue: buyers matching our offered services / zone.
--- ctx: { zone, canSummon, canPortal, portals }
function Registry.ListMatchingBuyers(ctx)
  local out = {}
  local now = Taxi.Util.Now()
  local me = Taxi.Util.PlayerName()
  for _, entry in pairs(Registry.offers) do
    if isFresh(entry, now) and entry.role == Taxi.ROLES.BUYER then
      if me and entry.name and entry.name:lower() == me:lower() then
        -- skip self
      elseif buyerMatchesDriver(entry, ctx) then
        out[#out + 1] = entry
      end
    end
  end
  table.sort(out, function(a, b)
    local aa = (a.hasAddon or a.source == Taxi.SOURCES.ADDON) and 0 or 1
    local ba = (b.hasAddon or b.source == Taxi.SOURCES.ADDON) and 0 or 1
    if aa ~= ba then return aa < ba end
    local zone = ctx and ctx.zone
    local as = 2
    local bs = 2
    if zone and zone ~= "" then
      if a.dest and Taxi.Destinations.SamePlace(a.dest, zone) then as = 0
      elseif a.dest and Taxi.Destinations.SameZone(a.dest, zone) then as = 1 end
      if b.dest and Taxi.Destinations.SamePlace(b.dest, zone) then bs = 0
      elseif b.dest and Taxi.Destinations.SameZone(b.dest, zone) then bs = 1 end
    end
    if as ~= bs then return as < bs end
    return (a.name or "") < (b.name or "")
  end)
  return out
end

--- Addon clickers in/near zone who look available to help summon.
--- Sorted: same region (subzone) first, then same place name, then same zone.
function Registry.ListNearbyClickers(zone)
  local out = {}
  local now = Taxi.Util.Now()
  local me = Taxi.Util.PlayerName()
  local region = Taxi.Util.RegionText and Taxi.Util.RegionText() or zone
  for _, entry in pairs(Registry.offers) do
    if isFresh(entry, now)
        and entry.role == Taxi.ROLES.CLICKER
        and (entry.hasAddon or entry.source == Taxi.SOURCES.ADDON)
        and not entry.self then
      if me and entry.name and entry.name:lower() == me:lower() then
        -- skip
      else
        local loc = Taxi.Util.EntryLocation(entry) or entry.zone or entry.from
        local near = not zone or zone == "" or not loc
          or Taxi.Destinations.SameZone(loc, zone)
        -- Available: not busy in a full party, preferably advertising assist/ready.
        local party = tonumber(entry.party) or 0
        local available = party < 3
        if near and available then
          out[#out + 1] = entry
        end
      end
    end
  end
  local function proximityScore(entry)
    local loc = Taxi.Util.EntryLocation(entry) or entry.zone or entry.from
    if type(loc) ~= "string" or loc == "" then return 3 end
    if region and region ~= "" and Taxi.Destinations.SamePlace(loc, region) then
      return 0
    end
    if zone and zone ~= "" and Taxi.Destinations.SamePlace(loc, zone) then
      return 1
    end
    return 2
  end
  table.sort(out, function(a, b)
    local sa, sb = proximityScore(a), proximityScore(b)
    if sa ~= sb then return sa < sb end
    return (a.name or "") < (b.name or "")
  end)
  return out
end

--- Summon-market gold/hr for a place (toGph = buyers wanting summons/ports TO here).
function Registry.DemandToGph(placeName)
  if type(placeName) ~= "string" or placeName == "" then return 0 end
  local list = Registry.ListDemand()
  local best, bestScore = 0, 99
  for i = 1, #list do
    local row = list[i]
    if row and row.name then
      local score = 99
      if Taxi.Destinations.SamePlace(row.name, placeName) then
        score = 0
      elseif Taxi.Destinations.SameZone(row.name, placeName) then
        score = 1
      end
      if score < bestScore then
        bestScore = score
        best = tonumber(row.toGph) or 0
      end
    end
  end
  return best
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
  local parseVer = Taxi.PARSE_VERSION or 1
  for k, entry in pairs(Registry.offers) do
    if not isFresh(entry, now) then
      if entry.name and entry.role then
        unpersistKnownSeller(entry.role, entry.name)
      end
      Registry.offers[k] = nil
      changed = true
    elseif entry.source == Taxi.SOURCES.TRADE
        and not entry.self
        and (tonumber(entry.parseVersion) or 0) ~= parseVer then
      -- Live trade row from an older parser — drop; next shout re-adds correctly.
      if entry.name and entry.role then
        unpersistKnownSeller(entry.role, entry.name)
      end
      Registry.offers[k] = nil
      changed = true
    elseif isKnownChatSeller(entry) then
      -- One UI nudge when a known seller tips past the 5m yellow threshold.
      local stale = Registry.IsKnownSellerStale(entry)
      if stale and not entry._staleNotified then
        entry._staleNotified = true
        changed = true
      elseif not stale then
        entry._staleNotified = nil
      end
    end
  end
  if Registry.EnforceLimit() then
    changed = true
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
      if entry.name and entry.role then
        unpersistKnownSeller(entry.role, entry.name)
      end
      Registry.offers[k] = nil
    end
  end
  Registry.demand = {}
  Registry.demandEpoch = nil
  notify()
end
