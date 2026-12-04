# Taxi Cab — agent notes

## Outbound whispers (player DMs)

Every whisper sent to a player must end with:

```text
 - Taxi Cab addon
```

(leading space before the dash). Examples:

- `inv for summon to Undercity 30s - Taxi Cab addon`
- `inviting for port to Orgrimmar 50s - Taxi Cab addon`
- `inviting you to click a summon in The Barrens - Taxi Cab addon`

Prefer formatting helpers in `Util.lua` (`FormatDestRequestTell`, `FormatBuyerInviteTell`, `FormatClickerInviteTell`, …). `Util.SendOutboundChat` appends the suffix for `WHISPER` if missing — still write it into formatters so mock logs and tests show the final copy.

Trade channel asks may use the same suffix (`FormatDestTradeAsk`).

## Drive queue invites

Queue rows use an **Invite** button (not row click). The button calls `Self.CanInviteBuyer` and is disabled when the driver is not ready: no mats, party not nearby / full, wrong zone for the rider, or `pauseInDungeon` while in a dungeon. Enabled click sends `FormatBuyerInviteTell` then `InvitePlayer`.

## Find clickers / Find warlock / Broker

Drive status has **one** action button (Drive tab):

- **Find clickers** — warlock short on party, or clicker with a soft-summon warlock who still needs another clicker.
- **Find warlock** — clicker with no suitable warlock (none / not nearby / has Taxi).
- **Broker** — otherwise while offering; disabled until Ready. Posts Trade (Services) via `FormatBarkerAsk`: `WTS {summon|port} to {dests} {price}`.

Find modes take priority over Broker. Shared `FIND_CLICKERS_COOLDOWN` (15s).

## /who spacing

Assume **1 SendWho per `WHO_MIN_INTERVAL` (7.5s)**. `Prospects.GlobalWhoCooldownRemaining` gates multi-step Dest scans; server throttle messages still bump the wait (+0.5s buffer). Dest who results time out after `WHO_RESULT_TIMEOUT` (0.5s). Main window bottom-left shows `/who ready` or `/who ready in 1.5s`. While `/taxi debug` is open, the **Who** tab logs sends, results, deferrals, and rate-limits (hover for details; click to copy `/who …`). The **Comms** tab logs raw addon-channel payloads: inbound live, outbound as `OUT*` (muted while debug is open).

## Registry size + parse fixes

- Live `Registry.offers` is capped at `Taxi.MAX_REGISTRY` (1000) via LRU (`Registry.EnforceLimit`).
- Trade rows stamp `parseVersion = Taxi.PARSE_VERSION`. When parse rules change, **bump `PARSE_VERSION`** in `Constants.lua`. On load/prune, older trade/known-seller rows are dropped; known sellers with stored `raw` are reparsed **once** (not on a timer), keeping the original `wallTime` so Ready freshness is not reset.
