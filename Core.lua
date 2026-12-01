local ADDON, Taxi = ...

local frame = CreateFrame("Frame")
local ready = false
local elapsed = 0
local demandElapsed = 0

local EVENTS = {
  "ADDON_LOADED",
  "PLAYER_LOGIN",
  "PLAYER_ENTERING_WORLD",
  "PLAYER_LOGOUT",
  "PLAYER_LEAVING_WORLD",
  "CHAT_MSG_ADDON",
  "CHAT_MSG_SYSTEM",
  "GROUP_ROSTER_UPDATE",
  "BAG_UPDATE",
  "ZONE_CHANGED_NEW_AREA",
  "PLAYER_MONEY",
  "WHO_LIST_UPDATE",
  "TRAIT_CONFIG_UPDATED",
  "TAXIMAP_OPENED",
}

-- Public chat the player can see: joined channels + proximity/group/guild.
-- Incoming whispers: buyers often ask for summons privately.
local CHAT_WATCH = {
  CHAT_MSG_CHANNEL = true,
  CHAT_MSG_SAY = true,
  CHAT_MSG_YELL = true,
  CHAT_MSG_GUILD = true,
  CHAT_MSG_OFFICER = true,
  CHAT_MSG_PARTY = true,
  CHAT_MSG_PARTY_LEADER = true,
  CHAT_MSG_RAID = true,
  CHAT_MSG_RAID_LEADER = true,
  CHAT_MSG_RAID_WARNING = true,
  CHAT_MSG_INSTANCE_CHAT = true,
  CHAT_MSG_INSTANCE_CHAT_LEADER = true,
  CHAT_MSG_WHISPER = true,
}

for _, event in ipairs(EVENTS) do
  pcall(frame.RegisterEvent, frame, event)
end
for event in pairs(CHAT_WATCH) do
  pcall(frame.RegisterEvent, frame, event)
end

