local _, Taxi = ...

local UI = {}
Taxi.UI = UI

local FRAME_W, FRAME_H = 620, 400
local ROW_H = 22
local PAD = 12
local SUGGEST_LIMIT = 8
-- Shared column geometry for headers + rows (x from list content left).
-- Status icon sits left of Name with no header label.
local COLS = {
  status   = { x = 4,   w = 18 },
  name     = { x = 26,  w = 140 },
  price    = { x = 170, w = 100 },
  toGph    = { x = 282, w = 120 },
  location = { x = 282, w = 260 },
  from     = { x = 282, w = 120 },
  to       = { x = 410, w = 140 },
}

local MEDIA = ("Interface\\AddOns\\%s\\Media\\"):format(Taxi.ADDON or "TaxiCab")
local STATUS_TEX = {
  ready = MEDIA .. "check",
  assist = MEDIA .. "check", -- addon clicker + lock without addon (yellow ✓)
  known = MEDIA .. "question", -- chat seller, no addon (green ?)
  unknown = MEDIA .. "question", -- who prospect / unknown (amber ?)
  blocked = MEDIA .. "cross",
}

local COL = {
  bg       = { 0.06, 0.07, 0.09, 0.96 },
  panel    = { 0.10, 0.11, 0.14, 1 },
  border   = { 0.35, 0.37, 0.42, 1 },
  accent   = { 1.00, 0.68, 0.26, 1 },
  title    = { 1.00, 0.92, 0.55, 1 },
  body     = { 0.78, 0.84, 0.88, 1 },
  dim      = { 0.50, 0.53, 0.58, 1 },
  header   = { 0.62, 0.66, 0.72, 1 },
  rowA     = { 1, 1, 1, 0.03 },
  rowB     = { 1, 1, 1, 0.055 },
  rowHover = { 1.00, 0.68, 0.26, 0.14 },
  tabOnBg  = { 0.18, 0.14, 0.08, 1 },
  tabOffBg = { 0.12, 0.13, 0.16, 1 },
  tabOn    = { 1.00, 0.78, 0.35, 1 },
  tabOff   = { 0.62, 0.65, 0.70, 1 },
  ready    = { 0.40, 0.88, 0.50, 1 },
  wait     = { 1.00, 0.78, 0.30, 1 },
  blocked  = { 0.92, 0.38, 0.38, 1 },
  trade    = { 0.82, 0.82, 0.84, 1 },
  empty    = { 0.55, 0.58, 0.62, 1 },
  suggest  = { 0.12, 0.13, 0.16, 0.98 },
}

local function solid(frame, r, g, b, a)
  local t = frame:CreateTexture(nil, "BACKGROUND")
  t:SetAllPoints()
  t:SetColorTexture(r, g, b, a)
  return t
end

local function border(frame, thickness)
  thickness = thickness or 1
  local function edge(pointA, pointB, w, h)
    local t = frame:CreateTexture(nil, "BORDER")
    t:SetColorTexture(COL.border[1], COL.border[2], COL.border[3], 1)
    t:SetPoint(pointA, frame, pointA, 0, 0)
    t:SetPoint(pointB, frame, pointB, 0, 0)
    if w then t:SetWidth(w) end
    if h then t:SetHeight(h) end
  end
  edge("TOPLEFT", "TOPRIGHT", nil, thickness)
  edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, thickness)
  edge("TOPLEFT", "BOTTOMLEFT", thickness, nil)
  edge("TOPRIGHT", "BOTTOMRIGHT", thickness, nil)

  local accent = frame:CreateTexture(nil, "ARTWORK")
  accent:SetColorTexture(COL.accent[1], COL.accent[2], COL.accent[3], 0.85)
  accent:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -32)
  accent:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -32)
  accent:SetHeight(1)
end

local function moneyEditToCopper(text)
  text = tostring(text or ""):lower():gsub("%s+", "")
  if text == "" then return 0 end
  local g, s = text:match("^(%d+)g(%d+)s$")
  if g then return tonumber(g) * 10000 + tonumber(s) * 100 end
  g = text:match("^(%d+)g$")
  if g then return tonumber(g) * 10000 end
  s = text:match("^(%d+)s$")
  if s then return tonumber(s) * 100 end
  local n = tonumber(text)
  if n then return math.floor(n * 10000) end
  return Taxi.Util.ParseMoney(text) or 0
end

local function copperToEdit(copper)
  copper = tonumber(copper) or 0
  local g = math.floor(copper / 10000)
  local s = math.floor((copper % 10000) / 100)
  if g > 0 and s > 0 then return string.format("%dg%ds", g, s) end
  if g > 0 then return string.format("%dg", g) end
  if s > 0 then return string.format("%ds", s) end
  return "0"
end

-- Settings price fields: number next to a silver coin (= silver).
local function copperToSilverEdit(copper)
  copper = tonumber(copper) or 0
  return tostring(math.floor(copper / 100 + 0.5))
end

local function silverEditToCopper(text)
  text = tostring(text or ""):lower():gsub("%s+", "")
  if text == "" then return 0 end
  if text:find("[gsc]") then
    return moneyEditToCopper(text)
  end
  local n = tonumber(text)
  if n then return math.floor(n * 100) end
  return moneyEditToCopper(text)
end

local function nameColor(entry)
  if entry.demand then
    return COL.body[1], COL.body[2], COL.body[3]
  end
  local r, g, b = Taxi.Util.ClassColor(entry.class or entry.role)
  if r then return r, g, b end
  return COL.trade[1], COL.trade[2], COL.trade[3]
end

local function noWrap(fs)
  if not fs then return end
  if fs.SetWordWrap then fs:SetWordWrap(false) end
  if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(false) end
  if fs.SetMaxLines then fs:SetMaxLines(1) end
end

local function locationLabel(entry)
  return Taxi.Util.EntryLocation(entry) or "-"
end

local function entryHasAddon(entry)
  return entry and (entry.hasAddon or entry.source == Taxi.SOURCES.ADDON) and true or false
end

local function entrySummonAssist(entry)
  if not entry or entry.role ~= Taxi.ROLES.CLICKER then return false end
  if not entryHasAddon(entry) then return false end
  if entry.summonAssist ~= nil then return entry.summonAssist and true or false end
  return entry.ready and true or false
end

--- Ready to summon/port: Taxi addon + mats + party of 3 in zone (self + 2).
--- Clickers use soft-ready (summonAssist) instead of mats.
local function entryServiceReady(entry)
  if not entryHasAddon(entry) then return false end
  if entry.role == Taxi.ROLES.CLICKER then
    return entrySummonAssist(entry)
  end
  if entry.ready ~= nil then return entry.ready and true or false end
  local party = tonumber(entry.party) or 0
  local mats = tonumber(entry.shards) or 0
  return party >= 3 and mats >= 1
end

--- Known from trade/chat (not a /who prospect) and not on Taxi.
local function entryKnownSeller(entry)
  if not entry or entryHasAddon(entry) then return false end
  if entry.prospect or entry.source == Taxi.SOURCES.PROSPECT then return false end
  return entry.role == Taxi.ROLES.WARLOCK
    or entry.role == Taxi.ROLES.MAGE
    or entry.role == Taxi.ROLES.CLICKER
end

--- Row status glyph: ready (green ✓), assist (yellow ✓), known (green ?),
--- unknown (amber ?), blocked (x).
local function entryStatus(entry, mode)
  if not entry or entry.demand or mode == "demand" then return nil end
  local has = entryHasAddon(entry)
  if mode == "buyers" then
    return has and "ready" or "unknown"
  end
  if mode == "clickers" then
    if not has then return "unknown" end
    return entrySummonAssist(entry) and "assist" or "ready"
  end
  -- Dest / Summons / Portals
  if has then
    if entry.role == Taxi.ROLES.CLICKER then
      return entrySummonAssist(entry) and "assist" or "blocked"
    end
    return entryServiceReady(entry) and "ready" or "blocked"
  end
  if entryKnownSeller(entry) then return "known" end
  return "unknown"
end

local function statusColor(kind)
  if kind == "ready" or kind == "known" then return COL.ready end
  if kind == "assist" then return COL.wait end
  if kind == "blocked" then return COL.blocked end
  return COL.wait
end

local function paintStatus(tex, kind)
  if not tex then return end
  if not kind then
    tex:Hide()
    return
  end
  tex:SetTexture(STATUS_TEX[kind] or STATUS_TEX.unknown)
  local c = statusColor(kind)
  tex:SetVertexColor(c[1], c[2], c[3])
  tex:Show()
end

local function matsLabel(entry)
  if entry.role == Taxi.ROLES.MAGE then return "Portal runes" end
  return "Soul shards"
end

