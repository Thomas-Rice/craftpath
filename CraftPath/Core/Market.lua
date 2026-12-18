-- CraftPath: market signals in game. What to buy and sell, each item's usual price, and its
-- cheap and dear weekdays.
--
-- Two sources, best first:
--   1. The market dashboard's data (TSM region data and months of history), written into the
--      small _CraftPathMarket addon by the scheduled update on your PC: CraftPathMarketData.
--      It's used while it's less than a day old.
--   2. Worked out here from CraftPath's own scans (two weeks of daily lows per crafting item),
--      TSM's realm prices and sale rates. Always available, with less history.
--
-- Market.Item(name) gives one item's numbers either way, in the same shape:
--   { item, now, usual, vsUsual, low14, high14, chg1d, chg7d, signal ("Buy", "Falling", "Wait",
--     "Sell", "High" or ""), falling, note, soldPerDay, held, heldValue, cheapDay, dearDay,
--     cheapPct, dearPct, flipGain, seen, bestTime, bestPct, wk = { Sun..Sat }, days = { {day, price}, ... },
--     source = "dashboard" or "game" }

local _, ns = ...
local Market = {}
ns.Market = Market

local DAY = 86400
local DASH_MAX_AGE = 36 * 3600 -- the dashboard file is used while younger than this
local DAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
Market.DAYS = DAYS
local cache, cacheAt = {}, 0

local function median(list)
  if #list == 0 then return nil end
  local s = {}
  for i, v in ipairs(list) do s[i] = v end
  table.sort(s)
  local n = #s
  if n % 2 == 1 then return s[(n + 1) / 2] end
  return (s[n / 2] + s[n / 2 + 1]) / 2
end
Market.Median = median

---------------------------------------------------------------------------
-- The dashboard's data
---------------------------------------------------------------------------

local function dash()
  local d = _G.CraftPathMarketData
  if type(d) ~= "table" or not d.built then return nil end
  if time() - d.built > DASH_MAX_AGE then return nil end
  return d
end
Market.Dashboard = dash

-- "Dashboard 12:51" / "Dashboard 2 days old" / nil
function Market.SourceText()
  local d = _G.CraftPathMarketData
  if type(d) ~= "table" or not d.built then return nil end
  local age = time() - d.built
  if age > DASH_MAX_AGE then return "Dashboard data " .. math.floor(age / DAY) .. "d old (using your scans)" end
  return "Dashboard " .. (date and date("%a %H:%M", d.built) or "")
end

-- The dashboard file uses short field names to stay small.
local FIELDS = { n = "now", u = "usual", v = "vsUsual", l = "low14", h = "high14", d1 = "chg1d", d7 = "chg7d",
  s = "signal", fa = "falling", no = "note", sp = "soldPerDay", ho = "held", hv = "heldValue", cd = "cheapDay",
  dd = "dearDay", cp = "cheapPct", dp = "dearPct", fg = "flipGain", se = "seen", bt = "bestTime", bp = "bestPct" }

