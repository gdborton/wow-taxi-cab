local _, Taxi = ...

local UI = {}
Taxi.UI = UI

local FRAME_W, FRAME_H = 620, 460
local ROW_H = 22
local PAD = 12
local SUGGEST_LIMIT = 8
-- Shared column geometry for headers + rows (x from list content left).
-- Addon + Ready/Available sit far right (content width ≈ FRAME_W-56).
local COLS = {
  name     = { x = 4,   w = 118 },
  price    = { x = 126, w = 90 },
  toGph    = { x = 224, w = 110 },
  location = { x = 224, w = 210 },
  from     = { x = 224, w = 110 },
  to       = { x = 340, w = 100 },
  status   = { x = 448, w = 44 }, -- Addon
  ready    = { x = 496, w = 60 }, -- Ready (dest/summons/portals) or Available (clickers)
  invite   = { x = 496, w = 68 }, -- Drive queue Invite button
}

local MEDIA = ("Interface\\AddOns\\%s\\Media\\"):format(Taxi.ADDON or "TaxiCab")
local STATUS_TEX = {
  ready = MEDIA .. "check",
  assist = MEDIA .. "check",
  stale = MEDIA .. "check", -- known seller, last heard >5m (yellow)
  known = MEDIA .. "question",
  unknown = MEDIA .. "question",
  blocked = MEDIA .. "cross",
  addon = MEDIA .. "check",
  noaddon = MEDIA .. "cross",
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

-- Polestar-like capsule switch: round disc knob, fill/edge art, 150ms slide.
local SWITCH_MEDIA = MEDIA .. "UI\\"
local TOGGLE_W, TOGGLE_H, KNOB, KNOB_IN, KNOB_PRESS = 36, 18, 14, 2, 4
local SWITCH_SLIDE, SWITCH_PRESS = 0.15, 0.10
local SWITCH_OFF_TRACK = { 0.16, 0.17, 0.20 }
local SWITCH_OFF_EDGE = { 0.34, 0.36, 0.40 }
local SWITCH_OFF_KNOB = { 0.62, 0.65, 0.70 }
local SWITCH_ON_KNOB = { 0.96, 0.97, 0.99 }
local SWITCH_OFF_SHADOW = { 0.02, 0.02, 0.03, 0.45 }
local SWITCH_ON_SHADOW = { 0.02, 0.02, 0.03, 0.70 }

local function switchEaseOut(t)
  local u = 1 - t
  return 1 - u * u * u * u
end

local function switchLerp(a, b, p)
  return a + (b - a) * p
end

local function switchBlend(tex, method, a, b, p, alpha)
  tex[method](tex, switchLerp(a[1], b[1], p), switchLerp(a[2], b[2], p), switchLerp(a[3], b[3], p), alpha)
end

local function createToggle(parent, width, height)
  width = width or TOGGLE_W
  height = height or TOGGLE_H
  local scale = height / TOGGLE_H
  local knobRest = KNOB * scale
  local knobIn = KNOB_IN * scale
  local knobPress = KNOB_PRESS * scale

  local btn = CreateFrame("Button", nil, parent)
  btn:SetSize(width, height)
  btn._on = false
  btn._p = 0
  btn._press = 0
  btn._hover = false
  btn._animTo = nil
  btn._animFrom = 0
  btn._animT0 = 0
  btn._pressTo = nil
  btn._pressFrom = 0
  btn._pressT0 = 0

  local track = CreateFrame("Frame", nil, btn)
  track:SetAllPoints(btn)
  local edge = track:CreateTexture(nil, "BORDER")
  edge:SetAllPoints(track)
  edge:SetTexture(SWITCH_MEDIA .. "switch-edge")
  local fill = track:CreateTexture(nil, "ARTWORK")
  fill:SetAllPoints(track)
  fill:SetTexture(SWITCH_MEDIA .. "switch-fill")
  btn._edge, btn._fill = edge, fill

  local knob = CreateFrame("Frame", nil, track)
  knob:SetSize(knobRest, knobRest)
  local shadow = track:CreateTexture(nil, "OVERLAY")
  shadow:SetTexture(SWITCH_MEDIA .. "knob-shadow")
  shadow:SetSize(knobRest + 4, knobRest + 4)
  local disc = knob:CreateTexture(nil, "ARTWORK")
  disc:SetAllPoints(knob)
  disc:SetTexture(SWITCH_MEDIA .. "disc")
  btn._knob, btn._disc, btn._shadow = knob, disc, shadow

  local function paint(self)
    local p = self._p or 0
    local press = self._press or 0
    local onTrack = COL.accent
    if self._hover then
      onTrack = {
        math.min(1, COL.accent[1] + 0.04),
        math.min(1, COL.accent[2] + 0.04),
        math.min(1, COL.accent[3] + 0.04),
      }
    end
    local offTrack = SWITCH_OFF_TRACK
    if self._hover then
      offTrack = {
        switchLerp(SWITCH_OFF_TRACK[1], 0.28, 0.3),
        switchLerp(SWITCH_OFF_TRACK[2], 0.30, 0.3),
        switchLerp(SWITCH_OFF_TRACK[3], 0.34, 0.3),
      }
    end
    switchBlend(self._fill, "SetVertexColor", offTrack, onTrack, p, 1)
    switchBlend(self._edge, "SetVertexColor", SWITCH_OFF_EDGE, onTrack, p, 1)
    switchBlend(self._disc, "SetVertexColor", SWITCH_OFF_KNOB, SWITCH_ON_KNOB, p, 1)
    local sa = switchLerp(SWITCH_OFF_SHADOW[4], SWITCH_ON_SHADOW[4], p)
    self._shadow:SetVertexColor(SWITCH_ON_SHADOW[1], SWITCH_ON_SHADOW[2], SWITCH_ON_SHADOW[3], sa)
    local kw = knobRest + knobPress * press
    self._knob:SetSize(kw, knobRest)
    self._shadow:SetSize(kw + 4, knobRest + 4)
    local x = knobIn + (width - 2 * knobIn - kw) * p
    self._knob:ClearAllPoints()
    self._knob:SetPoint("LEFT", self, "LEFT", x, 0)
    self._shadow:ClearAllPoints()
    self._shadow:SetPoint("CENTER", self._knob, "CENTER", 0, -1)
  end
  btn._paint = paint

  local function tick(self)
    local now = (GetTime and GetTime()) or 0
    local busy = false
    if self._animTo ~= nil then
      local dur = SWITCH_SLIDE
      local t = dur > 0 and (now - self._animT0) / dur or 1
      if t >= 1 then
        self._p = self._animTo
        self._animTo = nil
      else
        self._p = switchLerp(self._animFrom, self._animTo, switchEaseOut(t))
        busy = true
      end
    end
    if self._pressTo ~= nil then
      local dur = SWITCH_PRESS
      local t = dur > 0 and (now - self._pressT0) / dur or 1
      if t >= 1 then
        self._press = self._pressTo
        self._pressTo = nil
      else
        self._press = switchLerp(self._pressFrom, self._pressTo, switchEaseOut(t))
        busy = true
      end
    end
    paint(self)
    if not busy then self:SetScript("OnUpdate", nil) end
  end

  function btn:SetChecked(on, instant)
    on = on and true or false
    local to = on and 1 or 0
    self._on = on
    if instant or self._p == nil then
      self._p = to
      self._animTo = nil
      paint(self)
      return
    end
    if math.abs((self._p or 0) - to) < 0.001 and self._animTo == nil then
      return
    end
    self._animFrom = self._p or (1 - to)
    self._animTo = to
    self._animT0 = (GetTime and GetTime()) or 0
    self:SetScript("OnUpdate", tick)
  end
  function btn:GetChecked()
    return self._on
  end

  btn:EnableMouse(true)
  btn:RegisterForClicks("LeftButtonUp")
  btn:SetScript("OnEnter", function(self)
    self._hover = true
    paint(self)
  end)
  btn:SetScript("OnLeave", function(self)
    self._hover = false
    if (self._press or 0) > 0 then
      self._pressFrom = self._press
      self._pressTo = 0
      self._pressT0 = (GetTime and GetTime()) or 0
      self:SetScript("OnUpdate", tick)
    else
      paint(self)
    end
  end)
  btn:SetScript("OnMouseDown", function(self, button)
    if button ~= "LeftButton" then return end
    self._pressFrom = self._press or 0
    self._pressTo = 1
    self._pressT0 = (GetTime and GetTime()) or 0
    self:SetScript("OnUpdate", tick)
  end)
  btn:SetScript("OnMouseUp", function(self)
    self._pressFrom = self._press or 0
    self._pressTo = 0
    self._pressT0 = (GetTime and GetTime()) or 0
    self:SetScript("OnUpdate", tick)
  end)
  btn:SetScript("OnClick", function(self)
    self:SetChecked(not self:GetChecked(), false)
    if self._onClick then self:_onClick() end
  end)
  paint(btn)
  return btn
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

--- Ready: warlock = mats + party of 3 (not full); mage = mats + not full;
--- soft-summon clickers = assist and not full. Full party (5) = not ready.
local function entryServiceReady(entry)
  if not entryHasAddon(entry) then return false end
  local party = tonumber(entry.party) or 0
  if party >= 5 then return false end
  if entry.role == Taxi.ROLES.CLICKER then
    return entrySummonAssist(entry)
  end
  local mats = tonumber(entry.shards) or 0
  if entry.role == Taxi.ROLES.MAGE then
    return mats >= 1
  end
  if entry.ready ~= nil then return entry.ready and true or false end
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

local function showsAddonColumn(mode)
  return mode ~= "demand"
end

local function showsReadyColumn(mode)
  -- Drive queue is riders — always "ready"; no Ready column.
  return mode == "dest" or mode == "summons" or mode == "portals"
end

local function showsAvailableColumn(mode)
  return mode == "clickers"
end

local function roleTag(entry)
  if not entry or not entry.role then return "" end
  if entry.role == Taxi.ROLES.WARLOCK then return "[S] " end
  if entry.role == Taxi.ROLES.MAGE then return "[P] " end
  if entry.role == Taxi.ROLES.CLICKER then return "[C] " end
  return ""
end

--- Addon column: green ✓ if Taxi installed, red x otherwise.
local function entryAddonKind(entry, mode)
  if not showsAddonColumn(mode) or not entry or entry.demand then return nil end
  return entryHasAddon(entry) and "addon" or "noaddon"
end

--- Clickers tab Available: green if solo (not in a party), red if grouped.
local function entryAvailableKind(entry, mode)
  if not showsAvailableColumn(mode) or not entry then return nil end
  local party = tonumber(entry.party)
  if party == nil then return "unknown" end
  if party >= 2 then return "blocked" end
  return "ready"
end

--- Ready column: green ✓ if ready or recent known seller, yellow ✓ if known
--- seller last heard >5m, yellow ? if no addon, red x if addon not ready.
local function entryReadyKind(entry, mode)
  if not showsReadyColumn(mode) or not entry or entry.demand then return nil end
  if entryKnownSeller(entry) then
    if Taxi.Registry.IsKnownSellerStale and Taxi.Registry.IsKnownSellerStale(entry) then
      return "stale"
    end
    return "ready"
  end
  if not entryHasAddon(entry) then return "unknown" end
  if entry.role == Taxi.ROLES.CLICKER then
    if not entrySummonAssist(entry) then return "blocked" end
    return entryServiceReady(entry) and "ready" or "blocked"
  end
  if entry.role == Taxi.ROLES.WARLOCK or entry.role == Taxi.ROLES.MAGE then
    return entryServiceReady(entry) and "ready" or "blocked"
  end
  return nil
end

local function statusColor(kind)
  if kind == "ready" or kind == "known" or kind == "addon" then return COL.ready end
  if kind == "assist" or kind == "stale" then return COL.wait end
  if kind == "blocked" or kind == "noaddon" then return COL.blocked end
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
  else
    local price = entry.price
    local assumed = entry.assumedPrice or entry.source == Taxi.SOURCES.PROSPECT
    -- Dest soft-summon clickers: same assumed fare as other Dest taxis.
    if entry.role == Taxi.ROLES.CLICKER and UI.frame and isRideMode(UI.frame) then
      price = Taxi.ASSUMED_PRICE or 5000
      assumed = true
    end
    if price then
      local pr, pg, pb = COL.accent[1], COL.accent[2], COL.accent[3]
      if assumed then
        pr, pg, pb = COL.dim[1], COL.dim[2], COL.dim[3]
      end
      GameTooltip:AddDoubleLine("Price", Taxi.Util.FormatMoney(price), 1, 1, 1, pr, pg, pb)
      if assumed then
        GameTooltip:AddLine("Assumed price", COL.dim[1], COL.dim[2], COL.dim[3])
      end
    end
  end
  local loc = locationLabel(entry)
  if loc and loc ~= "-" then
    GameTooltip:AddDoubleLine("Location", loc, 1, 1, 1, COL.body[1], COL.body[2], COL.body[3])
  end
  if entry.role == Taxi.ROLES.WARLOCK or entry.role == Taxi.ROLES.CLICKER then
    local toLabel = Taxi.Util.EntrySummonDest(entry)
    if toLabel and toLabel ~= "" then
      GameTooltip:AddDoubleLine("Summoning to", toLabel, 1, 1, 1, COL.body[1], COL.body[2], COL.body[3])
    end
  elseif entry.from or entry.dest then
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
  local ac = statusColor(has and "addon" or "noaddon")
  GameTooltip:AddDoubleLine(
    "Addon",
    has and "Taxi installed" or "No Taxi addon",
    1, 1, 1, ac[1], ac[2], ac[3]
  )

  local onClickers = UI.frame and UI.frame.mode == "Drive" and UI.frame.driveSub == "clickers"
  if onClickers then
    local availKind = entryAvailableKind(entry, "clickers")
    local vc = statusColor(availKind or "unknown")
    local party = tonumber(entry.party)
    local availLabel
    if party == nil then
      availLabel = "Unknown"
    elseif party >= 2 then
      availLabel = "In a party"
    else
      availLabel = "Available"
    end
    GameTooltip:AddDoubleLine("Available", availLabel, 1, 1, 1, vc[1], vc[2], vc[3])
  end

  local serviceRole = entry.role == Taxi.ROLES.WARLOCK or entry.role == Taxi.ROLES.MAGE
  local assistClicker = entry.role == Taxi.ROLES.CLICKER and has and entrySummonAssist(entry)
  if not onClickers and (serviceRole or assistClicker or entryKnownSeller(entry)) then
    local readyKind = entryReadyKind(entry, "dest")
    local rc = statusColor(readyKind or "unknown")
    local readyLabel
    if entryKnownSeller(entry) then
      if readyKind == "stale" then
        readyLabel = "Known seller (last heard >5m)"
      else
        readyLabel = "Known seller"
      end
    elseif not has then
      readyLabel = "Unknown"
    elseif assistClicker then
      readyLabel = "Summon assist (lock without Taxi)"
    elseif entryServiceReady(entry) then
      readyLabel = entry.role == Taxi.ROLES.MAGE and "Ready to port" or "Ready to summon"
    else
      readyLabel = "Not ready"
    end
    GameTooltip:AddDoubleLine("Ready", readyLabel, 1, 1, 1, rc[1], rc[2], rc[3])

    if has and (serviceRole or assistClicker) then
      local mats = tonumber(entry.shards) or 0
      local mage = entry.role == Taxi.ROLES.MAGE
      local party = tonumber(entry.party) or 0
      local partyOk = mage and party < 5 or (party >= 3 and party < 5)
      local partyLabel = party >= 5 and "full" or (mage and tostring(party) or string.format("%d / 3", party))
      if serviceRole or not mage then
        GameTooltip:AddDoubleLine(
          "Party in zone",
          partyLabel,
          1, 1, 1,
          partyOk and COL.ready[1] or COL.blocked[1],
          partyOk and COL.ready[2] or COL.blocked[2],
          partyOk and COL.ready[3] or COL.blocked[3]
        )
      end
      if entry.role ~= Taxi.ROLES.CLICKER or not assistClicker then
        local matsText = tostring(mats)
        if mage and entry.self and Taxi.Util.HasReagentEconomy and Taxi.Util.HasReagentEconomy() then
          matsText = "Reagent Economy"
        end
        if entry.role ~= Taxi.ROLES.CLICKER then
          GameTooltip:AddDoubleLine(
            matsLabel(entry),
            matsText,
            1, 1, 1,
            mats >= 1 and COL.ready[1] or COL.blocked[1],
            mats >= 1 and COL.ready[2] or COL.blocked[2],
            mats >= 1 and COL.ready[3] or COL.blocked[3]
          )
        end
      end
    end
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
  local hint = "Click whisper · Right-click /who"
  if Taxi.Debug and Taxi.Debug.Active and Taxi.Debug.Active() then
    hint = hint .. " · Shift-Right-click show parse"
  end
  GameTooltip:AddLine(hint, COL.dim[1], COL.dim[2], COL.dim[3])
  GameTooltip:Show()
end

local MODE_ORDER = { "Ride", "Drive" }
local DRIVE_SUB_ORDER = {
  { id = "queue", label = "Queue" },
  { id = "demand", label = "Demand" },
  { id = "warlocks", label = "Warlocks", count = true },
  { id = "mages", label = "Mages", count = true },
  { id = "clickers", label = "Clickers", count = true },
  { id = "riders", label = "Riders", count = true },
}
local DRIVE_STATUS_H = 44
local DRIVE_SUB_H = 22

local function isRideMode(f)
  return f and (f.mode == "Ride" or f.mode == "Dest")
end

local function persistMode(f)
  local db = Taxi.Self and Taxi.Self.DB and Taxi.Self.DB()
  if not db or not f then return end
  db.uiMode = f.mode
  db.driveSub = f.driveSub
end

local function persistOpen(shown)
  local db = Taxi.Self and Taxi.Self.DB and Taxi.Self.DB()
  if not db then return end
  db.uiOpen = shown and true or false
end

local function loadSavedMode()
  local db = Taxi.Self and Taxi.Self.DB and Taxi.Self.DB()
  local mode = db and db.uiMode
  if mode == "Dest" then mode = "Ride" end
  if mode ~= "Ride" and mode ~= "Drive" then mode = "Ride" end
  local sub = db and db.driveSub
  -- Legacy combined Drivers tab → Warlocks.
  if sub == "road" or sub == "Drivers" then sub = "warlocks" end
  if sub ~= "queue" and sub ~= "demand"
      and sub ~= "warlocks" and sub ~= "mages" and sub ~= "clickers"
      and sub ~= "riders" then
    sub = "queue"
  end
  return mode, sub
end

local function driveSubRole(sub)
  if sub == "warlocks" then return Taxi.ROLES.WARLOCK end
  if sub == "mages" then return Taxi.ROLES.MAGE end
  if sub == "clickers" then return Taxi.ROLES.CLICKER end
  return nil
end

local function driveSubListMode(sub)
  if sub == "warlocks" then return "summons" end
  if sub == "mages" then return "portals" end
  if sub == "clickers" then return "clickers" end
  return nil
end

local function driverMatchCtx()
  local zone = Taxi.Util.ZoneText() or ""
  local canSummon = Taxi.Self and Taxi.Self.CanSummon and Taxi.Self.CanSummon()
  local canPortal = Taxi.Self and Taxi.Self.CanPortal and Taxi.Self.CanPortal()
  local db = Taxi.Self and Taxi.Self.DB and Taxi.Self.DB()
  if db then
    if canSummon and not db.offerSummon then canSummon = false end
    if canPortal and not db.offerPortal then canPortal = false end
  end
  if Taxi.Self and Taxi.Self.IsPausedInDungeon and Taxi.Self.IsPausedInDungeon() then
    canSummon, canPortal = false, false
  end
  local portals = nil
  if canPortal then
    if Taxi.Self.EnabledPortals then
      portals = Taxi.Self.EnabledPortals()
    elseif Taxi.Destinations and Taxi.Destinations.AllCapitals then
      portals = Taxi.Destinations.AllCapitals()
    end
  end
  return {
    zone = zone,
    canSummon = canSummon and true or false,
    canPortal = canPortal and true or false,
    portals = portals,
  }
end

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

--- Forward-declared: whisper best ready seller after destList exists.
local whisperReadyDestSeller

--- Register ourselves as a buyer for this Dest (Buyers tab + demand + comms).
--- Also whispers a known ready seller when one is listed for that Dest.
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
  if whisperReadyDestSeller then
    whisperReadyDestSeller(place)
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
  if not isRideMode(f) or f.settingsOpen then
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
    bar.tip:SetText(string.format("Request a ride to %s", place.name))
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
  if not f or not isRideMode(f) or not f.selectedPlace then return end
  if not Taxi.Prospects or not Taxi.Prospects.IsAwaitingClick then return end
  if not Taxi.Prospects.IsAwaitingClick() then return end
  Taxi.Prospects.StartForPlace(f.selectedPlace)
  UI.Refresh()
end

local function UpdateSuggestions(f)
  if not f.suggest or not isRideMode(f) then return end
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

-- Forward-declared: EnsureFrame's OnUpdate closes over these before bodies run.
local updateRefreshBtn
local updateDriveStatus
local updateWhoFooter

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
  f:SetScript("OnShow", function() persistOpen(true) end)
  f:SetScript("OnHide", function() persistOpen(false) end)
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

  local savedMode, savedSub = loadSavedMode()
  f.mode = savedMode
  f.driveSub = savedSub
  f.settingsOpen = false
  f.tabs = {}
  f.driveSubs = {}

  local tabBar = CreateFrame("Frame", nil, f)
  tabBar:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -40)
  tabBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -40)
  tabBar:SetHeight(24)
  f.tabBar = tabBar

  local modeWidth = 72
  for i, label in ipairs(MODE_ORDER) do
    local btn = CreateFrame("Button", nil, tabBar)
    btn:SetSize(modeWidth, 24)
    btn:SetPoint("LEFT", tabBar, "LEFT", (i - 1) * (modeWidth + 4), 0)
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
      f.mode = label
      f.settingsOpen = false
      persistMode(f)
      HideSuggestions(f)
      UI.Refresh()
    end)
    btn:SetScript("OnEnter", function(self)
      if f.mode ~= self.label then self.fs:SetTextColor(1, 1, 1) end
    end)
    btn:SetScript("OnLeave", function() UI.PaintTabs() end)
    f.tabs[label] = btn
  end

  -- Settings gear on the Ride/Drive bar (same tab chrome, not a WoW panel button).
  local gear = CreateFrame("Button", nil, tabBar)
  gear:SetSize(28, 24)
  gear:SetPoint("LEFT", tabBar, "LEFT", 2 * (modeWidth + 4) + 4, 0)
  gear.bg = solid(gear, COL.tabOffBg[1], COL.tabOffBg[2], COL.tabOffBg[3], 1)
  gear.icon = gear:CreateTexture(nil, "ARTWORK")
  gear.icon:SetSize(16, 16)
  gear.icon:SetPoint("CENTER")
  gear.icon:SetTexture("Interface\\Buttons\\UI-OptionsButton")
  gear.underline = gear:CreateTexture(nil, "ARTWORK")
  gear.underline:SetColorTexture(COL.accent[1], COL.accent[2], COL.accent[3], 1)
  gear.underline:SetPoint("BOTTOMLEFT", gear, "BOTTOMLEFT", 1, 0)
  gear.underline:SetPoint("BOTTOMRIGHT", gear, "BOTTOMRIGHT", -1, 0)
  gear.underline:SetHeight(2)
  gear.underline:Hide()
  gear:SetScript("OnClick", function()
    f.settingsOpen = not f.settingsOpen
    HideSuggestions(f)
    UI.Refresh()
  end)
  gear:SetScript("OnEnter", function(self)
    if not f.settingsOpen then
      self.bg:SetColorTexture(COL.tabOnBg[1], COL.tabOnBg[2], COL.tabOnBg[3], 1)
    end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Settings — offers, prices, tip")
    GameTooltip:Show()
  end)
  gear:SetScript("OnLeave", function()
    GameTooltip:Hide()
    UI.PaintTabs()
  end)
  f.gearBtn = gear

  -- Drive status strip: one action button (Find … or Broker)
  local driveStatus = CreateFrame("Frame", nil, f)
  driveStatus:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -72)
  driveStatus:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -72)
  driveStatus:SetHeight(DRIVE_STATUS_H)
  driveStatus:Hide()
  local STATUS_BTN_W = 130
  driveStatus.line = driveStatus:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  driveStatus.line:SetPoint("TOPLEFT", driveStatus, "TOPLEFT", 0, -2)
  driveStatus.line:SetPoint("RIGHT", driveStatus, "RIGHT", -(STATUS_BTN_W + 8), 0)
  driveStatus.line:SetJustifyH("LEFT")
  driveStatus.line:SetTextColor(COL.body[1], COL.body[2], COL.body[3])

  local actionBtn = CreateFrame("Button", nil, driveStatus, "UIPanelButtonTemplate")
  actionBtn:SetSize(STATUS_BTN_W, 22)
  actionBtn:SetPoint("TOPRIGHT", driveStatus, "TOPRIGHT", 0, 0)
  actionBtn:SetText("Broker")
  actionBtn:Hide()
  actionBtn._cdAccum = 0
  actionBtn:SetScript("OnClick", function()
    UI.DriveStatusAction()
  end)
  actionBtn:SetScript("OnUpdate", function(self, dt)
    if not self._readyAt then return end
    self._cdAccum = (self._cdAccum or 0) + dt
    if self._cdAccum < 0.2 then return end
    self._cdAccum = 0
    if UI.frame then updateDriveStatus(UI.frame) end
  end)
  driveStatus.actionBtn = actionBtn
  -- Aliases for older call sites / cooldown helpers.
  driveStatus.findBtn = actionBtn
  driveStatus.findClickers = actionBtn
  driveStatus.barkerBtn = actionBtn

  driveStatus.sub = driveStatus:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  driveStatus.sub:SetPoint("TOPLEFT", driveStatus.line, "BOTTOMLEFT", 0, -4)
  driveStatus.sub:SetPoint("RIGHT", driveStatus, "RIGHT", -(STATUS_BTN_W + 8), 0)
  driveStatus.sub:SetJustifyH("LEFT")
  driveStatus.sub:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
  f.driveStatus = driveStatus

  -- Drive sub-nav (Queue / Demand / Warlocks / Mages / Clickers / Riders)
  local driveSubBar = CreateFrame("Frame", nil, f)
  driveSubBar:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -72 - DRIVE_STATUS_H - 2)
  driveSubBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -72 - DRIVE_STATUS_H - 2)
  driveSubBar:SetHeight(DRIVE_SUB_H)
  driveSubBar:Hide()
  f.driveSubBar = driveSubBar
  local subGap = 3
  local subCount = #DRIVE_SUB_ORDER
  local subW = math.floor((FRAME_W - PAD * 2 - subGap * (subCount - 1)) / subCount)
  for i, info in ipairs(DRIVE_SUB_ORDER) do
    local btn = CreateFrame("Button", nil, driveSubBar)
    btn:SetSize(subW, DRIVE_SUB_H)
    btn:SetPoint("LEFT", driveSubBar, "LEFT", (i - 1) * (subW + subGap), 0)
    btn.bg = solid(btn, COL.tabOffBg[1], COL.tabOffBg[2], COL.tabOffBg[3], 1)
    btn.fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    btn.fs:SetPoint("CENTER")
    btn.fs:SetText(info.label)
    btn.underline = btn:CreateTexture(nil, "ARTWORK")
    btn.underline:SetColorTexture(COL.accent[1], COL.accent[2], COL.accent[3], 1)
    btn.underline:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 1, 0)
    btn.underline:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 0)
    btn.underline:SetHeight(2)
    btn.underline:Hide()
    btn.subId = info.id
    btn.baseLabel = info.label
    btn.showCount = info.count and true or false
    btn:SetScript("OnClick", function()
      f.driveSub = info.id
      persistMode(f)
      UI.Refresh()
    end)
    f.driveSubs[info.id] = btn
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
    if not isRideMode(f) or not f.selectedPlace then return end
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
  f.headerStatus = col("Addon", COLS.status)
  f.headerReady = col("Ready", COLS.ready)
  f.headerInvite = col("Invite", COLS.invite)
  f.headerInvite:Hide()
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

  me._layoutRows = {}
  local function trackRow(kind, widgets)
    me._layoutRows[#me._layoutRows + 1] = { kind = kind, widgets = widgets }
  end

  local function makeLabel(text)
    local fs = me:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetTextColor(COL.title[1], COL.title[2], COL.title[3])
    fs:SetText(text)
    return fs
  end

  local function makePriceEdit(priceField)
    local edit = CreateFrame("EditBox", nil, me, "InputBoxTemplate")
    edit:SetSize(52, 18)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(8)
    edit:SetJustifyH("RIGHT")
    edit:SetTextInsets(8, 10, 0, 0)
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
    coin:SetTexture("Interface\\MoneyFrame\\UI-SilverIcon")
    edit._coin = coin
    me["price_" .. priceField] = edit
    return edit
  end

  local function makeOfferRow(label, checkField, priceField)
    local cb = createToggle(me, TOGGLE_W, TOGGLE_H)
    cb.text = me:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    cb.text:SetTextColor(COL.body[1], COL.body[2], COL.body[3])
    cb.text:SetText(label)
    cb._field = checkField
    cb._onClick = function(self)
      Taxi.Self.Set(self._field, self:GetChecked() and true or false)
    end
    local edit = priceField and makePriceEdit(priceField) or nil
    me["check_" .. checkField] = cb
    trackRow("offer", { toggle = cb, label = cb.text, edit = edit, coin = edit and edit._coin })
    return cb
  end

  local function makeToggleRow(label, checkField)
    local cb = createToggle(me, TOGGLE_W, TOGGLE_H)
    cb.text = me:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    cb.text:SetTextColor(COL.body[1], COL.body[2], COL.body[3])
    cb.text:SetText(label)
    cb._field = checkField
    cb._onClick = function(self)
      Taxi.Self.Set(self._field, self:GetChecked() and true or false)
    end
    me["check_" .. checkField] = cb
    trackRow("toggle", { toggle = cb, label = cb.text })
    return cb
  end

  local function makePriceRow(label, priceField)
    local fs = me:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetTextColor(COL.body[1], COL.body[2], COL.body[3])
    fs:SetText(label)
    local edit = makePriceEdit(priceField)
    trackRow("price", { label = fs, edit = edit, coin = edit._coin })
  end

  -- Order: sell price first, then clicker + dungeon, class service, rider tip.
  local driverLabel = makeLabel("Driver Settings")
  trackRow("section", { label = driverLabel })
  makePriceRow("Summon/portal sell price", "sellPrice")
  makeOfferRow("Register as clicker", "offerClicker", "clickerMinPrice")
  makeToggleRow("Pause offers in dungeons", "pauseInDungeon")
  makeOfferRow("Offer summons", "offerSummon")
  makeOfferRow("Offer portals", "offerPortal")

  me.portalCityChecks = {}
  do
    local portalLabel = me:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    portalLabel:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
    portalLabel:SetText("Portal destinations")
    me.portalCitiesLabel = portalLabel
    trackRow("portalLabel", { label = portalLabel })
    local cityWidgets = {}
    for _, city in ipairs(Taxi.CAPITAL_ORDER or {}) do
      local cb = createToggle(me, 28, 14)
      cb.text = me:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      cb.text:SetTextColor(COL.body[1], COL.body[2], COL.body[3])
      cb.text:SetText((city:gsub(" City$", "")))
      cb._city = city
      cb._onClick = function(self)
        if Taxi.Self.SetPortalCity then
          Taxi.Self.SetPortalCity(self._city, self:GetChecked() and true or false)
        end
      end
      me.portalCityChecks[city] = cb
      cityWidgets[#cityWidgets + 1] = { city = city, toggle = cb, label = cb.text }
    end
    trackRow("portalCities", { cities = cityWidgets })
  end

  local riderLabel = makeLabel("Rider Settings")
  trackRow("section", { label = riderLabel })
  makePriceRow("Tip / offer price", "tipPrice")

  local footer = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, 8)
  footer:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
  f.footer = footer

  local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 8)
  hint:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
  hint:SetText("hover for message | click whisper | right-click /who")
  f.hint = hint

  f._whoStatusAccum = 0
  f:SetScript("OnUpdate", function(self, dt)
    self._whoStatusAccum = (self._whoStatusAccum or 0) + dt
    if self._whoStatusAccum < 0.05 then return end
    self._whoStatusAccum = 0
    updateWhoFooter(self)
  end)

  UI.frame = f
  updateWhoFooter(f)
  return f