--- Human label for where we heard them (tooltip discovery line).
local function discoveryLabel(entry)
  if entry.source == Taxi.SOURCES.ADDON then
    return "Taxi addon"
  end
  if entry.source == Taxi.SOURCES.PROSPECT or (entry.channel and tostring(entry.channel):lower() == "who") then
    return "Who list"
  end
  local ch = entry.channel
  if type(ch) ~= "string" or ch == "" then
    return "Chat"
  end
  local upper = ch:upper()
  local zone = entry.zone
  if zone == "" then zone = nil end

  if upper == "YELL" then
    return zone and ("Yell (" .. zone .. ")") or "Yell"
  end
  if upper == "SAY" then
    return zone and ("Say (" .. zone .. ")") or "Say"
  end
  if upper == "WHISPER" then return "Whisper" end
  if upper == "GUILD" then return "Guild" end
  if upper == "OFFICER" then return "Officer" end
  if upper:find("PARTY", 1, true) then return "Party" end
  if upper:find("RAID", 1, true) then return "Raid" end
  if upper:find("INSTANCE", 1, true) then return "Instance" end

  local lower = ch:lower()
  if lower:find("trade", 1, true) then
    return "Trade Chat"
  end
  if lower:find("region", 1, true) then
    return "Region Chat"
  end
  if lower:find("lookingforgroup", 1, true) or lower:find("looking for group", 1, true) or lower == "lfg" then
    return "Looking For Group"
  end
  if lower:find("general", 1, true) then
    local z = ch:match("%-%s*(.+)$") or zone
    if z and z ~= "" then
      z = z:match("^%s*(.-)%s*$")
      return "General (" .. z .. ")"
    end
    return "General"
  end
  if lower:find("localdefense", 1, true) or lower:find("local defense", 1, true) then
    local z = ch:match("%-%s*(.+)$") or zone
    if z and z ~= "" then
      z = z:match("^%s*(.-)%s*$")
      return "Local Defense (" .. z .. ")"
    end
    return "Local Defense"
  end

  -- "Something - Place" channels → "Something Chat" or keep readable name.
  local base = ch:match("^([^%-]+)") or ch
  base = base:match("^%s*(.-)%s*$") or base
  if not base:lower():find("chat", 1, true) then
    return base .. " Chat"
  end
  return base
end

local function showEntryTooltip(owner, entry)
  if not entry then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:AddLine(entry.name, COL.accent[1], COL.accent[2], COL.accent[3])
  if entry.demand then
    GameTooltip:AddDoubleLine(
      "From gold/hr",
      (entry.fromGph and entry.fromGph > 0) and Taxi.Util.FormatMoney(entry.fromGph, nil, true) or "-",
      1, 1, 1, COL.accent[1], COL.accent[2], COL.accent[3]
    )
    GameTooltip:AddDoubleLine(
      "To gold/hr",
      (entry.toGph and entry.toGph > 0) and Taxi.Util.FormatMoney(entry.toGph, nil, true) or "-",
      1, 1, 1, COL.accent[1], COL.accent[2], COL.accent[3]
    )
    if (entry.fromCount or 0) > 0 or (entry.toCount or 0) > 0 then
      GameTooltip:AddDoubleLine(
        "Buyers",
        string.format("%d leaving / %d arriving", entry.fromCount or 0, entry.toCount or 0),
        1, 1, 1, COL.body[1], COL.body[2], COL.body[3]
      )
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(
      "Extrapolated gold/hr from rolling 60 min samples",
      COL.dim[1], COL.dim[2], COL.dim[3]
    )
    GameTooltip:Show()
    return
  end
  if entry.tips then
    GameTooltip:AddDoubleLine("Price", "tips", 1, 1, 1, COL.dim[1], COL.dim[2], COL.dim[3])
  elseif entry.price then
    local assumed = entry.assumedPrice or entry.source == Taxi.SOURCES.PROSPECT
    local pr, pg, pb = COL.accent[1], COL.accent[2], COL.accent[3]
    if assumed then
      pr, pg, pb = COL.dim[1], COL.dim[2], COL.dim[3]
    end
    GameTooltip:AddDoubleLine("Price", Taxi.Util.FormatMoney(entry.price), 1, 1, 1, pr, pg, pb)
    if assumed then
      GameTooltip:AddLine("Assumed price", COL.dim[1], COL.dim[2], COL.dim[3])
    end
  end
  local loc = locationLabel(entry)
  if loc and loc ~= "-" then
    GameTooltip:AddDoubleLine("Location", loc, 1, 1, 1, COL.body[1], COL.body[2], COL.body[3])
  end
  if entry.from or entry.dest then
    local fromLabel = Taxi.Destinations.FormatLabel(entry.from) or entry.from or "-"
    local toLabel = Taxi.Destinations.FormatLabel(entry.dest) or entry.dest or "-"
    GameTooltip:AddDoubleLine("From", fromLabel, 1, 1, 1, COL.body[1], COL.body[2], COL.body[3])
    GameTooltip:AddDoubleLine("To", toLabel, 1, 1, 1, COL.body[1], COL.body[2], COL.body[3])
  end
  local portalsLabel = Taxi.Destinations.FormatPortals(entry.portals)
  if portalsLabel then
    GameTooltip:AddDoubleLine("Portals", portalsLabel, 1, 1, 1, COL.body[1], COL.body[2], COL.body[3])
  end
  local discovered = discoveryLabel(entry)
  GameTooltip:AddDoubleLine("Source", discovered, 1, 1, 1, COL.body[1], COL.body[2], COL.body[3])

  local has = entryHasAddon(entry)
  local serviceRole = entry.role == Taxi.ROLES.WARLOCK or entry.role == Taxi.ROLES.MAGE
  local assistClicker = entry.role == Taxi.ROLES.CLICKER and has and entrySummonAssist(entry)
  if serviceRole or assistClicker then
    if not has then
      local kind = entryKnownSeller(entry) and "known" or "unknown"
      local c = statusColor(kind)
      GameTooltip:AddDoubleLine(
        "Status",
        kind == "known" and "Known seller (no Taxi addon)" or "No Taxi addon",
        1, 1, 1, c[1], c[2], c[3]
      )
    elseif assistClicker then
      local c = statusColor("assist")
      GameTooltip:AddDoubleLine(
        "Status",
        "Summon assist (lock without Taxi)",
        1, 1, 1, c[1], c[2], c[3]
      )
      local party = tonumber(entry.party) or 0
      GameTooltip:AddDoubleLine(
        "Party in zone",
        string.format("%d / 3", party),
        1, 1, 1,
        party >= 3 and COL.ready[1] or COL.blocked[1],
        party >= 3 and COL.ready[2] or COL.blocked[2],
        party >= 3 and COL.ready[3] or COL.blocked[3]
      )
    else
      local ready = entryServiceReady(entry)
      local kind = ready and "ready" or "blocked"
      local c = statusColor(kind)
      GameTooltip:AddDoubleLine(
        "Status",
        ready and "Ready to summon/port" or "Not ready",
        1, 1, 1, c[1], c[2], c[3]
      )
      local party = tonumber(entry.party) or 0
      local mats = tonumber(entry.shards) or 0
      GameTooltip:AddDoubleLine(
        "Party in zone",
        string.format("%d / 3", party),
        1, 1, 1,
        party >= 3 and COL.ready[1] or COL.blocked[1],
        party >= 3 and COL.ready[2] or COL.blocked[2],
        party >= 3 and COL.ready[3] or COL.blocked[3]
      )
      GameTooltip:AddDoubleLine(
        matsLabel(entry),
        tostring(mats),
        1, 1, 1,
        mats >= 1 and COL.ready[1] or COL.blocked[1],
        mats >= 1 and COL.ready[2] or COL.blocked[2],
        mats >= 1 and COL.ready[3] or COL.blocked[3]
      )
    end
  else
    local kind = has and "ready" or "unknown"
    local c = statusColor(kind)
    GameTooltip:AddDoubleLine(
      "Addon",
      has and "Taxi installed" or "No Taxi addon",
      1, 1, 1, c[1], c[2], c[3]
    )
  end

  if entry.level then
    GameTooltip:AddDoubleLine("Level", tostring(entry.level), 1, 1, 1, COL.body[1], COL.body[2], COL.body[3])
  end
  if entry.raw and entry.raw ~= "" then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(discovered, 1, 1, 0)
    GameTooltip:AddLine(entry.raw, COL.body[1], COL.body[2], COL.body[3], true)
  end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(
    "Click whisper · Right-click /who · Shift-Right-click show parse",
    COL.dim[1], COL.dim[2], COL.dim[3]
  )
  GameTooltip:Show()
end

