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

function Util.PlayerClass()
  local _, classFile = Util.SafeCall(UnitClass, "player")
  return classFile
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
  for pos, g in lower:gmatch("()(%d+)%s*g%f[%A]") do
    local rest = lower:sub(pos)
    if not rest:match("^%d+%s*g%s*%d+%s*s") then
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
  -- Short "s" must not eat the leading s of "silver" (else "49.9 silver" → 9s).
  for pos, s in lower:gmatch("()(%d+)%s*s%f[%A]") do
    local before = lower:sub(math.max(1, pos - 12), pos - 1)
    if not before:match("%d+%s*g%s*$") and not before:match("%.$") then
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
    consider(pos, tonumber(n) * 10000)
  end

  return bestCopper
end

--- Copper amount with Blizzard gold/silver/copper coin icons (for FontStrings / tooltips).
function Util.FormatMoney(copper, fontHeight)
  if type(copper) ~= "number" or copper < 0 then return "?" end
  if copper == 0 then return "free" end
  fontHeight = fontHeight or 12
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
  local c = copper % 100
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
  return table.concat(parts, " ")
end

function Util.SoulShards()
  if GetItemCount then
    return Util.SafeCall(GetItemCount, Taxi.SOUL_SHARD_ID) or 0
  end
  return 0
end

function Util.PortalRunes()
  if GetItemCount and Taxi.RUNE_OF_PORTALS_ID then
    return Util.SafeCall(GetItemCount, Taxi.RUNE_OF_PORTALS_ID) or 0
  end
  return 0
end

--- Where a listed player is (Location column / tooltip) — not where they take you.
--- Prefer explicit From; addon/who zone when known; summon ads without From may
--- use dest (lock is usually there). Never use a trade listener's zone.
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
  if entry.role == Taxi.ROLES.WARLOCK then
    local dest = label(entry.dest)
    if dest then return dest end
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
function Util.UpdateAvailable()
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

function Util.PartySameZoneCount()
  local count = 1
  local n = Util.SafeCall(GetNumGroupMembers) or 0
  if n <= 1 then
    -- Classic party API fallback
    local party = Util.SafeCall(GetNumPartyMembers) or 0
    for i = 1, party do
      local unit = "party" .. i
      if Util.SafeCall(UnitExists, unit) and Util.SameMap(unit) then
        count = count + 1
      end
    end
    return count
  end
  local prefix = Util.SafeCall(IsInRaid) and "raid" or "party"
  for i = 1, n do
    local unit = prefix .. i
    if not Util.SafeCall(UnitIsUnit, unit, "player")
        and Util.SafeCall(UnitExists, unit)
        and Util.SameMap(unit) then
      count = count + 1
    end
  end
  return count
end

function Util.Now()
  return GetTime()
end

function Util.WallClock()
  return time()
end