local function fromDash(name)
  local d = dash()
  local e = d and d.items and d.items[name]
  if not e then return nil end
  local r = { item = name, source = "dashboard" }
  for k, v in pairs(FIELDS) do r[v] = e[k] end
  if e.wk then
    r.wk = {}
    for i = 1, 7 do r.wk[i] = e.wk[i] ~= false and e.wk[i] or nil end
  end
  if e.hd and d.histDay then
    r.days = {}
    for i, p in ipairs(e.hd) do
      if p and p ~= false and p > 0 then r.days[#r.days + 1] = { d.histDay - #e.hd + i, p } end
    end
  end
  return r
end

---------------------------------------------------------------------------
-- Worked out in game
---------------------------------------------------------------------------

-- Each weekday's low against the median of the week around it (so a rising or falling market
-- doesn't count), then the median per weekday. Same method as the dashboard.
local function weekly(byDay)
  local ratios = {}
  for d, p in pairs(byDay) do
    local around = {}
    for x = d - 3, d + 3 do if byDay[x] then around[#around + 1] = byDay[x] end end
    if #around >= 4 then
      local m = median(around)
      local r = math.max(0.33, math.min(3, p / m))
      local wd = tonumber(date("%w", d * DAY + 43200)) + 1 -- 1 = Sunday
      ratios[wd] = ratios[wd] or {}
      table.insert(ratios[wd], r)
    end
  end
  local wk, n = {}, 0
  for i = 1, 7 do
    if ratios[i] then wk[i] = median(ratios[i]) - 1; n = n + 1 end
  end
  if n < 5 then return nil end
  local cheap, dear
  for i = 1, 7 do
    if wk[i] then
      if not cheap or wk[i] < wk[cheap] then cheap = i end
      if not dear or wk[i] > wk[dear] then dear = i end
    end
  end
  local seen = math.min(#ratios[cheap], #ratios[dear])
  return wk, cheap, dear, seen
end

local function fromGame(name)
  local hist = ns.db and ns.db.history and ns.db.history[name]
  local now = ns.Prices.AH(name)
  if not now and not hist then return nil end
  local r = { item = name, source = "game", now = now }
  local byDay, days, today = {}, {}, math.floor(time() / DAY)
  for _, e in ipairs(hist or {}) do byDay[e.d] = e.p; days[#days + 1] = { e.d, e.p } end
  r.days = days
  local recent = {}
  for d = today - 13, today do if byDay[d] then recent[#recent + 1] = byDay[d] end end
  r.usual = median(recent) or now
  if #recent > 0 then
    r.low14, r.high14 = math.huge, 0
    for _, p in ipairs(recent) do r.low14 = math.min(r.low14, p); r.high14 = math.max(r.high14, p) end
  end
  if now and r.usual and r.usual > 0 then r.vsUsual = now / r.usual - 1 end
  local prev
  for d = today - 1, today - 3, -1 do if byDay[d] then prev = byDay[d]; break end end
  if now and prev then r.chg1d = now / prev - 1 end
  local wkAgo
  for d = today - 7, today - 9, -1 do if byDay[d] then wkAgo = byDay[d]; break end end
  if now and wkAgo then r.chg7d = now / wkAgo - 1 end
  local prev3 = {}
  for d = today - 3, today - 1 do if byDay[d] then prev3[#prev3 + 1] = byDay[d] end end
  local min3 = #prev3 > 0 and math.min(unpack(prev3)) or nil
  r.falling = (r.chg7d and r.chg7d <= -0.15) or (min3 and now and now < min3 * 0.95) or false
  local sales = ns.TSM and ns.TSM.Sales(name)
  r.soldPerDay = sales and sales.perDay
  r.held = ns.Holdings and (ns.Holdings(name)) or 0
  r.heldValue = now and r.held > 0 and math.floor(r.held * now * 0.95) or 0
  r.signal = ""
  if #recent >= 4 and r.vsUsual then
    if r.vsUsual <= -0.10 and now <= r.low14 * 1.05 then
      r.signal = r.falling and "Falling" or "Buy"
    elseif r.vsUsual >= 0.15 or (now >= r.high14 * 0.97 and r.vsUsual >= 0.05) then
      r.signal = r.held > 0 and "Sell" or "High"
    end
  end
  local wk, cheap, dear, seen = weekly(byDay)
  if wk then
    r.wk, r.cheapDay, r.dearDay, r.seen = wk, DAYS[cheap], DAYS[dear], seen
    r.cheapPct, r.dearPct = wk[cheap], wk[dear]
    r.flipGain = (1 + wk[dear]) / (1 + wk[cheap]) * 0.95 - 1
  end
  local best = ns.Timing and ns.Timing.Best(name)
  if best and best.best then
    r.bestTime, r.bestPct = ns.Timing.WindowText(best.best), best.best.pct
  end
  return r
end

-- Item(name): the dashboard's numbers while they're fresh, else CraftPath's own.
function Market.Item(name)
  if not name or not ns.db then return nil end
  if time() - cacheAt > 60 then wipe(cache); cacheAt = time() end
  local c = cache[name]
  if c == nil then
    c = fromDash(name) or fromGame(name) or false
    -- Today's price from your own scan beats a dashboard price from hours ago
    if c and c.source == "dashboard" then
      local e = ns.db.prices[name]
      if e and e.p and e.t and e.t > (dash().built or 0) then
        c.now = e.p
        if c.usual and c.usual > 0 then c.vsUsual = c.now / c.usual - 1 end
      end
    end
    cache[name] = c
  end
  return c or nil
end

function Market.Forget() wipe(cache) end

-- Every item with numbers: the dashboard's list, else every item CraftPath has history for.
function Market.Names()
  local out, seen = {}, {}
  local d = dash()
  if d and d.items then for n in pairs(d.items) do out[#out + 1] = n; seen[n] = true end end
  for n in pairs(ns.db and ns.db.history or {}) do if not seen[n] then out[#out + 1] = n; seen[n] = true end end
  table.sort(out)
  return out
end

-- Find(text): the best matching item name (exact, then starts with, then contains).
function Market.Find(text)
  text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if text == "" then return nil end
  local starts, contains
  for _, n in ipairs(Market.Names()) do
    local l = n:lower()
    if l == text then return n end
    if l:sub(1, #text) == text and (not starts or #n < #starts) then starts = n end
    if not starts and l:find(text, 1, true) and (not contains or #n < #contains) then contains = n end
  end
  if starts or contains then return starts or contains end
  for n in pairs(ns.db and ns.db.prices or {}) do
    if n:lower() == text then return n end
  end
end

---------------------------------------------------------------------------
-- Watchlist (in game). The scheduled update adds these to the dashboard's watchlist too.
---------------------------------------------------------------------------

function Market.Watched()
  ns.db.watch = ns.db.watch or {}
  local out, seen = {}, {}
  for n in pairs(ns.db.watch) do out[#out + 1] = n; seen[n] = true end
  local d = dash()
  for _, n in ipairs(d and d.watch or {}) do if not seen[n] then out[#out + 1] = n; seen[n] = true end end
  table.sort(out)
  return out
end

function Market.IsWatched(name)
  if ns.db.watch and ns.db.watch[name] then return true end
  local d = dash()
  for _, n in ipairs(d and d.watch or {}) do if n == name then return true end end
  return false
end

function Market.Watch(name, on)
  ns.db.watch = ns.db.watch or {}
  ns.db.watch[name] = on and true or nil
  if not on then
    ns.db.unwatch = ns.db.unwatch or {}
    ns.db.unwatch[name] = time()
  elseif ns.db.unwatch then
    ns.db.unwatch[name] = nil
  end
  ns.Fire("MARKET_DATA", "watch")
end

---------------------------------------------------------------------------
-- Today's plan: the dashboard's, else a simpler one from CraftPath's own numbers.
-- Rows: { group = "Sell" | "List today" | "Buy" | "Your positions" | "Avoid", item, action, why }
---------------------------------------------------------------------------

local function pct(v) return math.floor(math.abs(v or 0) * 100 + 0.5) .. "%" end

function Market.Plan()
  local d = dash()
  if d and d.plan then
    local out = {}
    for _, p in ipairs(d.plan) do out[#out + 1] = { group = p.g, item = p.i, action = p.a, why = p.w } end
    return out, d.headline, "dashboard"
  end
  local out = {}
  local items = {}
  for _, n in ipairs(Market.Names()) do
    local r = Market.Item(n)
    if r and r.now then items[#items + 1] = r end
  end
  local Money = ns.Prices.Money
  table.sort(items, function(a, b) return (a.heldValue or 0) > (b.heldValue or 0) end)
  for _, r in ipairs(items) do
    if r.signal == "Sell" and (r.heldValue or 0) >= 10000 and #out < 6 then
      out[#out + 1] = { group = "Sell", item = r.item, action = ("Sell %d at about %s"):format(r.held, Money(r.now)),
        why = ("%s above its usual %s."):format(pct(r.vsUsual), Money(r.usual)) }
    end
  end
  table.sort(items, function(a, b) return (a.vsUsual or 0) < (b.vsUsual or 0) end)
  local buys = 0
  for _, r in ipairs(items) do
    if r.signal == "Buy" and (r.usual or 0) >= 5000 and (not r.soldPerDay or r.soldPerDay >= 100) and buys < 5 then
      buys = buys + 1
      out[#out + 1] = { group = "Buy", item = r.item, action = "Buy at " .. Money(r.now) .. " or less",
        why = ("%s under its usual %s, at its two-week low and no longer falling."):format(pct(r.vsUsual), Money(r.usual)) }
    end
  end
  for _, n in ipairs(Market.Watched()) do
    local r = Market.Item(n)
    if r and (r.signal == "High" or r.signal == "Falling") then
      out[#out + 1] = { group = "Avoid", item = n, action = r.signal == "High" and "Don't buy" or "Not yet",
        why = r.signal == "High" and (pct(r.vsUsual) .. " above its usual " .. Money(r.usual) .. ".")
          or "Cheap but still falling: wait for it to stop making new lows." }
    end
  end
  local today = DAYS[tonumber(date("%w")) + 1]
  local nSell, nBuy = 0, 0
  for _, p in ipairs(out) do
    if p.group == "Sell" then nSell = nSell + 1 elseif p.group == "Buy" then nBuy = nBuy + 1 end
  end
  local head = ("%s: %d to sell, %d to buy (from your own scans; the dashboard's data adds TSM's region history)."):format(today, nSell, nBuy)
  return out, head, "game"
end

-- The verdict for one item, in a sentence or three (as on the dashboard).
function Market.Verdict(r)
  if not r then return "No prices for this item yet. Scan it at the auction house." end
  local Money = ns.Prices.Money
  local s = {}
  local v = r.vsUsual or 0
  if r.signal == "Buy" then s[#s + 1] = ("Good time to buy: %s under its usual %s, at its two-week low and no longer falling."):format(pct(v), Money(r.usual))
  elseif r.signal == "Falling" then s[#s + 1] = ("Cheap (%s under its usual %s) but still falling. Wait until it stops making new lows."):format(pct(v), Money(r.usual))
  elseif r.signal == "Wait" then s[#s + 1] = "Its supply just changed (" .. (r.note or "") .. "), so its old price is no guide. Wait for the new price to settle."
  elseif r.signal == "Sell" then s[#s + 1] = ("Sell: you hold %d and it's %s above its usual %s."):format(r.held or 0, pct(v), Money(r.usual))
  elseif r.signal == "High" then s[#s + 1] = ("Expensive: %s above its usual %s. Don't buy now."):format(pct(v), Money(r.usual))
  elseif r.usual then
    if math.abs(v) < 0.1 then s[#s + 1] = "Normal price: its usual is " .. Money(r.usual) .. "."
    elseif v < 0 then s[#s + 1] = pct(v) .. " under its usual " .. Money(r.usual) .. ", but not at its two-week low yet."
    else s[#s + 1] = pct(v) .. " above its usual " .. Money(r.usual) .. "." end
  end
  if r.note and r.signal ~= "Wait" then s[#s + 1] = "Its supply changed recently (" .. r.note .. ")." end
  if (r.held or 0) > 0 and r.signal ~= "Sell" then s[#s + 1] = "You hold " .. r.held .. "." end
  if r.cheapDay and r.seen and r.flipGain and r.flipGain > 0.05 then
    s[#s + 1] = ("Usually cheapest on %s and dearest on %s: buying and listing that way makes about %s after the cut (%s)."):format(
      r.cheapDay, r.dearDay, pct(r.flipGain), r.seen >= 3 and ("a pattern over " .. r.seen .. " weeks")
        or (r.seen == 1 and "an early hint from one week" or ("seen over " .. r.seen .. " weeks")))
    local today = DAYS[tonumber(date("%w")) + 1]
    if today == r.cheapDay then s[#s + 1] = "Today is its cheap day." elseif today == r.dearDay then s[#s + 1] = "Today is its dear day." end
  end
  if r.bestTime then s[#s + 1] = "Cheapest around " .. r.bestTime .. "." end
  if r.soldPerDay and r.soldPerDay < 30 then
    s[#s + 1] = ("Only about %d sell a day across the region, so it can take a while to sell."):format(math.max(1, math.floor(r.soldPerDay + 0.5)))
  end
  return table.concat(s, " ")
end

ns.On("PLAYER_LOGIN", function()
  if dash() then ns.Fire("MARKET_DATA", "dashboard") end
end)
ns.Listen("PRICES_UPDATED", function() Market.Forget() end)
