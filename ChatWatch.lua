local _, Taxi = ...

local ChatWatch = {}
Taxi.ChatWatch = ChatWatch

local OFFER_SUMMON = {
  "wts%s+summons?",
  "wts%s+[%w'/%-]+%s+summons?", -- WTS TB summon / WTS ORG summons
  "wts%s+[%w'/%-]+%s+sums?%s", -- WTS kargath sum …
  "wts%s+[%w'/%-]+%s+sums?$",
  "wts.-summons?", -- WTS … summon (dest or fluff between)
  "summons?%s+to",
  "sums?%s+to", -- sum to kargath
  "offering%s+summons?",
  "summoning%s+to",
  "summing%s+to", -- typo: SUMMING to ORG
  -- Require dest/price so "Warlock Summon Robins" guild names do not match.
  "locks?%s+summons?%s+to",
  "locks?%s+summons?%s+for",
  "locks?%s+summons?%s*%d",
  "summon%s+service",
  -- "uc Summons 70s" / "tb summon 50s" (place before service, priced).
  "[%w'/%-]+%s+summons?%s*%d",
  "[%w'/%-]+%s+sums?%s*%d",
}

-- Guild/network hiring ads mention summons/portals but are not sellers.
local RECRUIT = {
  "hiring",
  "recruiting",
  "recruits?",
  "pst%s+to%s+join",
  "whisper%s+to%s+join",
  "summoner%s+network",
  "growing%s+summon",
  "split%s+of%s+summon",
  "clickers?%s+receive",
}

-- Real sell intent; recruiting + these still counts as an offer.
local SELL_INTENT = {
  "wts",
  "selling",
  "offering%s+summons?",
  "offering%s+ports?",
  "offering%s+portals?",
}

local BUY_SUMMON = {
  "ltb%s+summon", -- Looking To Buy
  "ltb%s+sums?%f[%A]",
  "ltb%s+[%w'/%-]+%s+summons?",
  "ltb%s+[%w'/%-]+%s+sums?%s",
  "ltb%s+[%w'/%-]+%s+sums?$",
  "ltb.-summons?",
  "ltb.-sums?%f[%A]",
  "lf%s+summon",
  "lf%s+sums?%f[%A]", -- "LF SUM …" (abbrev; not LFW)
  "lf%s+[%w'/%-]+%s+summons?",
  "lf%s+[%w'/%-]+%s+sums?%s", -- lf kargath sum …
  "lf%s+[%w'/%-]+%s+sums?$",
  "lf%s+sums?%s+or%s+ports?", -- LF SUM OR PORT TO UC
  "lf%s+sums?%s+or%s+portals?",
  "lf%s+summons?%s+or%s+ports?",
  "lf%s+summons?%s+or%s+portals?",
  "lfs%s",
  "need%s+summon",
  "need%s+[%w'/%-]+%s+sums?%s",
  "need%s+[%w'/%-]+%s+sums?$",
  "looking%s+for%s+summon",
  "looking%s+for%s+sums?%f[%A]",
  "wtb%s+summon",
  "wtb%s+sums?%s", -- wtb sum …
  "wtb%s+sums?$",
  "wtb%s+[%w'/%-]+%s+summons?", -- wtb tb summon
  "wtb%s+[%w'/%-]+%s+sums?%s", -- wtb kargath sum 1g
  "wtb%s+[%w'/%-]+%s+sums?$",
  "wtb.-summons?",
  "wtb.-sums?%f[%A]", -- wtb port / sum to tb (sum not glued to a longer word)
  "can%s+i%s+get%s+a%s+summon",
  "summoning%?", -- "Summoning?" (often whispered)
  "summons?.-will%s+pay",
  "will%s+pay.-summons?",
  "buying%s+summons?", -- Buying summon to Moonglade
  "buying%s+sums?%f[%A]",
  "buying.-summons?",
  "buy%s+summons?",
  "buy%s+a%s+summons?",
  "buy%s+sums?%f[%A]",
  -- "anybody/anyone got summon to …"
  "anybody.-summons?",
  "anybody.-sums?%f[%A]",
  "anyone.-summons?",
  "anyone.-sums?%f[%A]",
  "someone.-summons?",
  "someone.-sums?%f[%A]",
  "got%s+a?%s*summons?%s+to",
  "got%s+a?%s*sums?%s+to",
}

