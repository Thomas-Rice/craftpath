# CraftPath

A World of Warcraft: Forever addon that works out the **cheapest way to level a profession** from your realm's live auction house prices, then gives you a shopping list you can click through at the auction house.

Starting with **Engineering** and **Blacksmithing**. A companion website showing the same routes is planned.

## The CraftPath window (1.0)

One window for all your professions, opened with `/cpath`, the minimap button or the button beside the auction house. It uses a dark theme with gold by default; a light theme is in Settings.

- **Levelling**: the cheapest route and shopping list (everything below).
- **Profit** (with Prophet): what to craft today for a profit, plus your history and trades.
- **Alts** (with AltStock): what each alt needs, one combined buy list, and a send plan for the mailbox.
- **Cooldowns**: every character's transmutes, Mooncloth and other cooldowns, with a live countdown. You get a pop-up, a sound and a chat line when one is ready, and alerts for your alts too. It also shows which cooldown craft is worth the most per day.
- **Market**: today's plan (what to sell, buy and avoid), an item look-up with its price history and buy and sell weekdays, your watchlist, weekly flips and your trades. It uses the market dashboard's data when the scheduled update has written it (the `_CraftPathMarket` addon), and your own scans otherwise.
- **Settings**: theme, minimap button, tooltips and alerts.

CraftPath is also the shared core your other addons use (prices, holdings, characters, cooldowns, market signals and tabs in this window). See [docs/API.md](docs/API.md). The old planner window is still there: `/cpath classic`.

## What it does

- **Plans the route** from your current skill to your target (up to 300). For every skill point it picks the recipe with the lowest expected gold per point, using the Classic skill-up rule (orange always, yellow and green fall off linearly to grey).
- **Prices every reagent** as the cheapest of the auction house, an NPC vendor, or crafting it yourself (for example, making your own Solid Blasting Powder instead of buying it).
- **Counts schematics and plans**: vendor and auction house recipes are charged once, and Merchant's Favor recipes are free in gold (the Favor needed is totalled).
- **Says where to get recipes.** Vendor recipes name the vendor and location for your faction, for example *Schematic: Thorium Widget* from Sovik in Orgrimmar's Valley of Honor. Merchant's Favor plans name the Favor vendor and cost; for Horde that's Gor'mak or Fizzlefuse at Durotar Supply and Logistics. Special trainers are named too, such as Brikk Keencraft in Booty Bay for Mithril Coif. Any merchant you visit that sells a recipe is remembered with its location.
- **Uses what you already have** (*Use my stock*). Materials in your bags and bank count as free when choosing recipes, up to how many you have. CraftPath compares a few routes on real gold cost, so your stock goes where it saves the most. With Mining, ore you have the skill to smelt counts as the bars it makes (and is marked to keep).
- **Builds a shopping list** by replaying the route, so items you make along the way (powders, bolts, grinding stones) are used before anything is bought. Items in your bags and bank are subtracted.
- **Scans the auction house** in three ways:
  - *Passive*: any search you do on the Buy tab records prices.
  - *Scan materials*: searches every reagent the profession uses, one by one, like an Auctionator shopping list.
  - *Full scan*: one-click full AH read (Blizzard allows one every 15 minutes).
- **Learns real vendor prices** when you open a merchant, and **reads the recipes you know** when you open your profession window.
- **Tooltips** show the last auction price CraftPath saw for an item.

### Shopping runs and buying

On the **Route & shopping** tab, click **Start buying**. This freezes the list (quantities and planned prices) and notes what was already in your bags, so the route doesn't reshuffle while you buy.

- **Get price** fetches the live price of the next item. Click again (**Buy 20× Iron Bar for …**) to buy it.
  - Blizzard only allows a purchase to start from a click, so there is no fully automatic buying: it takes one click to get the price and one to buy.
  - If the live price is more than the limit you set (default 25% above the plan), the button asks before buying.
  - **Skip item** moves on to the next item.
- **Every auction house purchase is tracked**, including ones made in Blizzard's own window. CraftPath watches the purchase calls, so items count as bought immediately, even while they're still in the mailbox.
- Each row shows what's left, bought vs needed, and the average paid against the plan. The run's total spend and what's left are in the summary.
- Vendor items: buy them at the vendor and right-click to tick them off.
- **Finish buying** ends tracking for this list. A log of the last 500 purchases is kept.

CraftPath never posts or cancels auctions.

### Crafting helper

Open your profession window and CraftPath opens a panel beside it. The panel shows:
- the current step (recipe, skill range, crafts left);
- the reagents in your bags against what the step needs;
- anything to make first (bolts, powders, grinding stones), and any recipe to learn or rank to train;
- the next recipe after this one.

**Craft N** crafts as many as your bags allow. **Show recipe** selects it in Blizzard's window. After each skill-up the panel replans from your new skill, and when it's time to change recipe it says so in chat. `/cpath craft` turns the panel on or off.