end

function UI.PaintTabs()
  local f = UI.frame
  if not f then return end
  for label, btn in pairs(f.tabs) do
    local on = label == f.mode and not f.settingsOpen
    btn.fs:SetText(label)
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
  for id, btn in pairs(f.driveSubs or {}) do
    local on = f.mode == "Drive" and f.driveSub == id and not f.settingsOpen
    local label = btn.baseLabel or id
    if btn.showCount and Taxi.Registry and Taxi.Registry.Count then
      local role = driveSubRole(id)
      if not role and id == "riders" then role = Taxi.ROLES.BUYER end
      local n = role and Taxi.Registry.Count(role) or 0
      label = string.format("%s %d", label, n)
    end
    btn.fs:SetText(label)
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
  if f.gearBtn then
    local on = f.settingsOpen and true or false
    if on then
      f.gearBtn.bg:SetColorTexture(COL.tabOnBg[1], COL.tabOnBg[2], COL.tabOnBg[3], 1)
      f.gearBtn.underline:Show()
    else
      f.gearBtn.bg:SetColorTexture(COL.tabOffBg[1], COL.tabOffBg[2], COL.tabOffBg[3], 1)
      f.gearBtn.underline:Hide()
    end
  end
end

--- True when offering a Drive service (Broker can apply).
local function driveShowsBroker(db)
  if not db then return false end
  if Taxi.Self.CanSummon and Taxi.Self.CanSummon() and db.offerSummon then return true end
  if Taxi.Self.CanPortal and Taxi.Self.CanPortal() and db.offerPortal then return true end
  local summoning = Taxi.Self.CanSummon and Taxi.Self.CanSummon() and db.offerSummon
  if db.offerClicker and not summoning then return true end
  return false