local BUY_PORTAL = {
  "wtb%s+ports?",
  "wtb%s+[%w'/%-]+%s+ports?", -- wtb tb port
  "wtb.-ports?",
  "wtb%s+portals?",
  "wtb%s+[%w'/%-]+%s+portals?",
  "wtb.-portals?",
  "wtb%s+[%w'/%-]+%s+tps?", -- wtb org tp
  "wtb.-tps?",
  -- Looking To Buy (often mistyped near WTB).
  "ltb%s+ports?",
  "ltb%s+[%w'/%-]+%s+ports?",
  "ltb.-ports?",
  "ltb%s+portals?",
  "ltb%s+[%w'/%-]+%s+portals?",
  "ltb.-portals?",
  "ltb%s+[%w'/%-]+%s+tps?",
  "ltb.-tps?",
  "ltb%s+tps?",
  -- Require a word break after lf so LFW (looking for work) does not match.
  "lf%s+ports?",
  "lf%s+[%w'/%-]+%s+ports?",
  "lf%s+portals?",
  "lf%s+[%w'/%-]+%s+portals?",
  "lf%s+[%w'/%-]+%s+tps?",
  "lf%s+tps?",
  "lf%s+mage%s+ports?",
  "lf%s+mage%s+portals?",
  -- LFM (looking for more) portal asks — not LFW.
  "lfm%s+.-ports?",
  "lfm%s+.-portals?",
  "lfm%s+.-tps?",
  "lfm%s+mage%s+ports?",
  "lfm%s+mage%s+portals?",
  "lf%s+ports?%s+or%s+sums?", -- LF PORT OR SUM TO UC
  "lf%s+ports?%s+or%s+summons?",
  "lf%s+portals?%s+or%s+sums?",
  "lf%s+portals?%s+or%s+summons?",
  "lf%s+sums?%s+or%s+ports?", -- also buy-portal so either phrase counts
  "lf%s+sums?%s+or%s+portals?",
  "lf%s+summons?%s+or%s+ports?",
  "lf%s+summons?%s+or%s+portals?",
  "need%s+ports?",
  "need%s+portals?",
  "need%s+a%s+ports?",
  "need%s+a?%s*[%w'/%-]+%s+ports?", -- need a uc port / need uc port
  "need%s+a?%s*[%w'/%-]+%s+portals?",
  "need%s+[%w'/%-]+%s+tps?",
  "i%s+need.-ports?",
  "i%s+need.-portals?",
  "looking%s+for%s+ports?",
  "looking%s+for%s+portals?",
  "looking%s+for%s+[%w'/%-]+%s+ports?",
  "looking%s+for%s+[%w'/%-]+%s+portals?",
  "looking%s+for%s+[%w'/%-]+%s+tps?", -- looking for org tp
  "looking%s+for%s+tps?",
  "want%s+ports?",
  "want%s+portals?",
  "can%s+i%s+get%s+a?%s*ports?", -- can i get a port to UC
  "can%s+i%s+get%s+a?%s*portals?",
  "can%s+i%s+get%s+a?%s*tps?",
  "get%s+a%s+ports?%s+to",
  "get%s+a%s+portals?%s+to",
  "buying%s+teleports?", -- buying teleport FROM org to UC
  "buying%s+ports?",
  "buying%s+portals?",
  "buying%s+tps?",
  "buying.-teleports?",
  "buying.-ports?",
  "buying.-portals?",
  -- Common typos: bying / buyin / buyng
  "bying%s+ports?",
  "bying%s+portals?",
  "bying%s+tps?",
  "bying.-ports?",
  "bying.-portals?",
  "buying?%s+ports?", -- buyin / buying
  "buying?%s+portals?",
  "buying?.-ports?",
  "buy%s+teleports?",
  "buy%s+a%s+teleports?",
  "buy%s+ports?",
  "buy%s+a%s+ports?",
  "teleports?%s+from",
  "teleports?%s+to",
  -- WTB/LTB after the service ("port to org wtb")
  "ports?.-wtb",
  "portals?.-wtb",
  "tps?.-wtb",
  "ports?.-ltb",
  "portals?.-ltb",
  "tps?.-ltb",
  -- Asking around: "any mages in tb have port to UC?"
  "any%s+mages?.-ports?",
  "any%s+mages?.-portals?",
  "any%s+.-ports?%s+to",
  "any%s+.-portals?%s+to",
  -- "anybody/anyone/someone got port to org" (no space after "any" in anybody)
  "anybody.-ports?",
  "anybody.-portals?",
  "anybody.-tps?",
  "anybody.-summons?",
  "anybody.-sums?%f[%A]",
  "anyone.-ports?",
  "anyone.-portals?",
  "anyone.-tps?",
  "anyone.-summons?",
  "anyone.-sums?%f[%A]",
  "someone.-ports?",
  "someone.-portals?",
  "someone.-tps?",
  "got%s+a?%s*ports?%s+to",
  "got%s+a?%s*portals?%s+to",
  "got%s+a?%s*tps?%s+to",
  "have%s+ports?%s+to",
  "have%s+a%s+ports?%s+to",
  "have%s+portals?%s+to",
  "have%s+a%s+portals?%s+to",
  "mages?.-have%s+ports?",
  "mages?.-have%s+portals?",
}

local OFFER_PORTAL = {
  "wts%s+ports?",
  "wts%s+portals?",
  "wts%s+[%w'/%-]+%s+ports?", -- WTS Ogr Port 50s
  "wts%s+[%w'/%-]+%s+portals?", -- WTS Ogr Portal 50s
  "wts.-portals?", -- WTS … waters … portals 50s
  "wts.-ports?",
  "selling%s+ports?",
  "selling%s+portals?",
  "selling%s+[%w'/%-]+%s+ports?", -- Selling UC ports
  "selling%s+[%w'/%-]+%s+portals?",
  "selling.-portals?",
  "selling.-ports?",
  "portals?%s+to",
  "ports?%s+to",
  "porting%s+to", -- PORTING TO UC FROM ORG …
  "ports?%s+in",
  "portals?%s+in",
  "ports?%s+[%a].-%-+%s*>", -- PORTS ORG ---> … / PORTS TB ------ >
  "portals?%s+[%a].-%-+%s*>",
  "^ports?%s+[%a]", -- PORTS ORG …
  "^portals?%s+[%a]",
  "mage%s+portals?", -- mage portal / mage ports
  "mage%s+ports?",
  "free%s+.-portals?", -- FREE MAGE PORTS … TIPS APPRECIATED
  "free%s+.-ports?",
  "offering%s+portals?",
  "offering%s+ports?",
  "lfw.-portals?", -- LFW … portals (craftsman / mage ad)
  "lfw.-ports?",
  "&%s*portals?",
  "portals?%s*/",
  "portals?%s+for%s+tips?",
  "ports?%s+for%s+tips?",
  "portals?%s+/%s*%d+", -- portals / 55 water
  "ports?%s+/%s*%d+",
  "pay%s+what%s+you%s+like",
  "pay%s+what%s+you%s+want",
}

local function matches(patterns, text)
  for _, pat in ipairs(patterns) do
    if text:find(pat) then return true end
  end
  return false
end

