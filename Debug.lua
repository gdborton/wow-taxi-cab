local _, Taxi = ...

--- Local-only overrides for UI debugging. Active only while the debug window is open.
--- While active, addon-channel broadcasting is muted (see Comms).
local Debug = {
  active = false,
  class = nil, -- classFile e.g. WARLOCK
  faction = nil, -- "Horde" | "Alliance"
  level = nil,
  hasMats = nil, -- bool
  hasParty = nil, -- bool → party count 3 vs 1; clicker assist when true
  partyFull = nil, -- bool → party count 5 (full)
  reagentEconomy = nil, -- bool override for Forever Legacy perk
  updateAvailable = nil, -- bool → force title "update available"
  fixtureSeq = 0,
  whoLog = {}, -- recent /who send/results/rate-limit rows (debug Who tab)
  whoLogSeq = 0,
  -- Rate-limit probe: gaps between successful who responses (GetTime seconds).
  whoSuccessAt = nil,
  whoSuccessMinGap = nil,
  whoSuccessLastGap = nil,
  whoSuccessGapCount = 0,
  commsLog = {}, -- raw addon-channel in/out (debug Comms tab)
  commsLogSeq = 0,
}
local WHO_LOG_MAX = 80
local COMMS_LOG_MAX = 100
-- Ignore sub-frame duplicate result logs when measuring gaps.
local WHO_SUCCESS_GAP_MIN = 0.05
Taxi.Debug = Debug

local function clearWhoSuccessStats()
  Debug.whoSuccessAt = nil
  Debug.whoSuccessMinGap = nil
  Debug.whoSuccessLastGap = nil
  Debug.whoSuccessGapCount = 0
end

local function noteWhoSuccess(at)
  at = tonumber(at) or 0
  local prev = Debug.whoSuccessAt
  local gap = nil
  if prev and at > prev then
    gap = at - prev
    if gap >= WHO_SUCCESS_GAP_MIN then
      Debug.whoSuccessLastGap = gap
      Debug.whoSuccessGapCount = (Debug.whoSuccessGapCount or 0) + 1
      if not Debug.whoSuccessMinGap or gap < Debug.whoSuccessMinGap then
        Debug.whoSuccessMinGap = gap
      end
    else
      gap = nil -- treat as duplicate of previous success
    end
  end
  Debug.whoSuccessAt = at
  return gap
end

function Debug.Active()
  return Debug.active == true
end

--- Seed overrides from the live character, then mark debug mode on.
function Debug.Enter()
  if Debug.active then return end
  Debug.active = true
  Debug.class = Taxi.Util.PlayerClassReal and Taxi.Util.PlayerClassReal() or Taxi.Util.PlayerClass()
  Debug.faction = Taxi.Util.PlayerFactionReal and Taxi.Util.PlayerFactionReal()
    or Taxi.Util.PlayerFaction and Taxi.Util.PlayerFaction()
    or nil
  Debug.level = Taxi.Util.PlayerLevelReal and Taxi.Util.PlayerLevelReal() or Taxi.Util.PlayerLevel()
  local class = Debug.class
  if class == "WARLOCK" then
    Debug.hasMats = (Taxi.Util.SoulShardsReal and Taxi.Util.SoulShardsReal() or 0) >= 1
  elseif class == "MAGE" then
    local runes = Taxi.Util.PortalRunesReal and Taxi.Util.PortalRunesReal() or 0
    local economy = Taxi.Util.HasReagentEconomyReal and Taxi.Util.HasReagentEconomyReal()
    Debug.hasMats = (runes >= 1) or (economy == true)
  else
    Debug.hasMats = false
  end
  Debug.hasParty = (Taxi.Util.PartySameZoneCountReal
    and Taxi.Util.PartySameZoneCountReal()
    or Taxi.Util.PartySameZoneCount() or 0) >= 3
  Debug.partyFull = false
  Debug.updateAvailable = false
  if Taxi.Util.CanDetectReagentEconomy and Taxi.Util.CanDetectReagentEconomy() then
    Debug.reagentEconomy = Taxi.Util.HasReagentEconomyReal and Taxi.Util.HasReagentEconomyReal() or false
  else
    Debug.reagentEconomy = nil
  end
  if Taxi.Comms and Taxi.Comms.MuteForDebug then
    Taxi.Comms.MuteForDebug()
  end