local TAB_ORDER = { "Dest", "Summons", "Portals", "Clickers", "Buyers", "Demand", "Settings" }
local TAB_ROLE = {
  Summons = function() return Taxi.ROLES.WARLOCK end,
  Portals = function() return Taxi.ROLES.MAGE end,
  Clickers = function() return Taxi.ROLES.CLICKER end,
  Buyers = function() return Taxi.ROLES.BUYER end,
}

local function HideSuggestions(f)
  if f.suggest then f.suggest:Hide() end
end

local function resolvePlaceFromText(text)
  text = tostring(text or ""):match("^%s*(.-)%s*$") or ""
  if text == "" then return nil end
  local exact = Taxi.Destinations.FindByName(text)
  if exact then return exact end
  local hits = Taxi.Destinations.Search(text, 1)
  return hits and hits[1] or nil
end

local function selfBuyerEntry()
  local name = Taxi.Util.PlayerName()
  if not name then return nil end
  local entry = Taxi.Registry.Get(Taxi.ROLES.BUYER, name)
  if entry and entry.self then return entry end
  return nil
end

--- Register ourselves as a buyer for this Dest (Buyers tab + demand + comms).
local function logDestRequest(place)
  if not place or not place.name then return end
  local name = Taxi.Util.PlayerName()
  if not name then return end
  local entry = Taxi.Registry.Upsert({
    name = name,
    role = Taxi.ROLES.BUYER,
    class = Taxi.Util.PlayerClass(),
    source = Taxi.SOURCES.ADDON,
    hasAddon = true,
    self = true,
    dest = place.name,
    from = Taxi.Util.ZoneText(),
    price = Taxi.ASSUMED_PRICE or 5000,
    assumedPrice = true,
    lastSeen = Taxi.Util.Now(),
    channel = "dest",
    raw = string.format("Looking for travel to %s", place.name),
  })
  if entry and Taxi.Comms and Taxi.Comms.Notify then
    Taxi.Comms.Notify("buyer", entry)
  end
end

local function cancelDestRequest()
  local entry = selfBuyerEntry()
  if not entry then return end
  local name = entry.name
  Taxi.Registry.Remove(Taxi.ROLES.BUYER, name)
  if Taxi.Comms and Taxi.Comms.Notify then
    Taxi.Comms.Notify("del", { role = Taxi.ROLES.BUYER, name = name })
  end
end

--- Drop our Dest request once we're in the same parent zone as the target
--- (Barrens clears a Crossroads request; city match not required).
local function maybeClearArrivedRequest()
  local entry = selfBuyerEntry()
  if not entry or not entry.dest then return false end
  local here = Taxi.Util.ZoneText()
  if not here or here == "" then return false end
  if not Taxi.Destinations.SameZone(entry.dest, here) then return false end
  cancelDestRequest()
  return true
end

local REQUEST_BAR_H = 26

local function updateDestCta(f)
  local bar = f and f.requestBar
  if not bar then return end
  if f.activeTab ~= "Dest" then
    bar:Hide()
    return
  end
  bar:Show()
  maybeClearArrivedRequest()
  local pending = selfBuyerEntry()
  local place = f.selectedPlace
  local btn = bar.btn
  if pending then
    local destLabel = Taxi.Destinations.FormatLabel(pending.dest) or pending.dest or "?"
    bar.tip:SetText(string.format("Requesting %s", destLabel))
    bar.tip:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
    btn:SetText("Cancel request")
    btn:Enable()
    btn._mode = "cancel"
  elseif place then
    bar.tip:SetText(string.format("Request travel to %s", place.name))
    bar.tip:SetTextColor(COL.body[1], COL.body[2], COL.body[3])
    btn:SetText("Request")
    btn:Enable()
    btn._mode = "request"
  else
    bar.tip:SetText("Search a location to request")
    bar.tip:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
    btn:SetText("Request")
    btn:Disable()
    btn._mode = "request"
  end
end

local function SelectDestination(f, place, fromHardware)
  if not place then return end
  -- SetText can re-enter OnTextChanged (sometimes with user=true); don't wipe selection.
  f._suppressSearchChange = true
  f.selectedPlace = place
  f.destIndex = 1
  if f.search then
    f.search:SetText(place.name or "")
    f.search:ClearFocus()
  end
  f._suppressSearchChange = false
  HideSuggestions(f)
  -- SendWho must run in this hardware event (Enter / mouse-down), not from Refresh.
  if fromHardware and Taxi.Prospects and Taxi.Prospects.StartForPlace then
    Taxi.Prospects.StartForPlace(place)
  end
  UI.Refresh()
end

--- Resume a paused multi-step /who from any Dest hardware event.
local function resumeAwaitingWho(f)
  if not f or f.activeTab ~= "Dest" or not f.selectedPlace then return end
  if not Taxi.Prospects or not Taxi.Prospects.IsAwaitingClick then return end
  if not Taxi.Prospects.IsAwaitingClick() then return end
  Taxi.Prospects.StartForPlace(f.selectedPlace)
  UI.Refresh()
end

