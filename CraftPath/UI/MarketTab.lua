-- CraftPath window, Market tab: the market dashboard in game. Today's plan, any item's prices
-- and history with what to do, your watchlist, cheap and dear weekdays, and your trades.

local _, ns = ...
local K = ns.Kit
local Hub = ns.Hub
local Market = ns.Market

local w = {}
local section = "today"
local looking -- the item shown in Look up
local Money = function(c) return c and ns.Prices.Money(c) or "—" end

local function pct(v, signed)
  if v == nil then return "—" end
  local n = math.floor(math.abs(v) * 100 + 0.5)
  if not signed then return n .. "%" end
  return (v > 0 and "+" or v < 0 and "−" or "") .. n .. "%"
end
local function tone(v, text) -- cheaper is good (green), dearer bad (red)
  if not v or math.abs(v) < 0.05 then return text end
  return K.Hex(v < 0 and "green" or "red", text)
end
local SIGNAL_COLOR = { Buy = "green", Sell = "orange", Wait = "orange", Falling = "red", High = "red" }
local function signalText(s) return s and s ~= "" and K.Hex(SIGNAL_COLOR[s] or "text", s) or "" end
local GROUP_COLOR = { Sell = "orange", ["List today"] = "orange", Buy = "green", ["Your positions"] = "blue", Avoid = "red" }

local function itemIcon(name)
  local id = ns.ItemID(name)
  if id and C_Item and C_Item.GetItemIconByID then
    local ok, icon = pcall(C_Item.GetItemIconByID, id)
    if ok then return icon end
  end
end

local function lookUp(name)
  looking = name
  Hub.Select("market", "lookup")
end

---------------------------------------------------------------------------
-- Today
---------------------------------------------------------------------------

local PLAN_LAYOUT = { base = 720, x = { 4, 210, 400 }, w = { 200, 184, 316 }, right = {} }
local ORDER = { "Sell", "List today", "Buy", "Your positions", "Avoid" }