-- Fluff that appears around arrows ("now ---> whisper") but is not a place.
local ARROW_NOISE = {
  now = true, whisper = true, pst = true, me = true, inv = true, word = true,
  the = true, a = true, an = true, to = true, ["for"] = true, tips = true, tip = true,
  please = true, asap = true, only = true, just = true, ["then"] = true, here = true,
  there = true, come = true, go = true, get = true, ["and"] = true, ["or"] = true,
  water = true, stacks = true, stack = true, each = true,
  -- English filler often captured by "to X" ("dont get to full of yourselfs").
  full = true, of = true, yourself = true, yourselfs = true, yourselves = true,
  so = true, as = true, soon = true, they = true, will = true, be = true,
  dont = true, ["don't"] = true, open = true, ["in"] = true,
}

local function cleanDest(dest)
  if not dest then return nil end
  dest = dest:gsub("[!%.,;:].*$", "")
  dest = dest:gsub("%s+from%s+.*$", "") -- "org from tb" → "org"
  dest = dest:gsub("%s+in%s+.*$", "") -- "org in uc" → "org"
  dest = dest:gsub("%s+to%s+.*$", "") -- "uc to tb" → "uc"
  dest = dest:gsub("%s+and%s*.*$", "") -- "ogr and" / "ogr and water"
  dest = dest:gsub("%s+for%s*.*$", "")
  dest = dest:gsub("%s+pst.*$", "") -- "tb pst" → "tb"
  dest = dest:gsub("%s+please.*$", "")
  dest = dest:gsub("%s+%d+.*$", "")
  dest = dest:gsub("%s+each.*$", "")
  dest = dest:gsub("%s+summons?.*$", "")
  dest = dest:gsub("%s+sums?.*$", "") -- "kargath sum"
  dest = dest:gsub("%s+ports?.*$", "")
  dest = dest:gsub("%s+portals?.*$", "")
  dest = dest:gsub("%s+tps?.*$", "")
  dest = dest:match("^%s*(.-)%s*$")
  if dest and ARROW_NOISE[dest:lower()] then return nil end
  if dest and #dest >= 2 and #dest <= 40 then return dest end
end

-- Prefer a token that resolves; for "ogr and" after clean → "ogr".
-- Never keep unresolved words ("full", "yourselfs") as destinations.
local function refinePlace(dest)
  dest = cleanDest(dest)
  if not dest then return nil end
  if ARROW_NOISE[dest:lower()] then return nil end
  if Taxi.Destinations.Resolve(dest) then return dest end
  local first = dest:match("^([%w'/%-]+)")
  if first and first ~= dest and not ARROW_NOISE[first:lower()] then
    if Taxi.Destinations.Resolve(first) then return first end
  end
  return nil
end

local function isPlaceToken(tok)
  if type(tok) ~= "string" or tok == "" then return false end
  if ARROW_NOISE[tok:lower()] then return false end
  return Taxi.Destinations.Resolve(tok) ~= nil
end