end

--- Single action mode: "findClickers" | "findWarlock" | "broker" | nil.
--- Find takes priority over Broker when the party still needs people.
local function driveActionMode(db)
  if not db then return nil end
  local summoning = Taxi.Self.CanSummon and Taxi.Self.CanSummon() and db.offerSummon
  if summoning then
    local need = Taxi.Util.ClickersNeeded and Taxi.Util.ClickersNeeded() or 0
    if need > 0 then return "findClickers" end
  elseif db.offerClicker then
    local gaps = Taxi.Util.ClickerAssistGaps and Taxi.Util.ClickerAssistGaps() or {}
    for i = 1, #gaps do
      local g = gaps[i]
      if g == "missing clicker" then return "findClickers" end
      if g == "no warlock" or g == "warlock not nearby" or g == "warlock has Taxi" then
        return "findWarlock"
      end
    end
  end
  if driveShowsBroker(db) then return "broker" end
  return nil
end

local function paintDriveBtnCooldown(btn, baseLabel, extra)
  if not btn then return end
  local now = Taxi.Util.Now()
  local readyAt = btn._readyAt
  local rem = readyAt and (readyAt - now) or 0
  if rem > 0 then
    btn:Disable()
    btn:SetText(string.format("%s (%d)", baseLabel, math.floor(rem)))
  else
    btn._readyAt = nil
    btn:SetText(extra or baseLabel)
    btn:Enable()
  end