local function UpdateSuggestions(f)
  if not f.suggest or f.activeTab ~= "Dest" then return end
  local query = f.search:GetText() or ""
  if f.selectedPlace and query == f.selectedPlace.name then
    HideSuggestions(f)
    return
  end

  if query:match("^%s*$") then
    HideSuggestions(f)
    return
  end

  local results = Taxi.Destinations.Search(query, SUGGEST_LIMIT)
  f.suggestResults = results
  if #results == 0 then
    HideSuggestions(f)
    return
  end

  if not f.destIndex or f.destIndex < 1 then
    f.destIndex = 1
  elseif f.destIndex > #results then
    f.destIndex = #results
  end

  f.suggest:Show()
  f.suggest:SetHeight(6 + #results * 20)
  for i = 1, SUGGEST_LIMIT do
    local row = f.suggest.rows[i]
    local place = results[i]
    if place then
      row:Show()
      row.place = place
      local kind = place.kind or ""
      row.fs:SetText(place.name)
      row.kind:SetText(kind)
      local hi = (f.destIndex == i)
      row.bg:SetColorTexture(1, 1, 1, hi and 0.12 or (i % 2 == 0 and 0.04 or 0.02))
    else
      row:Hide()
      row.place = nil
    end
  end
end

-- Forward-declared: EnsureFrame's OnUpdate closes over this before its body runs.
local updateRefreshBtn

local function EnsureFrame()
  if UI.frame then return UI.frame end

  local f = CreateFrame("Frame", "TaxiFrame", UIParent)
  f:SetSize(FRAME_W, FRAME_H)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
  f:SetToplevel(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:SetFrameStrata("DIALOG")
  f:Hide()
  solid(f, COL.bg[1], COL.bg[2], COL.bg[3], COL.bg[4])
  border(f, 1)
  tinsert(UISpecialFrames, "TaxiFrame")
  f.selectedPlace = nil
  f.destIndex = 0

  local titleBar = CreateFrame("Frame", nil, f)
  titleBar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  titleBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  titleBar:SetHeight(32)
  titleBar:EnableMouse(true)
  titleBar:RegisterForDrag("LeftButton")
  titleBar:SetScript("OnDragStart", function() f:StartMoving() end)
  titleBar:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
  solid(titleBar, 0.08, 0.09, 0.11, 1)

  local title = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("LEFT", titleBar, "LEFT", PAD, 0)
  title:SetTextColor(COL.title[1], COL.title[2], COL.title[3])
  title:SetText(Taxi.TITLE or "Taxi Cab")
  f.title = title

  local version = titleBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  version:SetPoint("LEFT", title, "RIGHT", 8, 0)
  version:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
  f.versionLabel = version
  UI.UpdateVersionLabel(f)

  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetSize(20, 20)
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -6)
  if close.GetNormalTexture and close:GetNormalTexture() then
    close:GetNormalTexture():SetTexCoord(0.1875, 0.8125, 0.1875, 0.8125)
    if close:GetHighlightTexture() then close:GetHighlightTexture():SetTexCoord(0.1875, 0.8125, 0.1875, 0.8125) end
    if close:GetPushedTexture() then close:GetPushedTexture():SetTexCoord(0.1875, 0.8125, 0.1875, 0.8125) end
  end
  close:SetScript("OnClick", function() f:Hide() end)

  local tabBar = CreateFrame("Frame", nil, f)
  tabBar:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -40)
  tabBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -40)
  tabBar:SetHeight(24)
  f.tabs = {}
  f.activeTab = "Dest"

  local tabWidth = 78
  for i, label in ipairs(TAB_ORDER) do
    local btn = CreateFrame("Button", nil, tabBar)
    btn:SetSize(tabWidth, 24)
    btn:SetPoint("LEFT", tabBar, "LEFT", (i - 1) * (tabWidth + 3), 0)
    btn.bg = solid(btn, COL.tabOffBg[1], COL.tabOffBg[2], COL.tabOffBg[3], 1)
    btn.fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    btn.fs:SetPoint("CENTER")
    btn.fs:SetText(label)
    btn.underline = btn:CreateTexture(nil, "ARTWORK")
    btn.underline:SetColorTexture(COL.accent[1], COL.accent[2], COL.accent[3], 1)
    btn.underline:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 1, 0)
    btn.underline:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 0)
    btn.underline:SetHeight(2)
    btn.underline:Hide()
    btn.label = label
    btn:SetScript("OnClick", function()
      f.activeTab = label
      HideSuggestions(f)
      UI.Refresh()
    end)
    btn:SetScript("OnEnter", function(self)
      if f.activeTab ~= self.label then self.fs:SetTextColor(1, 1, 1) end
    end)
    btn:SetScript("OnLeave", function() UI.PaintTabs() end)
    f.tabs[label] = btn
  end

  -- Dest request strip (above search; always visible on Dest)
  local requestBar = CreateFrame("Frame", nil, f)
  requestBar:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -72)
  requestBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -72)
  requestBar:SetHeight(REQUEST_BAR_H)
  requestBar:Hide()
  requestBar.tip = requestBar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  requestBar.tip:SetPoint("LEFT", requestBar, "LEFT", 0, 0)
  requestBar.tip:SetPoint("RIGHT", requestBar, "RIGHT", -118, 0)
  requestBar.tip:SetJustifyH("LEFT")
  requestBar.tip:SetText("Search a location to request")
  requestBar.tip:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
  noWrap(requestBar.tip)
  local requestBtn = CreateFrame("Button", nil, requestBar, "UIPanelButtonTemplate")
  requestBtn:SetSize(110, 22)
  requestBtn:SetPoint("RIGHT", requestBar, "RIGHT", 0, 0)
  requestBtn:SetText("Request")
  requestBtn:Disable()
  requestBtn:SetScript("OnClick", function(self)
    if self._mode == "cancel" then
      cancelDestRequest()
    elseif f.selectedPlace then
      logDestRequest(f.selectedPlace)
    end
    UI.Refresh()
  end)
  requestBar.btn = requestBtn
  f.requestBar = requestBar

  -- Dest search strip
  local searchBar = CreateFrame("Frame", nil, f)
  searchBar:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -72 - REQUEST_BAR_H - 4)
  searchBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -72 - REQUEST_BAR_H - 4)
  searchBar:SetHeight(28)
  searchBar:Hide()
  f.searchBar = searchBar

  local searchLabel = searchBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  searchLabel:SetPoint("LEFT", searchBar, "LEFT", 0, 0)
  searchLabel:SetTextColor(COL.header[1], COL.header[2], COL.header[3])
  searchLabel:SetText("Where to")

  local search = CreateFrame("EditBox", "TaxiDestSearch", searchBar, "InputBoxTemplate")
  search:SetPoint("LEFT", searchLabel, "RIGHT", 10, 0)
  search:SetPoint("RIGHT", searchBar, "RIGHT", -138, 0)
  search:SetHeight(20)
  search:SetAutoFocus(false)
  search:SetMaxLetters(48)
  search:SetScript("OnTextChanged", function(self, user)
    if f._suppressSearchChange then return end
    -- Only skip when the client explicitly marks a programmatic change.
    if user == false then return end
    local text = self:GetText() or ""
    local cleared = false
    if f.selectedPlace and text ~= f.selectedPlace.name then
      f.selectedPlace = nil
      cleared = true
    end
    -- Highlight first suggestion while typing, but do not who-scan until Enter.
    f.destIndex = 1
    UpdateSuggestions(f)
    -- Rebuild list only when selection was cleared (empty Dest list).
    if cleared then
      UI.RefreshListOnly()
    end
  end)
  search:SetScript("OnEditFocusGained", function()
    UpdateSuggestions(f)
  end)
  search:SetScript("OnEditFocusLost", function()
    -- delay hide so suggestion click registers
    C_Timer.After(0.15, function()
      if f.search and not f.search:HasFocus() then
        HideSuggestions(f)
      end
    end)
  end)
  search:SetScript("OnEscapePressed", function(self)
    HideSuggestions(f)
    self:ClearFocus()
  end)
  local function moveSuggestion(delta)
    local results = f.suggestResults or {}
    if #results == 0 then return end
    local idx = (f.destIndex or 1) + delta
    -- Clamp (no wrap): from the top item, Up used to wrap to the bottom and felt inverted.
    if idx < 1 then idx = 1 end
    if idx > #results then idx = #results end
    f.destIndex = idx
    UpdateSuggestions(f)
  end
  local function onDestCommit(self)
    local results = f.suggestResults or {}
    local suggestionsOpen = f.suggest and f.suggest:IsShown()
    local idx = f.destIndex or 1
    if idx < 1 then idx = 1 end
    -- Accepting a highlighted suggestion always wins over resuming /who.
    local pick = suggestionsOpen and results[idx] or nil
    if not pick then
      pick = resolvePlaceFromText(self:GetText())
    end
    if pick and not (f.selectedPlace and pick.name == f.selectedPlace.name
        and (self:GetText() or "") == f.selectedPlace.name
        and not suggestionsOpen) then
      SelectDestination(f, pick, true)
      return
    end
    -- Resume multi-step who (city → zone) when still on the same place.
    if f.selectedPlace and (self:GetText() or "") == f.selectedPlace.name
        and Taxi.Prospects and Taxi.Prospects.IsAwaitingClick
        and Taxi.Prospects.IsAwaitingClick() then
      resumeAwaitingWho(f)
      return
    end
    -- Already committed to this place name — Enter rescans.
    if f.selectedPlace and self:GetText() == f.selectedPlace.name then
      if Taxi.Prospects and Taxi.Prospects.StartForPlace then
        Taxi.Prospects.StartForPlace(f.selectedPlace)
      end
      UI.Refresh()
      return
    end
    self:ClearFocus()
  end
  -- With OnKeyDown set, Forever requires SetPropagateKeyboardInput. Always false
  -- while typing here so letters never hit game binds (e.g. H → honor).
  search:SetScript("OnKeyDown", function(self, key)
    if self.SetPropagateKeyboardInput then
      self:SetPropagateKeyboardInput(false)
    end
    -- List is top→bottom (index 1 at top): Up = previous, Down = next.
    if key == "UP" then
      moveSuggestion(-1)
    elseif key == "DOWN" then
      moveSuggestion(1)
    elseif key == "ENTER" or key == "NUMPADENTER" then
      self._taxiEnterHandled = true
      onDestCommit(self)
    end
  end)
  search:SetScript("OnEnterPressed", function(self)
    if self._taxiEnterHandled then
      self._taxiEnterHandled = nil
      return
    end
    onDestCommit(self)
  end)
  search:SetScript("OnTabPressed", function()
    moveSuggestion(1)
  end)
  -- Arrows handled in OnKeyDown only (avoid double-move with OnArrowPressed).
  search:SetScript("OnArrowPressed", nil)
  f.search = search

  local refreshBtn = CreateFrame("Button", nil, searchBar, "UIPanelButtonTemplate")
  refreshBtn:SetSize(72, 20)
  refreshBtn:SetPoint("RIGHT", searchBar, "RIGHT", 0, 0)
  refreshBtn:SetText("Refresh")
  refreshBtn:Disable()
  refreshBtn:SetScript("OnMouseDown", function()
    -- Re-bind from the search box if selection was lost (common after SetText quirks).
    if not f.selectedPlace and f.search then
      f.selectedPlace = resolvePlaceFromText(f.search:GetText())
    end
    if not f.selectedPlace then return end
    if Taxi.Prospects and Taxi.Prospects.RateLimitRemaining
        and Taxi.Prospects.RateLimitRemaining(f.selectedPlace) > 0 then
      return
    end
    if Taxi.Prospects and Taxi.Prospects.StartForPlace then
      Taxi.Prospects.StartForPlace(f.selectedPlace)
      UI.Refresh()
    end
  end)
  f.refreshBtn = refreshBtn
  f._whoCountdownAccum = 0
  searchBar:SetScript("OnUpdate", function(_, dt)
    if f.activeTab ~= "Dest" or not f.selectedPlace then return end
    if not Taxi.Prospects or not Taxi.Prospects.RateLimitRemaining then return end
    if not f._whoCountdownActive
        and (Taxi.Prospects.RateLimitRemaining(f.selectedPlace) or 0) <= 0 then
      return
    end
    f._whoCountdownAccum = (f._whoCountdownAccum or 0) + dt
    if f._whoCountdownAccum < 0.05 then return end
    f._whoCountdownAccum = 0
    local rem = Taxi.Prospects.RateLimitRemaining(f.selectedPlace) or 0
    local wasActive = f._whoCountdownActive
    if rem > 0 then
      f._whoCountdownActive = true
      updateRefreshBtn(f)
      if f.empty and f.empty:IsShown() then
        f.empty:SetText(string.format("Wait %.1fs", rem))
      end
      f.footer:SetText(string.format("who throttle — %.1fs", rem))
      if f.tryAgain then f.tryAgain:Hide() end
    elseif wasActive then
      f._whoCountdownActive = false
      updateRefreshBtn(f)
      UI.RefreshListOnly()
    end
  end)

  local clear = CreateFrame("Button", nil, searchBar, "UIPanelButtonTemplate")
  clear:SetSize(60, 20)
  clear:SetPoint("RIGHT", refreshBtn, "LEFT", -4, 0)
  clear:SetText("Clear")
  clear:SetScript("OnClick", function()
    f.selectedPlace = nil
    f.destIndex = 0
    search:SetText("")
    HideSuggestions(f)
    UI.Refresh()
  end)

  -- Suggestion dropdown
  local suggest = CreateFrame("Frame", "TaxiDestSuggest", f)
  suggest:SetPoint("TOPLEFT", search, "BOTTOMLEFT", -4, -2)
  suggest:SetPoint("TOPRIGHT", search, "BOTTOMRIGHT", 4, -2)
  suggest:SetFrameStrata("TOOLTIP")
  suggest:SetFrameLevel(100)
  solid(suggest, COL.suggest[1], COL.suggest[2], COL.suggest[3], COL.suggest[4])
  local sBorder = suggest:CreateTexture(nil, "BORDER")
  sBorder:SetColorTexture(COL.accent[1], COL.accent[2], COL.accent[3], 0.5)
  sBorder:SetPoint("TOPLEFT")
  sBorder:SetPoint("TOPRIGHT")
  sBorder:SetHeight(1)
  suggest.rows = {}
  for i = 1, SUGGEST_LIMIT do
    local row = CreateFrame("Button", nil, suggest)
    row:SetHeight(20)
    row:SetPoint("TOPLEFT", suggest, "TOPLEFT", 2, -3 - (i - 1) * 20)
    row:SetPoint("TOPRIGHT", suggest, "TOPRIGHT", -2, -3 - (i - 1) * 20)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.fs:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.fs:SetTextColor(COL.body[1], COL.body[2], COL.body[3])
    row.kind = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.kind:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.kind:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
    -- MouseDown counts as hardware for SendWho; OnClick alone may not.
    row:SetScript("OnMouseDown", function(self)
      if self.place then SelectDestination(f, self.place, true) end
    end)
    row:SetScript("OnEnter", function(self)
      self.bg:SetColorTexture(1, 1, 1, 0.12)
    end)
    row:SetScript("OnLeave", function(self)
      local hi = f.destIndex == i
      self.bg:SetColorTexture(1, 1, 1, hi and 0.12 or (i % 2 == 0 and 0.04 or 0.02))
    end)
    suggest.rows[i] = row
  end
  suggest:Hide()
  f.suggest = suggest

  -- List panel
  local panel = CreateFrame("Frame", nil, f)
  panel:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -72)
  panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 28)
  solid(panel, COL.panel[1], COL.panel[2], COL.panel[3], COL.panel[4])
  panel:EnableMouse(true)
  -- Clicks count as hardware and can continue a paused multi-step /who.
  panel:SetScript("OnMouseDown", function()
    resumeAwaitingWho(f)
  end)
  f.panel = panel

  local headers = CreateFrame("Frame", nil, panel)
  -- Same left inset as scroll/rows so header x matches cell x.
  headers:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, -4)
  headers:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -26, -4)
  headers:SetHeight(18)
  local function col(text, spec)
    local fs = headers:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("LEFT", headers, "LEFT", spec.x, 0)
    fs:SetWidth(spec.w)
    fs:SetJustifyH("LEFT")
    fs:SetTextColor(COL.header[1], COL.header[2], COL.header[3])
    fs:SetText(text)
    noWrap(fs)
    return fs
  end
  f.headerName = col("Name", COLS.name)
  f.headerPrice = col("Price", COLS.price)
  f.headerToGph = col("To gold/hr", COLS.toGph)
  f.headerLocation = col("Location", COLS.location)
  f.headerFrom = col("From", COLS.from)
  f.headerTo = col("To", COLS.to)
  f.headerToGph:Hide()
  f.headerLocation:Hide()
  f.headerFrom:Hide()
  f.headerTo:Hide()
  f.headers = headers

  local headerLine = panel:CreateTexture(nil, "ARTWORK")
  headerLine:SetColorTexture(0.22, 0.24, 0.28, 1)
  headerLine:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -24)
  headerLine:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, -24)
  headerLine:SetHeight(1)
  f.headerLine = headerLine

  local scroll = CreateFrame("ScrollFrame", "TaxiScroll", panel, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, -28)
  scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -26, 4)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(FRAME_W - 56, 1)
  content.rows = {}
  scroll:SetScrollChild(content)
  f.scroll = scroll
  f.content = content

  local empty = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  empty:SetPoint("CENTER", panel, "CENTER", 0, 4)
  empty:SetTextColor(COL.empty[1], COL.empty[2], COL.empty[3])
  empty:SetText("no taxis")
  empty:Hide()
  f.empty = empty

  local tryAgain = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  tryAgain:SetSize(100, 22)
  tryAgain:SetPoint("TOP", empty, "BOTTOM", 0, -10)
  tryAgain:SetText("Try again")
  tryAgain:Hide()
  tryAgain:SetScript("OnMouseDown", function()
    if f.selectedPlace and Taxi.Prospects and Taxi.Prospects.StartForPlace then
      Taxi.Prospects.StartForPlace(f.selectedPlace)
      UI.Refresh()
    end
  end)
  f.tryAgain = tryAgain

  -- Settings panel
  local me = CreateFrame("Frame", nil, f)
  me:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 4, -72)
  me:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 28)
  me:Hide()
  f.me = me

  local y = -4
  local function addLabel(text)
    local fs = me:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", me, "TOPLEFT", 0, y)
    fs:SetTextColor(COL.title[1], COL.title[2], COL.title[3])
    fs:SetText(text)
    y = y - 22
  end
  local function addOfferRow(label, checkField, priceField)
    local cb = CreateFrame("CheckButton", nil, me, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", me, "TOPLEFT", -4, y)
    cb:SetSize(24, 24)
    cb.text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    cb.text:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    cb.text:SetTextColor(COL.body[1], COL.body[2], COL.body[3])
    cb.text:SetText(label)
    cb._field = checkField
    cb:SetScript("OnClick", function(self)
      Taxi.Self.Set(self._field, self:GetChecked() and true or false)
    end)

    local edit = CreateFrame("EditBox", nil, me, "InputBoxTemplate")
    edit:SetSize(48, 18)
    edit:SetPoint("LEFT", me, "TOPLEFT", 280, y - 12)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(8)
    edit:SetJustifyH("RIGHT")
    edit._field = priceField
    edit:SetScript("OnEnterPressed", function(self)
      Taxi.Self.Set(self._field, silverEditToCopper(self:GetText()))
      self:ClearFocus()
      UI.Refresh()
    end)
    edit:SetScript("OnEscapePressed", function(self)
      self:ClearFocus()
      UI.Refresh()
    end)
    edit:SetScript("OnEditFocusLost", function(self)
      Taxi.Self.Set(self._field, silverEditToCopper(self:GetText()))
    end)

    local coin = me:CreateTexture(nil, "ARTWORK")
    coin:SetSize(14, 14)
    coin:SetPoint("LEFT", edit, "RIGHT", 4, 0)
    coin:SetTexture("Interface\\MoneyFrame\\UI-SilverIcon")

    y = y - 28
    me["check_" .. checkField] = cb
    me["price_" .. priceField] = edit
  end

  addLabel("Offer your services")
  addOfferRow("Offer summons (warlock)", "offerSummon", "summonPrice")
  addOfferRow("Offer portals (mage)", "offerPortal", "portalPrice")
  addOfferRow("Register as clicker", "offerClicker", "clickerMinPrice")

  local meStatus = me:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  meStatus:SetPoint("TOPLEFT", me, "TOPLEFT", 4, y - 8)
  meStatus:SetJustifyH("LEFT")
  meStatus:SetWidth(540)
  meStatus:SetTextColor(COL.body[1], COL.body[2], COL.body[3])
  me.status = meStatus

  local footer = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, 8)
  footer:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
  f.footer = footer

  local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 8)
  hint:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
  hint:SetText("hover for message | click whisper | right-click /who")
  f.hint = hint

  UI.frame = f
  return f