end

local function clearFixtures()
  if not Taxi.Registry or not Taxi.Registry.offers then return end
  local drop = {}
  for k, entry in pairs(Taxi.Registry.offers) do
    if entry and entry.debug then
      drop[#drop + 1] = k
    end
  end
  for _, k in ipairs(drop) do
    Taxi.Registry.offers[k] = nil
  end
  if #drop > 0 and Taxi.UI and Taxi.UI.MarkDirty then
    Taxi.UI.MarkDirty()
  end
end

--- Clear overrides and resume normal self + channel advertise.
function Debug.Exit()
  if not Debug.active then return end
  clearFixtures()
  Debug.active = false
  Debug.class = nil
  Debug.faction = nil
  Debug.level = nil
  Debug.hasMats = nil
  Debug.hasParty = nil
  Debug.partyFull = nil
  Debug.reagentEconomy = nil
  Debug.updateAvailable = nil
  Debug.whoLog = {}
  Debug.whoLogSeq = 0
  clearWhoSuccessStats()
  Debug.commsLog = {}
  Debug.commsLogSeq = 0
  if Taxi.Self and Taxi.Self.PublishLocal then
    Taxi.Self.PublishLocal()
  end
  if Taxi.Comms and Taxi.Comms.Notify then
    Taxi.Comms.Notify("settings")
  end
  if Taxi.UI and Taxi.UI.UpdateVersionLabel then
    Taxi.UI.UpdateVersionLabel()
  end
  if Taxi.UI and Taxi.UI.Refresh then
    Taxi.UI.Refresh()
  end
end

function Debug.Get()
  return {
    class = Debug.class,
    faction = Debug.faction,
    level = Debug.level,
    hasMats = Debug.hasMats,
    hasParty = Debug.hasParty,
    partyFull = Debug.partyFull,
    reagentEconomy = Debug.reagentEconomy,
    updateAvailable = Debug.updateAvailable,
  }
end

--- True when a results row means the server answered (not a silent timeout).
local function isWhoSuccess(rec)
  if not rec or rec.kind ~= "results" then return false end
  local note = type(rec.note) == "string" and rec.note or ""
  if note:find("no response", 1, true) then
    return false
  end
  return true
end

--- Log a /who event while the debug window is open.
--- rec: { kind="send"|"results"|"rateLimited"|"deferred", filter?, place?, wait?,
---        results?={{name,level,class,zone},...}, n?, note? }
function Debug.LogWho(rec)
  if not Debug.active or type(rec) ~= "table" then return end
  Debug.whoLogSeq = (Debug.whoLogSeq or 0) + 1
  local filter = rec.filter
  local cmd = rec.cmd
  if not cmd and type(filter) == "string" and filter ~= "" then
    cmd = "/who " .. filter
  end
  local at = Taxi.Util.Now and Taxi.Util.Now() or 0
  local successGap = nil
  if isWhoSuccess(rec) then
    successGap = noteWhoSuccess(at)
  end
  local row = {
    id = Debug.whoLogSeq,
    at = at,
    wall = Taxi.Util.WallClock and Taxi.Util.WallClock() or nil,
    kind = rec.kind or "send",
    place = rec.place,
    filter = filter,
    cmd = cmd,
    wait = tonumber(rec.wait),
    results = rec.results,
    n = tonumber(rec.n) or (rec.results and #rec.results) or nil,
    note = rec.note,
    successGap = successGap,
  }
  local log = Debug.whoLog
  log[#log + 1] = row
  while #log > WHO_LOG_MAX do
    table.remove(log, 1)
  end
  if Taxi.UI and Taxi.UI.RefreshDebugWho then
    Taxi.UI.RefreshDebugWho()
  end
  return row
end

function Debug.WhoLog()
  return Debug.whoLog
end

--- Min/last gap between successful who responses (for rate-limit probing).
function Debug.WhoSuccessStats()
  return {
    minGap = Debug.whoSuccessMinGap,
    lastGap = Debug.whoSuccessLastGap,
    gaps = Debug.whoSuccessGapCount or 0,
    lastAt = Debug.whoSuccessAt,
  }
end

function Debug.ClearWhoLog()
  Debug.whoLog = {}
  Debug.whoLogSeq = 0
  clearWhoSuccessStats()
  if Taxi.UI and Taxi.UI.RefreshDebugWho then
    Taxi.UI.RefreshDebugWho()
  end
end

--- Log a raw addon-channel payload while the debug window is open.
--- rec: { dir="in"|"out", body, sender?, dist?, muted?, kind?, note? }
function Debug.LogComms(rec)
  if not Debug.active or type(rec) ~= "table" then return end
  local body = rec.body
  if type(body) ~= "string" then return end
  Debug.commsLogSeq = (Debug.commsLogSeq or 0) + 1
  local dir = rec.dir == "out" and "out" or "in"
  local kind = rec.kind
  if not kind then
    -- Wire format: PROTO~KIND~...
    kind = body:match("^%d+~([^~]+)")
  end
  local row = {
    id = Debug.commsLogSeq,
    at = Taxi.Util.Now and Taxi.Util.Now() or 0,
    wall = Taxi.Util.WallClock and Taxi.Util.WallClock() or nil,
    dir = dir,
    body = body,
    sender = rec.sender,
    dist = rec.dist,
    muted = rec.muted and true or false,
    kind = kind,
    note = rec.note,
  }
  local log = Debug.commsLog
  log[#log + 1] = row
  while #log > COMMS_LOG_MAX do
    table.remove(log, 1)
  end
  if Taxi.UI and Taxi.UI.RefreshDebugComms then
    Taxi.UI.RefreshDebugComms()
  end
  return row
end

function Debug.CommsLog()
  return Debug.commsLog
end

function Debug.ClearCommsLog()
  Debug.commsLog = {}
  Debug.commsLogSeq = 0
  if Taxi.UI and Taxi.UI.RefreshDebugComms then
    Taxi.UI.RefreshDebugComms()
  end
end

local function refreshLocal()
  if Taxi.Self and Taxi.Self.PublishLocal then
    Taxi.Self.PublishLocal()
  end
  if Taxi.UI and Taxi.UI.Refresh then
    Taxi.UI.Refresh()
  end
  if Taxi.UI and Taxi.UI.RefreshDebug then
    Taxi.UI.RefreshDebug()
  end
end

function Debug.SetClass(classFile)
  if not Debug.active then return end
  Debug.class = Taxi.Util.ClassFile(classFile) or classFile
  refreshLocal()
end

function Debug.SetFaction(faction)
  if not Debug.active then return end
  if faction ~= "Horde" and faction ~= "Alliance" then return end
  Debug.faction = faction
  refreshLocal()
end

function Debug.SetLevel(level)
  if not Debug.active then return end
  level = tonumber(level)
  if not level then return end
  if level < 1 then level = 1 end
  if level > 60 then level = 60 end
  Debug.level = math.floor(level)
  refreshLocal()
end

function Debug.SetHasMats(on)
  if not Debug.active then return end
  Debug.hasMats = on and true or false
  refreshLocal()
end

function Debug.SetHasParty(on)
  if not Debug.active then return end
  Debug.hasParty = on and true or false
  if Debug.hasParty then
    Debug.partyFull = false
  end
  refreshLocal()
end

function Debug.SetPartyFull(on)
  if not Debug.active then return end
  Debug.partyFull = on and true or false
  if Debug.partyFull then
    Debug.hasParty = true
  end
  refreshLocal()
end

function Debug.SetReagentEconomy(on)
  if not Debug.active then return end
  Debug.reagentEconomy = on and true or false
  -- Economy implies portal mats for mage readiness.
  if Debug.reagentEconomy and (Debug.class == "MAGE" or (Taxi.Util.PlayerClass() == "MAGE")) then
    Debug.hasMats = true
  end
  refreshLocal()
end

function Debug.SetUpdateAvailable(on)
  if not Debug.active then return end
  Debug.updateAvailable = on and true or false
  if Taxi.UI and Taxi.UI.UpdateVersionLabel then
    Taxi.UI.UpdateVersionLabel()
  end
  refreshLocal()
end

function Debug.ClearFixtures()
  if not Debug.active then return end
  clearFixtures()
  refreshLocal()
end

local function nextName(prefix)
  Debug.fixtureSeq = (Debug.fixtureSeq or 0) + 1
  return string.format("%s %d", prefix, Debug.fixtureSeq)
end

local function hereZone()
  return Taxi.Util.ZoneText() or "Undercity"
end

local function upsertFixture(entry)
  entry.debug = true
  entry.source = entry.source or Taxi.SOURCES.ADDON
  entry.lastSeen = Taxi.Util.Now()
  entry.zone = entry.zone or hereZone()
  entry.from = entry.from or entry.zone
  Taxi.Registry.Upsert(entry)
  return entry
end

--- Spawn local-only fake players for Dest / Summons / Clickers UI testing.
--- kind: "solo" | "inMyParty" | "withLockMats" | "withLockNoMats"
function Debug.AddClickerScenario(kind)
  if not Debug.active then return end
  kind = kind or "solo"
  local zone = hereZone()

  if kind == "solo" then
    upsertFixture({
      name = nextName("DbgClick Solo"),
      role = Taxi.ROLES.CLICKER,
      class = "WARRIOR",
      hasAddon = true,
      price = tonumber(Taxi.Self and Taxi.Self.DB() and Taxi.Self.DB().clickerMinPrice) or 1000,
      party = 1,
      shards = 0,
      ready = false,
      summonAssist = false,
      zone = zone,
      from = zone,
      dest = zone,
      note = "debug: solo clicker",
    })
  elseif kind == "inMyParty" then
    local party = Taxi.Util.PartySameZoneCount() or 1
    upsertFixture({
      name = nextName("DbgClick Mine"),
      role = Taxi.ROLES.CLICKER,
      class = "WARRIOR",
      hasAddon = true,
      price = tonumber(Taxi.Self and Taxi.Self.DB() and Taxi.Self.DB().clickerMinPrice) or 1000,
      party = party,
      shards = 0,
      ready = false,
      summonAssist = false,
      inPartyWithMe = true,
      zone = zone,
      from = zone,
      dest = zone,
      note = "debug: clicker in my party",
    })
  elseif kind == "withLockMats" or kind == "withLockNoMats" then
    local mats = kind == "withLockMats"
    local clickName = nextName("DbgClick Soft")
    local lockName = nextName("DbgLock Soft")
    -- Soft-summon: Taxi clicker + warlock without Taxi, party of 3.
    upsertFixture({
      name = clickName,
      role = Taxi.ROLES.CLICKER,
      class = "WARRIOR",
      hasAddon = true,
      price = tonumber(Taxi.Self and Taxi.Self.DB() and Taxi.Self.DB().clickerMinPrice) or 1000,
      party = 3,
      shards = 0,
      ready = true,
      summonAssist = true,
      zone = zone,
      from = zone,
      dest = zone,
      note = mats and "debug: soft-summon (lock has mats)" or "debug: soft-summon (lock no mats)",
    })
    upsertFixture({
      name = lockName,
      role = Taxi.ROLES.WARLOCK,
      class = "WARLOCK",
      hasAddon = false,
      source = Taxi.SOURCES.TRADE,
      price = Taxi.ASSUMED_PRICE or 5000,
      assumedPrice = true,
      party = 3,
      shards = mats and 1 or 0,
      ready = mats and true or false,
      zone = zone,
      from = zone,
      dest = zone,
      note = mats and "debug: lock w/ shards (no Taxi)" or "debug: lock no shards (no Taxi)",
      raw = mats and "WTS summons" or "summoning soon",
    })
  end

  refreshLocal()
end