end

updateDriveStatus = function(f)
  local bar = f and f.driveStatus
  if not bar then return end
  if f.mode ~= "Drive" or f.settingsOpen then
    bar:Hide()
    if f.driveSubBar then f.driveSubBar:Hide() end
    return
  end
  bar:Show()
  if f.driveSubBar then f.driveSubBar:Show() end

  local zone = Taxi.Util.ZoneText() or "?"
  local db = Taxi.Self.DB and Taxi.Self.DB()
  local ready, reasons = false, {}
  if Taxi.Self.DriveReadyStatus then
    ready, reasons = Taxi.Self.DriveReadyStatus()
  end
  reasons = reasons or {}
  -- Single status line; reason in grey via color escape (FontStrings are one color otherwise).
  local dim = string.format(
    "|cff%02x%02x%02x",
    math.floor(COL.dim[1] * 255 + 0.5),
    math.floor(COL.dim[2] * 255 + 0.5),
    math.floor(COL.dim[3] * 255 + 0.5)
  )

  if ready then
    bar.line:SetText("Status: Ready")
    bar.line:SetTextColor(COL.ready[1], COL.ready[2], COL.ready[3])
  else
    local why = #reasons > 0 and table.concat(reasons, ", ") or nil
    if why then
      bar.line:SetText(string.format("Status: Not Ready %s(%s)|r", dim, why))
    else
      bar.line:SetText("Status: Not Ready")
    end
    bar.line:SetTextColor(COL.blocked[1], COL.blocked[2], COL.blocked[3])
  end
  bar.sub:SetText(zone)
  bar.sub:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])

  local mode = driveActionMode(db)
  bar._driveAction = mode
  local btn = bar.actionBtn
  if not btn then return end
  btn:SetShown(mode ~= nil)
  if not mode then return end

  if mode == "findWarlock" then
    paintDriveBtnCooldown(btn, "Find warlock")
  elseif mode == "findClickers" then
    local n = #(Taxi.Registry.ListNearbyClickers(zone) or {})
    local label = n > 0 and string.format("Find clickers (%d)", n) or "Find clickers"
    paintDriveBtnCooldown(btn, "Find clickers", label)
  else
    -- Broker: always shown while offering; disabled until Ready.
    paintDriveBtnCooldown(btn, "Broker")
    if not ready and not (btn._readyAt and btn._readyAt > (Taxi.Util.Now() or 0)) then
      btn:Disable()
      btn:SetText("Broker")
    end
  end
end

local function startDriveActionCooldown(btn, label)
  if not btn then return end
  local cd = Taxi.FIND_CLICKERS_COOLDOWN or 15
  btn._readyAt = (Taxi.Util.Now() or 0) + cd
  btn._cdAccum = 0
  btn:Disable()
  btn:SetText(string.format("%s (%d)", label or "Broker", math.floor(cd)))
end

function UI.DriveStatusAction()
  local f = UI.frame
  local mode = f and f.driveStatus and f.driveStatus._driveAction
  if mode == "findWarlock" then
    UI.FindWarlock()
  elseif mode == "findClickers" then
    UI.InviteNearbyClickers()
  elseif mode == "broker" then
    UI.PostBroker()
  end
end

local function postTradeAndYell(msg, yelledLabel)
  local chanId, chanName = Taxi.Util.FindTradeServicesChannel()
  if chanId then
    Taxi.Util.SendOutboundChat(msg, "CHANNEL", chanId, chanName or "Trade (Services)")
  elseif Taxi.Util.DebugMockActive and Taxi.Util.DebugMockActive() then
    Taxi.Util.MockLog(string.format('sending "%s" to Trade (Services)', msg))
  else
    print("|cff66ccffTaxi:|r no Trade (Services) channel; yelled only.")
  end
  Taxi.Util.SendOutboundChat(msg, "YELL", nil, yelledLabel or "Yell")
end

function UI.PostBroker()
  local f = UI.frame
  local btn = f and f.driveStatus and f.driveStatus.actionBtn
  if btn and btn._readyAt and (btn._readyAt - (Taxi.Util.Now() or 0)) > 0 then
    return
  end
  local ready = Taxi.Self.DriveReadyStatus and select(1, Taxi.Self.DriveReadyStatus())
  if not ready then
    print("|cff66ccffTaxi:|r not ready to broker.")
    return
  end

  local db = Taxi.Self.DB and Taxi.Self.DB()
  local zone = Taxi.Util.ZoneText() or ""
  local service, dests, price = "summon", zone, Taxi.ASSUMED_PRICE or 5000

  if Taxi.Self.SellPrice then
    price = Taxi.Self.SellPrice()
  elseif db then
    price = tonumber(db.sellPrice) or tonumber(db.summonPrice) or price
  end

  if Taxi.Self.CanSummon and Taxi.Self.CanSummon() and db and db.offerSummon then
    service = "summon"
    dests = zone
  elseif Taxi.Self.CanPortal and Taxi.Self.CanPortal() and db and db.offerPortal then
    service = "port"
    dests = Taxi.Self.EnabledPortals and Taxi.Self.EnabledPortals() or {}
  elseif db and db.offerClicker then
    service = "summon"
    dests = zone
  else
    print("|cff66ccffTaxi:|r nothing to broker.")
    return
  end

  local msg = Taxi.Util.FormatBarkerAsk and Taxi.Util.FormatBarkerAsk(service, dests, price)
  if not msg then
    print("|cff66ccffTaxi:|r no destinations to broker.")
    return
  end

  local chanId, chanName = Taxi.Util.FindTradeServicesChannel()
  if chanId then
    Taxi.Util.SendOutboundChat(msg, "CHANNEL", chanId, chanName or "Trade (Services)")
    print(string.format("|cff66ccffTaxi:|r brokered on %s.", chanName or "Trade (Services)"))
  elseif Taxi.Util.DebugMockActive and Taxi.Util.DebugMockActive() then
    Taxi.Util.MockLog(string.format('sending "%s" to Trade (Services)', msg))
  else
    print("|cff66ccffTaxi:|r no Trade (Services) channel.")
  end

  startDriveActionCooldown(btn, "Broker")
  if f then updateDriveStatus(f) end
end

-- Alias for older call sites.
UI.PostBarker = UI.PostBroker

function UI.FindWarlock()
  local f = UI.frame
  local btn = f and f.driveStatus and f.driveStatus.actionBtn
  if btn and btn._readyAt and (btn._readyAt - (Taxi.Util.Now() or 0)) > 0 then
    return
  end
  local zone = Taxi.Util.ZoneText() or ""
  local msg = Taxi.Util.FormatWarlockNeedAsk and Taxi.Util.FormatWarlockNeedAsk(zone)
    or "Need Warlock for summons."
  postTradeAndYell(msg, "Yell")
  print("|cff66ccffTaxi:|r asked Trade/Yell for a warlock.")
  startDriveActionCooldown(btn, "Find warlock")
  if f then updateDriveStatus(f) end
end

function UI.InviteNearbyClickers()
  local f = UI.frame
  local btn = f and f.driveStatus and f.driveStatus.actionBtn
  if btn and btn._readyAt and (btn._readyAt - (Taxi.Util.Now() or 0)) > 0 then
    return
  end

  local zone = Taxi.Util.ZoneText() or ""
  local need = Taxi.Util.ClickersNeeded and Taxi.Util.ClickersNeeded() or 0
  if need < 1 then
    print("|cff66ccffTaxi:|r party already has enough for summons.")
    startDriveActionCooldown(btn, "Find clickers")
    if f then updateDriveStatus(f) end
    return
  end

  local list = Taxi.Registry.ListNearbyClickers(zone) or {}
  local inviteN = need
  if inviteN > #list then inviteN = #list end

  local tell = Taxi.Util.FormatClickerInviteTell(zone)
  local invited = 0
  for i = 1, inviteN do
    local target = list[i]
    if target and target.name then
      Taxi.Util.InvitePlayer(target.name, tell)
      invited = invited + 1
      print(string.format("|cff66ccffTaxi:|r inviting clicker %s.", target.name))
    end
  end

  local stillNeed = need - invited
  if stillNeed > 0 then
    local db = Taxi.Self.DB and Taxi.Self.DB()
    local clickerPrice = db and tonumber(db.clickerMinPrice) or 1000
    local summonPrice = Taxi.Self.SellPrice and Taxi.Self.SellPrice()
      or (db and tonumber(db.sellPrice))
      or (db and tonumber(db.summonPrice))
      or (Taxi.ASSUMED_PRICE or 5000)
    local toGph = Taxi.Registry.DemandToGph and Taxi.Registry.DemandToGph(zone) or 0
    local est = Taxi.Util.ClickerShareGph(toGph, summonPrice, clickerPrice)
    local msg = Taxi.Util.FormatClickerNeedAsk(clickerPrice, est, stillNeed)
    postTradeAndYell(msg, "Yell")
    if invited == 0 then
      print("|cff66ccffTaxi:|r no nearby Taxi clickers — asked Trade/Yell.")
    else
      print(string.format("|cff66ccffTaxi:|r invited %d, asking for %d more.", invited, stillNeed))
    end
  end

  startDriveActionCooldown(btn, "Find clickers")
  if f then updateDriveStatus(f) end
end

local function inviteBuyerFromQueue(entry)
  if not entry or not entry.name or entry.self then return end
  local ready, service, reason = false, "summon", nil
  if Taxi.Self.CanInviteBuyer then
    ready, service, reason = Taxi.Self.CanInviteBuyer(entry)
  end
  if not ready then
    print(string.format("|cff66ccffTaxi:|r cannot invite (%s).", reason or "not ready"))
    return
  end
  service = service or "summon"
  local db = Taxi.Self.DB and Taxi.Self.DB()
  local price = Taxi.Self.SellPrice and Taxi.Self.SellPrice()
    or (db and tonumber(db.sellPrice))
    or (db and tonumber(db.summonPrice))
    or nil
  local tell = Taxi.Util.FormatBuyerInviteTell(entry, service, price)
  Taxi.Util.InvitePlayer(entry.name, tell)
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

  -- Addon + Ready glyphs (far right; headers label both on every tab).
  row.status = row:CreateTexture(nil, "ARTWORK")
  row.status:SetSize(14, 14)
  row.status:SetPoint("CENTER", row, "LEFT", COLS.status.x + COLS.status.w / 2, 0)
  row.status:Hide()

  row.readyIcon = row:CreateTexture(nil, "ARTWORK")
  row.readyIcon:SetSize(14, 14)
  row.readyIcon:SetPoint("CENTER", row, "LEFT", COLS.ready.x + COLS.ready.w / 2, 0)
  row.readyIcon:Hide()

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

  row.inviteBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
  row.inviteBtn:SetSize(COLS.invite.w - 4, 18)
  row.inviteBtn:SetPoint("LEFT", row, "LEFT", COLS.invite.x, 0)
  row.inviteBtn:SetText("Invite")
  row.inviteBtn:Hide()
  row.inviteBtn:SetScript("OnClick", function(self)
    local entry = self:GetParent() and self:GetParent().entry
    if entry then inviteBuyerFromQueue(entry) end
  end)
  row.inviteBtn:SetScript("OnEnter", function(self)
    local reason = self._disableReason
    if reason and reason ~= "" then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(reason)
      GameTooltip:Show()
    end
  end)
  row.inviteBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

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
    if shift and Taxi.Debug and Taxi.Debug.Active and Taxi.Debug.Active() then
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
    -- Drive queue: row click whispers; Invite button sends tell + party invite.
    ChatFrame_OpenChat("/w " .. entry.name .. " ")
  end)
  row.index = index
  parent.rows[index] = row
  return row
