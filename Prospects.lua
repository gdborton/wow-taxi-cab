local _, Taxi = ...

local Prospects = {
  cache = {}, -- placeName -> { entries = {}, at = 0, scanning = false }
  queue = {},
  busy = false,
  pending = nil, -- { placeName, queries, index, collected, started, waiting, gotUpdate, awaitingHardware, hwReadyAt }
  whoUiSuppressed = false,
  suppressedFrames = nil, -- frames we UnregisterEvent'd
  manualWho = nil, -- true while a right-click name /who is in flight
  manualWhoName = nil, -- player queried; used for offline ("0 players total")
}
Taxi.Prospects = Prospects

-- SendWho is #hwevent: never call it from C_Timer. Follow-up queries wait for a click/key.

local function now()
  return Taxi.Util.Now()
end

local function whoMinInterval()
  return tonumber(Taxi.WHO_MIN_INTERVAL) or 7.5
end

local function whoResultTimeout()
  return tonumber(Taxi.WHO_RESULT_TIMEOUT) or 0.5
end

--- Seconds until the next SendWho is allowed (1 per WHO_MIN_INTERVAL).
function Prospects.GlobalWhoCooldownRemaining()
  local last = Prospects.lastWhoSendAt or 0
  if last <= 0 then return 0 end
  return math.max(0, last + whoMinInterval() - now())
end

--- Footer label: "/who ready" or "/who ready in 1.5s".
function Prospects.WhoReadyStatusText()
  local rem = Prospects.GlobalWhoCooldownRemaining()
  if rem <= 0 then
    return "/who ready"
  end
  return string.format("/who ready in %.1fs", rem)
end

local function logWho(rec)
  if Taxi.Debug and Taxi.Debug.Active and Taxi.Debug.Active() and Taxi.Debug.LogWho then
    Taxi.Debug.LogWho(rec)
  end
end

local function readable(value, expect)
  if value == nil then return nil end
  if issecretvalue and issecretvalue(value) then return nil end
  if expect and type(value) ~= expect then return nil end
  return value
end

-- Forever routes who into LFGWhoListFrame, which ShowUIPanel(LFGParentFrame) on
-- WHO_LIST_UPDATE. Classic used FriendsFrame/WhoFrame. Unregister all of them
-- while we scan so Dest can read results with no window.
local WHO_UI_FRAMES = {
  "LFGWhoListFrame",
  "LFGParentFrame",
  "FriendsFrame",
  "WhoFrame",
  "SocialUIFrame",
}

