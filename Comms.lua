local _, Taxi = ...

local Comms = {
  registered = false,
  channelId = nil,
  nextJoin = 0,
  peers = {},
  tokens = 10,
  tokenCap = 10,
  lastTokenAt = 0,
  queue = {},
  pendingTimers = {},
  seenGo = {},
  seenHashAt = {},
  seenDelAt = {},
  lastMatsAvail = nil,
  lastPartyReady = nil,
  lastClickerGrouped = nil,
  advertised = {}, -- role -> true if we last PUT this role
}
Taxi.Comms = Comms

local PROTO = "2"
local CATCHUP_CAP = 8
local HASH_SEEN_TTL = 30
local GO_SEEN_TTL = 15

local PRIO = {
  HELLO = 1,
  GO = 1,
  DEL = 2,
  PUT_SELF = 3,
  PUT_CATCHUP = 4,
  PUT_TRADE = 5,
}

local function now()
  return Taxi.Util.Now()
end

local function sanitize(s)
  if type(s) ~= "string" then return "" end
  return (s:gsub("[|~%c]", " ")):sub(1, 80)
end

local function encode(kind, fields)
  local parts = { PROTO, kind }
  for _, f in ipairs(fields or {}) do
    if type(f) == "number" then
      parts[#parts + 1] = string.format("%.0f", f)
    else
      parts[#parts + 1] = sanitize(tostring(f or ""))
    end
  end
  local body = table.concat(parts, "~")
  if #body <= (Taxi.MAX_MSG or 240) then return body end
end

local function decode(data)
  if type(data) ~= "string" or #data > (Taxi.MAX_MSG or 240) or data:find("[|%c]") then return end
  local fields = {}
  for part in (data .. "~"):gmatch("(.-)~") do
    fields[#fields + 1] = part
    if #fields > 24 then return end
  end
  if fields[1] ~= PROTO or not fields[2] then return end
  local kind = fields[2]
  table.remove(fields, 1)
  table.remove(fields, 1)
  return kind, fields
end

local function bxor32(a, b)
  local r, p = 0, 1
  a = a % 4294967296
  b = b % 4294967296
  for _ = 1, 32 do
    local abit, bbit = a % 2, b % 2
    if abit ~= bbit then r = r + p end
    a, b, p = (a - abit) / 2, (b - bbit) / 2, p * 2
  end
  return r
end

--- 32-bit FNV-1a, 8 hex chars (pure Lua — no bit library required).
function Comms.EntryHash(entry)
  if not entry then return "00000000" end
  local portals = ""
  if type(entry.portals) == "table" then
    local copy = {}
    for i, p in ipairs(entry.portals) do copy[i] = p end
    table.sort(copy)
    portals = table.concat(copy, ",")
  end
  local raw = table.concat({
    tostring(entry.name or ""),
    tostring(entry.role or ""),
    tostring(tonumber(entry.price) or 0),
    tostring(entry.from or ""),
    tostring(entry.dest or ""),
    tostring(entry.zone or ""),
    entry.ready and "1" or "0",
    tostring(tonumber(entry.party) or 0),
    tostring(tonumber(entry.shards) or 0),
    portals,
    tostring(entry.source or ""),
    entry.summonAssist and "1" or "0",
  }, "|")
  local hash = 2166136261
  for i = 1, #raw do
    hash = bxor32(hash, raw:byte(i))
    hash = (hash * 16777619) % 4294967296
  end
  return string.format("%08x", hash)
end

function Comms.EnsurePrefix()
  if Comms.registered then return true end
  local api = C_ChatInfo
  if not api or not api.RegisterAddonMessagePrefix then return false end
  Taxi.Util.SafeCall(api.RegisterAddonMessagePrefix, Taxi.PREFIX)
  Comms.registered = api.IsAddonMessagePrefixRegistered
      and Taxi.Util.SafeCall(api.IsAddonMessagePrefixRegistered, Taxi.PREFIX) == true
  return Comms.registered
end

function Comms.EnsureChannel()
  local t = now()
  if t < (Comms.nextJoin or 0) then
    return Comms.channelId
  end
  Comms.nextJoin = t + 15
  local id = Taxi.Util.SafeCall(GetChannelName, Taxi.CHANNEL)
  if type(id) == "number" and id > 0 then
    Comms.channelId = id
    return id
  end
  if type(JoinTemporaryChannel) == "function" then
    Taxi.Util.SafeCall(JoinTemporaryChannel, Taxi.CHANNEL)
  elseif type(JoinChannelByName) == "function" then
    Taxi.Util.SafeCall(JoinChannelByName, Taxi.CHANNEL)
  end
  id = Taxi.Util.SafeCall(GetChannelName, Taxi.CHANNEL)
  if type(id) == "number" and id > 0 then
    Comms.channelId = id
    return id
  end
  Comms.channelId = nil
end

local function regenTokens()
  local t = now()
  if Comms.lastTokenAt == 0 then Comms.lastTokenAt = t end
  local gained = math.floor(t - Comms.lastTokenAt)
  if gained > 0 then
    Comms.tokens = math.min(Comms.tokenCap, (Comms.tokens or 0) + gained)
    Comms.lastTokenAt = Comms.lastTokenAt + gained
  end
end

local function sendResultCode(api, ...)
  local a, b = Taxi.Util.SafeCall(api.SendAddonMessage, ...)
  -- Forever/modern: result may be last return; older: boolean first.
  local result = select(-1, a, b)
  if type(result) == "number" then return result end
  if a == true or a == 0 then return 0 end
  if a == false then return 3 end -- treat as throttle
  return 0
end

local THROTTLE = {
  AddonMessageThrottle = true,
  ChannelThrottle = true,
  [3] = true,
  [8] = true,
}

local function logComms(rec)
  if Taxi.Debug and Taxi.Debug.Active and Taxi.Debug.Active() and Taxi.Debug.LogComms then
    Taxi.Debug.LogComms(rec)
  end
end

local function sendChannel(body)
  if not body then return false, "empty" end
  if Taxi.Debug and Taxi.Debug.Active() then
    logComms({ dir = "out", body = body, muted = true, dist = "CHANNEL", note = "muted" })
    return false, "debug"
  end
  local api = C_ChatInfo
  if not api or not api.SendAddonMessage then return false, "noapi" end
  if api.InChatMessagingLockdown and Taxi.Util.SafeCall(api.InChatMessagingLockdown) == true then
    return false, "lockdown"
  end
  local id = Comms.EnsureChannel()
  if not id then return false, "nochannel" end
  regenTokens()
  if (Comms.tokens or 0) < 1 then return false, "tokens" end
  local result = sendResultCode(api, Taxi.PREFIX, body, "CHANNEL", id)
  local EnumSAM = Enum and Enum.SendAddonMessageResult
  local throttled = THROTTLE[result]
      or (EnumSAM and (result == EnumSAM.AddonMessageThrottle or result == EnumSAM.ChannelThrottle))
  if throttled then
    return false, "throttle"
  end
  Comms.tokens = (Comms.tokens or 1) - 1
  logComms({ dir = "out", body = body, dist = "CHANNEL" })
  return true
end

local function queueSort()
  table.sort(Comms.queue, function(a, b)
    if a.prio ~= b.prio then return a.prio < b.prio end
    return (a.notBefore or 0) < (b.notBefore or 0)
  end)
end

local function enqueue(item)
  -- Debug mode: never queue addon-channel traffic (still log raw body).
  if Taxi.Debug and Taxi.Debug.Active() then
    if item and item.body then
      logComms({
        dir = "out",
        body = item.body,
        muted = true,
        kind = item.kind,
        dist = "CHANNEL",
        note = "muted",
      })
    end
    return
  end
  if item.coalesceKey then
    for i = #Comms.queue, 1, -1 do
      if Comms.queue[i].coalesceKey == item.coalesceKey then
        table.remove(Comms.queue, i)
      end
    end
  end
  Comms.queue[#Comms.queue + 1] = item
  queueSort()
end

local function clearQueue()
  for i = #Comms.queue, 1, -1 do
    Comms.queue[i] = nil
  end
end

--- Drop pending channel traffic while the debug window is open.
function Comms.MuteForDebug()
  clearQueue()
  for key in pairs(Comms.pendingTimers) do
    Comms.pendingTimers[key] = nil
  end
end

function Comms.DrainQueue()
  if Taxi.Debug and Taxi.Debug.Active() then
    if #Comms.queue > 0 then clearQueue() end
    return
  end
  regenTokens()
  local t = now()
  local i = 1
  while i <= #Comms.queue do
    local item = Comms.queue[i]
    if (item.notBefore or 0) > t then
      i = i + 1
    elseif (Comms.tokens or 0) < 1 then
      break
    else
      local ok, why = sendChannel(item.body)
      if ok then
        table.remove(Comms.queue, i)
      elseif why == "throttle" or why == "tokens" or why == "lockdown" then
        item.notBefore = t + math.min(8, 0.5 * (2 ^ (item.retries or 0)))
        item.retries = (item.retries or 0) + 1
        queueSort()
        break
      else
        -- nochannel / empty: retry shortly
        item.notBefore = t + 2
        item.retries = (item.retries or 0) + 1
        i = i + 1
      end
    end
  end
end

local function portalsWire(portals)
  if type(portals) ~= "table" or #portals == 0 then return "" end
  local all = Taxi.Destinations.AllCapitals()
  if #portals == #all then return "*" end
  local parts = {}
  for _, name in ipairs(portals) do
    parts[#parts + 1] = name
  end
  return table.concat(parts, "/")
end

local function portalsParse(s)
  if not s or s == "" then return nil end
  if s == "*" then return Taxi.Destinations.AllCapitals() end
  local out = {}
  for piece in (s .. "/"):gmatch("([^/]*)/") do
    piece = piece:match("^%s*(.-)%s*$")
    if piece and piece ~= "" then
      local place = Taxi.Destinations.Resolve(piece)
      out[#out + 1] = (place and place.name) or piece
    end
  end
  return out
end

function Comms.EncodePut(entry)
  if not entry or not entry.name or not entry.role then return end
  local hash = entry.hash or Comms.EntryHash(entry)
  local summonAssist = entry.summonAssist
  if summonAssist == nil and entry.role == Taxi.ROLES.CLICKER then
    summonAssist = entry.ready and true or false
  end
  return encode("PUT", {
    entry.role,
    entry.name,
    tonumber(entry.price) or 0,
    entry.from or "",
    entry.dest or "",
    entry.zone or "",
    entry.class or "",
    entry.hasAddon and "1" or "0",
    hash,
    tonumber(entry.party) or 0,
    tonumber(entry.shards) or 0,
    entry.ready and 1 or 0,
    portalsWire(entry.portals),
    tonumber(entry.qty) or 1,
    Taxi.VERSION or "", -- field 15: peer semver for update hints
    -- field 16: clicker soft-summon (party of 3 + warlock without addon)
    summonAssist and "1" or "0",
  })
end

function Comms.EncodeDel(role, name)
  return encode("DEL", { role, name })
end

function Comms.EnqueuePut(entry, prio, delay)
  if not entry then return end
  entry.hash = Comms.EntryHash(entry)
  local body = Comms.EncodePut(entry)
  if not body then return end
  local t = now()
  enqueue({
    kind = "PUT",
    body = body,
    prio = prio or PRIO.PUT_SELF,
    coalesceKey = "PUT:" .. entry.role .. ":" .. (entry.name or ""):lower(),
    notBefore = t + (delay or 0),
    hash = entry.hash,
  })
  if (delay or 0) <= 0 then Comms.DrainQueue() end
end

function Comms.EnqueueDel(role, name, delay)
  if not role or not name then return end
  local body = Comms.EncodeDel(role, name)
  if not body then return end
  local t = now()
  enqueue({
    kind = "DEL",
    body = body,
    prio = PRIO.DEL,
    coalesceKey = "DEL:" .. role .. ":" .. name:lower(),
    notBefore = t + (delay or 0),
    delKey = role .. "|" .. name:lower(),
  })
  if (delay or 0) <= 0 then Comms.DrainQueue() end
end

local function scheduleRandom(key, minSec, maxSec, fn)
  local existing = Comms.pendingTimers[key]
  if existing then return end
  local delay = minSec + (math.random() * (maxSec - minSec))
  local fireAt = now() + delay
  Comms.pendingTimers[key] = { at = fireAt, fn = fn }
end

local function cancelTimer(key)
  Comms.pendingTimers[key] = nil
end

local function fireDueTimers()
  local t = now()
  local due = {}
  for key, timer in pairs(Comms.pendingTimers) do
    if timer.at <= t then
      due[#due + 1] = key
    end
  end
  for _, key in ipairs(due) do
    local timer = Comms.pendingTimers[key]
    Comms.pendingTimers[key] = nil
    if timer and timer.fn then
      Taxi.Util.SafeCall(timer.fn)
    end
  end
end

local function entryZoneToken(entry)
  return Taxi.Util.EntryLocation(entry) or entry.zone or entry.from or entry.dest
end

local function sameZoneAs(zone, entry)
  if not zone or zone == "" or not entry then return false end
  for _, token in ipairs({ entry.from, entry.dest, entry.zone }) do
    if token and token ~= "" and Taxi.Destinations.SameZone(zone, token) then
      return true
    end
  end
  return false
end

local function isGrouped()
  return Taxi.Util.SafeCall(IsInGroup) == true or Taxi.Util.SafeCall(IsInRaid) == true
end

local function matsAvailable()
  local class = Taxi.Util.PlayerClass()
  if class == "WARLOCK" then
    return (Taxi.Util.SoulShards() or 0) >= 1
  end
  if class == "MAGE" then
    return (Taxi.Util.PortalRunes() or 0) >= 1
  end
  return false
end

local function partyReadyFlag()
  local party = Taxi.Util.PartySameZoneCount() or 0
  return party >= 3
end

--- Known capable city server for a trade buyer?
function Comms.CityCanServe(entry)
  if not entry or entry.role ~= Taxi.ROLES.BUYER then return false end
  local dest = entry.dest
  if not dest or dest == "" then return false end
  -- Port: ready mage with portal
  for _, mage in ipairs(Taxi.Registry.List(Taxi.ROLES.MAGE)) do
    if mage.hasAddon or mage.source == Taxi.SOURCES.ADDON then
      if mage.ready and mage.portals then
        for _, p in ipairs(mage.portals) do
          if Taxi.Destinations.SamePlace(p, dest) then return true end
        end
      elseif mage.ready and not mage.portals then
        -- Unknown portal set: treat as all capitals if dest is capital
        local place = Taxi.Destinations.Resolve(dest)
        if place and Taxi.CAPITALS[place.name] then return true end
      end
    end
  end
  -- Summon: ready warlock at dest
  for _, lock in ipairs(Taxi.Registry.List(Taxi.ROLES.WARLOCK)) do
    if (lock.hasAddon or lock.source == Taxi.SOURCES.ADDON) and lock.ready then
      local loc = entryZoneToken(lock)
      if loc and Taxi.Destinations.SamePlace(loc, dest) then return true end
    end
  end
  -- Soft summon: ready clicker assisting a lock without Taxi
  for _, clicker in ipairs(Taxi.Registry.List(Taxi.ROLES.CLICKER)) do
    if (clicker.hasAddon or clicker.source == Taxi.SOURCES.ADDON)
        and (clicker.summonAssist or clicker.ready) then
      local loc = entryZoneToken(clicker)
      if loc and Taxi.Destinations.SamePlace(loc, dest) then return true end
    end
  end
  return false
end

function Comms.HasZoneWarlock(fromZone)
  if not fromZone or fromZone == "" then return false end
  for _, lock in ipairs(Taxi.Registry.List(Taxi.ROLES.WARLOCK)) do
    if lock.hasAddon or lock.source == Taxi.SOURCES.ADDON then
      local loc = entryZoneToken(lock)
      if loc and Taxi.Destinations.SameZone(fromZone, loc) then return true end
    end
  end
  for _, clicker in ipairs(Taxi.Registry.List(Taxi.ROLES.CLICKER)) do
    if (clicker.hasAddon or clicker.source == Taxi.SOURCES.ADDON)
        and (clicker.summonAssist or clicker.ready) then
      local loc = entryZoneToken(clicker)
      if loc and Taxi.Destinations.SameZone(fromZone, loc) then return true end
    end
  end
  return false
end

--- Whether to CHANNEL-relay a trade-sourced entry.
function Comms.ShouldRelayTrade(entry)
  if not entry then return false end
  if entry.source == Taxi.SOURCES.ADDON and not entry.self then
    return false
  end
  if entry.role == Taxi.ROLES.BUYER then
    local fromZone = entry.from or Taxi.Util.ZoneText()
    local zoneLock = Comms.HasZoneWarlock(fromZone)
    if Comms.CityCanServe(entry) and not zoneLock then
      return false
    end
    return true
  end
  -- Sellers: relay if not already a fresh addon listing for same person
  if entry.role == Taxi.ROLES.WARLOCK or entry.role == Taxi.ROLES.MAGE
      or entry.role == Taxi.ROLES.CLICKER then
    local existing = Taxi.Registry.Get(entry.role, entry.name)
    if existing and existing.source == Taxi.SOURCES.ADDON and not existing.self
        and (now() - (existing.lastSeen or 0)) < 60 then
      return false
    end
    return true
  end
  return false
end

local function clickerShouldAdvertise(r, grouped)
  if not r or r.role ~= Taxi.ROLES.CLICKER then return true end
  -- Solo clickers stay on the clicker market. Grouped clickers only stay
  -- visible when soft-ready as a summon assist (lock without Taxi in party).
  if not grouped then return true end
  return (r.summonAssist or r.ready) and true or false
end

local function putSelfRoles(delay)
  local snap = Taxi.Self.PublishLocal()
  if not snap or not snap.name then return end
  local grouped = isGrouped()
  for _, r in ipairs(snap.roles) do
    if r.role == Taxi.ROLES.CLICKER and not clickerShouldAdvertise(r, grouped) then
      if Comms.advertised[r.role] then
        Comms.EnqueueDel(r.role, snap.name, delay or 0)
        Comms.advertised[r.role] = nil
      end
    else
      local entry = Taxi.Registry.Get(r.role, snap.name)
      if entry then
        Comms.EnqueuePut(entry, PRIO.PUT_SELF, delay or 0)
        Comms.advertised[r.role] = true
      end
    end
  end
  -- DEL roles we stopped offering
  for role, _ in pairs(Comms.advertised) do
    local still = false
    for _, r in ipairs(snap.roles) do
      if r.role == role and clickerShouldAdvertise(r, grouped) then
        still = true
        break
      end
    end
    if not still then
      Comms.EnqueueDel(role, snap.name, delay or 0)
      Comms.advertised[role] = nil
    end
  end
end

local function catchupForWarlock(helloName, helloZone)
  local key = "go:" .. (helloName or ""):lower()
  if Comms.seenGo[key] and (now() - Comms.seenGo[key]) < GO_SEEN_TTL then
    return
  end
  -- Claim with GO
  local goBody = encode("GO", { helloName })
  enqueue({
    kind = "GO",
    body = goBody,
    prio = PRIO.GO,
    coalesceKey = "GO:" .. (helloName or ""):lower(),
    notBefore = now(),
  })
  Comms.DrainQueue()
  Comms.seenGo[key] = now()

  local matched = {}
  for _, entry in ipairs(Taxi.Registry.List()) do
    if sameZoneAs(helloZone, entry) then
      matched[#matched + 1] = entry
    end
  end
  table.sort(matched, function(a, b)
    return (a.lastSeen or 0) > (b.lastSeen or 0)
  end)
  local n = 0
  for _, entry in ipairs(matched) do
    if n >= CATCHUP_CAP then break end
    Comms.EnqueuePut(entry, PRIO.PUT_CATCHUP, 0)
    n = n + 1
  end
end

function Comms.Notify(reason, arg)
  Comms.EnsurePrefix()
  Comms.EnsureChannel()
  reason = reason or "event"

  if reason == "login" then
    local snap = Taxi.Self.PublishLocal()
    if snap and snap.name then
      local body = encode("HELLO", { snap.name, snap.class or "", snap.zone or "", Taxi.VERSION })
      enqueue({
        kind = "HELLO",
        body = body,
        prio = PRIO.HELLO,
        coalesceKey = "HELLO",
        notBefore = now(),
      })
      Comms.DrainQueue()
      Comms.lastMatsAvail = matsAvailable()
      Comms.lastPartyReady = partyReadyFlag()
      Comms.lastClickerGrouped = isGrouped()
      -- Advertise self after short delay (event-based, not periodic)
      scheduleRandom("self-login-put", 0.2, 0.8, function()
        putSelfRoles(0)
      end)
    end
    return
  end

  if reason == "manual" or reason == "settings" then
    putSelfRoles(0)
    return
  end

  if reason == "buyer" or reason == "dest" then
    local entry = arg
    if entry then
      scheduleRandom("buyer:" .. (entry.name or ""):lower(), 0.2, 1.5, function()
        local cur = Taxi.Registry.Get(Taxi.ROLES.BUYER, entry.name)
        if cur then Comms.EnqueuePut(cur, PRIO.PUT_SELF, 0) end
      end)
    end
    return
  end

  if reason == "trade" then
    local entry = arg
    if not entry or not Comms.ShouldRelayTrade(entry) then return end
    local hash = Comms.EntryHash(entry)
    local tkey = "trade:" .. hash
    scheduleRandom(tkey, 1, 3, function()
      if Comms.seenHashAt[hash] and (now() - Comms.seenHashAt[hash]) < HASH_SEEN_TTL then
        return
      end
      local cur = Taxi.Registry.Get(entry.role, entry.name)
      if cur then Comms.EnqueuePut(cur, PRIO.PUT_TRADE, 0) end
    end)
    return
  end

  if reason == "who" then
    local entry = arg
    if entry then
      Comms.EnqueuePut(entry, PRIO.PUT_SELF, 0)
    end
    return
  end

  if reason == "del" or reason == "arrived" or reason == "pickup" then
    local role = type(arg) == "table" and arg.role or Taxi.ROLES.BUYER
    local name = type(arg) == "table" and arg.name or arg
    if name then
      local dkey = "del:" .. role .. ":" .. tostring(name):lower()
      scheduleRandom(dkey, 1, 3, function()
        local delKey = role .. "|" .. tostring(name):lower()
        if Comms.seenDelAt[delKey] and (now() - Comms.seenDelAt[delKey]) < HASH_SEEN_TTL then
          return
        end
        Comms.EnqueueDel(role, name, 0)
      end)
    end
    return
  end

  if reason == "roster" then
    Taxi.Self.PublishLocal()
    local grouped = isGrouped()
    local was = Comms.lastClickerGrouped
    local assistNow = Taxi.Util.ClickerSummonAssistReady and Taxi.Util.ClickerSummonAssistReady()
    local assistWas = Comms.lastClickerAssist
    Comms.lastClickerGrouped = grouped
    Comms.lastClickerAssist = assistNow
    local me = Taxi.Util.PlayerName()
    local db = Taxi.Self.DB()
    if db and db.offerClicker and me then
      -- Grouped without summon-assist → leave the clicker market.
      -- Summon-assist ready (or ungrouped) → stay/advertise via putSelfRoles.
      if grouped and not assistNow and (not was or assistWas) then
        Comms.EnqueueDel(Taxi.ROLES.CLICKER, me, 0)
        Comms.advertised[Taxi.ROLES.CLICKER] = nil
      elseif (not grouped and was) or (assistNow and not assistWas) then
        local entry = Taxi.Registry.Get(Taxi.ROLES.CLICKER, me)
        if entry then
          Comms.EnqueuePut(entry, PRIO.PUT_SELF, 0)
          Comms.advertised[Taxi.ROLES.CLICKER] = true
        end
      end
    end
    -- Party pickup: buyer in our group
    if me then
      local function checkUnit(unit)
        local n = Taxi.Util.SafeCall(UnitName, unit)
        if type(n) == "string" then
          local full = Taxi.Util.NormalizeName(n)
          if full and full:lower() ~= me:lower() then
            local buyer = Taxi.Registry.Get(Taxi.ROLES.BUYER, full)
            if buyer then
              Taxi.Registry.Remove(Taxi.ROLES.BUYER, full)
              Comms.Notify("pickup", { role = Taxi.ROLES.BUYER, name = full })
            end
          end
        end
      end
      if Taxi.Util.SafeCall(IsInRaid) then
        local n = Taxi.Util.SafeCall(GetNumGroupMembers) or 0
        for i = 1, n do checkUnit("raid" .. i) end
      elseif Taxi.Util.SafeCall(IsInGroup) then
        for i = 1, 4 do checkUnit("party" .. i) end
      end
      -- We are buyer and joined a seller party
      local selfBuyer = Taxi.Registry.Get(Taxi.ROLES.BUYER, me)
      if selfBuyer and grouped then
        local hasSeller = false
        local function checkSeller(unit)
          local n = Taxi.Util.SafeCall(UnitName, unit)
          local full = Taxi.Util.NormalizeName(type(n) == "string" and n or "")
          if not full then return end
          if Taxi.Registry.Get(Taxi.ROLES.WARLOCK, full)
              or Taxi.Registry.Get(Taxi.ROLES.MAGE, full)
              or Taxi.Registry.Get(Taxi.ROLES.CLICKER, full) then
            hasSeller = true
          end
        end
        if Taxi.Util.SafeCall(IsInRaid) then
          local n = Taxi.Util.SafeCall(GetNumGroupMembers) or 0
          for i = 1, n do checkSeller("raid" .. i) end
        else
          for i = 1, 4 do checkSeller("party" .. i) end
        end
        if hasSeller then
          Taxi.Registry.Remove(Taxi.ROLES.BUYER, me)
          Comms.Notify("pickup", { role = Taxi.ROLES.BUYER, name = me })
        end
      end
    end
    -- Seller party threshold / clicker summon-assist flips
    local readyNow = partyReadyFlag()
    if (Comms.lastPartyReady ~= nil and readyNow ~= Comms.lastPartyReady)
        or (assistWas ~= nil and assistNow ~= assistWas) then
      putSelfRoles(0.3)
    end
    Comms.lastPartyReady = readyNow
    return
  end

  if reason == "bags" then
    Taxi.Self.PublishLocal()
    local avail = matsAvailable()
    if Comms.lastMatsAvail ~= nil and avail ~= Comms.lastMatsAvail then
      putSelfRoles(0.3)
    end
    Comms.lastMatsAvail = avail
    return
  end

  if reason == "zone" then
    Comms.EnsureChannel()
    Taxi.Self.PublishLocal()
    local me = Taxi.Util.PlayerName()
    local grouped = isGrouped()
    putSelfRoles(0.3)
    -- Clicker zone while solo already handled in putSelfRoles
    if me and not grouped then
      local clicker = Taxi.Registry.Get(Taxi.ROLES.CLICKER, me)
      if clicker and Taxi.Self.DB().offerClicker then
        Comms.EnqueuePut(clicker, PRIO.PUT_SELF, 0.3)
      end
    end
    return
  end
end

--- Compat for UI / slash: enqueue self advertise.
function Comms.Broadcast(_force)
  Comms.Notify("manual")
end

local function applyPut(sender, fields)
  local role = fields[1]
  local name = Taxi.Util.NormalizeName(fields[2]) or sender
  if role ~= Taxi.ROLES.WARLOCK and role ~= Taxi.ROLES.MAGE
      and role ~= Taxi.ROLES.CLICKER and role ~= Taxi.ROLES.BUYER then
    return
  end
  local price = tonumber(fields[3]) or 0
  local from = fields[4] ~= "" and fields[4] or nil
  local dest = fields[5] ~= "" and fields[5] or nil
  local zone = fields[6] or ""
  -- Older peers omit dest for summons; treat standing zone as summoning-to.
  if (not dest or dest == "")
      and (role == Taxi.ROLES.WARLOCK or role == Taxi.ROLES.CLICKER) then
    dest = (zone ~= "" and zone) or from
  end
  local class = fields[7] or ""
  local hasAddon = fields[8] == "1"
  local hash = fields[9] or ""
  local party = tonumber(fields[10]) or 0
  local shards = tonumber(fields[11]) or 0
  local ready = fields[12] == "1"
  local portals = portalsParse(fields[13])
  local qty = tonumber(fields[14]) or 1
  -- Optional trailing version (older peers omit this field).
  if Taxi.Util.NotePeerVersion then
    Taxi.Util.NotePeerVersion(fields[15])
  end
  -- Optional field 16: clicker summon-assist (falls back to ready for clickers).
  local summonAssist = fields[16] == "1"
  if role == Taxi.ROLES.CLICKER and fields[16] == nil then
    summonAssist = ready
  end

  if hash ~= "" then
    Comms.seenHashAt[hash] = now()
    -- Cancel pending trade relay with same hash
    for i = #Comms.queue, 1, -1 do
      if Comms.queue[i].hash == hash then
        table.remove(Comms.queue, i)
      end
    end
    for key, timer in pairs(Comms.pendingTimers) do
      if key:find("trade:" .. hash, 1, true) then
        Comms.pendingTimers[key] = nil
      end
    end
  end

  Taxi.Registry.Upsert({
    name = name,
    role = role,
    source = Taxi.SOURCES.ADDON,
    hasAddon = hasAddon or role ~= Taxi.ROLES.BUYER,
    price = price,
    from = from,
    dest = dest,
    zone = zone,
    class = class,
    party = party,
    shards = shards,
    ready = ready,
    summonAssist = role == Taxi.ROLES.CLICKER and summonAssist or nil,
    portals = portals,
    qty = role == Taxi.ROLES.BUYER and qty or nil,
    hash = hash,
    lastSeen = now(),
  })
  Comms.peers[sender:lower()] = now()
end

local function applyDel(fields)
  local role = fields[1]
  local name = Taxi.Util.NormalizeName(fields[2])
  if not role or not name then return end
  local delKey = role .. "|" .. name:lower()
  Comms.seenDelAt[delKey] = now()
  for key, _ in pairs(Comms.pendingTimers) do
    if key:find("del:" .. role .. ":" .. name:lower(), 1, true) then
      Comms.pendingTimers[key] = nil
    end
  end
  for i = #Comms.queue, 1, -1 do
    if Comms.queue[i].delKey == delKey then
      table.remove(Comms.queue, i)
    end
  end
  Taxi.Registry.Remove(role, name)
end

function Comms.Receive(prefix, data, distribution, sender)
  if prefix ~= Taxi.PREFIX then return end
  if distribution ~= "CHANNEL" and distribution ~= "GUILD"
      and distribution ~= "RAID" and distribution ~= "PARTY" then
    return
  end
  local name = Taxi.Util.NormalizeName(sender)
  if type(data) == "string" then
    logComms({
      dir = "in",
      body = data,
      sender = name or sender,
      dist = distribution,
    })
  end
  if not name then return end
  local me = Taxi.Util.PlayerName()
  if me and name:lower() == me:lower() then return end

  local kind, fields = decode(data)
  if not kind then return end

  if kind == "HELLO" then
    Comms.peers[name:lower()] = now()
    local class = (fields[2] or ""):upper()
    local zone = fields[3] or ""
    if Taxi.Util.NotePeerVersion then
      Taxi.Util.NotePeerVersion(fields[4])
    end
    if class == "WARLOCK" and zone ~= "" then
      local tkey = "catchup:" .. name:lower()
      scheduleRandom(tkey, 1, 5, function()
        local gkey = "go:" .. name:lower()
        if Comms.seenGo[gkey] and (now() - Comms.seenGo[gkey]) < GO_SEEN_TTL then
          return
        end
        catchupForWarlock(name, zone)
      end)
    end
    return
  end

  if kind == "GO" then
    local target = Taxi.Util.NormalizeName(fields[1])
    if target then
      Comms.seenGo["go:" .. target:lower()] = now()
      cancelTimer("catchup:" .. target:lower())
    end
    return
  end

  if kind == "PUT" then
    applyPut(name, fields)
    return
  end

  if kind == "DEL" then
    applyDel(fields)
    Comms.peers[name:lower()] = now()
    return
  end
end

function Comms.OnLogout()
  if Taxi.Debug and Taxi.Debug.Active() then return end
  local me = Taxi.Util.PlayerName()
  if not me then return end
  Comms.EnsurePrefix()
  local id = Comms.EnsureChannel()
  local api = C_ChatInfo
  if not api or not api.SendAddonMessage or not id then return end
  local function forceDel(role)
    local body = Comms.EncodeDel(role, me)
    if not body then return end
    -- Best-effort: ignore token bucket on logout.
    Taxi.Util.SafeCall(api.SendAddonMessage, Taxi.PREFIX, body, "CHANNEL", id)
  end
  for role, _ in pairs(Comms.advertised) do
    forceDel(role)
  end
  for _, role in ipairs({ Taxi.ROLES.WARLOCK, Taxi.ROLES.MAGE, Taxi.ROLES.CLICKER, Taxi.ROLES.BUYER }) do
    local entry = Taxi.Registry.Get(role, me)
    if entry and entry.self then
      forceDel(role)
    end
  end
end

function Comms.Tick()
  Comms.EnsurePrefix()
  regenTokens()
  fireDueTimers()
  if #Comms.queue > 0 then
    Comms.EnsureChannel()
    Comms.DrainQueue()
  end
  Taxi.Registry.Prune()
end