end

local function isAssumedPrice(entry)
  return entry.assumedPrice or entry.source == Taxi.SOURCES.PROSPECT
end

--- Dest lists soft-summon clickers as taxis: show assumed summon price, not clicker min.
local function destListPrice(entry)
  if entry and entry.role == Taxi.ROLES.CLICKER then
    return Taxi.ASSUMED_PRICE or 5000, true
  end
  return entry and entry.price, isAssumedPrice(entry)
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
  local buyersMode = mode == "buyers" or mode == "queue"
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

    local paintMode = mode
    if mode == "queue" then
      paintMode = "buyers"
    end
    paintStatus(row.status, entryAddonKind(entry, paintMode))
    paintStatus(row.readyIcon, entryAvailableKind(entry, paintMode) or entryReadyKind(entry, paintMode))

    if row.inviteBtn then
      if mode == "queue" then
        row.inviteBtn:Show()
        local ready, _, reason = false, nil, "not ready"
        if Taxi.Self and Taxi.Self.CanInviteBuyer then
          ready, _, reason = Taxi.Self.CanInviteBuyer(entry)
        end
        row.inviteBtn._disableReason = ready and nil or (reason or "not ready")
        if ready then
          row.inviteBtn:Enable()
        else
          row.inviteBtn:Disable()
        end
      else
        row.inviteBtn:Hide()
        row.inviteBtn._disableReason = nil
      end
    end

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
    elseif mode == "dest" then
      local price, assumed = destListPrice(entry)
      setPriceCell(row.price, price, assumed, entry.tips)
      row.fromCol:Hide()
      row.toCol:Hide()
      row.toGph:Hide()
      row.location:Show()
      row.location:ClearAllPoints()
      row.location:SetPoint("LEFT", row, "LEFT", COLS.location.x, 0)
      row.location:SetWidth(COLS.location.w)
      row.location:SetText(locationLabel(entry))
    elseif mode == "summons" then
      setPriceCell(row.price, entry.price, isAssumedPrice(entry), entry.tips)
      row.fromCol:Hide()
      row.toGph:Hide()
      row.location:Show()
      row.location:ClearAllPoints()
      row.location:SetPoint("LEFT", row, "LEFT", COLS.from.x, 0)
      row.location:SetWidth(COLS.from.w)
      row.location:SetText(locationLabel(entry))
      row.toCol:Show()
      row.toCol:SetText(Taxi.Util.EntrySummonDest(entry) or "-")
    else
      -- Clickers: Name, Price, Location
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
    local hidden = content.rows[i]
    hidden:Hide()
    if hidden.inviteBtn then hidden.inviteBtn:Hide() end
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
  updateWhoFooter(f)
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
  local buyers = mode == "buyers" or mode == "queue"
  local queue = mode == "queue"
  local demand = mode == "demand"
  local portals = mode == "portals"
  local summons = mode == "summons"
  if f.headerStatus then f.headerStatus:SetShown(showsAddonColumn(mode)) end
  if f.headerReady then
    local showRight = (not queue) and (showsReadyColumn(mode) or showsAvailableColumn(mode))
    f.headerReady:SetShown(showRight)
    if showRight then
      f.headerReady:SetText(showsAvailableColumn(mode) and "Available" or "Ready")
    end
  end
  if f.headerInvite then f.headerInvite:SetShown(queue) end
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
  -- Location on Dest + Warlocks/Mages/Clickers (not Buyers/Queue/Demand).
  if f.headerLocation then
    if portals or summons then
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
    elseif summons then
      f.headerTo:SetText("Summoning to")
      f.headerTo:Show()
    elseif buyers then
      f.headerTo:SetText("To")
      f.headerTo:Show()
    else
      f.headerTo:Hide()
    end
  end
end

--- Prefer summoner/porter over clicker when the same player appears twice.
local function destRoleRank(entry)
  if not entry then return 9 end
  if entry.role == Taxi.ROLES.WARLOCK then return 1 end
  if entry.role == Taxi.ROLES.MAGE then return 2 end
  if entry.role == Taxi.ROLES.CLICKER then return 3 end
  return 9
end

--- Known registry taxis first, then /who potentials (deduped by name).
--- Warlock+clicker for the same name → keep the warlock.
local function mergeDestEntries(confirmed, prospects)
  local out = {}
  local byName = {}
  for _, group in ipairs({ confirmed or {}, prospects or {} }) do
    for _, entry in ipairs(group) do
      local k = (entry.name or ""):lower()
      if k ~= "" then
        local prev = byName[k]
        if not prev then
          byName[k] = entry
          out[#out + 1] = entry
        elseif destRoleRank(entry) < destRoleRank(prev) then
          byName[k] = entry
          for i = 1, #out do
            if out[i] == prev then
              out[i] = entry
              break
            end
          end
        end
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
  -- Locks/clickers: crow-flies flight-hub distance breaks ties (Ratchet before Org).
  local here = Taxi.Util.ZoneText()
  local flight = Taxi.FlightPaths
  for i = 1, #list do
    local e = list[i]
    e._locScore = Taxi.Destinations.DestLocationScore(e, place, here)
    e._destRank = destRank(e)
    e._flightDist = math.huge
    if e.role ~= Taxi.ROLES.MAGE and flight and flight.DestHubDistance then
      local loc = Taxi.Util.EntryLocation(e) or e.zone or e.from
      local d = flight.DestHubDistance(loc, place)
      if d then e._flightDist = d end
    end
    -- Tips sort as 0 copper (cheapest) on Dest.
    -- Soft-summon clickers sort by assumed fare, not clicker min price.
    if e.tips then
      e._sortPrice = 0
    elseif e.role == Taxi.ROLES.CLICKER then
      e._sortPrice = Taxi.ASSUMED_PRICE or 5000
    else
      e._sortPrice = tonumber(e.price) or math.huge
    end
  end
  table.sort(list, function(a, b)
    if a._locScore ~= b._locScore then return a._locScore < b._locScore end
    if a._destRank ~= b._destRank then return a._destRank < b._destRank end
    if a._flightDist ~= b._flightDist then return a._flightDist < b._flightDist end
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

--- Best Dest-row seller showing Ready (addon ready or known chat seller).
local function findReadyDestSeller(place)
  if not place then return nil end
  local list = destList(place)
  local me = Taxi.Util.PlayerName()
  local meLower = me and me:lower() or nil
  for i = 1, #list do
    local entry = list[i]
    if entry and entry.name and not entry.self and not entry.demand
        and entryReadyKind(entry, "dest") == "ready" then
      if not meLower or entry.name:lower() ~= meLower then
        return entry
      end
    end
  end
  return nil
end

--- Whisper a ready seller, or post WTB on Trade (Services) when none are ready.
whisperReadyDestSeller = function(place)
  if not place or not place.name then return end
  local seller = findReadyDestSeller(place)
  if seller then
    local msg = Taxi.Util.FormatDestRequestTell(seller, place.name)
    if not msg or msg == "" then return end
    Taxi.Util.RequestInviteFrom(seller.name)
    Taxi.Util.SendOutboundChat(msg, "WHISPER", seller.name, seller.name)
    return
  end
  local msg = Taxi.Util.FormatDestTradeAsk(place.name)
  if not msg or msg == "" then return end
  local chanId, chanName = Taxi.Util.FindTradeServicesChannel()
  if not chanId then
    if Taxi.Util.DebugMockActive() then
      Taxi.Util.MockLog(string.format('sending "%s" to Trade (Services)', msg))
    end
    return
  end
  Taxi.Util.SendOutboundChat(msg, "CHANNEL", chanId, chanName or "Trade (Services)")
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

updateWhoFooter = function(f)
  f = f or UI.frame
  if not f or not f.footer then return end
  if Taxi.Prospects and Taxi.Prospects.WhoReadyStatusText then
    f.footer:SetText(Taxi.Prospects.WhoReadyStatusText())
  else
    f.footer:SetText("/who ready")
  end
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
  updateWhoFooter(f)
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
  if not isRideMode(f) or f.settingsOpen or not f.selectedPlace then return end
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
  if not isRideMode(f) or f.settingsOpen then return end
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

local function layoutSettingsPanel(me)
  if not me or not me._layoutRows then return end
  local canSummon = Taxi.Self.CanSummon and Taxi.Self.CanSummon()
  local canPortal = Taxi.Self.CanPortal and Taxi.Self.CanPortal()
  local factionCities = {}
  if Taxi.Util.FactionCapitals then
    for _, name in ipairs(Taxi.Util.FactionCapitals()) do
      factionCities[name] = true
    end
  end

  local y = -4
  local PRICE_X = 280
  local function placeToggle(cb, label, yy)
    cb:ClearAllPoints()
    cb:SetPoint("TOPLEFT", me, "TOPLEFT", 0, yy - 3)
    cb:Show()
    if label then
      label:ClearAllPoints()
      label:SetPoint("LEFT", cb, "RIGHT", 8, 0)
      label:Show()
    end
  end
  local function placeEdit(edit, coin, yy)
    if not edit then return end
    edit:ClearAllPoints()
    edit:SetPoint("LEFT", me, "TOPLEFT", PRICE_X, yy - 12)
    edit:Show()
    if coin then
      coin:ClearAllPoints()
      coin:SetPoint("LEFT", edit, "RIGHT", 4, 0)
      coin:Show()
    end
  end
  local function hideAll(w)
    for _, v in pairs(w) do
      if v and v.Hide then v:Hide() end
    end
  end

  for _, row in ipairs(me._layoutRows) do
    local w = row.widgets
    if row.kind == "section" then
      w.label:ClearAllPoints()
      w.label:SetPoint("TOPLEFT", me, "TOPLEFT", 0, y)
      w.label:Show()
      y = y - 22
    elseif row.kind == "offer" then
      local show = true
      if w.toggle._field == "offerSummon" then show = canSummon end
      if w.toggle._field == "offerPortal" then show = canPortal end
      if show then
        placeToggle(w.toggle, w.label, y)
        placeEdit(w.edit, w.coin, y)
        y = y - 28
      else
        hideAll(w)
        if w.toggle then w.toggle:Hide() end
        if w.label then w.label:Hide() end
        if w.edit then w.edit:Hide() end
        if w.coin then w.coin:Hide() end
      end
    elseif row.kind == "toggle" then
      placeToggle(w.toggle, w.label, y)
      y = y - 28
    elseif row.kind == "price" then
      w.label:ClearAllPoints()
      w.label:SetPoint("TOPLEFT", me, "TOPLEFT", 4, y - 4)
      w.label:Show()
      placeEdit(w.edit, w.coin, y)
      y = y - 28
    elseif row.kind == "portalLabel" then
      if canPortal then
        w.label:ClearAllPoints()
        w.label:SetPoint("TOPLEFT", me, "TOPLEFT", 20, y)
        w.label:Show()
        y = y - 18
      else
        w.label:Hide()
      end
    elseif row.kind == "portalCities" then
      if canPortal then
        local colN = 0
        local rowY = y
        for _, city in ipairs(w.cities) do
          local allowed = factionCities[city.city]
          if allowed then
            local cx = (colN % 3) * 180
            local cy = rowY - math.floor(colN / 3) * 24
            city.toggle:ClearAllPoints()
            city.toggle:SetPoint("TOPLEFT", me, "TOPLEFT", 20 + cx, cy - 2)
            city.toggle:Show()
            city.label:ClearAllPoints()
            city.label:SetPoint("LEFT", city.toggle, "RIGHT", 6, 0)
            city.label:Show()
            colN = colN + 1
          else
            city.toggle:Hide()
            city.label:Hide()
          end
        end
        y = rowY - math.ceil(math.max(colN, 1) / 3) * 24 - 4
      else
        for _, city in ipairs(w.cities) do
          city.toggle:Hide()
          city.label:Hide()
        end
      end
    end
  end
end

local function syncSettingsPanel(f)
  local db = Taxi.Self.DB()
  local function syncCheck(field)
    local cb = f.me["check_" .. field]
    if not cb then return end
    cb:SetChecked(db[field] and true or false, true)
  end
  syncCheck("offerSummon")
  syncCheck("offerPortal")
  syncCheck("offerClicker")
  syncCheck("pauseInDungeon")
  if f.me.price_sellPrice then
    f.me.price_sellPrice:SetText(copperToSilverEdit(db.sellPrice))
  end
  if f.me.price_clickerMinPrice then
    f.me.price_clickerMinPrice:SetText(copperToSilverEdit(db.clickerMinPrice))
  end
  if f.me.price_tipPrice then
    f.me.price_tipPrice:SetText(copperToSilverEdit(db.tipPrice))
  end

  local cities = db.portalCities or {}
  for city, cb in pairs(f.me.portalCityChecks or {}) do
    cb:SetChecked(cities[city] ~= false, true)
  end

  layoutSettingsPanel(f.me)
end

function UI.Refresh()
  if not UI.frame or not UI.frame:IsShown() then return end
  dirtyScheduled = false
  local f = UI.frame
  if not f.mode then
    local mode, sub = loadSavedMode()
    f.mode = mode
    f.driveSub = sub
  end
  UI.PaintTabs()
  UI.UpdateVersionLabel(f)

  if f.settingsOpen then
    f.panel:Hide()
    f.searchBar:Hide()
    if f.requestBar then f.requestBar:Hide() end
    if f.driveStatus then f.driveStatus:Hide() end
    if f.driveSubBar then f.driveSubBar:Hide() end
    HideSuggestions(f)
    f.me:Show()
    f.hint:Hide()
    syncSettingsPanel(f)
    updateWhoFooter(f)
    return
  end

  f.me:Hide()
  f.panel:Show()
  f.hint:Show()

  if isRideMode(f) then
    if f.driveStatus then f.driveStatus:Hide() end
    if f.driveSubBar then f.driveSubBar:Hide() end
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
      updateWhoFooter(f)
      return
    end
    local list, scanning, awaiting, rateLimited, confirmedN, prospectN = destList(f.selectedPlace)
    fillDestList(f, list, scanning, awaiting, rateLimited, confirmedN, prospectN)
    return
  end

  -- Drive mode
  f.searchBar:Hide()
  if f.requestBar then f.requestBar:Hide() end
  HideSuggestions(f)
  updateDriveStatus(f)
  local driveTop = -72 - DRIVE_STATUS_H - 2 - DRIVE_SUB_H - 4
  f.panel:ClearAllPoints()
  f.panel:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, driveTop)
  f.panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 28)

  local sub = f.driveSub or "queue"
  if sub == "demand" then
    updateListHeaders(f, "demand")
    fillList(f, Taxi.Registry.ListDemand(), "no demand yet", "demand")
    f.hint:SetText("demand by place · gold/hr")
    return
  end

  local role = driveSubRole(sub)
  local listMode = driveSubListMode(sub)
  if role and listMode then
    updateListHeaders(f, listMode)
    local list = Taxi.Registry.ListOnTheRoad(role) or {}
    local empty = sub == "warlocks" and "no warlocks yet"
      or sub == "mages" and "no mages yet"
      or "no clickers yet"
    fillList(f, list, empty, listMode)
    f.hint:SetText("hover for message | click whisper | right-click /who")
    return
  end

  if sub == "riders" then
    updateListHeaders(f, "buyers")
    fillList(f, Taxi.Registry.List(Taxi.ROLES.BUYER) or {}, "no riders yet", "buyers")
    f.hint:SetText("hover for message | click whisper | right-click /who")
    return
  end

  -- Queue (default): matching riders for invite
  updateListHeaders(f, "queue")
  local buyers = Taxi.Registry.ListMatchingBuyers(driverMatchCtx())
  fillList(f, buyers, "no matching riders nearby", "queue")
  f.hint:SetText("Invite sends tell + party invite · click row to whisper · right-click /who")
