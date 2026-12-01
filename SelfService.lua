local _, Taxi = ...

local Self = {}
Taxi.Self = Self

local SETTINGS_VERSION = 4

local function defaultPortalCities()
  local t = {}
  for _, name in ipairs(Taxi.CAPITAL_ORDER or {}) do
    t[name] = true
  end
  return t
end

local defaults = {
  offerSummon = true,
  summonPrice = 5000, -- 50s (legacy; Broker/invites prefer sellPrice)
  offerPortal = true,
  portalPrice = 5000, -- 50s (legacy; Broker/invites prefer sellPrice)
  -- WTS / invite fare for summons and portals (clickers advertise this, not clickerMinPrice).
  sellPrice = 5000, -- 50s
  offerClicker = true,
  clickerMinPrice = 1000, -- 10s (clicker cut / Find-clickers ask)
  -- Mage: which capital portals we advertise / can invite for.
  portalCities = nil, -- filled in Init with all capitals
  -- Drivers: stop advertising / inviting while inside a dungeon.
  pauseInDungeon = true,
  -- Rider: what you offer when requesting travel / whispering sellers.
  tipPrice = 3000, -- 30s
  -- UI: last Ride/Drive mode + Drive sub-view + whether TaxiFrame was open.
  uiMode = "Ride",
  driveSub = "queue",
  uiOpen = false,
  -- Flight masters visited + known taxi nodeIDs (string keys).
  flightMasterVisited = false,
  flightNodes = {},
}

function Self.Init()
  TaxiDB = TaxiDB or {}
  TaxiCharDB = TaxiCharDB or {}
  local migrating = (TaxiCharDB.settingsVersion or 0) < SETTINGS_VERSION
  for k, v in pairs(defaults) do
    if migrating or TaxiCharDB[k] == nil then
      if k == "portalCities" then
        TaxiCharDB[k] = defaultPortalCities()
      else
        TaxiCharDB[k] = v
      end
    end
  end
  TaxiCharDB.note = nil
  if type(TaxiCharDB.flightNodes) ~= "table" then
    TaxiCharDB.flightNodes = {}
  end
  if TaxiCharDB.flightMasterVisited == nil then
    TaxiCharDB.flightMasterVisited = false
  end
  if type(TaxiCharDB.portalCities) ~= "table" then
    TaxiCharDB.portalCities = defaultPortalCities()
  else
    -- Ensure new capitals appear; keep prior opt-outs.
    for _, name in ipairs(Taxi.CAPITAL_ORDER or {}) do
      if TaxiCharDB.portalCities[name] == nil then
        TaxiCharDB.portalCities[name] = true
      end
    end
  end
  if TaxiCharDB.pauseInDungeon == nil then
    TaxiCharDB.pauseInDungeon = true
  end
  -- Prefer an existing summon/portal fare when introducing sellPrice.
  if TaxiCharDB.sellPrice == nil then
    TaxiCharDB.sellPrice = tonumber(TaxiCharDB.summonPrice)
      or tonumber(TaxiCharDB.portalPrice)
      or defaults.sellPrice
  end
  TaxiCharDB.settingsVersion = SETTINGS_VERSION
end

function Self.DB()
  return TaxiCharDB
end

--- Fare advertised on Broker / buyer invites (summon or portal).
function Self.SellPrice()
  local db = Self.DB()
  return tonumber(db and db.sellPrice)
    or tonumber(db and db.summonPrice)
    or tonumber(db and db.portalPrice)
    or Taxi.ASSUMED_PRICE
    or 5000
end

function Self.CanSummon()
  return Taxi.Util.PlayerClass() == "WARLOCK"
end

function Self.CanPortal()
  return Taxi.Util.PlayerClass() == "MAGE"
end

--- True when pauseInDungeon is on and we are standing in a dungeon.
function Self.IsPausedInDungeon()
  local db = Self.DB()
  if not db or not db.pauseInDungeon then return false end
  local zone = Taxi.Util.ZoneText()
  if not zone or zone == "" then return false end
  return Taxi.Destinations.IsDungeon(zone) and true or false
end