--- True when dest and/or from resolve to a known place (tb/org → either piece).
--- Do not ipairs({dest, from}): a nil dest stops ipairs before from is checked.
local function hasKnownPlace(dest, from)
  local tokens = {}
  if type(dest) == "string" and dest ~= "" then tokens[#tokens + 1] = dest end
  if type(from) == "string" and from ~= "" then tokens[#tokens + 1] = from end
  for _, token in ipairs(tokens) do
    for piece in (token .. "/"):gmatch("([^/]*)/") do
      piece = piece:match("^%s*(.-)%s*$")
      if piece and piece ~= "" and isPlaceToken(piece) then return true end
    end
  end
  return false
end

local PORTAL_TOKEN_NOISE = {
  ports = true, port = true, portals = true, portal = true, porting = true,
  teleport = true, teleports = true, tps = true, tp = true,
  wts = true, wtb = true, selling = true, offering = true, lfw = true, mage = true,
  any = true, city = true, cities = true, pay = true, what = true, you = true,
  like = true, pst = true, inv = true, ["for"] = true, the = true, a = true,
  an = true, tips = true, tip = true, each = true, water = true, stacks = true,
  stack = true, please = true, whisper = true, me = true, ["and"] = true,
  ["or"] = true, ["in"] = true, ["to"] = true, from = true, now = true,
}

local function allCapitalPortals()
  return Taxi.Destinations.AllCapitals()
end

local function capitalFromToken(tok)
  if type(tok) ~= "string" or tok == "" then return nil end
  local key = tok:lower()
  if PORTAL_TOKEN_NOISE[key] or ARROW_NOISE[key] then return nil end
  local place = Taxi.Destinations.Resolve(tok)
  if place and Taxi.CAPITALS[place.name] then return place.name end
end

local function splitPlaceList(s)
  local out = {}
  if type(s) ~= "string" or s == "" then return out end
  -- "org and uc" / "tb or uc" / "org, uc"
  s = s:gsub("%s+and%s+", "/"):gsub("%s+or%s+", "/"):gsub("%s*,%s*", "/")
  for piece in (s .. "/"):gmatch("([^/]*)/") do
    piece = piece:match("^%s*(.-)%s*$")
    if piece and piece ~= "" then out[#out + 1] = piece end
  end
  return out
end

local function addCapital(set, tok)
  local cap = capitalFromToken(tok)
  if cap then set[cap] = true end
end

local function addCapitalList(set, list)
  for _, piece in ipairs(splitPlaceList(list)) do
    addCapital(set, piece)
    -- "tb or uc" already split; also walk words inside a piece.
    for word in piece:gmatch("[%w'%-]+") do
      addCapital(set, word)
    end
  end
end

local function setSize(set)
  local n = 0
  for _ in pairs(set) do n = n + 1 end
  return n
end

--- Split "PORTS TB ------ > UC OR ORG …" into left token and right-hand text.
--- Allows spaces between dashes and ">" ("------ >").
local function splitPortalArrow(msg)
  local left, right = msg:match("([%w'/%-]+)%s*%-+%s*>%s*(.+)$")
  if left and right then return left, right end
  left, right = msg:match("([%w'/%-]+)%s*→%s*(.+)$")
  if left and right then return left, right end
end

local function cleanPortalRhs(rhs)
  if not rhs then return nil end
  -- Sentence end is . ! ; : — keep commas so "Orgrimmar, Thunder Bluff" survives.
  rhs = rhs:gsub("[!%.;:].*$", "")
  rhs = rhs:gsub("%s+%d+%s*[gs]c?.*$", "")
  rhs = rhs:gsub("%s+pay%s+.*$", "")
  rhs = rhs:gsub("%s+for%s+tips?.*$", "")
  rhs = rhs:gsub("%s+tips?.*$", "")
  rhs = rhs:gsub("%s+pst.*$", "")
  return rhs:match("^%s*(.-)%s*$")
end

--- Leading place tokens joined by and/or/slash/comma ("org and uc", "UC / TB",
--- "Orgrimmar, Thunder Bluff"). Stops at unrelated words ("UC / TB and Lvl …").
--- Slash/comma lists go through addCapitalList so multi-word capitals Resolve.
local function addPlaceChain(set, text)
  if type(text) ~= "string" or text == "" then return end
  -- Comma lists need the full "Thunder Bluff" piece (not word-at-a-time).
  if text:find(",", 1, true) then
    addCapitalList(set, cleanPortalRhs(text) or text)
    return
  end
  local first, rest = text:match("^([%w'/%-]+)(.*)$")
  if not first then return end
  local before = setSize(set)
  addCapitalList(set, first)
  if setSize(set) == before then return end
  rest = rest or ""
  while true do
    -- Prefer spaced "/" before and/or so "UC / TB and Lvl" keeps TB.
    local tok, more = rest:match("^%s*/%s*([%w'/%-]+)(.*)$")
    if not tok then
      tok, more = rest:match("^%s+and%s+([%w'/%-]+)(.*)$")
    end
    if not tok then
      tok, more = rest:match("^%s+or%s+([%w'/%-]+)(.*)$")
    end
    if not tok then break end
    before = setSize(set)
    addCapitalList(set, tok)
    if setSize(set) == before then break end
    rest = more or ""
  end
end

--- Capitals this mage ad offers. Empty mention → all capitals.
--- "in/from X" and arrow-left are location, not portals (unless also a dest).
local function extractMagePortals(msg, fromToken)
  local set = {}
  local arrowLeft, arrowRhs = splitPortalArrow(msg)
  local arrowLoc = arrowLeft and capitalFromToken(arrowLeft) or nil

  if arrowRhs then
    -- Arrow ads: only the right-hand cities are portal destinations.
    local rhs = cleanPortalRhs(arrowRhs)
    if rhs and rhs ~= "" then
      addCapitalList(set, rhs)
      addPlaceChain(set, rhs)
      for word in rhs:gmatch("[%w'%-]+") do
        addCapital(set, word)
      end
    end
  else
    -- "to org and uc" — chain past and/or, not only the first token.
    for tail in msg:gmatch("to%s+([%w'/%-]+.*)") do
      addPlaceChain(set, tail)
    end
    for list in msg:gmatch("ports?%s+([%w'/%-]+)") do
      addCapitalList(set, list)
    end
    for list in msg:gmatch("portals?%s+([%w'/%-]+)") do
      addCapitalList(set, list)
    end
    for tok in msg:gmatch("([%w'/%-]+)%s+ports?") do
      addCapital(set, tok)
    end
    for tok in msg:gmatch("([%w'/%-]+)%s+portals?") do
      addCapital(set, tok)
    end
    -- "in Orgrimmar: Orgrimmar, Undercity, Thunder Bluff. Whisper…"
    for list in msg:gmatch("in%s+[%w'/%-]+%s*:%s*([^%.%!]+)") do
      local cleaned = list
        :gsub("%s+whisper.*$", "")
        :gsub("%s+pst.*$", "")
        :gsub("%s+and%s+your.*$", "")
      addCapitalList(set, cleaned)
    end
  end

  -- Drop location-only capitals from "in X" / "from X" / arrow-left.
  local locOnly = {}
  if arrowLoc then locOnly[arrowLoc] = true end
  for tok in msg:gmatch("ports?%s+in%s+([%w'/%-]+)") do
    local cap = capitalFromToken(tok)
    if cap then locOnly[cap] = true end
  end
  for tok in msg:gmatch("portals?%s+in%s+([%w'/%-]+)") do
    local cap = capitalFromToken(tok)
    if cap then locOnly[cap] = true end
  end
  for tok in msg:gmatch("%sin%s+([%w'/%-]+)") do
    local cap = capitalFromToken(tok)
    if cap then locOnly[cap] = true end
  end
  for tok in msg:gmatch("%sfrom%s+([%w'/%-]+)") do
    local cap = capitalFromToken(tok)
    if cap then locOnly[cap] = true end
  end
  -- Dest-side mentions stay even if also "in X" elsewhere ("in UC to TB").
  local destMention = {}
  if arrowRhs then
    for cap in pairs(set) do destMention[cap] = true end
  else
    -- Same place-chain as extract ("to UC / TB and Lvl …" → both capitals).
    for tail in msg:gmatch("to%s+([%w'/%-]+.*)") do
      local tmp = {}
      addPlaceChain(tmp, tail)
      for cap in pairs(tmp) do destMention[cap] = true end
    end
    for list in msg:gmatch("ports?%s+([%w'/%-]+)") do
      if not list:match("^in$") and not list:match("^in%s") then
        for _, piece in ipairs(splitPlaceList(list)) do
          local cap = capitalFromToken(piece)
          if cap then destMention[cap] = true end
        end
      end
    end
    for tok in msg:gmatch("([%w'/%-]+)%s+ports?") do
      local cap = capitalFromToken(tok)
      if cap then destMention[cap] = true end
    end
    for list in msg:gmatch("in%s+[%w'/%-]+%s*:%s*([^%.%!]+)") do
      local cleaned = list
        :gsub("%s+whisper.*$", "")
        :gsub("%s+pst.*$", "")
        :gsub("%s+and%s+your.*$", "")
      for _, piece in ipairs(splitPlaceList(cleaned)) do
        local cap = capitalFromToken(piece)
        if cap then destMention[cap] = true end
      end
    end
  end

  for cap in pairs(locOnly) do
    if not destMention[cap] then set[cap] = nil end
  end
  if fromToken then
    local fromCap = capitalFromToken(fromToken)
    if fromCap and locOnly[fromCap] and not destMention[fromCap] then
      set[fromCap] = nil
    end
  end

  local out = {}
  for _, name in ipairs(Taxi.CAPITAL_ORDER or {}) do
    if set[name] then out[#out + 1] = name end
  end
  for name in pairs(set) do
    local seen = false
    for _, n in ipairs(out) do
      if n == name then seen = true break end
    end
    if not seen then out[#out + 1] = name end
  end

  if #out == 0 then return allCapitalPortals() end
  return out
end

local function portalsDestLabel(portals)
  if not portals or #portals == 0 then return nil end
  local all = allCapitalPortals()
  if #portals == #all then return nil end
  local labels = {}
  for _, name in ipairs(portals) do
    labels[#labels + 1] = name
  end
  return table.concat(labels, " / ")
end

--- "org -> uc" / "org-->uc" / "uc>tb" / "tb ------ > uc" / "org → uc" → from, to
local function extractArrow(text)
  -- Zero or more dashes so "WTB PORT UC>TB" works (not only "UC -> TB").
  local a, b = text:match("([%w'/%-]+)%s*%-*%s*>%s*([%w'/%-]+)")
  if a and b and isPlaceToken(a) and isPlaceToken(b) then return a, b end
  a, b = text:match("([%w'/%-]+)%s*→%s*([%w'/%-]+)")
  if a and b and isPlaceToken(a) and isPlaceToken(b) then return a, b end
end

--- "pay what you like" / "for tips" → tips (sorts as 0 copper on Dest).
local function isTipsPrice(msg)
  if not msg or msg == "" then return false end
  if msg:find("pay%s+what%s+you%s+like") then return true end
  if msg:find("pay%s+what%s+you%s+want") then return true end
  if msg:find("for%s+tips?") then return true end
  if msg:find("tips%s+welcome") then return true end
  if msg:find("tips%s+appreciated") then return true end
  if msg:find("tip%s+appreciated") then return true end
  -- "PORTS … TIPs :)" / bare "tips" without a coin amount.
  if msg:find("%stips?%f[%A]") or msg:find("^tips?%f[%A]") then return true end
  if msg:find("%spwyl%s*") or msg:find("^pwyl") or msg:find("%spwyl$") then return true end
  return false
end

-- Lua patterns do not backtrack: try two-word places before one-word.
-- Must start with a letter so "TB -" does not become a two-word place.
local W = "[%a][%w'/%-]*"
local function firstMatch(text, patterns)
  for _, pat in ipairs(patterns) do
    local hit = refinePlace(text:match(pat))
    if hit then return hit end
  end
end

--- Standing location for a portal ad ("in Orgrimmar:", "ports in UC", arrow-left).
local function extractPortalStanding(msg)
  if not msg or msg == "" then return nil end
  return firstMatch(msg, {
    "ports?%s+in%s+(" .. W .. "%s+" .. W .. ")",
    "ports?%s+in%s+(" .. W .. ")",
    "portals?%s+in%s+(" .. W .. "%s+" .. W .. ")",
    "portals?%s+in%s+(" .. W .. ")",
    -- "service in Orgrimmar:" before bare "in X"
    "%sin%s+(" .. W .. "%s+" .. W .. ")%s*:",
    "%sin%s+(" .. W .. ")%s*:",
    "%sin%s+(" .. W .. "%s+" .. W .. ")",
    "%sin%s+(" .. W .. ")",
    "%sfrom%s+(" .. W .. "%s+" .. W .. ")",
    "%sfrom%s+(" .. W .. ")",
  })
end

--- Mage "PORTS TB ------ > UC OR ORG": arrow-left is where they stand.
local function portalOfferFrom(msg, from)
  local arrowFrom = select(1, extractArrow(msg))
  if not arrowFrom then
    local left = select(1, splitPortalArrow(msg))
    if left and isPlaceToken(left) then arrowFrom = left end
  end
  if arrowFrom then return arrowFrom end
  if from then return from end
  return extractPortalStanding(msg)
end

local function extractDest(text)
  local _, arrowTo = extractArrow(text)
  if arrowTo then return refinePlace(arrowTo) end
  return firstMatch(text, {
    -- Prefer "to X from/in Y" so dest is only X (not "org in uc").
    "to%s+(" .. W .. "%s+" .. W .. ")%s+from%s+",
    "to%s+(" .. W .. ")%s+from%s+",
    "to%s+(" .. W .. "%s+" .. W .. ")%s+in%s+",
    "to%s+(" .. W .. ")%s+in%s+",
    -- "from org to UC" — dest is the to-side.
    "from%s+[%w'/%-]+%s+to%s+(" .. W .. "%s+" .. W .. ")",
    "from%s+[%w'/%-]+%s+to%s+(" .. W .. ")",
    -- One-word "to X" before two-word so "to ogr and …" ≠ "ogr and".
    "to%s+(" .. W .. ")%s+and%s+",
    "to%s+(" .. W .. "%s+" .. W .. ")",
    "to%s+(" .. W .. ")",
    "looking%s+for%s+(" .. W .. "%s+" .. W .. ")%s+tps?",
    "looking%s+for%s+(" .. W .. ")%s+tps?",
    "looking%s+for%s+(" .. W .. "%s+" .. W .. ")%s+ports?",
    "looking%s+for%s+(" .. W .. ")%s+ports?",
    "looking%s+for%s+(" .. W .. "%s+" .. W .. ")%s+portals?",
    "looking%s+for%s+(" .. W .. ")%s+portals?",
    -- "need a uc port" before two-word ("a uc")
    "need%s+a%s+(" .. W .. ")%s+ports?",
    "need%s+a%s+(" .. W .. ")%s+portals?",
    "need%s+a?%s*(" .. W .. "%s+" .. W .. ")%s+ports?",
    "need%s+a?%s*(" .. W .. ")%s+ports?",
    "need%s+a?%s*(" .. W .. "%s+" .. W .. ")%s+portals?",
    "need%s+a?%s*(" .. W .. ")%s+portals?",
    "need%s+a?%s*(" .. W .. ")%s+tps?",
    "wts%s+(" .. W .. "%s+" .. W .. ")%s+summons?",
    "wts%s+(" .. W .. ")%s+summons?",
    "wts%s+(" .. W .. ")%s+sums?", -- wts kargath sum
    -- "WTS Summons TB 50s" — place after the service word
    "summons?%s+(" .. W .. "%s+" .. W .. ")",
    "summons?%s+(" .. W .. ")",
    "sums?%s+(" .. W .. ")",
    -- "uc Summons 70s" — place before the service word
    "(" .. W .. "%s+" .. W .. ")%s+summons?",
    "(" .. W .. ")%s+summons?",
    "(" .. W .. "%s+" .. W .. ")%s+sums?%s*%d",
    "(" .. W .. ")%s+sums?%s*%d",
    "wts%s+(" .. W .. "%s+" .. W .. ")%s+ports?",
    "wts%s+(" .. W .. ")%s+ports?",
    "wts%s+(" .. W .. "%s+" .. W .. ")%s+portals?",
    "wts%s+(" .. W .. ")%s+portals?",
    "wtb%s+(" .. W .. "%s+" .. W .. ")%s+summons?",
    "wtb%s+(" .. W .. ")%s+summons?",
    "wtb%s+(" .. W .. ")%s+sums?", -- wtb kargath sum 1g
    "wtb%s+(" .. W .. "%s+" .. W .. ")%s+ports?",
    "wtb%s+(" .. W .. ")%s+ports?",
    "wtb%s+(" .. W .. "%s+" .. W .. ")%s+portals?",
    "wtb%s+(" .. W .. ")%s+portals?",
    "wtb%s+(" .. W .. ")%s+tps?",
    "lf%s+(" .. W .. "%s+" .. W .. ")%s+summons?",
    "lf%s+(" .. W .. ")%s+summons?",
    "lf%s+(" .. W .. ")%s+sums?",
    "lf%s+(" .. W .. "%s+" .. W .. ")%s+ports?",
    "lf%s+(" .. W .. ")%s+ports?",
    "lf%s+(" .. W .. ")%s+tps?",
    "need%s+(" .. W .. ")%s+sums?",
    "need%s+(" .. W .. ")%s+summons?",
    -- "wtb port org" / "port uc"
    "ports?%s+(" .. W .. "%s+" .. W .. ")",
    "ports?%s+(" .. W .. ")",
    "portals?%s+(" .. W .. "%s+" .. W .. ")",
    "portals?%s+(" .. W .. ")",
    "(" .. W .. ")%s+tps?",
  })
end

--- Party size for buyers; default 1. "2 of us", "x3", "3 people", etc.
local function extractQty(text)
  local n = text:match("(%d+)%s+of%s+us")
    or text:match("(%d+)%s+people")
    or text:match("(%d+)%s+pax")
    or text:match("party%s+of%s+(%d+)")
    or text:match("(%d+)%s*x%s")
    or text:match("(%d+)%s*x$")
    or text:match("%sx%s*(%d+)")
    or text:match("(%d+)%s+man")
  n = tonumber(n)
  if n and n >= 2 and n <= 40 then return n end
  return 1
end

local function extractFrom(text)
  local arrowFrom = extractArrow(text)
  if arrowFrom then return cleanDest(arrowFrom) end

  local function grab(patterns)
    for _, pat in ipairs(patterns) do
      local a, b = text:match(pat)
      -- Patterns with two captures: dest, from — use the last capture.
      local hit = refinePlace(b or a)
      if hit then return hit end
    end
  end

  return grab({
    "to%s+(" .. W .. "%s+" .. W .. ")%s+from%s+(" .. W .. "%s+" .. W .. ")",
    "to%s+(" .. W .. "%s+" .. W .. ")%s+from%s+(" .. W .. ")",
    "to%s+(" .. W .. ")%s+from%s+(" .. W .. "%s+" .. W .. ")",
    "to%s+(" .. W .. ")%s+from%s+(" .. W .. ")",
    "to%s+(" .. W .. "%s+" .. W .. ")%s+in%s+(" .. W .. "%s+" .. W .. ")",
    "to%s+(" .. W .. "%s+" .. W .. ")%s+in%s+(" .. W .. ")",
    "to%s+(" .. W .. ")%s+in%s+(" .. W .. "%s+" .. W .. ")",
    "to%s+(" .. W .. ")%s+in%s+(" .. W .. ")",
    -- "from org to UC" — from is the from-side (before bare from).
    "from%s+(" .. W .. "%s+" .. W .. ")%s+to%s+",
    "from%s+(" .. W .. ")%s+to%s+",
    "from%s+(" .. W .. "%s+" .. W .. ")",
    "from%s+(" .. W .. ")",
    -- "ports in UC to …" — one-word before two-word ("uc to")
    "ports?%s+in%s+(" .. W .. ")%s+to%s+",
    "portals?%s+in%s+(" .. W .. ")%s+to%s+",
    "ports?%s+in%s+(" .. W .. "%s+" .. W .. ")",
    "ports?%s+in%s+(" .. W .. ")",
    "portals?%s+in%s+(" .. W .. "%s+" .. W .. ")",
    "portals?%s+in%s+(" .. W .. ")",
    -- "any mages in tb have port to UC?" — standing city before have/port.
    "mages?%s+in%s+(" .. W .. "%s+" .. W .. ")",
    "mages?%s+in%s+(" .. W .. ")",
    "locks?%s+in%s+(" .. W .. "%s+" .. W .. ")",
    "locks?%s+in%s+(" .. W .. ")",
    "in%s+(" .. W .. "%s+" .. W .. ")%s+have%s+",
    "in%s+(" .. W .. ")%s+have%s+",
    "ports?%s+(" .. W .. "%s+" .. W .. ")%s+to%s+",
    "ports?%s+(" .. W .. ")%s+to%s+",
    "portals?%s+(" .. W .. "%s+" .. W .. ")%s+to%s+",
    "portals?%s+(" .. W .. ")%s+to%s+",
    "tps?%s+(" .. W .. ")%s+to%s+",
    "summons?%s+(" .. W .. "%s+" .. W .. ")%s+to%s+",
    "summons?%s+(" .. W .. ")%s+to%s+",
  })
end

--- Parse a public chat line from any watched channel/type.
--- channelName is informational (Trade, YELL, Guild, …).
--- guid is CHAT_MSG arg12 — used for real class via GetPlayerInfoByGUID.
--- heard (optional): { wallTime, lastSeen, silent }
---   wallTime/lastSeen — keep original heard time (PARSE_VERSION reparse).
---   silent — skip Comms.Notify (reparse must not look like a fresh shout).
function ChatWatch.Parse(text, playerName, channelName, guid, heard)
  if type(guid) == "table" and heard == nil then
    heard = guid
    guid = nil
  end
  heard = type(heard) == "table" and heard or nil

  local name = Taxi.Util.NormalizeName(playerName)
  if not name then return end
  local me = Taxi.Util.PlayerName()
  if me and name:lower() == me:lower() then return end

  local raw = text or ""
  -- Strip |c / |H escapes before matching so color codes aren't read as money/dest.
  local msg = Taxi.Util.StripWowEscapes(raw):lower()
  if msg == "" then return end

  -- Prefer money after the service word so "1g waters … portals 50s" → 50s.
  local function servicePrice(kinds)
    for i = 1, #kinds do
      local after = msg:match(kinds[i] .. "(.+)$")
      if after then
        local p = Taxi.Util.ParseMoney(after)
        if p then return p end
      end
    end
    return Taxi.Util.ParseMoney(msg)
  end
  local price = Taxi.Util.ParseMoney(msg)
  local zone = Taxi.Util.ZoneText()
  local dest = extractDest(msg)
  local from = extractFrom(msg)
  local qty = extractQty(msg)
  local now = Taxi.Util.Now()
  local wallNow = Taxi.Util.WallClock and Taxi.Util.WallClock() or nil
  local heardWall = heard and tonumber(heard.wallTime) or nil
  local heardSeen = heard and tonumber(heard.lastSeen) or nil
  local knownClass = Taxi.Util.ClassFromGUID(guid)

  -- "HIRING warlocks / portal clickers" is recruitment, not a summons offer.
  if matches(RECRUIT, msg) and not matches(SELL_INTENT, msg) then
    return
  end

  local function upsert(role, opts)
    opts = opts or {}
    local entryPrice = price
    local entryFrom = from
    local entryDest = dest
    local entryPortals = opts.portals
    local entryTips = opts.tips and true or nil
    if entryTips then
      entryPrice = 0
    elseif opts.assumePrice and not entryPrice then
      entryPrice = Taxi.ASSUMED_PRICE or 5000
    end
    if opts.fromZone and (not entryFrom or entryFrom == "") then
      -- Prefer city from channel name ("General - Orgrimmar"); else listener zone.
      entryFrom = opts.fromPlace or zone
    end
    -- Whisper summon ask: they want to come to where you are.
    if opts.destHere and (not entryDest or entryDest == "") and zone and zone ~= "" then
      entryDest = zone
    end
    if entryPortals and (not entryDest or entryDest == "" or entryDest == "in") then
      entryDest = portalsDestLabel(entryPortals) or entryDest
    end
    if entryPortals and entryDest == "in" then
      entryDest = portalsDestLabel(entryPortals)
    end
    -- Prefer real class from chat GUID; only fall back to service role guess.
    local class = knownClass
    if not class then
      if role == Taxi.ROLES.WARLOCK then
        class = "WARLOCK"
      elseif role == Taxi.ROLES.MAGE then
        class = "MAGE"
      end
    end
    local entry = Taxi.Registry.Upsert({
      name = name,
      role = role,
      class = class,
      source = Taxi.SOURCES.TRADE,
      price = entryPrice,
      dest = entryDest,
      from = entryFrom,
      portals = entryPortals,
      tips = entryTips,
      qty = (role == Taxi.ROLES.BUYER) and qty or nil,
      zone = zone,
      channel = channelName,
      raw = raw,
      lastSeen = heardSeen or now,
      wallTime = heardWall or wallNow,
      hasAddon = false,
      assumedPrice = (not entryTips) and opts.assumePrice and price == nil or nil,
      parseVersion = Taxi.PARSE_VERSION or 1,
    })
    if entry and Taxi.Comms and Taxi.Comms.Notify and not (heard and heard.silent) then
      Taxi.Comms.Notify("trade", entry)
    end
    return entry
  end

  -- Soft From = where we heard the line (Yell/Say/Trade/General/LocalDefense).
  -- Explicit "from/in X" in the message already wins (only fills when empty).
  local function isLocalChannel(ch)
    if type(ch) ~= "string" then return false end
    local u = ch:upper()
    return u == "YELL" or u == "SAY"
      or u:find("YELL", 1, true) ~= nil
      or u:find("SAY", 1, true) ~= nil
  end
  local function isTradeChannel(ch)
    if type(ch) ~= "string" then return false end
    return ch:lower():find("trade", 1, true) ~= nil
  end
  local function isCityZoneChannel(ch)
    if type(ch) ~= "string" then return false end
    local lower = ch:lower()
    return lower:find("general", 1, true) ~= nil
      or lower:find("localdefense", 1, true) ~= nil
      or lower:find("local defense", 1, true) ~= nil
  end
  --- "General - Orgrimmar" / "Local Defense - Undercity" → place when known.
  --- Ignore generic suffixes ("Trade - City", "Trade - English 52").
  local function channelPlace(ch)
    if type(ch) ~= "string" then return nil end
    local suffix = ch:match("%-%s*(.+)$")
    if not suffix then return nil end
    suffix = suffix:match("^%s*(.-)%s*$") or ""
    local key = suffix:lower()
    if key == "" or key == "city" or key:find("^english") or key:find("service", 1, true) then
      return nil
    end
    return refinePlace(suffix)
  end
  local localFrom = isLocalChannel(channelName)
  local softFrom = localFrom or isTradeChannel(channelName) or isCityZoneChannel(channelName)
  local softFromPlace = softFrom and channelPlace(channelName) or nil

  -- WTB/LF buy intent wins over offer phrases like "sum to" / "port to"
  -- ("WTB PORT / SUM TO TB FROM ORG" is a buyer, not a lock/mage seller).
  local isBuySummon = matches(BUY_SUMMON, msg)
  local isBuyPortal = matches(BUY_PORTAL, msg)
  local isBuying = isBuySummon or isBuyPortal
  -- Questions / open asks with "port to" / "summon to" and no sell intent are
  -- buyers, not ads ("any mages in tb have port to UC?", "anybody got port to org").
  if not isBuying and not matches(SELL_INTENT, msg) then
    local askCue = msg:find("%?", 1, true)
      or msg:find("anybody", 1, true)
      or msg:find("anyone", 1, true)
      or msg:find("someone", 1, true)
    if askCue and matches({ "ports?%s+to", "portals?%s+to", "summons?%s+to", "sums?%s+to" }, msg) then
      isBuyPortal = isBuyPortal or msg:find("port", 1, true) ~= nil
      isBuySummon = isBuySummon or (msg:find("sum", 1, true) ~= nil and not isBuyPortal)
      isBuying = isBuySummon or isBuyPortal
    end
  end

  if matches(OFFER_SUMMON, msg) and not isBuying then
    -- Skip vague "offering summons" with no resolvable city/zone/dungeon.
    if not hasKnownPlace(dest, from) then return end
    price = servicePrice({ "summons?", "summoning", "summing", "sums?" })
    local tips = isTipsPrice(msg) and not price
    -- dest = summoning-to (message only). Location from yell/city channel or
    -- explicit from/in — never soft Trade From (brokers sell remote summons).
    local summonHere = localFrom or isCityZoneChannel(channelName)
    return upsert(Taxi.ROLES.WARLOCK, {
      assumePrice = not tips,
      tips = tips,
      fromZone = summonHere,
      fromPlace = summonHere and softFromPlace or nil,
    })
  end

  -- Portal offers before buys: LFW/craftsman ads say "portals" without WTS.
  if matches(OFFER_PORTAL, msg) and not isBuying then
    from = portalOfferFrom(msg, from)
    local portals = extractMagePortals(msg, from)
    -- Prefer slash-list / named capitals over a bad single-token dest ("in").
    local portalDest = portalsDestLabel(portals)
    if portalDest then
      dest = portalDest
    elseif dest == "in" or (dest and not hasKnownPlace(dest, nil) and not capitalFromToken(dest)) then
      dest = nil
    end
    price = servicePrice({ "portals?", "ports?", "porting" })
    -- Tips only when the ad asks for tips / PWYL and states no coin amount.
    local tips = isTipsPrice(msg) and not price
    -- Location from yell/city channel or explicit from/in — never soft Trade
    -- From (Trade is cross-city; "WTS PORT TO ORG" ≠ standing in Org).
    local portalHere = localFrom or isCityZoneChannel(channelName)
    return upsert(Taxi.ROLES.MAGE, {
      assumePrice = not tips,
      tips = tips,
      fromZone = portalHere,
      fromPlace = portalHere and softFromPlace or nil,
      portals = portals,
    })
  end

  if isBuying then
    local isWhisper = type(channelName) == "string"
      and channelName:upper():find("WHISPER", 1, true)
    -- Whisper summon asks inherit our zone as To; everything else needs a real place.
    local destHere = isWhisper and isBuySummon
    -- Yell/say summon with no To still counts (From = here). Portal buys need a place.
    local localSummon = localFrom and isBuySummon and not isBuyPortal
    if not destHere and not localSummon and not hasKnownPlace(dest, from) then
      return
    end
    return upsert(Taxi.ROLES.BUYER, {
      assumePrice = true,
      fromZone = softFrom,
      fromPlace = softFromPlace,
      destHere = destHere, -- whisper summon: To = where we are
    })
  end
end

function ChatWatch.HandleChannel(text, playerName, _, _, channelName, _, _, _, _, _, _, guid)
  ChatWatch.Parse(text, playerName, channelName, guid)
end