end

function UI.PaintTabs()
  local f = UI.frame
  if not f then return end
  for label, btn in pairs(f.tabs) do
    local on = label == f.activeTab
    local count = 0
    -- Counts only — never build/sort full lists just for tab badges.
    if label == "Dest" and f.selectedPlace then
      count = Taxi.Registry.CountForDestination(f.selectedPlace)
    elseif label == "Demand" then
      count = Taxi.Registry.CountDemand()
    elseif TAB_ROLE[label] then
      count = Taxi.Registry.Count(TAB_ROLE[label]())
    end
    local text = label
    if count > 0 then
      text = string.format("%s (%d)", label, count)
    end
    btn.fs:SetText(text)
    if on then
      btn.bg:SetColorTexture(COL.tabOnBg[1], COL.tabOnBg[2], COL.tabOnBg[3], 1)
      btn.fs:SetTextColor(COL.tabOn[1], COL.tabOn[2], COL.tabOn[3])
      btn.underline:Show()
    else
      btn.bg:SetColorTexture(COL.tabOffBg[1], COL.tabOffBg[2], COL.tabOffBg[3], 1)
      btn.fs:SetTextColor(COL.tabOff[1], COL.tabOff[2], COL.tabOff[3])
      btn.underline:Hide()
    end
  end
