-- CraftPath: when in the day and week prices are usually lowest.
--
-- Every price CraftPath sees for a crafting material (your scans, searches at the auction
-- house, and TSM's realm price each time you log in or /reload) is noted with the time.
-- Each one is compared with that item's usual price (the middle of its last week of daily
-- lows), and kept in 24 hour-of-day and 7 day-of-week buckets, so a busy week doesn't look
-- like a cheap hour. The raw prices of the last two weeks are kept too, for the chart.
--
--   db.timing[name] = { hs = {sum of price/usual x1000 by hour 1..24}, hn = {count by hour},
--                       ws = {... by weekday 1..7, Sunday first}, wn = {...},
--                       pts = { {time, price}, ... }, last = hour seen last, nd = days seen,
--                       day = last day seen, tsm = TSM price recorded last }
--
-- Times are your computer's local time. Prophet shows it (/prophet timing) and the item
-- tooltip says when an item is usually cheapest once there's enough to go on.

local _, ns = ...
ns.Timing = ns.Timing or {}
local Timing = ns.Timing

local KEEP_DAYS = 14
local MAX_POINTS = 400
Timing.MIN_DAYS = 3   -- days with prices before saying anything
Timing.MIN_OBS = 10   -- prices (one per hour at most) before saying anything
Timing.WINDOW = 3     -- hours in a "best time to buy" window

local DAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
Timing.DAYS = DAYS

local function clock(t)
  local d = date("*t", t)
  return d.hour, d.wday
end
Timing.Clock = clock

local function entry(name, make)
  local db = ns.db
  if not db then return nil end
  db.timing = db.timing or {}
  local e = db.timing[name]
  if not e and make then
    e = { hs = {}, hn = {}, ws = {}, wn = {}, pts = {}, nd = 0 }
    db.timing[name] = e
  end
  return e
end