local function whoUiFrames()
  local frames = {}
  for _, name in ipairs(WHO_UI_FRAMES) do
    local f = _G[name]
    if f and f.UnregisterEvent then
      frames[#frames + 1] = f
    end
  end
  return frames
end

local function ensureWhoFramesLoaded()
  -- Forever who UI lives in this LoD addon; load it so we can unregister its event.
  if LFGWhoListFrame then return end
  if C_AddOns and C_AddOns.LoadAddOn then
    pcall(C_AddOns.LoadAddOn, "Blizzard_GroupFinder_VanillaStyle")
  elseif UIParentLoadAddOn then
    pcall(UIParentLoadAddOn, "Blizzard_GroupFinder_VanillaStyle")
  elseif LoadAddOn then
    pcall(LoadAddOn, "Blizzard_GroupFinder_VanillaStyle")
  end
end

local function hideWhoPanels()
  for _, name in ipairs({ "LFGParentFrame", "FriendsFrame", "WhoFrame", "SocialUIFrame", "LFGWhoListFrame" }) do
    local f = _G[name]
    if f then
      if HideUIPanel then
        pcall(HideUIPanel, f)
      end
      if f.Hide then
        pcall(f.Hide, f)
      end
    end
  end
end

local function wrapWhoEventFrame(frame)
  if not frame or frame._taxiWhoWrapped then return end
  frame._taxiWhoWrapped = true
  local prev = frame.GetScript and frame:GetScript("OnEvent")
  frame:SetScript("OnEvent", function(self, event, ...)
    if Prospects.whoUiSuppressed and event == "WHO_LIST_UPDATE" then
      return
    end
    if prev then
      return prev(self, event, ...)
    end
  end)
end

local function ensureWhoHooks()
  ensureWhoFramesLoaded()
  wrapWhoEventFrame(LFGWhoListFrame)
  wrapWhoEventFrame(FriendsFrame)
  wrapWhoEventFrame(WhoFrame)
  wrapWhoEventFrame(SocialUIFrame)

  if not Prospects._showHookInstalled and type(hooksecurefunc) == "function" then
    Prospects._showHookInstalled = true
    if type(ShowUIPanel) == "function" then
      hooksecurefunc("ShowUIPanel", function(frame)
        if not Prospects.whoUiSuppressed or not frame then return end
        if frame == LFGParentFrame or frame == FriendsFrame or frame == WhoFrame
            or frame == SocialUIFrame or frame == LFGWhoListFrame then
          hideWhoPanels()
        end
      end)
    end
    if type(ShowWhoPanel) == "function" then
      hooksecurefunc("ShowWhoPanel", function()
        if Prospects.whoUiSuppressed then hideWhoPanels() end
      end)
    end
    if type(ToggleFriendsFrame) == "function" then
      hooksecurefunc("ToggleFriendsFrame", function()
        if Prospects.whoUiSuppressed then hideWhoPanels() end
      end)
    end
    if LFGWhoListFrame and LFGWhoListFrame.UpdateWhoList then
      hooksecurefunc(LFGWhoListFrame, "UpdateWhoList", function()
        if Prospects.whoUiSuppressed then hideWhoPanels() end
      end)
    end
  end
end

local function suppressWhoUI()
  ensureWhoHooks()
  local frames = whoUiFrames()
  for _, f in ipairs(frames) do
    f:UnregisterEvent("WHO_LIST_UPDATE")
  end
  Prospects.suppressedFrames = frames
  Prospects.whoUiSuppressed = true
end

local function restoreWhoUI()
  if not Prospects.whoUiSuppressed then return end
  local frames = Prospects.suppressedFrames or whoUiFrames()
  for _, f in ipairs(frames) do
    if f.RegisterEvent then
      f:RegisterEvent("WHO_LIST_UPDATE")
    end
  end
  Prospects.suppressedFrames = nil
  Prospects.whoUiSuppressed = false
end

local function setWhoToUi(enabled)
  if C_FriendList and C_FriendList.SetWhoToUi then
    pcall(C_FriendList.SetWhoToUi, enabled and true or false)
  elseif C_FriendList and C_FriendList.SetWhoToUI then
    pcall(C_FriendList.SetWhoToUI, enabled and true or false)
  elseif SetWhoToUI then
    pcall(SetWhoToUI, enabled and 1 or 0)
  end
end

-- True while our sendWho wrapper is inside C_FriendList.SendWho / SendWho (skip hook dup).
local ownWhoSend = false

local function recordWhoSend(filter, note)
  Prospects.lastWhoSendAt = now()
  local p = Prospects.pending
  local filterStr = type(filter) == "string" and filter or tostring(filter or "")
  logWho({
    kind = "send",
    filter = filterStr,
    place = p and not Prospects.manualWho and p.placeName or nil,
    note = note,
  })
end

local function ensureWhoSendHook()
  if Prospects._sendWhoHooked then return end
  if type(hooksecurefunc) ~= "function" then return end
  Prospects._sendWhoHooked = true
  local function onExternalSend(filter)
    if ownWhoSend then return end
    recordWhoSend(filter, "chat/other")
  end
  if C_FriendList and C_FriendList.SendWho then
    hooksecurefunc(C_FriendList, "SendWho", onExternalSend)
  elseif SendWho then
    hooksecurefunc("SendWho", onExternalSend)
  end
end

--- Install SendWho hook so chat /who appears on the debug Who tab.
function Prospects.EnsureWhoSendHook()
  ensureWhoSendHook()
end

local function sendWho(filter, note)
  ensureWhoSendHook()
  suppressWhoUI()
  -- Route to WHO_LIST_UPDATE / GetWhoInfo; UI open is blocked by suppress hooks.
  setWhoToUi(true)

  ownWhoSend = true
  recordWhoSend(filter, note or (Prospects.manualWho and "name" or "dest"))

  -- Do not pcall: blocked hardware calls still spam BugGrabber as ADDON_ACTION_BLOCKED.
  if C_FriendList and C_FriendList.SendWho then
    -- Prefer Unknown origin so Blizzard Social/Chat UI is less likely to open.
    local origin = Enum and Enum.SocialWhoOrigin and Enum.SocialWhoOrigin.Unknown
    if origin ~= nil then
      C_FriendList.SendWho(filter, origin)
    else
      C_FriendList.SendWho(filter)
    end
    ownWhoSend = false
    hideWhoPanels()
    return true
  end
  if SendWho then
    SendWho(filter)
    ownWhoSend = false
    hideWhoPanels()
    return true
  end
  ownWhoSend = false
  return false
end

function Prospects.IsAwaitingClick()
  local p = Prospects.pending
  return p and p.awaitingHardware == true
end

local function whoCount()
  if C_FriendList and C_FriendList.GetNumWhoResults then
    local ok, n = pcall(C_FriendList.GetNumWhoResults)
    n = readable(n, "number")
    if ok and n then return n end
  end
  if GetNumWhoResults then
    local ok, n = pcall(GetNumWhoResults)
    n = readable(n, "number")
    if ok and n then return n end
  end
  return 0
end

-- Exact who tags: c-"Class" N-M z-"Zone"
-- Class filter matters: a classless who fills the ~50-row cap with random players.
function Prospects.BuildWhoFilter(class, destination, minLevel)
  minLevel = minLevel or 1
  local maxLevel = Taxi.WHO_MAX_LEVEL or 60
  destination = tostring(destination or ""):match("^%s*(.-)%s*$") or ""
  class = tostring(class or ""):match("^%s*(.-)%s*$") or ""
  if class == "" then
    if destination == "" then
      return string.format("%d-%d", minLevel, maxLevel)
    end
    return string.format('%d-%d z-"%s"', minLevel, maxLevel, destination)
  end
  if destination == "" then
    return string.format('c-"%s" %d-%d', class, minLevel, maxLevel)
  end
  return string.format('c-"%s" %d-%d z-"%s"', class, minLevel, maxLevel, destination)
end

function Prospects.QueriesFor(place)
  local queries = {}
  if not place or not place.name or place.name == "" then return queries end

  -- Capital → capital: look for mages where we stand (they portal us to the target).
  -- Otherwise: warlocks at the destination (parent zone when it helps coverage).
  local hereCapital = Taxi.Destinations.CapitalName(Taxi.Util.ZoneText())
  local destCapital = Taxi.Destinations.CapitalName(place)
  if hereCapital and destCapital then
    local portalLevel = Taxi.Destinations.PortalLevel(place)
    queries[1] = {
      class = "Mage",
      zone = hereCapital,
      minLevel = portalLevel,
      role = Taxi.ROLES.MAGE,
      label = "portal",
      placeName = place.name,
      portals = { place.name },
    }
    return queries
  end

  local zones = Taxi.Destinations.WhoZones(place)
  if #zones == 0 then zones = { place.name } end
  local zone = zones[#zones]
  queries[1] = {
    class = "Warlock",
    zone = zone,
    minLevel = Taxi.WARLOCK_SUMMON_LEVEL or 20,
    role = Taxi.ROLES.WARLOCK,
    label = "summon",
    placeName = place.name,
  }
  return queries
end

local function readWhoEntry(i)
  if C_FriendList and C_FriendList.GetWhoInfo then
    local ok, info = pcall(C_FriendList.GetWhoInfo, i)
    if ok and type(info) == "table" and not (issecrettable and issecrettable(info)) then
      local name = readable(info.fullName, "string")
        or readable(info.name, "string")
        or readable(info.fullGlobalName, "string")
      local level = readable(info.level, "number")
      local area = readable(info.area, "string") or readable(info.zone, "string")
      local classFile = readable(info.filename, "string")
        or readable(info.classFileName, "string")
        or readable(info.classStr, "string")
        or readable(info.className, "string")
      return name, level, area, classFile
    end
  end
  if GetWhoInfo then
    -- Classic: name, guild, level, race, class, zone, classFileName
    local ok, name, _, level, _, class, zone, classFile = pcall(GetWhoInfo, i)
    if ok then
      return readable(name, "string"),
        readable(level, "number"),
        readable(zone, "string"),
        readable(classFile, "string") or readable(class, "string")
    end
  end
end

--- Snapshot current who list into the debug Who tab (chat / name / list updates).
local function logWhoListSnapshot(note, filter, place)
  local n = whoCount()
  local batch = {}
  local limit = math.min(n, 25)
  for i = 1, limit do
    local name, level, area, classFile = readWhoEntry(i)
    if name then
      batch[#batch + 1] = {
        name = name,
        level = level,
        class = classFile,
        zone = area,
      }
    end
  end
  logWho({
    kind = "results",
    place = place,
    filter = filter,
    results = batch,
    n = n,
    note = note or string.format("%d on who list", n),
  })
end

--- placeName = Dest search target (e.g. The Crossroads). query.zone may be the
--- parent who filter (The Barrens); Location must use the who row's real area.
local function readWhoResults(query, placeName)
  local out = {}
  local n = whoCount()
  local me = Taxi.Util.PlayerName()
  local seen = {}
  local queryClass = Taxi.Util.ClassFile(query.class or query.role)
  local destName = placeName or query.placeName or query.zone
  for i = 1, n do
    local rawName, level, area, whoClass = readWhoEntry(i)
    local name = Taxi.Util.NormalizeName(rawName)
    level = level or 0
    local classFile = Taxi.Util.ClassFile(whoClass) or queryClass
    -- Trust the who filter, but drop obvious mismatches if class is readable.
    if queryClass and classFile and classFile ~= queryClass then
      name = nil
    end
    if name and not seen[name:lower()]
        and (not me or name:lower() ~= me:lower())
        and level >= (query.minLevel or 0) then
      seen[name:lower()] = true
      -- Prefer the client's area string (Crossroads, Ratchet, …) over the z- filter.
      local where = area
      if type(where) ~= "string" or where == "" then
        where = query.zone
      end
      -- Who prospects: summoning-to = where they stand (no message dest).
      local summonTo = where
      if query.role ~= Taxi.ROLES.WARLOCK then
        summonTo = destName
      end
      out[#out + 1] = {
        name = name,
        role = query.role,
        class = classFile,
        source = Taxi.SOURCES.PROSPECT,
        hasAddon = false,
        level = level,
        price = Taxi.ASSUMED_PRICE or 5000,
        assumedPrice = true,
        zone = where,
        from = where,
        dest = summonTo,
        portals = query.portals,
        channel = "who",
        raw = string.format(
          "Potential %s (lvl %d) in %s",
          query.label or query.class,
          level,
          where or "?"
        ),
        lastSeen = now(),
        prospect = true,
      }
    end
  end
  return out
end

local function notifyUI(placeName)
  if Taxi.UI and Taxi.UI.RefreshProspects then
    Taxi.UI.RefreshProspects(placeName)
  elseif Taxi.UI and Taxi.UI.Refresh then
    Taxi.UI.Refresh()
  end
end

local function finishScan(placeName, entries)
  table.sort(entries, function(a, b)
    if (a.role or "") ~= (b.role or "") then
      return (a.role or "") < (b.role or "")
    end
    if (a.level or 0) ~= (b.level or 0) then
      return (a.level or 0) > (b.level or 0)
    end
    return (a.name or "") < (b.name or "")
  end)
  Prospects.cache[placeName] = {
    entries = entries,
    at = now(),
    scanning = false,
    rateLimited = false,
  }
  Prospects.busy = false
  Prospects.pending = nil
  restoreWhoUI()
  setWhoToUi(false)
  hideWhoPanels()
  notifyUI(placeName)
  Prospects.Pump()
end

--- Push partial /who hits into the cache so Dest updates without waiting for Refresh.
local function publishCollected(p, stillScanning)
  if not p or not p.placeName then return end
  local entries = {}
  for i, row in ipairs(p.collected or {}) do
    entries[i] = row
  end
  Prospects.cache[p.placeName] = {
    entries = entries,
    at = now(),
    scanning = stillScanning and true or false,
    rateLimited = false,
  }
  notifyUI(p.placeName)
end

local function ensureWorldResumeHook()
  if Prospects._worldHooked then return end
  if not WorldFrame or not WorldFrame.HookScript then return end
  Prospects._worldHooked = true
  -- Capitals need a second classed /who (mage). Any world click counts as hardware.
  WorldFrame:HookScript("OnMouseDown", function()
    local p = Prospects.pending
    if not p or not p.awaitingHardware then return end
    if now() < (p.hwReadyAt or 0) then return end
    p.awaitingHardware = false
    Prospects.SendCurrent()
  end)
end

local function advancePending(p)
  p.index = p.index + 1
  p.waiting = false
  p.gotUpdate = false
  if p.index > #p.queries then
    finishScan(p.placeName, p.collected)
    return
  end
  -- Show hits from this query immediately (do not wait for Refresh / full scan).
  publishCollected(p, true)
  -- Further SendWho calls need a real click/key (#hwevent), and respect WHO_MIN_INTERVAL.
  -- Restore Blizzard /who UI so typed /who works while we wait for the next click.
  restoreWhoUI()
  setWhoToUi(false)
  ensureWorldResumeHook()
  p.awaitingHardware = true
  local cool = Prospects.GlobalWhoCooldownRemaining()
  p.hwReadyAt = now() + math.max(0, cool)
end

function Prospects.ConsumeWhoResults()
  local p = Prospects.pending
  if not p or not p.waiting then return false end
  local q = p.queries[p.index]
  if not q then return false end

  local elapsed = now() - (p.started or 0)
  local n = whoCount()
  local timeout = whoResultTimeout()

  -- Wait briefly for WHO_LIST_UPDATE; after timeout assume empty / no response.
  if n == 0 and elapsed < timeout then
    return false
  end

  local rows = readWhoResults(q, p.placeName)
  local batch = {}
  for _, row in ipairs(rows) do
    local dup = false
    for _, existing in ipairs(p.collected) do
      if existing.name:lower() == row.name:lower() and existing.role == row.role then
        dup = true
        break
      end
    end
    if not dup then
      p.collected[#p.collected + 1] = row
      batch[#batch + 1] = {
        name = row.name,
        level = row.level,
        class = row.class,
        zone = row.zone or row.from,
        role = row.role,
      }
    end
  end
  logWho({
    kind = "results",
    place = p.placeName,
    filter = p.lastFilter,
    results = batch,
    n = #batch,
    note = string.format("%d hit(s) this query", #batch),
  })
  hideWhoPanels()
  advancePending(p)
  return true
end

function Prospects.SendCurrent()
  local p = Prospects.pending
  if not p then
    Prospects.busy = false
    return
  end
  local q = p.queries[p.index]
  if not q then
    finishScan(p.placeName, p.collected)
    return
  end
  local filter = Prospects.BuildWhoFilter(q.class, q.zone, q.minLevel)
  local cool = Prospects.GlobalWhoCooldownRemaining()
  if cool > 0 then
    p.awaitingHardware = true
    p.waiting = false
    p.hwReadyAt = now() + cool
    p.lastFilter = filter
    restoreWhoUI()
    setWhoToUi(false)
    logWho({
      kind = "deferred",
      place = p.placeName,
      filter = filter,
      wait = cool,
      note = string.format("1 per %.1fs — wait %.1fs", whoMinInterval(), cool),
    })
    -- Surface countdown on Dest Refresh without aborting the scan.
    local cached = Prospects.cache[p.placeName]
    if cached then
      cached.rateLimited = true
      cached.rateLimitedUntil = p.hwReadyAt
      cached.scanning = true
    end
    notifyUI(p.placeName)
    ensureWorldResumeHook()
    return
  end
  p.awaitingHardware = false
  p.started = now()
  p.waiting = true
  p.gotUpdate = false
  p.lastFilter = filter
  -- Clear soft spacing mark once we actually send.
  local cached = Prospects.cache[p.placeName]
  if cached then
    cached.rateLimited = false
    cached.rateLimitedUntil = nil
  end
  sendWho(filter, string.format("%s %s+", tostring(q.class or "?"), tostring(q.minLevel or 1)))
  hideWhoPanels()

  -- Polling only reads results; it never calls SendWho.
  if C_Timer and C_Timer.After then
    local timeout = whoResultTimeout()
    local function tick()
      if Prospects.pending ~= p or not p.waiting then return end
      if Prospects.ConsumeWhoResults() then return end
      if (now() - p.started) >= timeout then
        -- ConsumeWhoResults accepts empty after timeout; call once more.
        if Prospects.ConsumeWhoResults() then return end
        logWho({
          kind = "results",
          place = p.placeName,
          filter = p.lastFilter,
          results = {},
          n = 0,
          note = "no response (timeout)",
        })
        hideWhoPanels()
        advancePending(p)
        return
      end
      C_Timer.After(0.05, tick)
    end
    C_Timer.After(0.05, tick)
  end
end

function Prospects.Pump()
  if Prospects.busy then return end
  local nextJob = table.remove(Prospects.queue, 1)
  if not nextJob then return end
  Prospects.busy = true
  Prospects.pending = {
    placeName = nextJob.placeName,
    queries = nextJob.queries,
    index = 1,
    collected = {},
    started = now(),
    waiting = false,
    gotUpdate = false,
    awaitingHardware = false,
    hwReadyAt = 0,
  }
  local cached = Prospects.cache[nextJob.placeName]
  if cached then cached.scanning = true end
  -- First query must run in the caller's hardware event (Dest select / click).
  Prospects.SendCurrent()
end

--- Read the current who result rows and update any matching buyers.
function Prospects.ApplyWhoListToBuyers()
  local n = whoCount()
  if n <= 0 then return end
  for i = 1, n do
    local rawName, level, area, whoClass = readWhoEntry(i)
    local name = Taxi.Util.NormalizeName(rawName)
    if name and area and area ~= "" then
      Taxi.Registry.ApplyWhoSighting({
        name = name,
        zone = area,
        level = level,
        class = whoClass,
      })
    end
  end
end

--- /who a single player by name (n-"Name"). Safe from row right-click (#hwevent).
function Prospects.WhoPlayer(name)
  name = Taxi.Util.NormalizeName(name)
  if not name or name == "" then return false end
  local me = Taxi.Util.PlayerName()
  if me and name:lower() == me:lower() then return false end

  local p = Prospects.pending
  if p and p.waiting then
    -- Name who replaces in-flight Dest results; retry Dest on next hardware click.
    p.waiting = false
    p.gotUpdate = false
    p.awaitingHardware = true
    p.hwReadyAt = now()
  end

  Prospects.manualWho = true
  Prospects.manualWhoName = name
  return sendWho(string.format('n-"%s"', name))
end

local function finishManualWhoOffline()
  local whoName = Prospects.manualWhoName
  Prospects.manualWho = nil
  Prospects.manualWhoName = nil
  if whoName and Taxi.Registry and Taxi.Registry.MarkOffline then
    Taxi.Registry.MarkOffline(whoName)
  end
  restoreWhoUI()
  setWhoToUi(false)
end

function Prospects.OnWhoListUpdate()
  if Prospects.manualWho then
    hideWhoPanels()
    if whoCount() <= 0 then
      -- Offline (or left world): empty list often arrives before "0 players total".
      logWhoListSnapshot("name who empty", string.format('n-"%s"', tostring(Prospects.manualWhoName or "")), nil)
      finishManualWhoOffline()
      return
    end
    local whoName = Prospects.manualWhoName
    Prospects.manualWho = nil
    Prospects.manualWhoName = nil
    logWhoListSnapshot(
      "name who",
      whoName and string.format('n-"%s"', whoName) or nil,
      nil
    )
    -- Update buyers/sellers from this name lookup; do not feed Dest scan.
    Prospects.ApplyWhoListToBuyers()
    restoreWhoUI()
    setWhoToUi(false)
    return
  end
  local p = Prospects.pending
  if p and p.waiting then
    p.gotUpdate = true
    -- Only suppress the who window for Dest scans we started.
    if Prospects.whoUiSuppressed then
      hideWhoPanels()
    end
    Prospects.ConsumeWhoResults()
    Prospects.ApplyWhoListToBuyers()
    return
  end
  -- User-typed /who (or another addon): leave the Blizzard window alone; still log for debug.
  logWhoListSnapshot("who list update", nil, nil)
  Prospects.ApplyWhoListToBuyers()
end

--- Players matched by a who query from the system total line, or nil.
--- "0 players total" / "1 player total" / "0 |4player:players; total"
function Prospects.ParseWhoTotal(msg)
  if type(msg) ~= "string" or msg == "" then return nil end
  local plain = Taxi.Util.StripWowEscapes(msg)
  plain = plain:match("^%s*(.-)%s*$") or plain
  local lower = plain:lower()
  local n = lower:match("^(%d+)%s+|4player:players;%s+total")
    or lower:match("^(%d+)%s+players?%s+total")
  if not n then return nil end
  return tonumber(n)
end

--- Parse a who result printed to chat (CHAT_MSG_SYSTEM).
--- Forever: "[52:Name]: Level 52 Undead Mage <Guild> - Orgrimmar"
---   (after StripWowEscapes: "52:Name: Level 52 … - Zone")
--- Classic: "Name : Level 52 Race Class <Guild> - Zone"
--- -> { name, level, zone, class } | nil
function Prospects.ParseWhoChatLine(msg)
  if type(msg) ~= "string" or msg == "" then return nil end
  local plain = Taxi.Util.StripWowEscapes(msg)
  plain = plain:match("^%s*(.-)%s*$") or plain
  if plain == "" then return nil end
  local lower = plain:lower()
  -- Totals: "1 player total" / "1 |4player:players; total"
  if lower:find("total", 1, true) and lower:match("^%d+") then return nil end
  if lower:find("|4player:players;", 1, true) then return nil end

  local name, level, rest
  -- Forever level-prefixed name (link stripped): "52:Triti Manascar: Level 52 … - Zone"
  name, level, rest = plain:match("^%d+:([^:]+):%s*[Ll]evel%s+(%d+)%s+(.+)$")
  -- Bracket form if escapes were not stripped: "[52:Name]: Level 52 …"
  if not name then
    name, level, rest = plain:match("^%[%d+:([^%]]+)%]%s*:%s*[Ll]evel%s+(%d+)%s+(.+)$")
  end
  -- Classic WHO_LIST(_GUILD)_FORMAT: "Name : Level 52 Race Class <Guild> - Zone"
  if not name then
    name, level, rest = plain:match("^([^:]+)%s*:%s*[Ll]evel%s+(%d+)%s+(.+)$")
  end
  if not name or not rest then return nil end
  name = Taxi.Util.NormalizeName(name)
  level = tonumber(level)
  if not name or not level then return nil end

  local zone = rest:match("%-%s*(.-)%s*$")
  if not zone or zone == "" then return nil end
  zone = zone:match("^([^%(]+)") or zone
  zone = zone:match("^%s*(.-)%s*$")

  local mid = rest:match("^(.-)%s*%-%s*") or ""
  mid = mid:gsub("%s*<[^>]*>%s*", " ")
  mid = mid:match("^%s*(.-)%s*$") or ""
  -- Last word(s) → class ("Mage", "Death Knight")
  local class = mid:match("([%a]+%s+Knight)$") or mid:match("([%a]+)%s*$")

  return {
    name = name,
    level = level,
    zone = zone,
    class = class,
  }
end

local function clearExpiredRateLimit(cached)
  if not cached then return end
  if cached.rateLimited and cached.rateLimitedUntil and now() >= cached.rateLimitedUntil then
    cached.rateLimited = false
    cached.rateLimitedUntil = nil
  end
end

function Prospects.Get(place)
  if not place or not place.name then return {}, false, false, false end
  local cached = Prospects.cache[place.name]
  if not cached then return {}, false, false, false end
  clearExpiredRateLimit(cached)
  local p = Prospects.pending
  local forPlace = p and p.placeName == place.name
  local awaiting = forPlace and p.awaitingHardware == true
  local scanning = cached.scanning == true or (forPlace and p.waiting == true)
  -- Prefer live collected rows while a scan is in flight.
  local entries = cached.entries or {}
  if forPlace and p.collected and #p.collected > 0 then
    entries = p.collected
  end
  return entries, scanning, awaiting, cached.rateLimited == true
end

-- Extra wait after the game's stated /who cooldown before offering Refresh.
local WHO_RATE_BUFFER = 0.5
local WHO_RATE_DEFAULT = 2

--- Seconds to wait from a who-throttle system message, or nil if not that message.
function Prospects.ParseWhoRateLimit(msg)
  if type(msg) ~= "string" or msg == "" then return nil end
  local lower = msg:lower()
  -- "You must wait 2 seconds before using /who again."
  local secs = lower:match("must wait (%d+%.?%d*)%s*seconds?%s+before.-/who")
    or lower:match("wait (%d+%.?%d*)%s*seconds?%s+before.-/who")
    or lower:match("/who.-wait (%d+%.?%d*)%s*seconds?")
  if secs then return tonumber(secs) end
  if lower:find("wait a moment longer", 1, true) and lower:find("/who", 1, true) then
    return WHO_RATE_DEFAULT
  end
  if lower:find("who query too quickly", 1, true) then
    return WHO_RATE_DEFAULT
  end
  local glob = WHO_QUERY_TOO_QUICKLY
  if type(glob) == "string" and glob ~= "" then
    local plain = glob:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    plain = plain:gsub("%%[%d%.]*[sdf]", ""):lower()
    plain = plain:match("^%s*(.-)%s*$") or plain
    if #plain >= 12 and lower:find(plain:sub(1, math.min(24, #plain)), 1, true) then
      secs = lower:match("(%d+%.?%d*)%s*seconds?")
      return tonumber(secs) or WHO_RATE_DEFAULT
    end
  end
  return nil
end

--- Remaining who-throttle seconds (place mark + global 1/WHO_MIN_INTERVAL), or 0.
function Prospects.RateLimitRemaining(place)
  local globalRem = Prospects.GlobalWhoCooldownRemaining()
  if not place or not place.name then return globalRem end
  local cached = Prospects.cache[place.name]
  if not cached then return globalRem end
  clearExpiredRateLimit(cached)
  local placeRem = 0
  if cached.rateLimited and cached.rateLimitedUntil then
    placeRem = math.max(0, cached.rateLimitedUntil - now())
  end
  if globalRem > placeRem then return globalRem end
  return placeRem
end

function Prospects.MarkRateLimited(placeName, waitSeconds)
  placeName = placeName or (Prospects.pending and Prospects.pending.placeName)
  waitSeconds = tonumber(waitSeconds) or WHO_RATE_DEFAULT
  local untilAt = now() + waitSeconds + WHO_RATE_BUFFER
  local filter = Prospects.pending and Prospects.pending.lastFilter
  logWho({
    kind = "rateLimited",
    place = placeName,
    filter = filter,
    wait = waitSeconds,
    note = string.format("server throttle %.1fs (+%.1fs buffer)", waitSeconds, WHO_RATE_BUFFER),
  })
  local entries = {}
  if Prospects.pending and Prospects.pending.collected then
    entries = Prospects.pending.collected
  elseif placeName and Prospects.cache[placeName] then
    entries = Prospects.cache[placeName].entries or {}
  end
  if Prospects.pending then
    Prospects.pending = nil
    Prospects.busy = false
    Prospects.queue = {}
    restoreWhoUI()
    setWhoToUi(false)
    hideWhoPanels()
  end
  -- Keep global spacing in sync with the server wait.
  Prospects.lastWhoSendAt = now() + waitSeconds + WHO_RATE_BUFFER - whoMinInterval()
  if placeName then
    Prospects.cache[placeName] = {
      entries = entries,
      at = now(),
      scanning = false,
      rateLimited = true,
      rateLimitedUntil = untilAt,
    }
    notifyUI(placeName)
  end
end

function Prospects.OnSystemMessage(msg)
  local secs = Prospects.ParseWhoRateLimit(msg)
  if secs then
    Prospects.MarkRateLimited(nil, secs)
    return
  end
  local total = Prospects.ParseWhoTotal(msg)
  if total ~= nil then
    if total == 0 and Prospects.manualWhoName then
      finishManualWhoOffline()
    end
    return
  end
  local sighting = Prospects.ParseWhoChatLine(msg)
  if sighting then
    Taxi.Registry.ApplyWhoSighting(sighting)
  end
end

function Prospects.Request(place, force)
  if not place or not place.name then return end
  local queries = Prospects.QueriesFor(place)
  if #queries == 0 then
    Prospects.cache[place.name] = { entries = {}, at = now(), scanning = false }
    notifyUI(place.name)
    return
  end
  local cached = Prospects.cache[place.name]
  if not force and cached and not cached.scanning then
    local age = now() - (cached.at or 0)
    local n = cached.entries and #cached.entries or 0
    -- Keep populated results briefly; allow quick retry on empty (who throttle / miss).
    if n > 0 and age < 60 then return end
    if n == 0 and age < 5 then return end
  end
  if Prospects.pending and Prospects.pending.placeName == place.name then
    return
  end
  for _, job in ipairs(Prospects.queue) do
    if job.placeName == place.name then return end
  end
  Prospects.cache[place.name] = {
    entries = (cached and cached.entries) or {},
    at = (cached and cached.at) or 0,
    scanning = true,
  }
  Prospects.queue[#Prospects.queue + 1] = {
    placeName = place.name,
    queries = queries,
  }
  notifyUI(place.name)
  Prospects.Pump()
end

--- Start or resume a who scan from Dest Enter / suggestion / Refresh click.
function Prospects.StartForPlace(place)
  if not place or not place.name then return end

  local p = Prospects.pending
  if p and p.placeName == place.name and not (Prospects.cache[place.name] and Prospects.cache[place.name].rateLimited) then
    if p.awaitingHardware and now() >= (p.hwReadyAt or 0) then
      p.awaitingHardware = false
      Prospects.SendCurrent()
    end
    -- Already scanning this place — do not restart from stray input.
    return
  end

  if p then
    local abandoned = p.placeName
    Prospects.pending = nil
    Prospects.busy = false
    Prospects.queue = {}
    restoreWhoUI()
    setWhoToUi(false)
    -- Do not leave the previous Dest target stuck on "scanning…".
    if abandoned and abandoned ~= place.name and Prospects.cache[abandoned] then
      Prospects.cache[abandoned].scanning = false
      notifyUI(abandoned)
    end
  end

  local cached = Prospects.cache[place.name]
  if cached then
    cached.rateLimited = false
    cached.rateLimitedUntil = nil
  end
  Prospects.Request(place, true)
end

ensureWhoSendHook()