local function todayRows()
  local plan, headline, source = Market.Plan()
  w.headline:SetText(headline or "")
  local out = {}
  for _, g in ipairs(ORDER) do
    local first = true
    for _, p in ipairs(plan) do
      if p.group == g then
        if first then out[#out + 1] = { section = g }; first = false end
        out[#out + 1] = { p.item, K.Hex(GROUP_COLOR[g] or "text", p.action), K.Hex("mute", p.why or ""),
          layout = PLAN_LAYOUT, icon = itemIcon(p.item), tip = { p.item, p.action, p.why, "Click: everything about this item" },
          onClick = function() lookUp(p.item) end }
      end
    end
  end
  if #out == 0 then out[1] = { section = "Nothing worth doing today" } end
  out[#out + 1] = { section = "" }
  out[#out + 1] = { K.Hex("mute", source == "dashboard" and "From the market dashboard's last update (TSM region data and your scans)."
    or "From your own scans. The dashboard's data (written by the scheduled update on your PC) adds TSM's region history."),
    layout = { base = 720, x = { 4 }, w = { 710 }, right = {} } }
  return out
end

---------------------------------------------------------------------------
-- Look up
---------------------------------------------------------------------------

local function showItem()
  local name = looking
  local r = name and Market.Item(name)
  w.name:SetText(name or "Type an item's name above")
  w.nameIcon:SetTexture(name and itemIcon(name) or "Interface\\Icons\\INV_Misc_Spyglass_03")
  w.watch:SetShown(name ~= nil)
  w.ahs:SetShown(name ~= nil)
  if name then w.watch:SetLabel(Market.IsWatched(name) and "Watching ✓" or "Watch") end
  w.verdict:SetText(name and Market.Verdict(r) or "Search any item with prices: its history, its usual price, and when in the week to buy and sell it.")
  local k = w.kpis
  if r then
    k[1]:Set(Money(r.now), "gold", true)
    k[2]:Set(Money(r.usual), "text")
    k[3]:Set(r.low14 and (Money(r.low14) .. " – " .. Money(r.high14)) or "—", "text")
    k[4]:Set(r.signal ~= "" and r.signal or "None", SIGNAL_COLOR[r.signal] or "mute")
    k[5]:Set(r.cheapDay and (r.cheapDay .. " / " .. r.dearDay) or "not enough yet", r.cheapDay and "text" or "mute")
    k[6]:Set(r.bestTime or "not enough yet", r.bestTime and "text" or "mute")
    k[7]:Set(r.soldPerDay and tostring(math.floor(r.soldPerDay + 0.5)) or "—", "text")
    k[8]:Set((r.held or 0) > 0 and tostring(r.held) or "none", (r.held or 0) > 0 and "gold" or "mute")
    local pts = {}
    for _, d in ipairs(r.days or {}) do pts[#pts + 1] = { d[1], d[2] } end
    w.chart:SetSeries(pts, r.usual, Money, function(day) return date and date("%d %b", day * 86400 + 43200) or tostring(day) end)
    local vals = {}
    local order = { 2, 3, 4, 5, 6, 7, 1 } -- Mon..Sun
    for i, d in ipairs(order) do vals[i] = r.wk and r.wk[d] or nil end
    w.bars:SetValues(vals, { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }, "Needs about two weeks of prices.")
  else
    for _, x in ipairs(k) do x:Set("—", "mute") end
    w.chart:SetSeries({}, nil)
    w.bars:SetValues({}, { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" })
  end
end

---------------------------------------------------------------------------
-- Watchlist, Buy day / sell day, Your trades
---------------------------------------------------------------------------

local WATCH_LAYOUT = { base = 720, x = { 4, 196, 270, 344, 404, 466, 536, 596, 658 }, w = { 186, 70, 70, 56, 58, 66, 56, 58, 56 },
  right = { false, true, true, true, true, false, false, false, true } }

local function watchRows()
  local out = { { K.Hex("mute", "Item"), K.Hex("mute", "Now"), K.Hex("mute", "Usual"), K.Hex("mute", "vs usual"),
    K.Hex("mute", "7 days"), K.Hex("mute", "Signal"), K.Hex("mute", "Buy day"), K.Hex("mute", "Sell day"), K.Hex("mute", "You hold"),
    layout = WATCH_LAYOUT } }
  local list = Market.Watched()
  for _, n in ipairs(list) do
    local r = Market.Item(n) or {}
    out[#out + 1] = { n, Money(r.now), Money(r.usual), tone(r.vsUsual, pct(r.vsUsual, true)), pct(r.chg7d, true),
      signalText(r.signal) .. (r.note and K.Hex("orange", " ⚑") or ""), r.cheapDay or "", r.dearDay or "",
      (r.held or 0) > 0 and tostring(r.held) or "", layout = WATCH_LAYOUT, icon = itemIcon(n),
      tip = { n, Market.Verdict(r.item and r or nil), "Click: look up  ·  Right-click: stop watching" },
      onClick = function(_, btn)
        if btn == "RightButton" then Market.Watch(n, false); w.render() else lookUp(n) end
      end }
  end
  if #list == 0 then out[#out + 1] = { "", K.Hex("mute", "Nothing watched yet. Look up an item and click Watch."), layout = PLAN_LAYOUT } end
  return out
end

local FLIP_LAYOUT = { base = 720, x = { 4, 220, 300, 380, 470, 530, 620 }, w = { 210, 76, 76, 84, 54, 84, 90 },
  right = { false, false, false, true, true, true, true } }
local RECIPE = "^(Recipe|Pattern|Formula|Schematic|Plans|Manual|Design):"

local function weeklyRows()
  local today = Market.DAYS[tonumber(date("%w")) + 1]
  local out = { { section = "Today is " .. today .. ": buy what's cheapest today, list what's dearest" },
    { K.Hex("mute", "Item"), K.Hex("mute", "Buy on"), K.Hex("mute", "Sell on"), K.Hex("mute", "Gain after cut"),
      K.Hex("mute", "Weeks"), K.Hex("mute", "Now"), K.Hex("mute", "Sold/day"), layout = FLIP_LAYOUT } }
  local list = {}
  for _, n in ipairs(Market.Names()) do
    local r = Market.Item(n)
    if r and r.flipGain and r.flipGain >= 0.08 and r.flipGain <= 1.5 and not r.note and (r.usual or 0) >= 1000
      and (not r.soldPerDay or r.soldPerDay >= 300) and not n:find("^Recipe:") and not n:find("^Pattern:") and not n:find("^Formula:")
      and not n:find("^Schematic:") and not n:find("^Plans:") then
      list[#list + 1] = r
    end
  end
  table.sort(list, function(a, b) if (a.seen or 0) ~= (b.seen or 0) then return (a.seen or 0) > (b.seen or 0) end return a.flipGain > b.flipGain end)
  for i, r in ipairs(list) do
    if i > 60 then break end
    local hl = function(d) return d == today and K.Hex("gold", d) or d end
    out[#out + 1] = { r.item, hl(r.cheapDay) .. K.Hex("mute", " " .. pct(r.cheapPct, true)), hl(r.dearDay) .. K.Hex("mute", " " .. pct(r.dearPct, true)),
      K.Hex("green", pct(r.flipGain, true)), tostring(r.seen or ""), Money(r.now), r.soldPerDay and tostring(math.floor(r.soldPerDay)) or "",
      layout = FLIP_LAYOUT, icon = itemIcon(r.item), selected = r.cheapDay == today or nil,
      tip = { r.item, ("Cheapest on %s, dearest on %s: about %s after the 5%% cut."):format(r.cheapDay, r.dearDay, pct(r.flipGain, true)),
        ("Seen over %d week%s: 1 is an early hint, 3 or more a pattern."):format(r.seen or 0, r.seen == 1 and "" or "s"), "Click: look up" },
      onClick = function() lookUp(r.item) end }
  end
  if #list == 0 then out[#out + 1] = { "", K.Hex("mute", "Not enough history for weekly patterns yet."), layout = PLAN_LAYOUT } end
  return out
end

local TRADE_LAYOUT = { base = 720, x = { 4, 196, 246, 320, 370, 444, 520, 576, 646 }, w = { 186, 46, 70, 46, 70, 72, 52, 66, 70 },
  right = { false, true, true, true, true, true, true, true, true } }

local function tradeRows()
  local out = { { K.Hex("mute", "Item"), K.Hex("mute", "Bought"), K.Hex("mute", "Avg paid"), K.Hex("mute", "Sold"), K.Hex("mute", "Avg sold"),
    K.Hex("mute", "Profit"), K.Hex("mute", "Unsold"), K.Hex("mute", "Now"), K.Hex("mute", "If sold now"), layout = TRADE_LAYOUT } }
  local list = {}
  local d = Market.Dashboard()
  if d and d.trades then
    for _, t in ipairs(d.trades) do list[#list + 1] = t end
  elseif ns.Ledger and ns.Ledger.Trades then
    for _, e in ipairs(ns.Ledger.Trades(time() - 90 * 86400)) do
      list[#list + 1] = { item = e.name, bought = e.bought, avgBuy = e.avgBuy, sold = e.sold, avgSell = e.avgSell, profit = e.profit,
        unsold = e.open, now = e.now, unsoldGain = e.unrealised }
    end
  end
  local signed = function(v) if not v then return "—" end return v >= 0 and K.Hex("green", "+" .. Money(v)) or K.Hex("red", "-" .. Money(-v)) end
  for i, t in ipairs(list) do
    if i > 80 then break end
    out[#out + 1] = { t.item, (t.bought or 0) > 0 and tostring(t.bought) or "", t.avgBuy and Money(t.avgBuy) or "", (t.sold or 0) > 0 and tostring(t.sold) or "",
      t.avgSell and Money(t.avgSell) or "", signed(t.profit), (t.unsold or 0) > 0 and tostring(t.unsold) or "",
      (t.unsold or 0) > 0 and Money(t.now) or "", (t.unsold or 0) > 0 and signed(t.unsoldGain) or "",
      layout = TRADE_LAYOUT, icon = itemIcon(t.item), onClick = function() lookUp(t.item) end,
      tip = { t.item, "Profit sets each sale against the oldest copies bought before it; sale money is after the 5% cut.", "Click: look up" } }
  end
  if #list == 0 then out[#out + 1] = { "", K.Hex("mute", "No auction trades recorded yet (Prophet and TSM record them)."), layout = PLAN_LAYOUT } end
  return out
end

---------------------------------------------------------------------------

local TITLES = { today = "Today", lookup = "Look up an item", watch = "Watchlist", weekly = "Buy day, sell day", trades = "Your trades" }

local function render()
  if not (w.c and w.c:IsShown()) then return end
  local isLook, isToday = section == "lookup", section == "today"
  w.look:SetShown(isLook)
  w.list:SetShown(not isLook)
  w.head:SetText(TITLES[section] or "")
  w.headline:SetShown(isToday)
  w.list:ClearAllPoints()
  w.list:SetPoint("TOPLEFT", w.c, "TOPLEFT", 0, isToday and -50 or -26)
  w.list:SetPoint("BOTTOMRIGHT", w.c, "BOTTOMRIGHT", 0, 0)
  if isLook then showItem(); return end
  local rows = section == "watch" and watchRows() or section == "weekly" and weeklyRows() or section == "trades" and tradeRows() or todayRows()
  w.list:SetData(rows, true)
end
w.render = render

local function build(c)
  w.c = c
  w.head = K.Section(c, "")
  w.head:SetPoint("TOPLEFT", 0, 0)
  w.head:SetPoint("RIGHT", c, "RIGHT", 0, 0)
  w.headline = K.Text(c, "normal", K.C.text)
  w.headline:SetPoint("TOPLEFT", 0, -24)
  w.headline:SetPoint("RIGHT", c, "RIGHT", 0, 0)
  w.headline:SetWordWrap(true)
  w.list = K.Rows(c, { layout = PLAN_LAYOUT, rowH = 22 })

  -- Look up
  local a = CreateFrame("Frame", nil, c)
  a:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -26)
  a:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", 0, 0)
  w.look = a
  w.search = K.Input(a, 300, "Any item, e.g. Black Lotus", function(text)
    local name = Market.Find(text)
    if name then looking = name; w.search:SetText(""); showItem()
    else w.verdict:SetText(K.Hex("red", "No prices for \"" .. text .. "\". Check the spelling, or scan it once at the auction house.")) end
  end)
  w.search:SetPoint("TOPLEFT", 0, 0)
  w.watch = K.Button(a, "Watch", 96, function()
    if looking then Market.Watch(looking, not Market.IsWatched(looking)); showItem() end
  end, "Watch", "Keep this item on your watchlist (here and on the dashboard).")
  w.watch:SetPoint("LEFT", w.search, "RIGHT", 8, 0)
  w.ahs = K.Button(a, "Search the AH", 110, function() if looking then ns.UI.SearchAH(looking) end end, "Search the auction house",
    "With the auction house open: search for this item.")
  w.ahs:SetPoint("LEFT", w.watch, "RIGHT", 6, 0)
  w.nameIcon = a:CreateTexture(nil, "ARTWORK")
  w.nameIcon:SetSize(22, 22)
  w.nameIcon:SetPoint("TOPLEFT", 0, -32)
  if w.nameIcon.SetTexCoord then w.nameIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
  w.name = K.Text(a, "large", K.C.title)
  w.name:SetPoint("LEFT", w.nameIcon, "RIGHT", 8, 0)
  w.name:SetPoint("RIGHT", a, "RIGHT", 0, 0)
  w.verdict = K.Text(a, "normal", K.C.text)
  w.verdict:SetPoint("TOPLEFT", 0, -60)
  w.verdict:SetPoint("RIGHT", a, "RIGHT", 0, 0)
  w.verdict:SetWordWrap(true)
  w.verdict:SetHeight(48)
  w.verdict:SetJustifyV("TOP")
  local labels = {
    { "Lowest price now", "Your scan, else TSM's realm price." }, { "Usual (14-day median)", "The middle of the last two weeks' daily lows." },
    { "14-day low – high", nil }, { "Signal", "Buy: well under usual and no longer falling. Falling: cheap but still dropping. Sell/High: well above usual." },
    { "Buy day / sell day", "Its usual cheapest and dearest weekdays." }, { "Usually cheapest (hour)", "From prices seen through the day." },
    { "Sold a day (EU)", "TSM's region sale rate." }, { "You hold", "Every character: bags, bank, mail and auctions." },
  }
  w.kpis = {}
  for i, l in ipairs(labels) do
    local k = K.KPI(a, l[1], 176, l[1], l[2])
    k:SetPoint("TOPLEFT", a, "TOPLEFT", ((i - 1) % 4) * 182, -112 - math.floor((i - 1) / 4) * 48)
    w.kpis[i] = k
  end
  w.chart = K.LineChart(a)
  w.chart:SetPoint("TOPLEFT", a, "TOPLEFT", 0, -212)
  w.chart:SetPoint("RIGHT", a, "RIGHT", -250, 0)
  w.chart:SetPoint("BOTTOM", a, "BOTTOM", 0, 0)
  w.bars = K.BarChart(a)
  w.bars:SetPoint("TOPLEFT", w.chart, "TOPRIGHT", 8, 0)
  w.bars:SetPoint("BOTTOMRIGHT", a, "BOTTOMRIGHT", 0, 0)
  local cl = K.Text(a, "small", K.C.mute)
  cl:SetPoint("BOTTOMLEFT", w.chart, "TOPLEFT", 0, 3)
  cl:SetText("Daily lowest price, with the usual price")
  local bl = K.Text(a, "small", K.C.mute)
  bl:SetPoint("BOTTOMLEFT", w.bars, "TOPLEFT", 0, 3)
  bl:SetText("By weekday: below the line is cheaper")
end

Hub.RegisterModule({
  id = "market", title = "Market", icon = "Interface\\Icons\\INV_Misc_Coin_17", order = 40,
  tip = "What to buy and sell today, any item's price history, and when in the week to trade it.",
  sections = {
    { id = "today", label = "Today", icon = "Interface\\Icons\\INV_Misc_Note_02", count = function() return (#(Market.Plan())) end,
      tip = "The day's plan: what to sell, list, buy and avoid." },
    { id = "lookup", label = "Look up", icon = "Interface\\Icons\\INV_Misc_Spyglass_03", tip = "Any item's prices, history and when to trade it." },
    { id = "watch", label = "Watchlist", icon = "Interface\\Icons\\Ability_Hunter_MarkedForDeath", count = function() return #Market.Watched() end },
    { id = "weekly", label = "Buy day, sell day", icon = "Interface\\Icons\\INV_Misc_PocketWatch_02",
      tip = "Items with a weekly pattern: buy on the cheap day, list on the dear one." },
    { id = "trades", label = "Your trades", icon = "Interface\\Icons\\INV_Misc_Coin_02", tip = "What you paid and sold for, item by item." },
  },
  build = build,
  show = function(sec) section = sec or "today"; render() end,
  refresh = function(sec) section = sec or section; render() end,
  search = function(text)
    local name = Market.Find(text)
    looking = name or looking
    Hub.Select("market", "lookup")
    if not name and w.verdict then w.verdict:SetText(K.Hex("red", "No prices for \"" .. text .. "\".")) end
  end,
})

ns.Listen("MARKET_DATA", function() Market.Forget(); render() end)