frame:SetScript("OnEvent", function(_, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= ADDON then return end
    Taxi.Self.Init()
    if Taxi.Registry and Taxi.Registry.LoadKnownSellers then
      Taxi.Registry.LoadKnownSellers()
    end
    Taxi.Destinations.Rebuild()
    if Taxi.FlightPaths and Taxi.FlightPaths.Rebuild then
      Taxi.FlightPaths.Rebuild()
    end
    Taxi.Comms.EnsurePrefix()
    if Taxi.MinimapButton and Taxi.MinimapButton.Init then
      Taxi.MinimapButton.Init()
    end
    ready = true
    -- Catch chat /who + other addons' SendWho for the debug Who tab.
    if Taxi.Prospects and Taxi.Prospects.EnsureWhoSendHook then
      Taxi.Prospects.EnsureWhoSendHook()
    end
    if Taxi.UI and Taxi.UI.RestoreIfOpen then
      Taxi.UI.RestoreIfOpen()
    end
    return
  end

  if not ready then return end

  if event == "CHAT_MSG_ADDON" then
    Taxi.Comms.Receive(...)
    return
  end

  if event == "WHO_LIST_UPDATE" then
    Taxi.Prospects.OnWhoListUpdate()
    return
  end

  if event == "CHAT_MSG_SYSTEM" then
    Taxi.Prospects.OnSystemMessage(...)
    return
  end

  if CHAT_WATCH[event] then
    local text, playerName = ...
    local guid = select(12, ...)
    local label
    if event == "CHAT_MSG_CHANNEL" then
      label = select(9, ...) or select(4, ...)
    else
      label = event:gsub("^CHAT_MSG_", "")
    end
    Taxi.ChatWatch.Parse(text, playerName, label, guid)
    return
  end

  if event == "PLAYER_LOGOUT" or event == "PLAYER_LEAVING_WORLD" then
    if Taxi.Comms and Taxi.Comms.OnLogout then
      Taxi.Comms.OnLogout()
    end
    return
  end

  if event == "TAXIMAP_OPENED" then
    if Taxi.FlightPaths and Taxi.FlightPaths.RecordTaxiMapVisit then
      Taxi.FlightPaths.RecordTaxiMapVisit()
    end
    return
  end

  if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
    Taxi.Destinations.Rebuild()
    if Taxi.FlightPaths and Taxi.FlightPaths.Rebuild then
      Taxi.FlightPaths.Rebuild()
    end
    Taxi.Comms.EnsurePrefix()
    Taxi.Comms.EnsureChannel()
    Taxi.Self.PublishLocal()
    Taxi.Comms.Notify("login")
    if Taxi.MinimapButton and Taxi.MinimapButton.Init then
      Taxi.MinimapButton.Init()
    end
    return
  end

  if event == "GROUP_ROSTER_UPDATE" then
    Taxi.Self.PublishLocal()
    Taxi.Comms.Notify("roster")
    Taxi.UI.Refresh()
    return
  end

  if event == "BAG_UPDATE" then
    Taxi.Self.PublishLocal()
    Taxi.Comms.Notify("bags")
    Taxi.UI.Refresh()
    return
  end

  if event == "TRAIT_CONFIG_UPDATED" then
    -- Legacy / talent spends (e.g. Reagent Economy) can flip mage mats.
    Taxi.Self.PublishLocal()
    Taxi.Comms.Notify("bags")
    if Taxi.UI and Taxi.UI.RefreshDebug then Taxi.UI.RefreshDebug() end
    Taxi.UI.Refresh()
    return
  end

  if event == "ZONE_CHANGED_NEW_AREA" then
    Taxi.Self.PublishLocal()
    Taxi.Comms.EnsureChannel()
    Taxi.Comms.Notify("zone")
    -- Dest buyer request clears when we enter the target's parent zone.
    if Taxi.UI and Taxi.UI.Refresh then
      Taxi.UI.Refresh()
    end
    return
  end
end)

frame:SetScript("OnUpdate", function(_, dt)
  if not ready then return end
  demandElapsed = demandElapsed + dt
  local demandEvery = Taxi.DEMAND_UI_INTERVAL or 30
  if demandElapsed >= demandEvery then
    demandElapsed = 0
    if Taxi.UI and Taxi.UI.RefreshDemand then
      Taxi.UI.RefreshDemand()
    end
  end
  elapsed = elapsed + dt
  if elapsed < 0.25 then return end
  elapsed = 0
  -- Retry/timers only — no periodic broadcast.
  Taxi.Comms.Tick()
end)

local function chatTag()
  return "|cff66ccff" .. (Taxi.TITLE or "Taxi Cab") .. "|r"
end

SLASH_TAXI1 = "/taxi"
SLASH_TAXI2 = "/taxicab"
SlashCmdList.TAXI = function(input)
  local cmd = (input or ""):match("^%s*(%S*)"):lower()
  if cmd == "broadcast" or cmd == "bc" then
    Taxi.Comms.Notify("manual")
    print(chatTag() .. ": broadcast queued.")
  elseif cmd == "clear" then
    Taxi.Registry.ClearTrade()
    print(chatTag() .. ": cleared trade-chat listings.")
  elseif cmd == "debug" then
    if Taxi.UI and Taxi.UI.OpenDebug then
      Taxi.UI.OpenDebug()
    end
  elseif cmd == "status" then
    local snap = Taxi.Self.Snapshot()
    local dbg = Taxi.Debug and Taxi.Debug.Active() and " debug" or ""
    print(string.format(
      "%s: %s | class=%s lvl=%s shards=%d party=%d channel=%s offers=%d queue=%d tokens=%.0f%s",
      chatTag(),
      snap.name or "?",
      snap.class or "?",
      tostring(snap.level or "?"),
      Taxi.Util.SoulShards(),
      Taxi.Util.PartySameZoneCount(),
      tostring(Taxi.Comms.channelId or "none"),
      #Taxi.Registry.List(),
      #(Taxi.Comms.queue or {}),
      Taxi.Comms.tokens or 0,
      dbg
    ))
  else
    Taxi.UI.Toggle()
  end
end

print(chatTag() .. " " .. Taxi.VERSION .. " loaded. Type |cffffff00/taxi|r to open.")