end

function UI.RefreshDemand()
  if not UI.frame or not UI.frame:IsShown() then return end
  local f = UI.frame
  if f.mode ~= "Drive" or f.driveSub ~= "demand" or f.settingsOpen then return end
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

--- Re-open TaxiFrame after reload/login if it was open when last hidden/saved.
function UI.RestoreIfOpen()
  local db = Taxi.Self and Taxi.Self.DB and Taxi.Self.DB()
  if not db or not db.uiOpen then return end
  UI.Open()
end

function UI.Open(tab)
  local f = EnsureFrame()
  if tab then
    -- Map legacy tab names onto Ride/Drive (+ settings / subviews).
    if tab == "Dest" or tab == "Ride" then
      f.mode = "Ride"
      f.settingsOpen = false
    elseif tab == "Drive" then
      f.mode = "Drive"
      f.settingsOpen = false
    elseif tab == "Settings" then
      f.settingsOpen = true
    elseif tab == "Demand" then
      f.mode = "Drive"
      f.driveSub = "demand"
      f.settingsOpen = false
    elseif tab == "Queue" then
      f.mode = "Drive"
      f.driveSub = "queue"
      f.settingsOpen = false
    elseif tab == "Buyers" or tab == "Riders" or tab == "riders" then
      f.mode = "Drive"
      f.driveSub = "riders"
      f.settingsOpen = false
    elseif tab == "Summons" or tab == "Warlocks" or tab == "warlocks"
        or tab == "road" or tab == "Drivers" then
      f.mode = "Drive"
      f.driveSub = "warlocks"
      f.settingsOpen = false
    elseif tab == "Portals" or tab == "Mages" or tab == "mages" then
      f.mode = "Drive"
      f.driveSub = "mages"
      f.settingsOpen = false
    elseif tab == "Clickers" or tab == "clickers" then
      f.mode = "Drive"
      f.driveSub = "clickers"
      f.settingsOpen = false
    end
    persistMode(f)
  end
  f:Show()
  UI.Refresh()
end

--- /taxi debug — local-only class/level/mats/party overrides; mutes addon channel.
local debugFrame
local function paintDebug(f)
  if not f or not Taxi.Debug or not Taxi.Debug.Active() then return end
  local d = Taxi.Debug.Get()
  local class = d.class or "?"
  local faction = d.faction or "?"
  for _, btn in ipairs(f.classBtns or {}) do
    local on = btn.classFile == class
    btn:SetNormalFontObject(on and "GameFontHighlight" or "GameFontDisable")
    if btn.bg then
      local c = on and COL.tabOnBg or COL.tabOffBg
      btn.bg:SetColorTexture(c[1], c[2], c[3], 1)
    end
  end
  for _, btn in ipairs(f.factionBtns or {}) do
    local on = btn.faction == faction
    btn:SetNormalFontObject(on and "GameFontHighlight" or "GameFontDisable")
    if btn.bg then
      local c = on and COL.tabOnBg or COL.tabOffBg
      btn.bg:SetColorTexture(c[1], c[2], c[3], 1)
    end
  end
  if f.levelEdit and not f.levelEdit:HasFocus() then
    f.levelEdit:SetText(tostring(d.level or ""))
  end
  if f.matsCheck then f.matsCheck:SetChecked(d.hasMats and true or false) end
  if f.partyCheck then f.partyCheck:SetChecked(d.hasParty and true or false) end
  if f.fullCheck then f.fullCheck:SetChecked(d.partyFull and true or false) end
  if f.updateCheck then f.updateCheck:SetChecked(d.updateAvailable and true or false) end
  if f.economyRow then
    local can = Taxi.Util.CanDetectReagentEconomy and Taxi.Util.CanDetectReagentEconomy()
    f.economyRow:SetShown(can and true or false)
    if can and f.economyCheck then
      f.economyCheck:SetChecked(d.reagentEconomy and true or false)
    end
  end
  local snap = Taxi.Self and Taxi.Self.Snapshot and Taxi.Self.Snapshot()
  local ready = false
  if snap and snap.roles then
    for _, r in ipairs(snap.roles) do
      if r.ready then ready = true; break end
    end
  end
  if f.status then
    local economyBit = ""
    if Taxi.Util.CanDetectReagentEconomy and Taxi.Util.CanDetectReagentEconomy() then
      economyBit = string.format("  reagentEconomy=%s", d.reagentEconomy and "yes" or "no")
    end
    f.status:SetText(string.format(
      "Local preview — channel MUTED\nclass=%s  faction=%s  level=%s  mats=%s  party=%d%s  ready=%s  update=%s%s",
      class,
      faction,
      tostring(d.level or "?"),
      d.hasMats and "yes" or "no",
      Taxi.Util.PartySameZoneCount(),
      d.partyFull and " (full)" or "",
      ready and "yes" or "no",
      (Taxi.Util.UpdateAvailable and Taxi.Util.UpdateAvailable()) and "yes" or "no",
      economyBit
    ))
  end
end

local whoCmdFrame
local function showWhoCmdDialog(cmd, titleText)
  if type(cmd) ~= "string" or cmd == "" then return end
  if not whoCmdFrame then
    local f = CreateFrame("Frame", "TaxiWhoCmdDump", UIParent)
    f:SetSize(420, 120)
    f:SetPoint("CENTER")
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    solid(f, COL.bg[1], COL.bg[2], COL.bg[3], COL.bg[4])
    border(f, 1)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -10)
    title:SetTextColor(COL.title[1], COL.title[2], COL.title[3])
    f.title = title
    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    hint:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
    hint:SetText("Select text and Ctrl+C to copy")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() f:Hide() end)
    local edit = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    edit:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 4, -48)
    edit:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -48)
    edit:SetHeight(24)
    edit:SetAutoFocus(true)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus(); f:Hide() end)
    f.edit = edit
    whoCmdFrame = f
  end
  whoCmdFrame.title:SetText(titleText or "/who command")
  whoCmdFrame.edit:SetText(cmd)
  whoCmdFrame.edit:HighlightText()
  whoCmdFrame.edit:SetFocus()
  whoCmdFrame:Show()
  whoCmdFrame:Raise()
end

local function whoLogSummary(row)
  if not row then return "?" end
  local kind = row.kind or "?"
  if kind == "send" then
    return string.format("SEND  %s", row.filter or row.cmd or "")
  end
  if kind == "results" then
    local gap = row.successGap and string.format("  +%.2fs", row.successGap) or ""
    return string.format("RESULT  %d hit(s)%s%s", row.n or 0, gap, row.place and ("  " .. row.place) or "")
  end
  if kind == "rateLimited" then
    return string.format("RATE LIMITED  %.1fs%s", row.wait or 0, row.place and ("  " .. row.place) or "")
  end
  if kind == "deferred" then
    return string.format("DEFER  %.1fs  %s", row.wait or 0, row.filter or "")
  end
  return kind
end

local function whoSuccessStatsText()
  local stats = Taxi.Debug and Taxi.Debug.WhoSuccessStats and Taxi.Debug.WhoSuccessStats()
  if not stats or not stats.minGap then
    return "Min success gap: —  (right-click who, then spam another)"
  end
  return string.format(
    "Min success gap: %.2fs  ·  last %.2fs  ·  %d sample%s",
    stats.minGap,
    stats.lastGap or stats.minGap,
    stats.gaps or 0,
    (stats.gaps or 0) == 1 and "" or "s"
  )
end

