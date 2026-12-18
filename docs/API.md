# CraftPath API

CraftPath is two things: the profession window you see in game, and a **shared core** that
your other addons build on. The core holds prices, recipes, characters, holdings, cooldowns
and market signals. Prophet, AltStock, StudyYield, SupplyRun, BargainHunter and ReelProfit
all read from it.

Everything is on the global `CraftPathAPI`. Check the version before using anything newer
than version 1:

```lua
local CP = CraftPathAPI
if not CP or (CP.API_VERSION or 1) < 2 then return end
```

Add `## RequiredDeps: CraftPath` (or `OptionalDeps`) to your `.toc` so CraftPath loads first.

Names in this file are kept stable. New things get added, and existing names keep working.
Older calls (`CP.Prices.AH`, `CP.Planner.Plan`, `CP.db.ids`, ...) still work too.

## Events

These are CraftPath's own events, not WoW events.

| Event | Arguments | When |
|---|---|---|
| `PRICES_UPDATED` | kind: `"full"`, `"list"` | A full scan or shopping-list scan finished |
| `SCAN_STATUS` | text | The scanner's status line changed |
| `PLAN_UPDATED` | plan | The levelling route was worked out again |
| `COOLDOWN_READY` | entry | A tracked cooldown is ready (entry as in `Cooldowns.List`) |
| `COOLDOWNS_CHANGED` | — | A cooldown was read, used or set |
| `CHARACTER_UPDATED` | key | This character's level, professions or skills changed |
| `MARKET_DATA` | source | Market signals changed: `"dashboard"`, `"game"` or `"watch"` |

```lua
CP.Listen("PRICES_UPDATED", function(kind) MyAddon.Revalue() end, "MyAddon")
CP.Unlisten("PRICES_UPDATED", "MyAddon")    -- by owner, or by the handle Listen returned
CP.Fire("MY_EVENT", ...)                     -- any addon can fire its own
```

An error in one listener never stops the others.

## Characters

- `CP.CharKey()` returns `"Name-Realm"` for this character.
- `CP.Characters()` returns a list of `{ key, name, realm, class, level, faction, profs, seen, me }`, with you first. `profs[profession] = { skill, max }`.
- `CP.ClassName(c)` returns the name in its class colour.

## Items and prices

- `CP.ItemID(name)` and `CP.ItemName(id)` convert between names and IDs, using scans and the game's cache.
- `CP.ItemIcon(name)` returns the item's texture.
- `CP.Price(name)` returns `copper, source`. The price is your scan from the last week, or else TSM's. The source is `"scan"` or TSM's price source.
- `CP.PriceInfo(name)` returns `{ now, source, age, listed, low, median, high, days, soldPerDay, vendor, market }`.
- `CP.Prices.Money(copper)` formats a price with coin icons.
- `CP.PriceStatus()` returns `{ lastFullScan, scanText, tsm, tsmTime }`.

## Holdings

`CP.Holdings(name)` returns `total, byCharacter, source`.

- `byCharacter[name]` is `{ bags, bank, mail, auctions }`.
- The source is `"tsm"` when TSM has every character's counts. It is `"craftpath"` when the counts are this character live plus the others as of their last logout.

## Cooldowns

The core reads every learned recipe with a cooldown each time a profession window opens. It
starts the timer again when you craft one, keeps timers for every character, and alerts when
one is ready.

- `CP.Cooldowns.List()` returns entries `{ charKey, char, key, label, prof, ready, left, dur, recipes, icon, me }`, soonest first.
- `CP.Cooldowns.ReadyCount()` returns how many timers are ready now.
- `CP.Cooldowns.LeftText(seconds)` returns text such as `"Ready"`, `"3h 20m"` or `"2d 4h"`.

Your addon can add its own timers. They show in the Cooldowns tab and get the same alerts:

```lua
CP.Cooldowns.Set(CP.CharKey(), "Dedicated Study", time() + 86400,
  { label = "Dedicated Study", prof = "Legacy", dur = 86400, icon = 134939 })
CP.Cooldowns.Forget(CP.CharKey(), "Dedicated Study")
```

## Market

`CP.Market.Item(name)` returns one item's market view, or nil:

```
{ item, now, usual, vsUsual, low14, high14, chg1d, chg7d,
  signal ("Buy", "Falling", "Wait", "Sell", "High" or ""), falling, note,
  soldPerDay, held, heldValue, cheapDay, dearDay, cheapPct, dearPct, flipGain, seen,
  bestTime, bestPct, wk = { Sun..Sat fraction vs usual }, days = { {day, price}, ... },
  source = "dashboard" or "game" }
```

The data comes from one of two sources:

- **The dashboard.** The market dashboard's scheduled update writes the `_CraftPathMarket` addon on the PC, which sets `CraftPathMarketData`. This data includes TSM region data and months of history. It is used while it is less than 36 hours old. WoW reads addon files only at login or `/reload`.
- **In game.** Otherwise the numbers are worked out from CraftPath's own scans and TSM's realm data.

Other market calls:

- `CP.Market.Plan()` returns `rows, headline, source`. Each row is `{ group, item, action, why }`.
- `CP.Market.Verdict(r)` returns one sentence of advice for an item.
- `CP.Market.Watched()`, `CP.Market.IsWatched(name)` and `CP.Market.Watch(name, on)` manage the watchlist. Your in-game watchlist is merged into the dashboard's on its next update.

## Adding a tab to the CraftPath window

```lua
CP.Hub.RegisterModule({
  id = "fishing", title = "Fishing", icon = "Interface\\Icons\\Trade_Fishing", order = 60,
  tip = "ReelProfit: what your fishing is worth.",
  sections = {
    { id = "session", label = "This session", icon = "...", count = function() return 3 end, tip = "..." },
    { id = "history", label = "History", icon = "..." },
  },
  build = function(content, hub) ... end,     -- once: make your widgets inside content
  show = function(section, content) ... end,   -- each time the tab or a section is chosen
  refresh = function(section) ... end,         -- optional: the window asks for fresh numbers
  hide = function() ... end,                   -- optional: your tab was left or the window closed
  badge = function() return nil end,           -- optional: a number on the tab
  status = function() return "..." end,        -- optional: the status bar text while shown
})
CP.Hub.Open("fishing", "session")
```

`CP.Kit` gives you the window's look: `Button`, `Toggle`, `Section`, `KPI`, `Input`, `Rows`
(a virtual list), `LineChart`, `BarChart`, `Toast`, plus the theme colours in `CP.Kit.C`. It
follows the light or dark theme the user picked. Three tabs show the patterns to copy:

- `Prophet/UI/HubTab.lua` builds a tab from rows and toggles.
- AltStock's `Tab.lua` embeds an existing window.
- `CraftPath/UI/CooldownsTab.lua` uses sections, a live countdown and settings toggles.