## Install

Copy the `CraftPath` folder (and `Prophet` / `StudyYield` if you want them) into `World of Warcraft/_forever_/Interface/AddOns/` (or your Forever client's `Interface/AddOns`), then restart the game.

## Prophet (profits)

The profit side lives in a companion addon, **Prophet** (the `Prophet` folder), so CraftPath stays about levelling. Prophet runs on CraftPath's price scans and recipe data (CraftPath exposes them as `CraftPathAPI`), so it needs CraftPath installed; CraftPath works without it.

- **Profits** (`/prophet`, or `/cprofit`): what you can craft today for a profit, after the auction cut and allowing for prices moving; recipes you could learn; with TradeSkillMaster, how many sell a day.
- **Smelt it or sell it?**: the ore you have, worth as ore or as bars, and the most to pay for ore to smelt for profit.
- **History** (`/prophet history`): what you've bought, sold and crafted, with auction sales read from your mail, and the profit by item.

Its data is in its own saved variables (`ProphetDB`); history recorded by older CraftPath versions moves over the first time it loads.

## StudyYield (Dedicated Study earnings)

**StudyYield** (the `StudyYield` folder) tracks what the Legacy perk **Dedicated Study** gives each character, and keeps a permanent record of what the perk has earned. It works on its own; with CraftPath installed it prices items from your CraftPath scans first (then TradeSkillMaster).

- **Every cast is recorded** per character: the essences it gave (from the loot message, or from your bags if there isn't one), or the skill-up while your tradeskills are under 300.
- **Each item is valued** on the day you got it, and the price source is noted.
- **Sales are matched** to your oldest unsold essences: auction sales from the "Auction successful" mail (after the cut), and vendor sales. This character's essences come first, then your other characters' (for when you mail them to one character to sell). `/sy across` turns that off.
- **Bought and made essences are kept apart.** Auction house purchases (from CraftPath's purchase tracking, or StudyYield's own without it), essences you create (transmutes), essences looted from mobs, and whatever each character already had when StudyYield first saw its bags and bank are all tracked as separate lots. Sales and crafts use up the oldest essences first, whatever their source, and only Dedicated Study's count towards its earnings.
- **Used in a craft?** Essences that leave your bags during a craft (a transmute) count as used, at their value the day you got them. You can also right-click a row in History to mark what's left as used.
- **Earned** = what you sold for + what you used (value then) + what you still hold (at today's price).

`/sy` opens the window: *Summary* (lifetime and month by month), *Items*, *Characters* (with when each can cast again: 23-hour cooldown) and *History*. `/sy total` prints the lifetime total; `/sy add 3 Essence of Fire` records a cast it missed. Data is in `StudyYieldDB` and nothing is ever deleted.

## Use

1. `/cpath` opens the CraftPath window (`/cpath cooldowns`, `market`, `alts` or `settings` opens a tab; `/cpath classic` opens the old planner).
2. Choose a profession. Leave **Start from my current skill** ticked, or set From/To.
3. At the auction house, click **Scan AH prices** (or **Full AH scan**).
4. The **Sell** button (top row) sets whether the route counts what you get back for the items you make: *off*, *vendor* (default, guaranteed) or *vendor + AH* (careful: auction prices at 20% under the week's low, only for items with 10+ listed). The route then picks recipes by cost after selling, and the Route & shopping tab shows what each step sells back and how this compares with the cheapest route that ignores selling.
5. Read the **Route & shopping** tab: each step with its materials (and what your bags, bank and mailbox cover), then the shopping list for the whole route.

Options:
- *Use bought recipes*
- *Use Merchant's Favor recipes*
- *Stop at my level's cap*: Journeyman needs level 10, Expert 20, Artisan 35.
- Engineering specialisation (Goblin or Gnomish).
- *Overtime perk (0–5)*: the Legacy perk Working Overtime, +4% skill-up chance per rank.

Commands:
- `/cpath scan`: full scan
- `/cpath list`: materials scan
- `/cpath sell`: what to do with the crafts in your bags: keep (a later step needs it), auction it (it sells, and for clearly more than a vendor pays) or sell it to a vendor. The same advice is at the top of the Route tab and in item tooltips.
- `/cpath tsm [on|off|item]`: TradeSkillMaster as an extra source (prices for items you haven't scanned, and how many sell a day across the region); your own scans come first, and nothing from TSM goes to the website
- `/cpath reset`: clear prices
- `/cpath perf`: print anything that takes a noticeable time (for lag reports)
- `/cpath help`

## Data

The recipe data is in `CraftPath/Data/` as one line per recipe:

`Name|learn|orange|yellow|green|grey|makes|source|Reagent*qty;…`

It comes from the WoW: Forever client data (build 1.60.1.70790) as published by metabot.gg, and is checked against Wowhead's Forever leveling guides. Recipes that need hidden or raid-only items, an Anarchist's Workbench, or are learned at 300+ are left out.

To add a profession, add `Data/<Profession>.lua` in the same format and list it in `CraftPath.toc`.

## Keeping recipes up to date

Forever is new, so recipes are still being added. CraftPath keeps up in two ways:

- **From the game client (daily).** `.github/workflows/recipe-sync.yml` runs `tools/sync_recipes.py` every morning. The script:
  - finds the newest Forever client build on [wago.tools](https://wago.tools), product `wowf`;
  - downloads that build's recipe tables: `SkillLineAbility`, `SpellName`, `SpellReagents`, `SpellEffect` and `ItemSparse`;
  - rebuilds `Data/*.lua`;
  - opens a pull request listing new, changed and removed recipes.

  Sources set by hand are kept: Merchant's Favor, gold vendors, Goblin/Gnomish only. Trainer recipes don't carry a learn skill in the client, so the existing number is kept, and new trainer recipes are estimated and flagged in the PR.
- **From the game itself (as you play).**
  - Opening a profession window logs any recipe the game shows that CraftPath's data lacks, with its reagents.
  - Opening a trainer records the real skill each recipe needs; the planner uses these over the data's estimates.
  - It also records what the trainer charges for each recipe and rank. Routes count these fees (ranks the route passes included); fees nobody has recorded yet come from WoW Classic's trainer data (`data/trainer-costs-classic.json`, taken from [cmangos classic-db](https://github.com/cmangos/classic-db), GPL-3.0; Forever charges the same fees), and recipes new in Forever are estimated from recipes at a similar skill. `tools/export_prices.py` publishes them to `data/trainer-costs.json` and `CraftPath/Data/TrainerCosts.lua`, and Prophet logs each payment to a trainer.
  - Routes say where to go, for your faction: the trainer for each rank and recipe (capital cities first, with coordinates) and the vendors that sell each material. Generated by `tools/npc_locations.py` (the manual "NPC locations" workflow) from Classic's NPC data ([cmangos classic-db](https://github.com/cmangos/classic-db)) and Forever's own maps, into `CraftPath/Data/Locations.lua`.
  - Logged recipes are listed on the Notes tab.

To run the sync by hand: `python3 tools/sync_recipes.py` (or `--build 1.60.1.70790`).

## Known limits

- **Trainer learn skills.** The client doesn't state when a trainer offers some recipes, so a few of those are estimated.
- **Vendor estimates.** Vendor reagent and schematic prices start as Classic-era estimates and are replaced the first time you visit that merchant. Estimated prices are marked "(est.)".
- **Trainer fees** aren't counted.
- **Working Overtime.** The bonus is assumed to add 4 percentage points per rank.
- **Recipe sources.** For recipe items ("R"), the route only uses a recipe once its schematic or plan has been seen on the auction house or at a vendor.

## Development

```
pip install lupa
python3 tests/run_tests.py --show   # planner tests + sample routes
python3 tests/check_addon.py        # whole addon against a stubbed WoW API
python3 tests/test_sync.py          # recipe sync against wago.tools-style CSVs
python3 tools/export_json.py        # recipe data → web/data/recipes.json for the website
```

The planner (`Core/Planner.lua`) and data parser (`Core/Recipes.lua`) are plain Lua 5.1 with no game calls. They run the same in tests, in game, and can be ported to the website.

## Website

`web/` is the website (deployed to Cloudflare Pages at https://craftpath.pages.dev). The planner page runs the
addon's own Lua planner in the browser with [wasmoon](https://github.com/ceifa/wasmoon), so routes match the
addon exactly (`tests/test_web.py` checks this).

- `data/prices.json`: auction price snapshot. Refresh it from your own scan:
  `python3 tools/export_prices.py "<WoW>/_forever_/WTF/Account/<ACCOUNT>/SavedVariables/CraftPath.lua"`
  (only recipe-related prices are exported; nothing about your character).
- `data/recipe-changes.json`: written by the daily recipe sync; shown on the Recipe updates page.
- Build locally: `npm ci && python3 tools/build_site.py`, then serve `site/`.
- Every push to `main` that touches the data, planner or site redeploys it (`.github/workflows/site.yml`,
  needs the `CLOUDFLARE_API_TOKEN` repo secret).

### Best time to buy (Prophet 1.2, CraftPath 0.18)

CraftPath notes the time of every price it sees for a crafting material (your scans and searches, and TSM's realm price each time you log in or /reload) and compares it with the item's usual price, in hour-of-day and day-of-week buckets. `/prophet timing` (or the Timing button in Profits) shows when each material, and all materials together, are usually cheapest, with the last two weeks of prices. Item tooltips add a "CraftPath cheapest" line once there are at least 10 prices over 3 days.