-- A price seen at time t (default now). One per item per clock hour counts; a lower price in
-- the same hour replaces the earlier one in the chart.
function Timing.Observe(name, price, t)
  if not (name and price and price > 0) then return end
  t = t or time()
  local e = entry(name, true)
  local hourKey = math.floor(t / 3600)
  local pts = e.pts
  if e.last == hourKey then
    local p = pts[#pts]
    if p and price < p[2] then p[2] = math.floor(price + 0.5) end
    return
  end
  e.last = hourKey
  pts[#pts + 1] = { t, math.floor(price + 0.5) }
  local cutoff = t - KEEP_DAYS * 86400
  while #pts > 0 and (pts[1][1] < cutoff or #pts > MAX_POINTS) do table.remove(pts, 1) end
  local day = math.floor(t / 86400)
  if e.day ~= day then e.day = day; e.nd = (e.nd or 0) + 1 end
  local stats = ns.Prices.Stats(name, 7)
  local usual = stats and stats.median
  if not usual or usual <= 0 then return end
  local r = math.floor(price / usual * 1000 + 0.5)
  local h, w = clock(t)
  e.hs[h + 1] = (e.hs[h + 1] or 0) + r
  e.hn[h + 1] = (e.hn[h + 1] or 0) + 1
  e.ws[w] = (e.ws[w] or 0) + r
  e.wn[w] = (e.wn[w] or 0) + 1
end

-- The pattern for one item, or for every material together (name nil):
-- { hours = {[0..23] = ratio or nil}, days = {[1..7] = ratio or nil}, n = prices, nd = days,
--   hourN = {[0..23] = count}, dayN = {...} }. A ratio of 0.9 means 10% under usual.
function Timing.Profile(name)
  local all = ns.db and ns.db.timing
  if not all then return nil end
  local list = {}
  if name then
    if all[name] then list[1] = all[name] end
  else
    for _, e in pairs(all) do list[#list + 1] = e end
  end
  if #list == 0 then return nil end
  local hs, hn, ws, wn, n, nd = {}, {}, {}, {}, 0, 0
  for _, e in ipairs(list) do
    for i = 1, 24 do
      if e.hn[i] then
        hs[i] = (hs[i] or 0) + e.hs[i]; hn[i] = (hn[i] or 0) + e.hn[i]; n = n + e.hn[i]
      end
    end
    for i = 1, 7 do
      if e.wn[i] then ws[i] = (ws[i] or 0) + e.ws[i]; wn[i] = (wn[i] or 0) + e.wn[i] end
    end
    nd = math.max(nd, e.nd or 0)
  end
  local p = { hours = {}, days = {}, hourN = {}, dayN = {}, n = n, nd = nd }
  for i = 1, 24 do
    if hn[i] then p.hours[i - 1] = hs[i] / hn[i] / 1000; p.hourN[i - 1] = hn[i] end
  end
  for i = 1, 7 do
    if wn[i] then p.days[i] = ws[i] / wn[i] / 1000; p.dayN[i] = wn[i] end
  end
  -- compare with the item's own average, so "cheapest" means cheaper than its other hours
  local sum, cnt = 0, 0
  for i = 1, 24 do if hn[i] then sum = sum + hs[i]; cnt = cnt + hn[i] end end
  p.mean = cnt > 0 and sum / cnt / 1000 or 1
  return p
end

-- Enough to go on?
function Timing.Ready(p)
  return p and p.n >= Timing.MIN_OBS and (p.nd or 0) >= Timing.MIN_DAYS
end

-- The cheapest and dearest WINDOW-hour stretch of the day, and the cheapest and dearest day:
-- { best = { from = hour, to = hour, pct = -0.08 }, worst = {...}, bestDay = { day = 3, pct },
--   worstDay = {...} } with pct relative to the item's average. nil without enough prices.
function Timing.Best(name)
  local p = Timing.Profile(name)
  if not Timing.Ready(p) then return nil, p end
  local function window(start)
    local s, c = 0, 0
    for k = 0, Timing.WINDOW - 1 do
      local h = (start + k) % 24
      if p.hours[h] then s = s + p.hours[h] * p.hourN[h]; c = c + p.hourN[h] end
    end
    if c < 2 then return nil end
    return s / c
  end
  local res = {}
  for h = 0, 23 do
    local v = window(h)
    if v then
      local pct = v / p.mean - 1
      if not res.best or pct < res.best.pct then res.best = { from = h, to = (h + Timing.WINDOW) % 24, pct = pct } end
      if not res.worst or pct > res.worst.pct then res.worst = { from = h, to = (h + Timing.WINDOW) % 24, pct = pct } end
    end
  end
  for d = 1, 7 do
    if p.days[d] and p.dayN[d] >= 2 then
      local pct = p.days[d] / p.mean - 1
      if not res.bestDay or pct < res.bestDay.pct then res.bestDay = { day = d, pct = pct } end
      if not res.worstDay or pct > res.worstDay.pct then res.worstDay = { day = d, pct = pct } end
    end
  end
  if not res.best then return nil, p end
  return res, p
end

local function hh(h) return ("%02d:00"):format(h) end
function Timing.WindowText(w) return hh(w.from) .. "–" .. hh(w.to) end
function Timing.PctText(pct)
  local v = math.floor(math.abs(pct) * 100 + 0.5)
  return (pct < 0 and "−" or "+") .. v .. "%"
end

-- One line for tooltips: "Wed, 03:00–06:00 (−8%)", or nil.
function Timing.Summary(name)
  local b = Timing.Best(name)
  if not b or b.best.pct > -0.02 then return nil end
  local day = b.bestDay and b.bestDay.pct < -0.02 and (DAYS[b.bestDay.day] .. ", ") or ""
  return day .. Timing.WindowText(b.best) .. " (" .. Timing.PctText(b.best.pct) .. ")"
end

-- TSM's realm price for every material, noted each time you log in or /reload (TSM's
-- AppHelper refreshes its data roughly hourly while the TSM app runs). A price that hasn't
-- changed since the last note isn't counted again. Spread over a few seconds.
function Timing.SampleTSM()
  if not (ns.TSM and ns.TSM.Available() and ns.db and ns.db.settings.tsm ~= false) then return 0 end
  local names = {}
  for name in pairs(ns.Prices.Tracked()) do names[#names + 1] = name end
  local i, noted = 0, 0
  local function batch()
    for _ = 1, 150 do
      i = i + 1
      local name = names[i]
      if not name then return end
      local info = ns.TSM.Info(name)
      local v = info and info.minBuyout
      if v then
        local e = entry(name, true)
        if e.tsm ~= v then
          e.tsm = v
          Timing.Observe(name, v)
          noted = noted + 1
        end
      end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.2, batch) else batch() end
  end
  batch()
  return noted
end

ns.On("PLAYER_LOGIN", function()
  if C_Timer and C_Timer.After then C_Timer.After(20, Timing.SampleTSM) else Timing.SampleTSM() end
end)
