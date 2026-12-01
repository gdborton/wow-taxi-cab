local _, Taxi = ...

local Util = {}
Taxi.Util = Util

function Util.SafeCall(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d = pcall(fn, ...)
  if not ok then return nil end
  return a, b, c, d
end

function Util.PlayerName()
  local a, b = Util.SafeCall(UnitName, "player")
  if type(a) == "string" and type(b) == "string" and b ~= "" then
    return a .. " " .. b
  end
  if type(a) == "string" and a ~= "" then
    return a
  end
  local full = Util.SafeCall(UnitFullName, "player")
  if type(full) == "string" and full ~= "" then
    return full:gsub("%-", " ")
  end
end

function Util.NormalizeName(raw)
  if type(raw) ~= "string" or raw == "" then return nil end
  local name = raw:gsub("%-", " "):match("^%s*(.-)%s*$")
  if not name or name == "" or #name > 48 then return nil end
  return name
end

function Util.PlayerClassReal()
  local _, classFile = Util.SafeCall(UnitClass, "player")
  return classFile
end

function Util.PlayerClass()
  if Taxi.Debug and Taxi.Debug.Active() and Taxi.Debug.class then
    return Taxi.Debug.class
  end
  return Util.PlayerClassReal()
end

function Util.PlayerFactionReal()
  local f = Util.SafeCall(UnitFactionGroup, "player")
  if f == "Horde" or f == "Alliance" then return f end
  return nil
end

--- "Horde" / "Alliance" (debug may override via Taxi.Debug.faction).
function Util.PlayerFaction()
  if Taxi.Debug and Taxi.Debug.Active() and Taxi.Debug.faction then
    return Taxi.Debug.faction
  end
  return Util.PlayerFactionReal()
end

--- Capitals for the player's faction (portal destination toggles).
function Util.FactionCapitals()
  local f = Util.PlayerFaction()
  if f == "Alliance" then return Taxi.ALLIANCE_CAPITALS or {} end
  if f == "Horde" then return Taxi.HORDE_CAPITALS or {} end
  return Taxi.CAPITAL_ORDER or {}
end

function Util.PlayerLevelReal()
  return tonumber(Util.SafeCall(UnitLevel, "player")) or 0
end

function Util.PlayerLevel()
  if Taxi.Debug and Taxi.Debug.Active() and Taxi.Debug.level ~= nil then
    return tonumber(Taxi.Debug.level) or 0
  end
  return Util.PlayerLevelReal()
end

local CLASS_FILE = {
  warlock = "WARLOCK",
  mage = "MAGE",
  warrior = "WARRIOR",
  paladin = "PALADIN",
  hunter = "HUNTER",
  rogue = "ROGUE",
  priest = "PRIEST",
  shaman = "SHAMAN",
  druid = "DRUID",
  deathknight = "DEATHKNIGHT",
  death_knight = "DEATHKNIGHT",
  monk = "MONK",
  demonhunter = "DEMONHUNTER",
  demon_hunter = "DEMONHUNTER",
  evoker = "EVOKER",
}

--- Normalize class display name, file token, or taxi role to a classFile (e.g. WARLOCK).
function Util.ClassFile(classOrRole)
  if type(classOrRole) ~= "string" or classOrRole == "" then return nil end
  local raw = classOrRole:match("^%s*(.-)%s*$")
  if not raw or raw == "" then return nil end
  local compact = raw:lower():gsub("[%s%-_]+", "")
  if CLASS_FILE[compact] then return CLASS_FILE[compact] end
  local upper = raw:upper():gsub("[%s%-]+", "")
  if CLASS_FILE[upper:lower()] then return CLASS_FILE[upper:lower()] end
  if RAID_CLASS_COLORS and RAID_CLASS_COLORS[upper] then return upper end
  return nil
end

--- r, g, b from the live client class color table (RAID_CLASS_COLORS / GetClassColor).
function Util.ClassColor(classOrRole)
  local file = Util.ClassFile(classOrRole)
  if not file then return nil end
  if RAID_CLASS_COLORS and RAID_CLASS_COLORS[file] then
    local c = RAID_CLASS_COLORS[file]
    return c.r, c.g, c.b
  end
  if type(GetClassColor) == "function" then
    local r, g, b = GetClassColor(file)
    if type(r) == "number" then return r, g, b end
  end
  if C_ClassColor and C_ClassColor.GetClassColor then
    local ok, color = pcall(C_ClassColor.GetClassColor, file)
    if ok and color and type(color.GetRGB) == "function" then
      return color:GetRGB()
    end
    if ok and color and type(color.r) == "number" then
      return color.r, color.g, color.b
    end
  end
  return nil
end

--- Class file from a chat-event GUID (same source the chat UI uses for name color).
function Util.ClassFromGUID(guid)
  if type(guid) ~= "string" or guid == "" then return nil end
  if type(GetPlayerInfoByGUID) ~= "function" then return nil end
  -- localizedClass, englishClass, localizedRace, englishRace, sex, name, realm
  local ok, _, classFile = pcall(GetPlayerInfoByGUID, guid)
  if not ok then return nil end
  return Util.ClassFile(classFile)
end

function Util.ZoneText()
  return Util.SafeCall(GetRealZoneText) or Util.SafeCall(GetZoneText) or ""
end

--- Subzone / minimap region when available (e.g. Crossroads inside Barrens).
function Util.RegionText()
  local region = Util.SafeCall(GetMinimapZoneText) or Util.SafeCall(GetSubZoneText)
  if type(region) == "string" and region ~= "" then return region end
  return Util.ZoneText()
end

--- How many more clickers we need for a summon party (lock + 2).
function Util.ClickersNeeded()
  local needParty = Taxi.SUMMON_PARTY_SIZE or 3
  local party = Util.PartySameZoneCount() or 1
  if party < 1 then party = 1 end
  local need = needParty - party
  if need < 0 then need = 0 end
  return need
end

--- Clicker's share of a summon gold/hr rate (clickerPrice / summonPrice).
function Util.ClickerShareGph(summonGph, summonPrice, clickerPrice)
  summonGph = tonumber(summonGph) or 0
  summonPrice = tonumber(summonPrice) or 0
  clickerPrice = tonumber(clickerPrice) or 0
  if summonGph <= 0 or summonPrice <= 0 or clickerPrice <= 0 then return 0 end
  return math.floor(summonGph * (clickerPrice / summonPrice) + 0.5)
end

function Util.InTradeCity()
  local zone = Util.ZoneText()
  return Taxi.TRADE_ZONES[zone] == true
end

function Util.MapID(unit)
  unit = unit or "player"
  if C_Map and C_Map.GetBestMapForUnit then
    return Util.SafeCall(C_Map.GetBestMapForUnit, unit)
  end
end

function Util.SameMap(unit)
  local mine = Util.MapID("player")
  local theirs = Util.MapID(unit)
  return mine and theirs and mine == theirs
end

--- Strip |cAARRGGBB / |Hlinks|h / textures so they are not parsed as money (e.g. |cff6ca2c0 → 6c).
function Util.StripWowEscapes(text)
  if type(text) ~= "string" then return "" end
  text = text:gsub("|c%x%x%x%x%x%x%x%x", "")
  text = text:gsub("|r", "")
  text = text:gsub("|H.-|h%[(.-)%]|h", "%1")
  text = text:gsub("|H.-|h(.-)|h", "%1")
  text = text:gsub("|T.-|t", "")
  text = text:gsub("|A.-|a", "")
  text = text:gsub("|K.-|k", "")
  text = text:gsub("|n", " ")
  return text
end

-- Round a silver-denominated amount (possibly fractional) to copper.
-- "49.9 silver" → 50s; decimals ignored beyond nearest silver.
local function silverToCopper(whole, frac)
  local n = tonumber(whole) or 0
  if frac and frac ~= "" then
    n = n + (tonumber("0." .. frac) or 0)
  end
  return math.floor(n + 0.5) * 100
end

-- Fractional gold → copper ("1.55g" → 1g55s = 15500).
local function goldToCopper(whole, frac)
  local n = tonumber(whole) or 0
  if frac and frac ~= "" then
    n = n + (tonumber("0." .. frac) or 0)
  end
  return math.floor(n * 10000 + 0.5)
end

-- First money amount in the string (so "50s each … 1g water" → 50s).
function Util.ParseMoney(text)
  if type(text) ~= "string" then return nil end
  local lower = Util.StripWowEscapes(text):lower()
  local bestPos, bestCopper

  local function consider(pos, copper)
    if not pos or not copper then return end
    if not bestPos or pos < bestPos then
      bestPos, bestCopper = pos, copper
    end
  end

  for pos, g, s in lower:gmatch("()(%d+)%s*g%s*(%d+)%s*s%f[%A]") do
    consider(pos, tonumber(g) * 10000 + tonumber(s) * 100)
  end
  -- Decimal gold before bare "Ng" so "1.55g" ≠ "55g".
  for pos, w, f in lower:gmatch("()(%d+)%.(%d+)%s*g%f[%A]") do
    consider(pos, goldToCopper(w, f))
  end
  for pos, w, f in lower:gmatch("()(%d+)%.(%d+)%s*gold") do
    consider(pos, goldToCopper(w, f))
  end
  for pos, g in lower:gmatch("()(%d+)%s*g%f[%A]") do
    local rest = lower:sub(pos)
    local before = lower:sub(math.max(1, pos - 12), pos - 1)
    -- Skip fractional tail ("1.55g" → do not take "55g") and "NgMs" (handled above).
    if not before:match("%.$") and not rest:match("^%d+%s*g%s*%d+%s*s") then
      consider(pos, tonumber(g) * 10000)
    end
  end
  -- Decimal silver: "49.9 silver" / "49.9s" → nearest silver.
  for pos, w, f in lower:gmatch("()(%d+)%.(%d+)%s*silver") do
    consider(pos, silverToCopper(w, f))
  end
  for pos, w, f in lower:gmatch("()(%d+)%.(%d+)%s*s%f[%A]") do
    consider(pos, silverToCopper(w, f))
  end
  for pos, s in lower:gmatch("()(%d+)%s*silver") do
    consider(pos, silverToCopper(s))
  end
  -- Abbrev "50 silv" / "50 silve" (not "silver", which is above).
  for pos, s in lower:gmatch("()(%d+)%s*silve?%f[%A]") do
    consider(pos, silverToCopper(s))
  end
  for pos, s in lower:gmatch("()(%d+)%s*silv%f[%A]") do
    consider(pos, silverToCopper(s))
  end
  -- Short "s" must not eat the leading s of "silver"/"silv" (else "49.9 silver" → 9s).
  for pos, s in lower:gmatch("()(%d+)%s*s%f[%A]") do
    local before = lower:sub(math.max(1, pos - 12), pos - 1)
    local rest = lower:sub(pos)
    if not before:match("%d+%s*g%s*$") and not before:match("%.$")
        and not rest:match("^%d+%s*s%s*ilv") then
      consider(pos, silverToCopper(s))
    end
  end
  for pos, c in lower:gmatch("()(%d+)%s*c%f[%A]") do
    local before = lower:sub(math.max(1, pos - 12), pos - 1)
    if not before:match("%d+%s*[gs]%s*$") then
      consider(pos, tonumber(c))
    end
  end
  for pos, n in lower:gmatch("()(%d+)%s*gold") do
    local before = lower:sub(math.max(1, pos - 12), pos - 1)
    if not before:match("%.$") then
      consider(pos, tonumber(n) * 10000)
    end
  end

  return bestCopper
end

--- Plain chat money: 50s / 1g / 1g50s (no coin textures).
function Util.FormatChatMoney(copper)
  copper = tonumber(copper) or 0
  if copper <= 0 then return "0" end
  local g = math.floor(copper / 10000)
  local s = math.floor((copper % 10000) / 100)
  if g > 0 and s > 0 then return string.format("%dg%ds", g, s) end
  if g > 0 then return string.format("%dg", g) end
  if s > 0 then return string.format("%ds", s) end
  return "0"
end

--- Rider tip copper from settings (default 30s).
function Util.TipPriceCopper(override)
  local tip = tonumber(override)
  if not tip and Taxi.Self and Taxi.Self.DB then
    local db = Taxi.Self.DB()
    tip = db and tonumber(db.tipPrice) or nil
  end
  if not tip or tip < 0 then
    tip = 3000
  end
  return tip
end

--- True while the debug window is open (no real chat / invites).
function Util.DebugMockActive()
  return Taxi.Debug and Taxi.Debug.Active and Taxi.Debug.Active() and true or false
end

--- Chat-frame mock line: [taxi cab][mock] - …
function Util.MockLog(detail)
  local line = string.format(
    "|cff66ccff[taxi cab]|r|cffff9900[mock]|r - %s",
    tostring(detail or "")
  )
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    Util.SafeCall(DEFAULT_CHAT_FRAME.AddMessage, DEFAULT_CHAT_FRAME, line)
  elseif type(print) == "function" then
    print(line)
  end
  return line
end

--- Dest Request whisper to a ready seller.
--- Tips sellers get the rider tip price; otherwise the seller's listed fare.
--- "inv for summon to Undercity 30s - Taxi Cab addon"
function Util.FormatDestRequestTell(entry, destName, tipCopper)
  if type(entry) ~= "table" or type(destName) ~= "string" or destName == "" then
    return nil
  end
  local service = "summon"
  if entry.role == Taxi.ROLES.MAGE then
    service = "port"
  end
  local dest = Taxi.Destinations.FormatLabel(destName) or destName
  local amount
  if entry.tips then
    amount = Util.FormatChatMoney(Util.TipPriceCopper(tipCopper))
  else
    local price = tonumber(entry.price)
    if entry.role == Taxi.ROLES.CLICKER or not price then
      price = Taxi.ASSUMED_PRICE or 5000
    end
    amount = Util.FormatChatMoney(price)
  end
  return string.format(
    "inv for %s to %s %s - Taxi Cab addon",
    service,
    dest,
    amount
  )
end

--- Trade (Services) ask when no ready seller on Dest Request.
--- "WTB port/summon Orgrimmar 50s - Taxi Cab addon"
function Util.FormatDestTradeAsk(destName, priceCopper)
  if type(destName) ~= "string" or destName == "" then return nil end
  local dest = Taxi.Destinations.FormatLabel(destName) or destName
  local price = tonumber(priceCopper) or Taxi.ASSUMED_PRICE or 5000
  return string.format(
    "WTB port/summon %s %s - Taxi Cab addon",
    dest,
    Util.FormatChatMoney(price)
  )
end

--- Channel id + display name for Trade (Services), else any Trade channel.
function Util.FindTradeServicesChannel()
  if type(GetChannelList) ~= "function" then return nil end
  -- GetChannelList returns id, name, disabled triples; need the full vararg.
  local list = { GetChannelList() }
  local fallbackId, fallbackName
  for i = 1, #list, 3 do
    local id, name = list[i], list[i + 1]
    if type(id) == "number" and type(name) == "string" then
      local lower = name:lower()
      if lower:find("trade", 1, true) and lower:find("service", 1, true) then
        return id, name
      end
      if not fallbackId and lower:find("trade", 1, true) then
        fallbackId, fallbackName = id, name
      end
    end
  end
  return fallbackId, fallbackName
end

local WHISPER_SUFFIX = " - Taxi Cab addon"

--- Ensure player whispers end with " - Taxi Cab addon".
function Util.EnsureWhisperSuffix(msg)
  if type(msg) ~= "string" or msg == "" then return msg end
  if msg:find("Taxi Cab addon", 1, true) then return msg end
  return msg .. WHISPER_SUFFIX
end

--- Send a chat line, or mock-log when debug is open. Never invites while mocked.
--- target: player name (WHISPER) or channel id (CHANNEL).
--- label: human destination for mock lines (player / channel name).
--- Player DMs (WHISPER) always get the "- Taxi Cab addon" suffix.
function Util.SendOutboundChat(msg, chatType, target, label)
  if type(msg) ~= "string" or msg == "" then return false, "empty" end
  chatType = chatType or "SAY"
  if chatType == "WHISPER" then
    msg = Util.EnsureWhisperSuffix(msg)
  end
  local destLabel = label or (type(target) == "string" and target) or chatType or "?"
  if Util.DebugMockActive() then
    Util.MockLog(string.format('sending "%s" to %s', msg, destLabel))
    return true, "mock"
  end
  if type(SendChatMessage) ~= "function" then return false, "noapi" end
  if chatType == "WHISPER" then
    Util.SafeCall(SendChatMessage, msg, "WHISPER", nil, target)
  elseif chatType == "CHANNEL" then
    Util.SafeCall(SendChatMessage, msg, "CHANNEL", nil, target)
  else
    Util.SafeCall(SendChatMessage, msg, chatType, nil, target)
  end
  return true
end

--- Ask a player for an invite (mock-only log while debug is open).
function Util.RequestInviteFrom(name)
  name = Util.NormalizeName(name) or name
  if type(name) ~= "string" or name == "" then return false end
  if Util.DebugMockActive() then
    Util.MockLog("requesting invite from " .. name)
    return true, "mock"
  end
  -- Dest Request whispers "inv for …"; we do not InviteUnit the seller.
  return true
end

--- Clarifying whisper when a warlock invites a Taxi clicker to help summon.
function Util.FormatClickerInviteTell(zone)
  local where = ""
  if type(zone) == "string" and zone ~= "" then
    where = Taxi.Destinations.FormatLabel(zone) or zone
  end
  if where ~= "" then
    return string.format(
      "inviting you to click a summon in %s - Taxi Cab addon",
      where
    )
  end
  return "inviting you to click a summon - Taxi Cab addon"
end

--- Trade/Yell ask when Find clickers needs more hands.
--- "Need Clickers for summons 10s each. est 2g gold/hour"
function Util.FormatClickerNeedAsk(clickerPrice, estGph, needCount)
  local price = Util.FormatChatMoney(tonumber(clickerPrice) or 0)
  local n = tonumber(needCount) or 2
  local word = (n == 1) and "Clicker" or "Clickers"
  local msg = string.format("Need %s for summons %s each.", word, price)
  local est = tonumber(estGph) or 0
  if est > 0 then
    msg = msg .. string.format(" est %s gold/hour", Util.FormatChatMoney(est))
  end
  return msg
end

--- Yell/Trade ask when a clicker needs a warlock for soft-summon.
--- "Need Warlock for summons in The Barrens."
function Util.FormatWarlockNeedAsk(zone)
  local where = ""
  if type(zone) == "string" and zone ~= "" then
    where = Taxi.Destinations.FormatLabel(zone) or zone
  end
  if where ~= "" then
    return string.format("Need Warlock for summons in %s.", where)
  end
  return "Need Warlock for summons."
end

--- Trade (Services) bark when Drive status is Ready.
--- "WTS summon to The Barrens 50s" / "WTS port to Orgrimmar, Undercity 50s"
--- destinations: string or list of place names/labels.
function Util.FormatBarkerAsk(service, destinations, priceCopper)
  service = (service == "port") and "port" or "summon"
  local labels = {}
  if type(destinations) == "string" and destinations ~= "" then
    labels[1] = Taxi.Destinations.FormatLabel(destinations) or destinations
  elseif type(destinations) == "table" then
    for i = 1, #destinations do
      local d = destinations[i]
      if type(d) == "string" and d ~= "" then
        labels[#labels + 1] = Taxi.Destinations.FormatLabel(d) or d
      end
    end
  end
  if #labels == 0 then return nil end
  local price = Util.FormatChatMoney(tonumber(priceCopper) or Taxi.ASSUMED_PRICE or 5000)
  return string.format("WTS %s to %s %s", service, table.concat(labels, ", "), price)
end

--- Clarifying whisper when a driver invites a matching buyer.
--- "inviting for summon to Undercity 50s - Taxi Cab addon"
function Util.FormatBuyerInviteTell(buyer, service, priceCopper)
  if type(buyer) ~= "table" then return nil end
  service = service or "summon"
  local dest = buyer.dest
  local destLabel = dest and (Taxi.Destinations.FormatLabel(dest) or dest) or nil
  local price = tonumber(priceCopper) or tonumber(buyer.price) or Taxi.ASSUMED_PRICE or 5000
  local amount = Util.FormatChatMoney(price)
  if destLabel then
    return string.format(
      "inviting for %s to %s %s - Taxi Cab addon",
      service,
      destLabel,
      amount
    )
  end
  return string.format(
    "inviting for %s %s - Taxi Cab addon",
    service,
    amount
  )
end

--- Whisper a clarifying tell, then InviteUnit (mock-logged while debug is open).
function Util.InvitePlayer(name, tellMsg)
  name = Util.NormalizeName(name) or name
  if type(name) ~= "string" or name == "" then return false end
  if type(tellMsg) == "string" and tellMsg ~= "" then
    Util.SendOutboundChat(tellMsg, "WHISPER", name, name)
  end
  if Util.DebugMockActive() then
    Util.MockLog("inviting " .. name)
    return true, "mock"
  end
  if type(InviteUnit) == "function" then
    Util.SafeCall(InviteUnit, name)
  elseif C_PartyInfo and C_PartyInfo.InviteUnit then
    Util.SafeCall(C_PartyInfo.InviteUnit, name)
  else
    return false, "noapi"
  end
  return true
end

--- Copper amount with Blizzard gold/silver/copper coin icons (for FontStrings / tooltips).
--- Pass noCopper=true to round to the nearest silver (gold/hr rates).
function Util.FormatMoney(copper, fontHeight, noCopper)
  if type(copper) ~= "number" or copper < 0 then return "?" end
  if copper == 0 then return "free" end
  fontHeight = fontHeight or 12
  if noCopper then
    copper = math.floor(copper / 100 + 0.5) * 100
    if copper <= 0 then return "free" end
  end
  if C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then
    local s = Util.SafeCall(C_CurrencyInfo.GetCoinTextureString, copper, fontHeight)
    if type(s) == "string" and s ~= "" then return s end
  end
  if type(GetCoinTextureString) == "function" then
    local s = Util.SafeCall(GetCoinTextureString, copper, fontHeight)
    if type(s) == "string" and s ~= "" then return s end
  end
  local g = math.floor(copper / 10000)
  local s = math.floor((copper % 10000) / 100)
  local c = noCopper and 0 or (copper % 100)
  local parts = {}
  local function coin(amount, kind)
    return string.format(
      "%d|TInterface\\MoneyFrame\\UI-%sIcon:%d:%d:2:0|t",
      amount, kind, fontHeight, fontHeight
    )
  end
  if g > 0 then parts[#parts + 1] = coin(g, "Gold") end
  if s > 0 then parts[#parts + 1] = coin(s, "Silver") end
  if c > 0 then parts[#parts + 1] = coin(c, "Copper") end
  if #parts == 0 then return "free" end
  return table.concat(parts, " ")
end

function Util.SoulShardsReal()
  if GetItemCount then
    return Util.SafeCall(GetItemCount, Taxi.SOUL_SHARD_ID) or 0
  end
  return 0
end

function Util.SoulShards()
  if Taxi.Debug and Taxi.Debug.Active() and Taxi.Debug.hasMats ~= nil then
    if Taxi.Debug.class == "WARLOCK" or Util.PlayerClass() == "WARLOCK" then
      return Taxi.Debug.hasMats and 1 or 0
    end
  end
  return Util.SoulShardsReal()
end

--- Forever Legacy "Reagent Economy" — vendor reagents (portal runes) free.
--- Prefers C_Traits node rank; falls back to the known spell/aura id.
function Util.HasReagentEconomy()
  if Taxi.Debug and Taxi.Debug.Active() and Taxi.Debug.reagentEconomy ~= nil then
    return Taxi.Debug.reagentEconomy and true or false
  end
  return Util.HasReagentEconomyReal()
end

function Util.HasReagentEconomyReal()
  local nodeID = Taxi.REAGENT_ECONOMY_NODE_ID or 110309
  local treeID = Taxi.LEGACY_TREE_PROGRESSION_ID or 1189
  if Constants and Constants.LegacyConsts and Constants.LegacyConsts.LEGACY_TREE_PROGRESSION_ID then
    treeID = Constants.LegacyConsts.LEGACY_TREE_PROGRESSION_ID
  end
  if C_Traits and C_Traits.GetNodeInfo and C_Traits.GetConfigIDByTreeID then
    local configID = Util.SafeCall(C_Traits.GetConfigIDByTreeID, treeID)
    if type(configID) == "number" then
      local info = Util.SafeCall(C_Traits.GetNodeInfo, configID, nodeID)
      if type(info) == "table" then
        local rank = tonumber(info.currentRank)
          or tonumber(info.activeRank)
          or tonumber(info.ranksPurchased)
          or 0
        if rank > 0 then return true end
      end
    end
  end
  local spellID = Taxi.REAGENT_ECONOMY_SPELL_ID or 1262638
  if type(IsPlayerSpell) == "function" then
    local ok = Util.SafeCall(IsPlayerSpell, spellID)
    if ok then return true end
  end
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    local ok = Util.SafeCall(C_SpellBook.IsSpellKnown, spellID)
    if ok then return true end
  end
  if type(IsSpellKnown) == "function" then
    local ok = Util.SafeCall(IsSpellKnown, spellID)
    if ok then return true end
  end
  return false
end

--- True when the client exposes Legacy trait/spell APIs we can query.
function Util.CanDetectReagentEconomy()
  if C_Traits and C_Traits.GetNodeInfo and C_Traits.GetConfigIDByTreeID then
    return true
  end
  if type(IsPlayerSpell) == "function" then return true end
  if C_SpellBook and C_SpellBook.IsSpellKnown then return true end
  if type(IsSpellKnown) == "function" then return true end
  return false
end

function Util.PortalRunesReal()
  if GetItemCount and Taxi.RUNE_OF_PORTALS_ID then
    return Util.SafeCall(GetItemCount, Taxi.RUNE_OF_PORTALS_ID) or 0
  end
  return 0
end

function Util.PortalRunes()
  if Taxi.Debug and Taxi.Debug.Active() and Taxi.Debug.hasMats ~= nil then
    if Taxi.Debug.class == "MAGE" or Util.PlayerClass() == "MAGE" then
      return Taxi.Debug.hasMats and 1 or 0
    end
  end
  local n = Util.PortalRunesReal() or 0
  -- Legacy Reagent Economy removes portal rune cost → treat as having mats.
  if Util.HasReagentEconomy() and n < 1 then
    return 1
  end
  return n
end

--- Where a listed player is (Location column / tooltip) — not summoning-to.
--- Prefer explicit From (message / who / yell); addon/who zone when known.
--- Trade summon dest is summoning-to (brokers), never used as Location.
function Util.EntryLocation(entry)
  if not entry or entry.demand then return nil end
  local function label(token)
    if type(token) ~= "string" or token == "" then return nil end
    return Taxi.Destinations.FormatLabel(token) or token
  end
  local from = label(entry.from)
  if from then return from end
  -- Addon broadcasts and /who rows carry the player's real area.
  if entry.source == Taxi.SOURCES.ADDON or entry.self or entry.hasAddon
      or entry.prospect or entry.source == Taxi.SOURCES.PROSPECT then
    local zone = label(entry.zone)
    if zone then return zone end
  end
  -- Soft-summon clickers without From: treat dest as where the ritual is.
  if entry.role == Taxi.ROLES.CLICKER and (entry.summonAssist or entry.ready) then
    local dest = label(entry.dest)
    if dest then return dest end
  end
  return nil
end

--- Summoning-to label: message dest, else addon warlock/clicker standing zone.
function Util.EntrySummonDest(entry)
  if not entry or entry.demand then return nil end
  local function label(token)
    if type(token) ~= "string" or token == "" then return nil end
    return Taxi.Destinations.FormatLabel(token) or token
  end
  local dest = label(entry.dest)
  if dest then return dest end
  if (entry.hasAddon or entry.source == Taxi.SOURCES.ADDON)
      and (entry.role == Taxi.ROLES.WARLOCK or entry.role == Taxi.ROLES.CLICKER) then
    return Util.EntryLocation(entry)
  end
  return nil
end

--- Parse "1.2.3" / "v1.2.3" → {1,2,3} or nil.
function Util.ParseSemver(v)
  if type(v) ~= "string" then return nil end
  local a, b, c = v:match("^v?(%d+)%.(%d+)%.(%d+)")
  if not a then return nil end
  return { tonumber(a), tonumber(b), tonumber(c) }
end

--- -1 if a<b, 0 if equal, 1 if a>b, nil if either is unparsable.
function Util.CompareSemver(a, b)
  local pa, pb = Util.ParseSemver(a), Util.ParseSemver(b)
  if not pa or not pb then return nil end
  for i = 1, 3 do
    if pa[i] < pb[i] then return -1 end
    if pa[i] > pb[i] then return 1 end
  end
  return 0
end

--- True when a peer has advertised a newer semver than Taxi.VERSION.
--- Debug window can force this on for UI testing.
function Util.UpdateAvailable()
  if Taxi.Debug and Taxi.Debug.Active() and Taxi.Debug.updateAvailable then
    return true
  end
  local newest = Taxi.newestPeerVersion
  if not newest then return false end
  return Util.CompareSemver(newest, Taxi.VERSION) == 1
end

--- Remember peer addon version from HELLO/PUT; refresh title if newer.
function Util.NotePeerVersion(v)
  if type(v) ~= "string" or v == "" then return end
  local peer = Util.ParseSemver(v)
  if not peer then return end
  local label = v:match("^v?(%d+%.%d+%.%d+)") or v
  local cur = Taxi.newestPeerVersion
  if not cur or Util.CompareSemver(label, cur) == 1 then
    Taxi.newestPeerVersion = label
    if Taxi.UI and Taxi.UI.UpdateVersionLabel then
      Taxi.UI.UpdateVersionLabel()
    end
  end
end

local function foreachPartyUnit(fn)
  local n = Util.SafeCall(GetNumGroupMembers) or 0
  if n <= 1 then
    local party = Util.SafeCall(GetNumPartyMembers) or 0
    for i = 1, party do
      fn("party" .. i)
    end
    return
  end
  local prefix = Util.SafeCall(IsInRaid) and "raid" or "party"
  for i = 1, n do
    local unit = prefix .. i
    if not Util.SafeCall(UnitIsUnit, unit, "player") then
      fn(unit)
    end
  end
end

function Util.PartySameZoneCountReal()
  local count = 1
  foreachPartyUnit(function(unit)
    if Util.SafeCall(UnitExists, unit) and Util.SameMap(unit) then
      count = count + 1
    end
  end)
  return count
end

function Util.PartySameZoneCount()
  if Taxi.Debug and Taxi.Debug.Active() then
    if Taxi.Debug.partyFull then return 5 end
    if Taxi.Debug.hasParty ~= nil then
      return Taxi.Debug.hasParty and 3 or 1
    end
  end
  return Util.PartySameZoneCountReal()
end

--- True if we have seen this player on Taxi (PUT/HELLO peer or addon registry row).
function Util.PlayerHasAddon(name)
  name = Util.NormalizeName(name)
  if not name then return false end
  local me = Util.PlayerName()
  if me and name:lower() == me:lower() then return true end
  if Taxi.Registry and Taxi.Registry.Get then
    for _, role in pairs(Taxi.ROLES or {}) do
      local entry = Taxi.Registry.Get(role, name)
      if entry and (entry.hasAddon or entry.source == Taxi.SOURCES.ADDON) then
        return true
      end
    end
  end
  local peers = Taxi.Comms and Taxi.Comms.peers
  if peers and peers[name:lower()] then return true end
  return false
end

--- Party warlock scan for clicker soft-summon readiness.
--- -> { any, nearby, nearbyWithoutAddon }
function Util.PartyWarlockInfo()
  local info = { any = false, nearby = false, nearbyWithoutAddon = false }
  foreachPartyUnit(function(unit)
    if not Util.SafeCall(UnitExists, unit) then return end
    local _, classFile = Util.SafeCall(UnitClass, unit)
    classFile = Util.ClassFile(classFile)
    if classFile ~= "WARLOCK" then return end
    info.any = true
    if not Util.SameMap(unit) then return end
    info.nearby = true
    local raw = Util.SafeCall(UnitName, unit)
    local name = Util.NormalizeName(type(raw) == "string" and raw or nil)
    if name and not Util.PlayerHasAddon(name) then
      info.nearbyWithoutAddon = true
    end
  end)
  return info
end

--- Party has a same-zone warlock who is not running Taxi (ritual lock + addon clickers).
function Util.PartyHasWarlockWithoutAddon()
  local info = Util.PartyWarlockInfo()
  return info.nearbyWithoutAddon and true or false
end

--- Clicker is a soft summoner: addon + party of 3+ + lock without addon.
--- Still true when party is full (5) so they stay listed; readiness is separate.
function Util.ClickerSummonAssistReady()
  local party = Util.PartySameZoneCount() or 0
  if Taxi.Debug and Taxi.Debug.Active() and Taxi.Debug.hasParty ~= nil then
    -- Debug "has party" implies soft-summon identity for clicker UI testing.
    return Taxi.Debug.hasParty and true or false
  end
  return party >= 3 and Util.PartyHasWarlockWithoutAddon()
end

--- Why a clicker is not soft-summon ready (for Drive status). Empty when ready.
--- Prefers: no warlock → warlock not nearby → warlock has Taxi → missing clicker.
function Util.ClickerAssistGaps()
  if Taxi.Debug and Taxi.Debug.Active() and Taxi.Debug.hasParty ~= nil then
    if Taxi.Debug.hasParty then return {} end
    return { "no warlock" }
  end
  local gaps = {}
  local info = Util.PartyWarlockInfo()
  local party = Util.PartySameZoneCount() or 0
  if not info.any then
    gaps[#gaps + 1] = "no warlock"
  elseif not info.nearby then
    gaps[#gaps + 1] = "warlock not nearby"
  elseif not info.nearbyWithoutAddon then
    gaps[#gaps + 1] = "warlock has Taxi"
  elseif party < 3 then
    gaps[#gaps + 1] = "missing clicker"
  end
  return gaps
end

function Util.Now()
  return GetTime()
end

function Util.WallClock()
  return time()
end

function Util.SetClipboard(text)
  if type(text) ~= "string" or text == "" then return false end
  if type(CopyToClipboard) == "function" then
    CopyToClipboard(text)
    return true
  end
  if C_Clipboard and C_Clipboard.SetClipboard then
    return Util.SafeCall(C_Clipboard.SetClipboard, text) and true or false
  end
  return false
end

--- Multi-line dump of a registry row for pasting mismatch reports.
function Util.FormatParseDump(entry)
  if type(entry) ~= "table" then return "" end
  local lines = {
    "TaxiCab parse dump",
    "name: " .. tostring(entry.name or ""),
    "class: " .. tostring(entry.class or ""),
    "role: " .. tostring(entry.role or ""),
    "channel: " .. tostring(entry.channel or ""),
    "source: " .. tostring(entry.source or ""),
    -- entry.zone is where we heard the line (listener ZoneText), not speaker city.
    "heardIn: " .. tostring(entry.zone or ""),
    "from: " .. tostring(entry.from or ""),
    "dest: " .. tostring(entry.dest or ""),
    "location: " .. tostring(Util.EntryLocation(entry) or ""),
    "price: " .. tostring(entry.price or ""),
    "tips: " .. tostring(entry.tips and true or false),
    "assumedPrice: " .. tostring(entry.assumedPrice and true or false),
    "qty: " .. tostring(entry.qty or ""),
    "lastSeen: " .. tostring(entry.lastSeen or ""),
  }
  if entry.role == Taxi.ROLES.WARLOCK or entry.role == Taxi.ROLES.CLICKER then
    -- dest = summoning-to (message / standing zone for addon); location = where they stand.
    lines[#lines + 1] = "summoningTo: " .. tostring(Util.EntrySummonDest(entry) or "")
  end
  if entry.wallTime then
    local stamp = entry.wallTime
    if type(date) == "function" then
      stamp = date("%Y-%m-%d %H:%M:%S", entry.wallTime) or entry.wallTime
    end
    lines[#lines + 1] = "wallTime: " .. tostring(stamp)
  end
  if type(entry.portals) == "table" and #entry.portals > 0 then
    lines[#lines + 1] = "portals: " .. table.concat(entry.portals, ", ")
  end
  lines[#lines + 1] = "raw: " .. tostring(entry.raw or "")
  return table.concat(lines, "\n")
end
