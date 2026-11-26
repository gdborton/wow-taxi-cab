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
Taxi.DEMAND_WINDOW = 3600 -- demand gold/hr rolling window (seconds)
Taxi.DEMAND_BUCKET = 60 -- per-minute buckets inside the window
Taxi.DEMAND_UI_INTERVAL = 30 -- how often the Demand tab redraws gold/hr
Taxi.BROADCAST_INTERVAL = 12
Taxi.SOUL_SHARD_ID = 6265
Taxi.RUNE_OF_PORTALS_ID = 17032 -- mage portal reagent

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
-- Assumed asking price for Dest potentials (who-list prospects).
Taxi.ASSUMED_PRICE = 5000 -- 50s
