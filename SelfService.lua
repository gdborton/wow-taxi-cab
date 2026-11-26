local _, Taxi = ...

local Self = {}
Taxi.Self = Self

local SETTINGS_VERSION = 2

local defaults = {
  offerSummon = true,
  summonPrice = 5000, -- 50s
  offerPortal = true,
  portalPrice = 5000, -- 50s
  offerClicker = true,
  clickerMinPrice = 1000, -- 10s
}

function Self.Init()
  TaxiDB = TaxiDB or {}
  TaxiCharDB = TaxiCharDB or {}
  local migrating = (TaxiCharDB.settingsVersion or 0) < SETTINGS_VERSION
  for k, v in pairs(defaults) do
    if migrating or TaxiCharDB[k] == nil then
      TaxiCharDB[k] = v
    end
  end
  TaxiCharDB.note = nil
  TaxiCharDB.settingsVersion = SETTINGS_VERSION
end

function Self.DB()
  return TaxiCharDB
end

function Self.CanSummon()
  return Taxi.Util.PlayerClass() == "WARLOCK"
end

function Self.CanPortal()
  return Taxi.Util.PlayerClass() == "MAGE"
end

function Self.Snapshot()
  local db = Self.DB()
  local class = Taxi.Util.PlayerClass()
  local roles = {}

  if Self.CanSummon() and db.offerSummon then
    local party = Taxi.Util.PartySameZoneCount()
    local shards = Taxi.Util.SoulShards()
    roles[#roles + 1] = {
      role = Taxi.ROLES.WARLOCK,
      price = tonumber(db.summonPrice) or 0,
      party = party,
      shards = shards,
      ready = party >= 3 and shards >= 1,
    }
  end

  if Self.CanPortal() and db.offerPortal then
    local party = Taxi.Util.PartySameZoneCount()
    local runes = Taxi.Util.PortalRunes()
    roles[#roles + 1] = {
      role = Taxi.ROLES.MAGE,
      price = tonumber(db.portalPrice) or 0,
      party = party,
      shards = runes, -- mats count on the wire (portal runes)
      ready = party >= 3 and runes >= 1,
      portals = Taxi.Destinations.AllCapitals(),
    }
  end

  if db.offerClicker then
    local party = Taxi.Util.PartySameZoneCount()
    local assist = Taxi.Util.ClickerSummonAssistReady and Taxi.Util.ClickerSummonAssistReady()
    roles[#roles + 1] = {
      role = Taxi.ROLES.CLICKER,
      price = tonumber(db.clickerMinPrice) or 0,
      party = party,
      shards = 0,
      -- Soft-ready summoner: party of 3 + warlock without Taxi in zone.
      ready = assist and true or false,
      summonAssist = assist and true or false,
    }
  end

  return {
    name = Taxi.Util.PlayerName(),
    class = class,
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
    Taxi.Registry.Upsert({
      name = snap.name,
      role = r.role,
      source = Taxi.SOURCES.ADDON,
      hasAddon = true,
      self = true,
      price = r.price,
      -- Where we are (Location / From for other Taxi clients).
      from = snap.zone,
      zone = snap.zone,
      map = snap.map,
      note = "",
      party = r.party,
      shards = r.shards,
      ready = r.ready,
      summonAssist = r.summonAssist,
      portals = r.portals,
      class = snap.class,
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
