local ADDON, Taxi = ...

Taxi.ADDON = ADDON
Taxi.TITLE = "Taxi Cab"
Taxi.VERSION = "0.0.1"
Taxi.PREFIX = "Taxi1"
Taxi.CHANNEL = "TaxiNet"
Taxi.MAX_MSG = 240
Taxi.STALE_SECONDS = 180
Taxi.TRADE_STALE = 300
Taxi.BUYER_STALE = 120 -- buyers tab live listing window
-- Cap live registry (buyers + sellers + prospects); LRU by lastSeen/wallTime.
Taxi.MAX_REGISTRY = 1000
-- Bump when ChatWatch trade-parse rules change. Stale knownSellers with an
-- older parseVersion are dropped (and reparsed from raw once on load).
Taxi.PARSE_VERSION = 6
-- Known chat sellers (no Taxi addon): stay listed across reloads; yellow check after this.
Taxi.KNOWN_SELLER_YELLOW = 300 -- wall-clock seconds since last heard → yellow ✓
Taxi.KNOWN_SELLER_KEEP = 86400 -- wall-clock keep window (persist + list)
Taxi.DEMAND_WINDOW = 3600 -- demand gold/hr rolling window (seconds)
Taxi.DEMAND_BUCKET = 60 -- per-minute buckets inside the window
Taxi.DEMAND_UI_INTERVAL = 30 -- how often the Demand tab redraws gold/hr
Taxi.BROADCAST_INTERVAL = 12
Taxi.SOUL_SHARD_ID = 6265
Taxi.RUNE_OF_PORTALS_ID = 17032 -- mage portal reagent
-- Forever Legacy "Reagent Economy" (Resourcefulness / Progression tree).
Taxi.REAGENT_ECONOMY_SPELL_ID = 1262638
Taxi.REAGENT_ECONOMY_NODE_ID = 110309
Taxi.LEGACY_TREE_PROGRESSION_ID = 1189 -- Constants.LegacyConsts.LEGACY_TREE_PROGRESSION_ID

-- Zones where Trade is routinely watched for travel ads.
Taxi.TRADE_ZONES = {
  ["Stormwind City"] = true,
  ["Ironforge"] = true,
  ["Darnassus"] = true,
  ["Orgrimmar"] = true,
  ["Undercity"] = true,
  ["Thunder Bluff"] = true,
  ["The Exodar"] = true,
  ["Silvermoon City"] = true,
  ["Shattrath City"] = true,
  ["Dalaran"] = true,
  ["Booty Bay"] = true,
}

Taxi.ROLES = {
  WARLOCK = "warlock",
  MAGE = "mage",
  CLICKER = "clicker",
  BUYER = "buyer",
}

Taxi.SOURCES = {
  ADDON = "addon",
  TRADE = "trade",
  PROSPECT = "prospect",
}

-- Capitals where mages learn portals (vanilla).
Taxi.CAPITALS = {
  ["Stormwind City"] = true,
  ["Ironforge"] = true,
  ["Darnassus"] = true,
  ["Orgrimmar"] = true,
  ["Undercity"] = true,
  ["Thunder Bluff"] = true,
}

-- Stable order for "all portals" when an ad names none.
Taxi.CAPITAL_ORDER = {
  "Orgrimmar",
  "Undercity",
  "Thunder Bluff",
  "Stormwind City",
  "Ironforge",
  "Darnassus",
}

-- Faction portal sets (vanilla). A full set displays as "All capitals".
Taxi.HORDE_CAPITALS = {
  "Orgrimmar",
  "Undercity",
  "Thunder Bluff",
}
Taxi.ALLIANCE_CAPITALS = {
  "Stormwind City",
  "Ironforge",
  "Darnassus",
}

Taxi.WARLOCK_SUMMON_LEVEL = 20
Taxi.MAGE_PORTAL_LEVEL = 40 -- fallback when a capital isn't listed below
-- Vanilla portal spell levels by destination capital.
Taxi.MAGE_PORTAL_LEVELS = {
  ["Orgrimmar"] = 40,
  ["Undercity"] = 40,
  ["Thunder Bluff"] = 50,
  ["Stormwind City"] = 40,
  ["Ironforge"] = 40,
  ["Darnassus"] = 50,
}
Taxi.WHO_MAX_LEVEL = 60
-- Client-side /who spacing: at most one SendWho per this many seconds.
-- Measured ~server accept gap; 7.5s leaves a little headroom.
Taxi.WHO_MIN_INTERVAL = 7.5
-- Give up on WHO_LIST_UPDATE after this many seconds (no response → empty).
Taxi.WHO_RESULT_TIMEOUT = 0.5
-- Assumed asking price for Dest potentials (who-list prospects).
Taxi.ASSUMED_PRICE = 5000 -- 50s
-- Warlock summons need this many players in-zone (lock + 2 clickers).
Taxi.SUMMON_PARTY_SIZE = 3
-- Find clickers button cooldown (seconds) after invite/shout.
Taxi.FIND_CLICKERS_COOLDOWN = 15