--- Capitals the mage is willing to portal to (ordered).
function Self.EnabledPortals()
  local db = Self.DB()
  local cities = db and db.portalCities
  local out = {}
  for _, name in ipairs(Taxi.CAPITAL_ORDER or {}) do
    if type(cities) ~= "table" or cities[name] ~= false then
      out[#out + 1] = name
    end
  end
  return out
end

function Self.SetPortalCity(name, enabled)
  local db = Self.DB()
  if type(name) ~= "string" or name == "" then return end
  if type(db.portalCities) ~= "table" then
    db.portalCities = defaultPortalCities()
  end
  db.portalCities[name] = enabled and true or false
  Self.PublishLocal()
  if Taxi.Comms and Taxi.Comms.Notify then
    Taxi.Comms.Notify("settings")
  end
  if Taxi.UI and Taxi.UI.Refresh then
    Taxi.UI.Refresh()
  end
end

--- Drive-tab readiness for offering service (not buyer-specific).
--- -> ready:boolean, reasons:string[] (e.g. "missing mats", "missing clickers")
function Self.DriveReadyStatus()
  local reasons = {}
  local db = Self.DB()
  if Self.IsPausedInDungeon() then
    reasons[#reasons + 1] = "paused in dungeon"
    return false, reasons
  end

  local party = Taxi.Util.PartySameZoneCount() or 0

  if Self.CanSummon() and db.offerSummon then
    local shards = Taxi.Util.SoulShards() or 0
    if shards < 1 then reasons[#reasons + 1] = "missing mats" end
    if party < 3 then reasons[#reasons + 1] = "missing clickers" end
    if party >= 5 then reasons[#reasons + 1] = "party full" end
    return #reasons == 0, reasons
  end

  if Self.CanPortal() and db.offerPortal then
    local runes = Taxi.Util.PortalRunes() or 0
    if runes < 1 then reasons[#reasons + 1] = "missing mats" end
    if party >= 5 then reasons[#reasons + 1] = "party full" end
    if #(Self.EnabledPortals()) == 0 then reasons[#reasons + 1] = "no portals enabled" end
    return #reasons == 0, reasons
  end

  if db.offerClicker then
    if party >= 5 then reasons[#reasons + 1] = "party full" end
    local gaps = Taxi.Util.ClickerAssistGaps and Taxi.Util.ClickerAssistGaps() or {}
    for i = 1, #gaps do
      reasons[#reasons + 1] = gaps[i]
    end
    return #reasons == 0, reasons
  end

  reasons[#reasons + 1] = "not offering"
  return false, reasons
end

--- Whether we can invite this buyer right now (mats, party, zone, dungeon pause).
--- -> ready:boolean, service:"summon"|"port"|nil, reason:string|nil
function Self.CanInviteBuyer(buyer)
  if type(buyer) ~= "table" then return false, nil, "no buyer" end
  if Self.IsPausedInDungeon() then return false, nil, "in dungeon" end
  local db = Self.DB()
  local zone = Taxi.Util.ZoneText() or ""
  local party = Taxi.Util.PartySameZoneCount() or 0

  if Self.CanSummon() and db.offerSummon then
    local shards = Taxi.Util.SoulShards() or 0
    if shards < 1 then return false, "summon", "no mats" end
    if party < 3 then return false, "summon", "party not nearby" end
    if party >= 5 then return false, "summon", "party full" end
    local okZone = false
    if zone ~= "" then
      if buyer.dest and Taxi.Destinations.SameZone(buyer.dest, zone) then okZone = true end
      if not okZone and buyer.from and Taxi.Destinations.SameZone(buyer.from, zone) then
        okZone = true
      end
    end
    if not okZone then return false, "summon", "wrong zone" end
    return true, "summon", nil
  end

  if Self.CanPortal() and db.offerPortal then
    local runes = Taxi.Util.PortalRunes() or 0
    if runes < 1 then return false, "port", "no mats" end
    if party >= 5 then return false, "port", "party full" end
    local dest = buyer.dest
    if not dest or dest == "" then return false, "port", "wrong zone" end
    local okDest = false
    for _, p in ipairs(Self.EnabledPortals()) do
      if Taxi.Destinations.SamePlace(p, dest) then
        okDest = true
        break
      end
    end
    if not okDest then return false, "port", "wrong zone" end
    return true, "port", nil
  end

  return false, nil, "not offering"
end

function Self.Snapshot()
  local db = Self.DB()
  local class = Taxi.Util.PlayerClass()
  local roles = {}
  local paused = Self.IsPausedInDungeon()

  local sell = Self.SellPrice()

  if Self.CanSummon() and db.offerSummon and not paused then
    local party = Taxi.Util.PartySameZoneCount()
    local shards = Taxi.Util.SoulShards()
    roles[#roles + 1] = {
      role = Taxi.ROLES.WARLOCK,
      price = sell,
      party = party,
      shards = shards,
      -- Need 3 in zone + mats; full party (5) cannot take riders.
      ready = party >= 3 and party < 5 and shards >= 1,
    }
  end

  if Self.CanPortal() and db.offerPortal and not paused then
    local party = Taxi.Util.PartySameZoneCount()
    local runes = Taxi.Util.PortalRunes()
    local portals = Self.EnabledPortals()
    roles[#roles + 1] = {
      role = Taxi.ROLES.MAGE,
      price = sell,
      party = party,
      shards = runes, -- mats count on the wire (portal runes)
      -- Portals need a rune; full party (5) is not ready.
      ready = runes >= 1 and party < 5 and #portals > 0,
      portals = portals,
    }
  end

  -- Warlock offering summons is a summoner, not a clicker (even if clicker is checked).
  local summoning = Self.CanSummon() and db.offerSummon and not paused
  if db.offerClicker and not summoning and not paused then
    local party = Taxi.Util.PartySameZoneCount()
    local assist = Taxi.Util.ClickerSummonAssistReady and Taxi.Util.ClickerSummonAssistReady()
    -- Stay listed as soft summoner when full; ready only if they can take riders.
    roles[#roles + 1] = {
      role = Taxi.ROLES.CLICKER,
      price = tonumber(db.clickerMinPrice) or 0,
      party = party,
      shards = 0,
      ready = (assist and party < 5) and true or false,
      summonAssist = assist and true or false,
    }
  end

  return {
    name = Taxi.Util.PlayerName(),
    class = class,
    level = Taxi.Util.PlayerLevel and Taxi.Util.PlayerLevel() or nil,
    zone = Taxi.Util.ZoneText(),
    map = Taxi.Util.MapID("player") or 0,
    note = "",
    roles = roles,
  }
end

function Self.PublishLocal()
  local snap = Self.Snapshot()
  if not snap.name then return snap end
  local now = Taxi.Util.Now()
  -- Clear our own previous addon offers before republishing active ones.
  for _, role in pairs(Taxi.ROLES) do
    if role ~= Taxi.ROLES.BUYER then
      local existing = Taxi.Registry.Get(role, snap.name)
      if existing and existing.source == Taxi.SOURCES.ADDON and existing.self then
        local still = false
        for _, r in ipairs(snap.roles) do
          if r.role == role then still = true; break end
        end
        if not still then
          Taxi.Registry.Remove(role, snap.name)
        end
      end
    end
  end
  for _, r in ipairs(snap.roles) do
    -- Warlock/clicker: summoning-to defaults to where we stand. A trade spam with
    -- an explicit dest locks that until we leave the zone.
    local dest, destFromChat
    if r.role == Taxi.ROLES.WARLOCK or r.role == Taxi.ROLES.CLICKER then
      dest = snap.zone
      local prev = Taxi.Registry.Get(r.role, snap.name)
      if prev and prev.destFromChat and prev.dest and prev.dest ~= ""
          and prev.zone and snap.zone
          and Taxi.Destinations.SameZone(prev.zone, snap.zone) then
        dest = prev.dest
        destFromChat = true
      end
    end
    Taxi.Registry.Upsert({
      name = snap.name,
      role = r.role,
      source = Taxi.SOURCES.ADDON,
      hasAddon = true,
      self = true,
      price = r.price,
      -- Where we are (Location / From for other Taxi clients).
      from = snap.zone,
      dest = dest,
      -- false clears a prior chat lock when we leave the zone (pairs skips nil).
      destFromChat = destFromChat and true or false,
      zone = snap.zone,
      map = snap.map,
      note = "",
      party = r.party,
      shards = r.shards,
      ready = r.ready,
      summonAssist = r.summonAssist,
      portals = r.portals,
      class = snap.class,
      level = snap.level,
      lastSeen = now,
    })
  end
  return snap
end

function Self.Set(field, value)
  local db = Self.DB()
  db[field] = value
  Self.PublishLocal()
  if Taxi.Comms and Taxi.Comms.Notify then
    Taxi.Comms.Notify("settings")
  end
  if Taxi.UI and Taxi.UI.Refresh then
    Taxi.UI.Refresh()
  end
end