local function paintDebugWho(f)
  if not f or not f.whoRows then return end
  if f.whoStats then
    f.whoStats:SetText(whoSuccessStatsText())
    if Taxi.Debug and Taxi.Debug.WhoSuccessStats then
      local stats = Taxi.Debug.WhoSuccessStats()
      if stats and stats.minGap then
        f.whoStats:SetTextColor(COL.ready[1], COL.ready[2], COL.ready[3])
      else
        f.whoStats:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
      end
    end
  end
  local log = Taxi.Debug and Taxi.Debug.WhoLog and Taxi.Debug.WhoLog() or {}
  local n = #log
  f.whoEmpty:SetShown(n == 0)
  for i, rowBtn in ipairs(f.whoRows) do
    local entry = log[n - i + 1] -- newest first
    if entry then
      rowBtn:Show()
      rowBtn.entry = entry
      rowBtn.fs:SetText(whoLogSummary(entry))
      if entry.kind == "rateLimited" then
        rowBtn.fs:SetTextColor(COL.blocked[1], COL.blocked[2], COL.blocked[3])
      elseif entry.kind == "deferred" then
        rowBtn.fs:SetTextColor(COL.wait[1], COL.wait[2], COL.wait[3])
      elseif entry.kind == "results" then
        rowBtn.fs:SetTextColor(COL.ready[1], COL.ready[2], COL.ready[3])
      else
        rowBtn.fs:SetTextColor(COL.body[1], COL.body[2], COL.body[3])
      end
    else
      rowBtn:Hide()
      rowBtn.entry = nil
    end
  end
  local height = math.max(1, math.min(n, #f.whoRows)) * 20
  f.whoContent:SetHeight(height)
end

local function commsLogSummary(row)
  if not row then return "?" end
  local tag = row.dir == "out" and (row.muted and "OUT*" or "OUT ") or "IN  "
  local who = ""
  if row.dir == "in" and row.sender then
    who = "  " .. tostring(row.sender)
  elseif row.kind then
    who = "  " .. tostring(row.kind)
  end
  local body = row.body or ""
  if #body > 48 then
    body = body:sub(1, 45) .. "…"
  end
  return string.format("%s%s  %s", tag, who, body)
end

local function paintDebugComms(f)
  if not f or not f.commsRows then return end
  local log = Taxi.Debug and Taxi.Debug.CommsLog and Taxi.Debug.CommsLog() or {}
  local n = #log
  f.commsEmpty:SetShown(n == 0)
  for i, rowBtn in ipairs(f.commsRows) do
    local entry = log[n - i + 1] -- newest first
    if entry then
      rowBtn:Show()
      rowBtn.entry = entry
      rowBtn.fs:SetText(commsLogSummary(entry))
      if entry.dir == "out" then
        if entry.muted then
          rowBtn.fs:SetTextColor(COL.wait[1], COL.wait[2], COL.wait[3])
        else
          rowBtn.fs:SetTextColor(COL.accent[1], COL.accent[2], COL.accent[3])
        end
      else
        rowBtn.fs:SetTextColor(COL.ready[1], COL.ready[2], COL.ready[3])
      end
    else
      rowBtn:Hide()
      rowBtn.entry = nil
    end
  end
  local height = math.max(1, math.min(n, #f.commsRows)) * 20
  f.commsContent:SetHeight(height)
end

local function setDebugTab(f, tab)
  f.debugTab = tab
  if f.youPanel then f.youPanel:SetShown(tab == "you") end
  if f.whoPanel then f.whoPanel:SetShown(tab == "who") end
  if f.commsPanel then f.commsPanel:SetShown(tab == "comms") end
  for id, btn in pairs(f.debugTabs or {}) do
    local on = id == tab
    if on then
      btn.bg:SetColorTexture(COL.tabOnBg[1], COL.tabOnBg[2], COL.tabOnBg[3], 1)
      btn.fs:SetTextColor(COL.tabOn[1], COL.tabOn[2], COL.tabOn[3])
    else
      btn.bg:SetColorTexture(COL.tabOffBg[1], COL.tabOffBg[2], COL.tabOffBg[3], 1)
      btn.fs:SetTextColor(COL.tabOff[1], COL.tabOff[2], COL.tabOff[3])
    end
  end
  if tab == "who" then
    paintDebugWho(f)
  elseif tab == "comms" then
    paintDebugComms(f)
  else
    paintDebug(f)
  end
end

function UI.RefreshDebug()
  if debugFrame and debugFrame:IsShown() then
    if debugFrame.debugTab == "who" then
      paintDebugWho(debugFrame)
    elseif debugFrame.debugTab == "comms" then
      paintDebugComms(debugFrame)
    else
      paintDebug(debugFrame)
    end
  end
end

function UI.RefreshDebugWho()
  if debugFrame and debugFrame:IsShown() and debugFrame.debugTab == "who" then
    paintDebugWho(debugFrame)
  end
end

function UI.RefreshDebugComms()
  if debugFrame and debugFrame:IsShown() and debugFrame.debugTab == "comms" then
    paintDebugComms(debugFrame)
  end
end

function UI.OpenDebug()
  if not Taxi.Debug then return end
  if not debugFrame then
    local f = CreateFrame("Frame", "TaxiDebugFrame", UIParent)
    f:SetSize(420, 540)
    f:SetPoint("CENTER", UIParent, "CENTER", 80, 40)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:SetScript("OnHide", function()
      if Taxi.Debug and Taxi.Debug.Active() then
        Taxi.Debug.Exit()
      end
    end)
    f:SetScript("OnShow", function()
      if Taxi.Debug and not Taxi.Debug.Active() then
        Taxi.Debug.Enter()
      end
      setDebugTab(f, f.debugTab or "you")
    end)
    solid(f, COL.bg[1], COL.bg[2], COL.bg[3], COL.bg[4])
    border(f, 1)

    local DEBUG_TITLE_H = 48
    local titleBar = CreateFrame("Frame", nil, f)
    titleBar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    titleBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    titleBar:SetHeight(DEBUG_TITLE_H)
    titleBar:EnableMouse(true)
    titleBar:RegisterForDrag("LeftButton")
    titleBar:SetScript("OnDragStart", function() f:StartMoving() end)
    titleBar:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    solid(titleBar, 0.08, 0.09, 0.11, 1)

    local title = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", titleBar, "TOPLEFT", PAD, -8)
    title:SetPoint("RIGHT", titleBar, "RIGHT", -36, 0)
    title:SetJustifyH("LEFT")
    title:SetTextColor(COL.title[1], COL.title[2], COL.title[3])
    title:SetText("Taxi Cab debug")

    local hint = titleBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    hint:SetPoint("RIGHT", titleBar, "RIGHT", -36, 0)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
    hint:SetText("Local only — channel muted. Close to exit.")

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -6)
    close:SetScript("OnClick", function() f:Hide() end)

    local tabBar = CreateFrame("Frame", nil, f)
    tabBar:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(DEBUG_TITLE_H + 6))
    tabBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -(DEBUG_TITLE_H + 6))
    tabBar:SetHeight(22)
    f.debugTabs = {}
    for i, info in ipairs({
      { id = "you", label = "You" },
      { id = "who", label = "Who" },
      { id = "comms", label = "Comms" },
    }) do
      local btn = CreateFrame("Button", nil, tabBar)
      btn:SetSize(72, 22)
      btn:SetPoint("LEFT", tabBar, "LEFT", (i - 1) * 76, 0)
      btn.bg = solid(btn, COL.tabOffBg[1], COL.tabOffBg[2], COL.tabOffBg[3], 1)
      btn.fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      btn.fs:SetPoint("CENTER")
      btn.fs:SetText(info.label)
      btn:SetScript("OnClick", function() setDebugTab(f, info.id) end)
      f.debugTabs[info.id] = btn
    end

    local panelTop = DEBUG_TITLE_H + 6 + 22 + 6 -- title + gap + tabs + gap
    local you = CreateFrame("Frame", nil, f)
    you:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -panelTop)
    you:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 8)
    f.youPanel = you

    local y = -4
    local classLabel = you:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    classLabel:SetPoint("TOPLEFT", you, "TOPLEFT", PAD, y)
    classLabel:SetTextColor(COL.header[1], COL.header[2], COL.header[3])
    classLabel:SetText("Class")
    y = y - 20

    f.classBtns = {}
    local classes = {
      { "Warlock", "WARLOCK" },
      { "Mage", "MAGE" },
      { "Warrior", "WARRIOR" },
    }
    local x = PAD
    for _, row in ipairs(classes) do
      local btn = CreateFrame("Button", nil, you)
      btn:SetSize(90, 22)
      btn:SetPoint("TOPLEFT", you, "TOPLEFT", x, y)
      btn.bg = solid(btn, COL.tabOffBg[1], COL.tabOffBg[2], COL.tabOffBg[3], 1)
      btn:SetNormalFontObject("GameFontDisable")
      btn:SetText(row[1])
      btn.classFile = row[2]
      btn:SetScript("OnClick", function(self)
        Taxi.Debug.SetClass(self.classFile)
      end)
      f.classBtns[#f.classBtns + 1] = btn
      x = x + 96
    end
    y = y - 28

    local factionLabel = you:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    factionLabel:SetPoint("TOPLEFT", you, "TOPLEFT", PAD, y)
    factionLabel:SetTextColor(COL.header[1], COL.header[2], COL.header[3])
    factionLabel:SetText("Faction")
    y = y - 20

    f.factionBtns = {}
    local factions = { "Horde", "Alliance" }
    x = PAD
    for _, name in ipairs(factions) do
      local btn = CreateFrame("Button", nil, you)
      btn:SetSize(90, 22)
      btn:SetPoint("TOPLEFT", you, "TOPLEFT", x, y)
      btn.bg = solid(btn, COL.tabOffBg[1], COL.tabOffBg[2], COL.tabOffBg[3], 1)
      btn:SetNormalFontObject("GameFontDisable")
      btn:SetText(name)
      btn.faction = name
      btn:SetScript("OnClick", function(self)
        Taxi.Debug.SetFaction(self.faction)
      end)
      f.factionBtns[#f.factionBtns + 1] = btn
      x = x + 96
    end
    y = y - 28

    local levelLabel = you:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    levelLabel:SetPoint("TOPLEFT", you, "TOPLEFT", PAD, y)
    levelLabel:SetTextColor(COL.header[1], COL.header[2], COL.header[3])
    levelLabel:SetText("Level")

    local levelEdit = CreateFrame("EditBox", "TaxiDebugLevel", you, "InputBoxTemplate")
    levelEdit:SetSize(50, 20)
    levelEdit:SetPoint("LEFT", levelLabel, "RIGHT", 12, 0)
    levelEdit:SetAutoFocus(false)
    levelEdit:SetMaxLetters(2)
    levelEdit:SetNumeric(true)
    levelEdit:SetScript("OnEnterPressed", function(self)
      Taxi.Debug.SetLevel(self:GetText())
      self:ClearFocus()
    end)
    levelEdit:SetScript("OnEditFocusLost", function(self)
      Taxi.Debug.SetLevel(self:GetText())
    end)
    f.levelEdit = levelEdit
    y = y - 26

    local function addCheck(label, onClick)
      local cb = CreateFrame("CheckButton", nil, you, "UICheckButtonTemplate")
      cb:SetPoint("TOPLEFT", you, "TOPLEFT", PAD - 4, y)
      cb:SetScript("OnClick", function(self)
        onClick(self:GetChecked())
      end)
      local fs = you:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
      fs:SetTextColor(COL.body[1], COL.body[2], COL.body[3])
      fs:SetText(label)
      y = y - 24
      return cb
    end

    f.matsCheck = addCheck("Has mats (shard / portal rune)", function(on)
      Taxi.Debug.SetHasMats(on)
    end)
    f.partyCheck = addCheck("Has party (3 in zone / soft-summon)", function(on)
      Taxi.Debug.SetHasParty(on)
    end)
    f.fullCheck = addCheck("Party full (5/5)", function(on)
      Taxi.Debug.SetPartyFull(on)
    end)
    f.updateCheck = addCheck("Update available (title badge)", function(on)
      Taxi.Debug.SetUpdateAvailable(on)
    end)

    local economyRow = CreateFrame("Frame", nil, you)
    economyRow:SetPoint("TOPLEFT", you, "TOPLEFT", PAD - 4, y)
    economyRow:SetSize(340, 24)
    local economy = CreateFrame("CheckButton", nil, economyRow, "UICheckButtonTemplate")
    economy:SetPoint("LEFT", economyRow, "LEFT", 0, 0)
    economy:SetScript("OnClick", function(self)
      Taxi.Debug.SetReagentEconomy(self:GetChecked())
    end)
    local economyLabel = economyRow:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    economyLabel:SetPoint("LEFT", economy, "RIGHT", 2, 0)
    economyLabel:SetTextColor(COL.body[1], COL.body[2], COL.body[3])
    economyLabel:SetText("Reagent Economy (Legacy)")
    f.economyRow = economyRow
    f.economyCheck = economy
    y = y - 28

    local fixLabel = you:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fixLabel:SetPoint("TOPLEFT", you, "TOPLEFT", PAD, y)
    fixLabel:SetTextColor(COL.header[1], COL.header[2], COL.header[3])
    fixLabel:SetText("Add other players (local fixtures)")
    y = y - 20

    local function addFixtureBtn(label, kind, w)
      local btn = CreateFrame("Button", nil, you, "UIPanelButtonTemplate")
      btn:SetSize(w or 170, 22)
      btn:SetText(label)
      btn:SetScript("OnClick", function()
        Taxi.Debug.AddClickerScenario(kind)
      end)
      return btn
    end

    local b1 = addFixtureBtn("Clicker solo", "solo", 170)
    b1:SetPoint("TOPLEFT", you, "TOPLEFT", PAD, y)
    local b2 = addFixtureBtn("Clicker in my party", "inMyParty", 170)
    b2:SetPoint("LEFT", b1, "RIGHT", 8, 0)
    y = y - 26
    local b3 = addFixtureBtn("Clicker+lock (mats)", "withLockMats", 170)
    b3:SetPoint("TOPLEFT", you, "TOPLEFT", PAD, y)
    local b4 = addFixtureBtn("Clicker+lock (no mats)", "withLockNoMats", 170)
    b4:SetPoint("LEFT", b3, "RIGHT", 8, 0)
    y = y - 28

    local clearBtn = CreateFrame("Button", nil, you, "UIPanelButtonTemplate")
    clearBtn:SetSize(120, 22)
    clearBtn:SetPoint("TOPLEFT", you, "TOPLEFT", PAD, y)
    clearBtn:SetText("Clear fixtures")
    clearBtn:SetScript("OnClick", function()
      Taxi.Debug.ClearFixtures()
    end)
    y = y - 32

    local status = you:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    status:SetPoint("TOPLEFT", you, "TOPLEFT", PAD, y)
    status:SetPoint("RIGHT", you, "RIGHT", -PAD, 0)
    status:SetJustifyH("LEFT")
    status:SetTextColor(COL.body[1], COL.body[2], COL.body[3])
    f.status = status

    -- Who log tab
    local who = CreateFrame("Frame", nil, f)
    who:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -panelTop)
    who:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 8)
    who:Hide()
    f.whoPanel = who

    local whoStats = who:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    whoStats:SetPoint("TOPLEFT", who, "TOPLEFT", PAD, -4)
    whoStats:SetPoint("RIGHT", who, "RIGHT", -100, 0)
    whoStats:SetJustifyH("LEFT")
    whoStats:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
    whoStats:SetText(whoSuccessStatsText())
    f.whoStats = whoStats

    local whoHint = who:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    whoHint:SetPoint("TOPLEFT", whoStats, "BOTTOMLEFT", 0, -2)
    whoHint:SetPoint("RIGHT", who, "RIGHT", -PAD, 0)
    whoHint:SetJustifyH("LEFT")
    whoHint:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
    whoHint:SetText("Hover for details · click to copy · RESULT +gap = time since last success")

    local clearWho = CreateFrame("Button", nil, who, "UIPanelButtonTemplate")
    clearWho:SetSize(90, 20)
    clearWho:SetPoint("TOPRIGHT", who, "TOPRIGHT", -PAD, -2)
    clearWho:SetText("Clear")
    clearWho:SetScript("OnClick", function()
      if Taxi.Debug and Taxi.Debug.ClearWhoLog then Taxi.Debug.ClearWhoLog() end
    end)

    local scroll = CreateFrame("ScrollFrame", "TaxiDebugWhoScroll", who, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", who, "TOPLEFT", PAD, -42)
    scroll:SetPoint("BOTTOMRIGHT", who, "BOTTOMRIGHT", -32, 8)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(360, 20)
    scroll:SetScrollChild(content)
    f.whoContent = content
    f.whoRows = {}
    for i = 1, 40 do
      local row = CreateFrame("Button", nil, content)
      row:SetSize(360, 20)
      row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(i - 1) * 20)
      row.fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      row.fs:SetPoint("LEFT", row, "LEFT", 2, 0)
      row.fs:SetPoint("RIGHT", row, "RIGHT", -2, 0)
      row.fs:SetJustifyH("LEFT")
      noWrap(row.fs)
      row:SetScript("OnEnter", function(self)
        if not self.entry then return end
        local e = self.entry
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(e.kind or "who", COL.title[1], COL.title[2], COL.title[3])
        if e.place then GameTooltip:AddDoubleLine("Place", e.place, 1, 1, 1, COL.body[1], COL.body[2], COL.body[3]) end
        if e.cmd then GameTooltip:AddLine(e.cmd, COL.accent[1], COL.accent[2], COL.accent[3], true) end
        if e.wait then GameTooltip:AddDoubleLine("Wait", string.format("%.1fs", e.wait), 1, 1, 1, COL.wait[1], COL.wait[2], COL.wait[3]) end
        if e.successGap then
          GameTooltip:AddDoubleLine("Since last success", string.format("%.2fs", e.successGap), 1, 1, 1, COL.ready[1], COL.ready[2], COL.ready[3])
        end
        if e.note then GameTooltip:AddLine(e.note, COL.dim[1], COL.dim[2], COL.dim[3], true) end
        if e.results and #e.results > 0 then
          GameTooltip:AddLine(" ")
          GameTooltip:AddLine("Results", COL.header[1], COL.header[2], COL.header[3])
          for j = 1, math.min(12, #e.results) do
            local r = e.results[j]
            GameTooltip:AddLine(
              string.format("%s  %s  L%d  %s", r.name or "?", r.class or "?", r.level or 0, r.zone or "-"),
              COL.body[1], COL.body[2], COL.body[3]
            )
          end
          if #e.results > 12 then
            GameTooltip:AddLine(string.format("… +%d more", #e.results - 12), COL.dim[1], COL.dim[2], COL.dim[3])
          end
        elseif e.kind == "results" then
          GameTooltip:AddLine("No hits", COL.dim[1], COL.dim[2], COL.dim[3])
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click to copy /who command", COL.dim[1], COL.dim[2], COL.dim[3])
        GameTooltip:Show()
      end)
      row:SetScript("OnLeave", function() GameTooltip:Hide() end)
      row:SetScript("OnClick", function(self)
        if self.entry and self.entry.cmd then
          showWhoCmdDialog(self.entry.cmd, "Who command")
        end
      end)
      row:Hide()
      f.whoRows[i] = row
    end

    local whoEmpty = who:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    whoEmpty:SetPoint("CENTER", scroll, "CENTER", 0, 0)
    whoEmpty:SetTextColor(COL.empty[1], COL.empty[2], COL.empty[3])
    whoEmpty:SetText("no /who activity yet")
    f.whoEmpty = whoEmpty

    -- Comms log tab (raw addon-channel in/out)
    local comms = CreateFrame("Frame", nil, f)
    comms:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -panelTop)
    comms:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 8)
    comms:Hide()
    f.commsPanel = comms

    local commsHint = comms:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    commsHint:SetPoint("TOPLEFT", comms, "TOPLEFT", PAD, -6)
    commsHint:SetPoint("RIGHT", comms, "RIGHT", -100, 0)
    commsHint:SetJustifyH("LEFT")
    commsHint:SetTextColor(COL.dim[1], COL.dim[2], COL.dim[3])
    commsHint:SetText("OUT* = muted while debug open · hover for details · click to copy")

    local clearComms = CreateFrame("Button", nil, comms, "UIPanelButtonTemplate")
    clearComms:SetSize(90, 20)
    clearComms:SetPoint("TOPRIGHT", comms, "TOPRIGHT", -PAD, -2)
    clearComms:SetText("Clear")
    clearComms:SetScript("OnClick", function()
      if Taxi.Debug and Taxi.Debug.ClearCommsLog then Taxi.Debug.ClearCommsLog() end
    end)

    local commsScroll = CreateFrame("ScrollFrame", "TaxiDebugCommsScroll", comms, "UIPanelScrollFrameTemplate")
    commsScroll:SetPoint("TOPLEFT", comms, "TOPLEFT", PAD, -32)
    commsScroll:SetPoint("BOTTOMRIGHT", comms, "BOTTOMRIGHT", -32, 8)
    local commsContent = CreateFrame("Frame", nil, commsScroll)
    commsContent:SetSize(360, 20)
    commsScroll:SetScrollChild(commsContent)
    f.commsContent = commsContent
    f.commsRows = {}
    for i = 1, 50 do
      local row = CreateFrame("Button", nil, commsContent)
      row:SetSize(360, 20)
      row:SetPoint("TOPLEFT", commsContent, "TOPLEFT", 0, -(i - 1) * 20)
      row.fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      row.fs:SetPoint("LEFT", row, "LEFT", 2, 0)
      row.fs:SetPoint("RIGHT", row, "RIGHT", -2, 0)
      row.fs:SetJustifyH("LEFT")
      noWrap(row.fs)
      row:SetScript("OnEnter", function(self)
        if not self.entry then return end
        local e = self.entry
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:ClearLines()
        local title = e.dir == "out" and (e.muted and "OUT (muted)" or "OUT") or "IN"
        GameTooltip:AddLine(title, COL.title[1], COL.title[2], COL.title[3])
        if e.kind then
          GameTooltip:AddDoubleLine("Kind", e.kind, 1, 1, 1, COL.body[1], COL.body[2], COL.body[3])
        end
        if e.sender then
          GameTooltip:AddDoubleLine("Sender", e.sender, 1, 1, 1, COL.body[1], COL.body[2], COL.body[3])
        end
        if e.dist then
          GameTooltip:AddDoubleLine("Dist", e.dist, 1, 1, 1, COL.dim[1], COL.dim[2], COL.dim[3])
        end
        if e.note then
          GameTooltip:AddLine(e.note, COL.dim[1], COL.dim[2], COL.dim[3], true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(e.body or "", COL.accent[1], COL.accent[2], COL.accent[3], true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click to copy raw body", COL.dim[1], COL.dim[2], COL.dim[3])
        GameTooltip:Show()
      end)
      row:SetScript("OnLeave", function() GameTooltip:Hide() end)
      row:SetScript("OnClick", function(self)
        if self.entry and self.entry.body then
          showWhoCmdDialog(self.entry.body, "Addon channel message")
        end
      end)
      row:Hide()
      f.commsRows[i] = row
    end

    local commsEmpty = comms:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    commsEmpty:SetPoint("CENTER", commsScroll, "CENTER", 0, 0)
    commsEmpty:SetTextColor(COL.empty[1], COL.empty[2], COL.empty[3])
    commsEmpty:SetText("no addon channel traffic yet")
    f.commsEmpty = commsEmpty

    f.debugTab = "you"
    tinsert(UISpecialFrames, "TaxiDebugFrame")
    debugFrame = f
  end

  if not Taxi.Debug.Active() then
    Taxi.Debug.Enter()
  end
  UI.Open()
  debugFrame:Show()
  debugFrame:Raise()
  setDebugTab(debugFrame, debugFrame.debugTab or "you")
  if Taxi.UI.Refresh then Taxi.UI.Refresh() end
end