end

--- Shift-Right-click: selectable dump (addons cannot write the OS clipboard).
local parseDumpFrame
local function showParseDumpDialog(entry)
  local dump = Taxi.Util.FormatParseDump(entry)
  if not dump or dump == "" then return end

  if not parseDumpFrame then
    local f = CreateFrame("Frame", "TaxiParseDump", UIParent)
    f:SetSize(420, 320)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetScript("OnHide", function(self)
      if self.edit then self.edit:ClearFocus() end
    end)
    solid(f, COL.bg[1], COL.bg[2], COL.bg[3], COL.bg[4])
    border(f, 1)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -10)
    title:SetTextColor(COL.title[1], COL.title[2], COL.title[3])
    title:SetText("Parse dump")
    f.title = title

    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    hint:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
    hint:SetText("Select text and Ctrl+C to copy")

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() f:Hide() end)

    local scroll = CreateFrame("ScrollFrame", "TaxiParseDumpScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -48)
    scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -32, 40)

    local edit = CreateFrame("EditBox", "TaxiParseDumpEdit", scroll)
    edit:SetMultiLine(true)
    edit:SetFontObject(GameFontHighlightSmall)
    edit:SetWidth(360)
    edit:SetAutoFocus(false)
    edit:EnableMouse(true)
    edit:SetTextInsets(4, 4, 4, 4)
    edit:SetScript("OnEscapePressed", function(self)
      self:ClearFocus()
      f:Hide()
    end)
    edit:SetScript("OnTextChanged", function(self, user)
      if user then
        -- Keep dump read-only for reporting; restore after accidental edits.
        if f.lockedText and self:GetText() ~= f.lockedText then
          local pos = self:GetCursorPosition()
          self:SetText(f.lockedText)
          self:SetCursorPosition(math.min(pos or 0, #f.lockedText))
        end
      end
      local h = self:GetHeight() or 0
      if h < 220 then h = 220 end
      scroll:UpdateScrollChildRect()
    end)
    scroll:SetScrollChild(edit)
    f.edit = edit
    f.scroll = scroll

    local done = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    done:SetSize(80, 22)
    done:SetPoint("BOTTOM", f, "BOTTOM", 0, 10)
    done:SetText("Close")
    done:SetScript("OnClick", function() f:Hide() end)

    tinsert(UISpecialFrames, "TaxiParseDump")
    parseDumpFrame = f
  end

  local f = parseDumpFrame
  local who = entry and entry.name or ""
  f.title:SetText(who ~= "" and ("Parse dump — " .. who) or "Parse dump")
  f.lockedText = dump
  f.edit:SetText(dump)
  f.edit:HighlightText()
  f.edit:SetFocus()
  f:Show()
  f:Raise()
end

local function ensureRow(parent, index)
  local row = parent.rows[index]
  if row then return row end
  row = CreateFrame("Button", nil, parent)
  row:SetSize(FRAME_W - 56, ROW_H)
  row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * ROW_H)
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()
  local shade = index % 2 == 0 and COL.rowB or COL.rowA
  row.bg:SetColorTexture(shade[1], shade[2], shade[3], shade[4])

  row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  row.name:SetPoint("LEFT", row, "LEFT", COLS.name.x, 0)
  row.name:SetWidth(COLS.name.w)
  row.name:SetJustifyH("LEFT")
  noWrap(row.name)

  row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  row.price:SetPoint("LEFT", row, "LEFT", COLS.price.x, 0)
  row.price:SetWidth(COLS.price.w)
  row.price:SetJustifyH("LEFT")
  row.price:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
  noWrap(row.price)

  row.toGph = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  row.toGph:SetPoint("LEFT", row, "LEFT", COLS.toGph.x, 0)
  row.toGph:SetWidth(COLS.toGph.w)
  row.toGph:SetJustifyH("LEFT")
  row.toGph:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
  row.toGph:Hide()
  noWrap(row.toGph)

  row.location = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.location:SetPoint("LEFT", row, "LEFT", COLS.location.x, 0)
  row.location:SetWidth(COLS.location.w)
  row.location:SetJustifyH("LEFT")
  row.location:SetTextColor(COL.body[1], COL.body[2], COL.body[3])
  row.location:Hide()
  noWrap(row.location)

  -- Status glyph left of name: check / ? / x (Media/*.tga), tinted at paint time.
  row.status = row:CreateTexture(nil, "ARTWORK")
  row.status:SetSize(14, 14)
  row.status:SetPoint("CENTER", row, "LEFT", COLS.status.x + COLS.status.w / 2, 0)
  row.status:Hide()

  row.fromCol = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.fromCol:SetPoint("LEFT", row, "LEFT", COLS.from.x, 0)
  row.fromCol:SetWidth(COLS.from.w)
  row.fromCol:SetJustifyH("LEFT")
  row.fromCol:SetTextColor(COL.body[1], COL.body[2], COL.body[3])
  row.fromCol:Hide()
  noWrap(row.fromCol)

  row.toCol = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.toCol:SetPoint("LEFT", row, "LEFT", COLS.to.x, 0)
  row.toCol:SetWidth(COLS.to.w)
  row.toCol:SetJustifyH("LEFT")
  row.toCol:SetTextColor(COL.body[1], COL.body[2], COL.body[3])
  row.toCol:Hide()
  noWrap(row.toCol)

  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  row:SetScript("OnEnter", function(self)
    self.bg:SetColorTexture(COL.rowHover[1], COL.rowHover[2], COL.rowHover[3], COL.rowHover[4])
    showEntryTooltip(self, self.entry)
  end)
  row:SetScript("OnLeave", function(self)
    local i = self.index or 1
    local shade = i % 2 == 0 and COL.rowB or COL.rowA
    self.bg:SetColorTexture(shade[1], shade[2], shade[3], shade[4])
    GameTooltip:Hide()
  end)
  -- MouseDown keeps SendWho inside a hardware event (OnClick alone can fail).
  row:SetScript("OnMouseDown", function(self, button)
    if button ~= "RightButton" then return end
    local entry = self.entry
    if not entry or not entry.name or entry.demand then return end
    local shift = IsShiftKeyDown and IsShiftKeyDown()
    if shift then
      showParseDumpDialog(entry)
      return
    end
    if entry.self then return end
    if Taxi.Prospects and Taxi.Prospects.WhoPlayer then
      Taxi.Prospects.WhoPlayer(entry.name)
    end
  end)
  row:SetScript("OnClick", function(self, button)
    if button and button ~= "LeftButton" then return end
    local entry = self.entry
    if not entry or not entry.name or entry.demand or entry.self then return end
    local me = Taxi.Util.PlayerName()
    if me and entry.name:lower() == me:lower() then return end
    ChatFrame_OpenChat("/w " .. entry.name .. " ")
  end)
  row.index = index
  parent.rows[index] = row
  return row
end

local function isAssumedPrice(entry)
  return entry.assumedPrice or entry.source == Taxi.SOURCES.PROSPECT
end

local function setPriceCell(fs, copper, assumed, tips, noCopper)
  if tips then
    fs:SetText("tips")
    fs:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
    return
  end
  if not copper or copper <= 0 then
    fs:SetText("-")
    fs:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
    return
  end
  fs:SetText(Taxi.Util.FormatMoney(copper, nil, noCopper))
  if assumed then
    fs:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
  else
    fs:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
  end
end

local function fillList(f, list, emptyText, mode)
  local content = f.content
  local buyersMode = mode == "buyers"
  local demandMode = mode == "demand"
  local portalsMode = mode == "portals"
  local rateLimited = type(emptyText) == "string"
    and (emptyText == "Rate Limited" or emptyText:match("^Wait "))
  for i, entry in ipairs(list) do
    local row = ensureRow(content, i)
    row:Show()
    row.entry = entry
    row.index = i
    local r, g, b = nameColor(entry)
    row.name:SetTextColor(r, g, b)
    local nameLabel = entry.name or ""
    if entry.qty and entry.qty > 1 then
      nameLabel = string.format("%s (%d)", nameLabel, entry.qty)
    end
    row.name:SetText(nameLabel)

    paintStatus(row.status, entryStatus(entry, mode))

    if demandMode then
      setPriceCell(row.price, entry.fromGph, false, nil, true)
      row.toGph:Show()
      setPriceCell(row.toGph, entry.toGph, false, nil, true)
      row.location:Hide()
      row.fromCol:Hide()
      row.toCol:Hide()
    elseif buyersMode then
      setPriceCell(row.price, entry.price, isAssumedPrice(entry), entry.tips)
      row.toGph:Hide()
      row.location:Hide()
      row.fromCol:Show()
      row.toCol:Show()
      row.fromCol:SetText(Taxi.Destinations.FormatLabel(entry.from) or entry.from or "-")
      row.toCol:SetText(Taxi.Destinations.FormatLabel(entry.dest) or entry.dest or "-")
    elseif portalsMode then
      -- Portals: Name, Price, Location, Destinations (cities they can port to).
      setPriceCell(row.price, entry.price, isAssumedPrice(entry), entry.tips)
      row.fromCol:Hide()
      row.toGph:Hide()
      row.location:Show()
      row.location:ClearAllPoints()
      row.location:SetPoint("LEFT", row, "LEFT", COLS.from.x, 0)
      row.location:SetWidth(COLS.from.w)
      row.location:SetText(locationLabel(entry))
      row.toCol:Show()
      row.toCol:SetText(Taxi.Destinations.FormatPortals(entry.portals) or "-")
    else
      -- Dest / Summons / Clickers: Name, Price, Location
      setPriceCell(row.price, entry.price, isAssumedPrice(entry), entry.tips)
      row.fromCol:Hide()
      row.toCol:Hide()
      row.toGph:Hide()
      row.location:Show()
      row.location:ClearAllPoints()
      row.location:SetPoint("LEFT", row, "LEFT", COLS.location.x, 0)
      row.location:SetWidth(COLS.location.w)
      row.location:SetText(locationLabel(entry))
    end
  end
  for i = #list + 1, #content.rows do
    content.rows[i]:Hide()
  end
  content:SetHeight(math.max(1, #list * ROW_H))

  if #list == 0 then
    f.empty:SetText(emptyText or "no taxis")
    f.empty:Show()
    if f.tryAgain then
      -- Dest rate-limit retry is the Refresh button (after countdown).
      f.tryAgain:SetShown(rateLimited and emptyText == "Rate Limited")
    end
  else
    f.empty:Hide()
    if f.tryAgain then f.tryAgain:Hide() end
  end
  f.footer:SetText(string.format("%d listed", #list))
end

updateRefreshBtn = function(f)
  if not f.refreshBtn then return end
  local remaining = 0
  if f.selectedPlace and Taxi.Prospects and Taxi.Prospects.RateLimitRemaining then
    remaining = Taxi.Prospects.RateLimitRemaining(f.selectedPlace) or 0
  end
  if remaining > 0 then
    f.refreshBtn:Disable()
    f.refreshBtn:SetText(string.format("%.1fs", remaining))
    f._whoCountdownActive = true
  elseif f.selectedPlace then
    f.refreshBtn:Enable()
    f.refreshBtn:SetText("Refresh")
  else
    f.refreshBtn:Disable()
    f.refreshBtn:SetText("Refresh")
  end
end

local function updateListHeaders(f, mode)
  local buyers = mode == "buyers"
  local demand = mode == "demand"
  local portals = mode == "portals"
  if f.headerName then
    f.headerName:SetText(demand and "Location" or "Name")
    f.headerName:Show()
  end
  if f.headerPrice then
    if demand then
      f.headerPrice:SetText("From gold/hr")
    else
      f.headerPrice:SetText("Price")
    end
    f.headerPrice:Show()
  end
  if f.headerToGph then f.headerToGph:SetShown(demand) end
  -- Location on Dest + Summons/Portals/Clickers (not Buyers/Demand).
  -- Portals shares From/To geometry: Location | Destinations.
  if f.headerLocation then
    if portals then
      f.headerLocation:ClearAllPoints()
      f.headerLocation:SetPoint("LEFT", f.headers, "LEFT", COLS.from.x, 0)
      f.headerLocation:SetWidth(COLS.from.w)
      f.headerLocation:Show()
    elseif not buyers and not demand then
      f.headerLocation:ClearAllPoints()
      f.headerLocation:SetPoint("LEFT", f.headers, "LEFT", COLS.location.x, 0)
      f.headerLocation:SetWidth(COLS.location.w)
      f.headerLocation:Show()
    else
      f.headerLocation:Hide()
    end
  end
  if f.headerFrom then f.headerFrom:SetShown(buyers) end
  if f.headerTo then
    if portals then
      f.headerTo:SetText("Destinations")
      f.headerTo:Show()
    elseif buyers then
      f.headerTo:SetText("To")
      f.headerTo:Show()
    else
      f.headerTo:Hide()
    end
  end
end

--- Known registry taxis first, then /who potentials (deduped by name).
local function mergeDestEntries(confirmed, prospects)
  local out = {}
  local seen = {}
  for _, group in ipairs({ confirmed or {}, prospects or {} }) do
    for _, entry in ipairs(group) do
      local k = (entry.name or ""):lower()
      if k ~= "" and not seen[k] then
        seen[k] = true
        out[#out + 1] = entry
      end
    end
  end
  return out
end

-- 1 addon+ready, 2 soft-ready clicker assist, 3 addon not ready,
-- 4 known chat seller, 5 who prospect
local function destRank(entry)
  if entryHasAddon(entry) then
    if entry.role == Taxi.ROLES.CLICKER then
      return entrySummonAssist(entry) and 2 or 3
    end
    return entryServiceReady(entry) and 1 or 3
  end
  if entry.prospect or entry.source == Taxi.SOURCES.PROSPECT then
    return 5
  end
  return 4
end

local function sortDestList(list, place)
  -- Precompute geo/rank keys once. Comparing inside table.sort re-ran
  -- SamePlace/SameZone/Resolve (fuzzy Search) O(n log n) times and lagged Dest.
  -- Mages: geo is vs the player (same city first); locks: vs the Dest search.
  local here = Taxi.Util.ZoneText()
  for i = 1, #list do
    local e = list[i]
    e._locScore = Taxi.Destinations.DestLocationScore(e, place, here)
    e._destRank = destRank(e)
    -- Tips sort as 0 copper (cheapest) on Dest.
    e._sortPrice = e.tips and 0 or (tonumber(e.price) or math.huge)
  end
  table.sort(list, function(a, b)
    if a._locScore ~= b._locScore then return a._locScore < b._locScore end
    if a._destRank ~= b._destRank then return a._destRank < b._destRank end
    if a._sortPrice ~= b._sortPrice then return a._sortPrice < b._sortPrice end
    return (a.name or "") < (b.name or "")
  end)
  return list
end

--- Always merge chat/addon listings with /who potentials (who still runs when known taxis exist).
local function destList(place)
  local confirmed = Taxi.Registry.ListForDestination(place) or {}
  local prospects, scanning, awaiting, rateLimited = {}, false, false, false
  if Taxi.Prospects and Taxi.Prospects.Get then
    prospects, scanning, awaiting, rateLimited = Taxi.Prospects.Get(place)
  end
  prospects = prospects or {}
  local list = sortDestList(mergeDestEntries(confirmed, prospects), place)
  return list, scanning == true, awaiting == true, rateLimited == true, #confirmed, #prospects
end

local function prospectEmptyText(scanning, awaiting, rateLimited, remaining)
  if rateLimited then
    if remaining and remaining > 0 then
      return string.format("Wait %.1fs", remaining)
    end
    return "Rate Limited"
  end
  if scanning or awaiting then return "scanning region..." end
  return "no taxis"
end

local function destFooter(list, confirmedN, prospectN, scanning, awaiting, rateLimited, remaining)
  confirmedN = confirmedN or 0
  prospectN = prospectN or 0
  if rateLimited then
    if remaining and remaining > 0 then
      return string.format("who throttle — %.1fs", remaining)
    end
    return "who throttle — tap Refresh"
  end
  if scanning or awaiting then
    if confirmedN > 0 and prospectN > 0 then
      return string.format("%d known, %d potential — scanning...", confirmedN, prospectN)
    end
    if confirmedN > 0 then
      return string.format("%d known — scanning...", confirmedN)
    end
    if prospectN > 0 then
      return string.format("%d potential — scanning...", prospectN)
    end
    return "scanning..."
  end
  if confirmedN > 0 and prospectN > 0 then
    return string.format("%d known, %d potential", confirmedN, prospectN)
  end
  if prospectN > 0 then
    return string.format("%d potential", prospectN)
  end
  if #list > 0 then
    return string.format("%d listed", #list)
  end
  return "0 listed"
end

local function fillDestList(f, list, scanning, awaiting, rateLimited, confirmedN, prospectN)
  local remaining = 0
  if rateLimited and f.selectedPlace and Taxi.Prospects and Taxi.Prospects.RateLimitRemaining then
    remaining = Taxi.Prospects.RateLimitRemaining(f.selectedPlace) or 0
  end
  local emptyText
  if #list == 0 then
    emptyText = prospectEmptyText(scanning, awaiting, rateLimited, remaining)
  end
  updateDestCta(f)
  fillList(f, list, emptyText, "dest")
  f.footer:SetText(destFooter(list, confirmedN, prospectN, scanning, awaiting, rateLimited, remaining))
  updateRefreshBtn(f)
  -- Countdown lives on Refresh; Try again only after the wait ends.
  if f.tryAgain then
    f.tryAgain:SetShown(rateLimited and remaining <= 0 and #list == 0)
  end
end

local dirtyScheduled = false

--- Coalesce Registry/chat/comms bursts into one Refresh.
function UI.MarkDirty()
  if dirtyScheduled then return end
  if not UI.frame or not UI.frame:IsShown() then return end
  dirtyScheduled = true
  local function flush()
    dirtyScheduled = false
    if UI.frame and UI.frame:IsShown() then
      UI.Refresh()
    end
  end
  if C_Timer and C_Timer.After then
    C_Timer.After(0.08, flush)
  else
    flush()
  end
end

function UI.RefreshProspects(placeName)
  if not UI.frame or not UI.frame:IsShown() then return end
  local f = UI.frame
  if f.activeTab ~= "Dest" or not f.selectedPlace then return end
  if placeName and f.selectedPlace.name ~= placeName then return end
  updateRefreshBtn(f)
  updateListHeaders(f, "dest")
  -- Display only — do not kick off another /who from the completion callback.
  local list, scanning, awaiting, rateLimited, confirmedN, prospectN = destList(f.selectedPlace)
  fillDestList(f, list, scanning, awaiting, rateLimited, confirmedN, prospectN)
  if f.search then
    if awaiting then
      -- So Enter can fire the next SendWho without clicking the box again.
      f.search:SetFocus()
    elseif not scanning and (f.search:GetText() or "") == (f.selectedPlace.name or "") then
      f.search:ClearFocus()
    end
  end
end

function UI.RefreshListOnly()
  if not UI.frame or not UI.frame:IsShown() then return end
  local f = UI.frame
  if f.activeTab ~= "Dest" then return end
  if not f.selectedPlace and f.search then
    local typed = f.search:GetText() or ""
    if typed ~= "" then
      local recovered = Taxi.Destinations.FindByName(typed)
      if recovered then f.selectedPlace = recovered end
    end
  end
  updateRefreshBtn(f)
  updateListHeaders(f, "dest")
  if not f.selectedPlace then
    updateDestCta(f)
    fillList(f, {}, "search a city, region, or dungeon", "dest")
    if f.tryAgain then f.tryAgain:Hide() end
    return
  end
  local list, scanning, awaiting, rateLimited, confirmedN, prospectN = destList(f.selectedPlace)
  fillDestList(f, list, scanning, awaiting, rateLimited, confirmedN, prospectN)
end

function UI.UpdateVersionLabel(frame)
  local f = frame or UI.frame
  if not f or not f.versionLabel then return end
  local ver = Taxi.VERSION or "?"
  if Taxi.Util.UpdateAvailable and Taxi.Util.UpdateAvailable() then
    f.versionLabel:SetText(string.format("v%s  (update available)", ver))
  else
    f.versionLabel:SetText(string.format("v%s", ver))
  end
end

function UI.Refresh()
  if not UI.frame or not UI.frame:IsShown() then return end
  dirtyScheduled = false
  local f = UI.frame
  local tab = f.activeTab
  UI.PaintTabs()
  UI.UpdateVersionLabel(f)

  if tab == "Settings" then
    f.panel:Hide()
    f.searchBar:Hide()
    if f.requestBar then f.requestBar:Hide() end
    HideSuggestions(f)
    f.me:Show()
    f.hint:Hide()
    local db = Taxi.Self.DB()
    local function syncCheck(field)
      local cb = f.me["check_" .. field]
      if not cb then return end
      cb:SetChecked(db[field] and true or false)
    end
    syncCheck("offerSummon")
    syncCheck("offerPortal")
    syncCheck("offerClicker")
    f.me.price_summonPrice:SetText(copperToSilverEdit(db.summonPrice))
    f.me.price_portalPrice:SetText(copperToSilverEdit(db.portalPrice))
    f.me.price_clickerMinPrice:SetText(copperToSilverEdit(db.clickerMinPrice))
    local snap = Taxi.Self.Snapshot()
    f.me.status:SetText(string.format(
      "%s  (%s)\nSoul shards: %d    Portal runes: %d    Party in zone: %d    Channel: %s",
      snap.name or "?",
      snap.class or "?",
      Taxi.Util.SoulShards(),
      Taxi.Util.PortalRunes(),
      Taxi.Util.PartySameZoneCount(),
      Taxi.Comms.channelId and ("#" .. Taxi.Comms.channelId) or "joining..."
    ))
    f.footer:SetText("saved per character")
    return
  end

  f.me:Hide()
  f.panel:Show()
  f.hint:Show()

  if tab == "Dest" then
    local destTop = -72 - REQUEST_BAR_H - 4 - 28 - 4
    f.requestBar:Show()
    f.searchBar:Show()
    f.panel:ClearAllPoints()
    f.panel:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, destTop)
    f.panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 28)
    -- Recover selection when the box shows a place name but selectedPlace was cleared.
    if not f.selectedPlace and f.search then
      local typed = f.search:GetText() or ""
      if typed ~= "" then
        local recovered = Taxi.Destinations.FindByName(typed)
        if recovered then f.selectedPlace = recovered end
      end
    end
    updateDestCta(f)
    updateRefreshBtn(f)
    updateListHeaders(f, "dest")
    if not f.selectedPlace then
      fillList(f, {}, "search a city, region, or dungeon", "dest")
      if f.tryAgain then f.tryAgain:Hide() end
      f.footer:SetText("")
      return
    end
    local list, scanning, awaiting, rateLimited, confirmedN, prospectN = destList(f.selectedPlace)
    fillDestList(f, list, scanning, awaiting, rateLimited, confirmedN, prospectN)
    return
  end

  f.searchBar:Hide()
  if f.requestBar then f.requestBar:Hide() end
  HideSuggestions(f)
  f.panel:ClearAllPoints()
  f.panel:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -72)
  f.panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 28)

  if tab == "Demand" then
    updateListHeaders(f, "demand")
    fillList(f, Taxi.Registry.ListDemand(), "no demand yet", "demand")
    return
  end

  local role = TAB_ROLE[tab] and TAB_ROLE[tab]()
  local mode = ({
    Buyers = "buyers",
    Summons = "summons",
    Portals = "portals",
    Clickers = "clickers",
  })[tab]
  updateListHeaders(f, mode)
  local list
  if tab == "Summons" and Taxi.Registry.ListSummons then
    list = Taxi.Registry.ListSummons()
  else
    list = Taxi.Registry.List(role)
  end
  fillList(f, list, tab == "Buyers" and "no buyers" or "no taxis", mode)
end

function UI.RefreshDemand()
  if not UI.frame or not UI.frame:IsShown() then return end
  local f = UI.frame
  if f.activeTab ~= "Demand" then return end
  updateListHeaders(f, "demand")
  fillList(f, Taxi.Registry.ListDemand(), "no demand yet", "demand")
end

function UI.Toggle()
  local f = EnsureFrame()
  if f:IsShown() then
    f:Hide()
  else
    f:Show()
    UI.Refresh()
  end
end

function UI.Open(tab)
  local f = EnsureFrame()
  if tab then f.activeTab = tab end
  f:Show()
  UI.Refresh()
end
