-- CraftPath Ledger: a history of what you buy, sell and craft, and how much it made you.
--
-- Recorded automatically:
--   buy     auction house purchases (from the shopping/buy tracking)
--   vbuy    things bought from a vendor
--   sell    auction house sales, read from the "Auction successful" mails (sale price and cut)
--   vsell   things sold to a vendor
--   craft   each craft: what it made, and the market value of the materials used
--   skill   profession skill-ups
--   train   paying a trainer for a recipe or rank (p = profession)
-- Events are kept for each character in ProphetDB.ledger (the newest 8000), and running
-- totals per item are kept forever, so the Items view still adds up after old events go.

-- Prophet runs on CraftPath's shared core (prices, recipes, game state, the profit engine),
-- which CraftPath exposes as CraftPathAPI. Prophet's own data is ns.pdb (ProphetDB).
local ns = CraftPathAPI
ns.Ledger = ns.Ledger or {}
local Ledger = ns.Ledger

local MAX_EVENTS = 8000
local tradeCache, tradeCacheAt -- Ledger.Paid's per-item trades, cleared on each new event

local function charKey()
  return (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "")
end
Ledger.CharKey = charKey

local function store()
  local db = ns.pdb
  db.ledger = db.ledger or {}
  local l = db.ledger
  l.events = l.events or {}
  l.items = l.items or {}
  l.seenMail = l.seenMail or {}
  return l
end

-- Running totals per item: made (count, material value), bought (count, gold), sold (count, gold).
local function itemTotals(name)
  local items = store().items
  local e = items[name]
  if not e then
    e = { made = 0, madeCost = 0, bought = 0, spent = 0, sold = 0, earned = 0 }
    items[name] = e
  end
  return e
end

-- kind, item name, quantity, gold (copper: + money in, - money out or material value used), extra fields
function Ledger.Add(kind, name, qty, gold, extra)
  if not ns.pdb or not name then return end
  local l = store()
  local ev = { t = time(), k = kind, n = name, q = qty or 1, g = math.floor((gold or 0) + 0.5), ch = charKey() }
  if extra then for k, v in pairs(extra) do ev[k] = v end end
  l.events[#l.events + 1] = ev
  if #l.events > MAX_EVENTS then table.remove(l.events, 1) end
  local it = kind ~= "skill" and kind ~= "train" and itemTotals(name)
  if kind == "craft" then
    it.made = it.made + ev.q; it.madeCost = it.madeCost - ev.g
  elseif kind == "buy" or kind == "vbuy" then
    it.bought = it.bought + ev.q; it.spent = it.spent - ev.g
  elseif kind == "sell" or kind == "vsell" then
    it.sold = it.sold + ev.q; it.earned = it.earned + ev.g
  end
  tradeCache = nil
  if ns.LedgerUI and ns.LedgerUI.Refresh then ns.LedgerUI.Refresh() end
  return ev
end

---------------------------------------------------------------------------
-- Adding up
---------------------------------------------------------------------------

-- Events since a time (nil = all), optionally only this character's.
function Ledger.Events(since, onlyMe)
  local out, me = {}, charKey()
  for _, ev in ipairs(store().events) do
    if (not since or ev.t >= since) and (not onlyMe or ev.ch == me) then out[#out + 1] = ev end
  end
  return out
end

-- Summary of a list of events: money in/out by kind, crafting, skill-ups, and per-item results.
-- Profit on an item = what it sold for, minus what making (or buying) the sold ones cost.
function Ledger.Summarise(events)
  local s = { income = { sell = 0, vsell = 0 }, spend = { buy = 0, vbuy = 0, train = 0 }, crafts = 0, craftValue = 0,
    skills = {}, items = {}, training = {} }
  local function item(n)
    local e = s.items[n]
    if not e then
      e = { name = n, made = 0, madeCost = 0, bought = 0, spent = 0, sold = 0, earned = 0 }
      s.items[n] = e
    end
    return e
  end
  for _, ev in ipairs(events) do
    if ev.k == "sell" or ev.k == "vsell" then
      s.income[ev.k] = s.income[ev.k] + ev.g
      local e = item(ev.n); e.sold = e.sold + ev.q; e.earned = e.earned + ev.g
    elseif ev.k == "buy" or ev.k == "vbuy" then
      s.spend[ev.k] = s.spend[ev.k] - ev.g
      local e = item(ev.n); e.bought = e.bought + ev.q; e.spent = e.spent - ev.g
    elseif ev.k == "craft" then
      s.crafts = s.crafts + 1
      s.craftValue = s.craftValue - ev.g
      local e = item(ev.n); e.made = e.made + ev.q; e.madeCost = e.madeCost - ev.g
      e.profession = ev.p or e.profession
    elseif ev.k == "train" then
      s.spend.train = s.spend.train - ev.g
      local p = ev.p or "?"
      s.training[p] = (s.training[p] or 0) - ev.g
    elseif ev.k == "skill" then
      local k = s.skills[ev.n]
      if not k then k = { name = ev.n, from = ev.from or ev.q - 1, to = ev.q }; s.skills[ev.n] = k end
      if ev.q > k.to then k.to = ev.q end
      if (ev.from or ev.q - 1) < k.from then k.from = ev.from or ev.q - 1 end
    end
  end
  s.moneyIn = s.income.sell + s.income.vsell
  s.moneyOut = s.spend.buy + s.spend.vbuy + s.spend.train
  s.net = s.moneyIn - s.moneyOut
  -- Per item: average cost of one (made, else bought), and profit on the ones sold.
  local list = {}
  for _, e in pairs(s.items) do
    local all = itemTotals(e.name) -- lifetime averages are steadier than one week's
    if all.made > 0 then e.unitCost = all.madeCost / all.made
    elseif all.bought > 0 then e.unitCost = all.spent / all.bought end
    if e.sold > 0 then
      e.unitSale = e.earned / e.sold
      if e.unitCost then e.profit = e.earned - e.unitCost * e.sold end
    end
    list[#list + 1] = e
  end
  table.sort(list, function(a, b) return (a.profit or -math.huge) > (b.profit or -math.huge) end)
  s.list = list
  s.craftProfit = 0
  for _, e in ipairs(list) do if e.made > 0 and e.profit then s.craftProfit = s.craftProfit + e.profit end end
  return s
end

---------------------------------------------------------------------------
-- Recording: vendor, mail (auction sales), crafting, skill-ups
---------------------------------------------------------------------------

local function sellPriceOf(name) return ns.SellPrice(name) end

-- Bag contents just before a vendor sale (the item is gone afterwards).
local bagSnap = {}
local function snapBags()
  if not (C_Container and C_Container.GetContainerNumSlots) then return end
  wipe(bagSnap)
  for bag = 0, 4 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
      if ok and info then
        local n = info.hyperlink and info.hyperlink:match("%[(.-)%]")
        if n then bagSnap[bag .. ":" .. slot] = { n = n, q = info.stackCount or 1 } end
      end
    end
  end
end
Ledger.SnapBags = snapBags

function Ledger.Hook()
  if Ledger.hooked then return end
  Ledger.hooked = true
  -- Selling to a vendor (right-click at a merchant)
  if C_Container and C_Container.UseContainerItem then
    hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot)
      if not (MerchantFrame and MerchantFrame:IsShown()) then return end
      local e = bagSnap[bag .. ":" .. slot]
      if not e then return end
      local each = sellPriceOf(e.n)
      if each and each > 0 then Ledger.Add("vsell", e.n, e.q, each * e.q) end
      bagSnap[bag .. ":" .. slot] = nil
    end)
  end
  -- Buying from a vendor
  if BuyMerchantItem then
    hooksecurefunc("BuyMerchantItem", function(index, qty)
      local name, price, stack
      if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local ok, info = pcall(C_MerchantFrame.GetItemInfo, index)
        if ok and info then name, price, stack = info.name, info.price, info.stackCount end
      elseif GetMerchantItemInfo then
        local _
        name, _, price, stack = GetMerchantItemInfo(index)
      end
      if not name or not price or price <= 0 then return end
      qty = qty or (stack or 1)
      local each = price / math.max(1, stack or 1)
      Ledger.Add("vbuy", name, qty, -each * qty)
    end)
  end
end

-- Auction sales: every "Auction successful" mail carries an invoice with the item, sale price
-- and the auction house's cut. Each mail is counted once.
local function readInvoices()
  if not (GetInboxNumItems and GetInboxInvoiceInfo and GetInboxHeaderInfo) then return end
  local l = store()
  local now = time()
  for i = 1, GetInboxNumItems() or 0 do
    -- invoiceType, itemName, playerName, bid, buyout, deposit, consignment (the cut),
    -- moneyDelay, etaHour, etaMin, count
    local ok, kind, itemName, buyer, bid, _, _, cut, _, _, _, count = pcall(GetInboxInvoiceInfo, i)
    if ok and kind == "seller" and itemName and bid then
      count = (type(count) == "number" and count > 0) and count or 1
      local daysLeft = select(7, GetInboxHeaderInfo(i))
      -- A mail's expiry time is fixed, so (item, price, count, expiry) identifies it on later
      -- visits; expiry is worked out from "days left", so allow it to drift a little. The
      -- buyer's name isn't part of the key: it can load after the mail does.
      local expires = now + (daysLeft or 0) * 86400
      local key = table.concat({ itemName, bid, count }, "|")
      -- Same item and price with the same expiry is the same mail, whatever the rest of the
      -- key says (older versions put a wrong count and the buyer in it).
      local prefix = itemName .. "|" .. bid .. "|"
      local dup = false
      for k, v in pairs(l.seenMail) do
        if type(v) == "table" and k:sub(1, #prefix) == prefix then
          for _, x in ipairs(v.x) do if math.abs(x - expires) < 1800 then dup = true break end end
        end
        if dup then break end
      end
      local seen = l.seenMail[key]
      if type(seen) ~= "table" then seen = { t = now, x = {} }; l.seenMail[key] = seen end
      if not dup then
        seen.x[#seen.x + 1] = math.floor(expires)
        seen.t = now
        Ledger.Add("sell", itemName, count, bid - (cut or 0), { buyer = buyer, cut = cut })
      end
    end
  end
  -- forget mail keys after 40 days (mail lasts 30)
  for k, v in pairs(l.seenMail) do
    if type(v) ~= "table" or now - (v.t or 0) > 40 * 86400 then l.seenMail[k] = nil end
  end
end
Ledger.ReadInvoices = readInvoices

---------------------------------------------------------------------------
-- Repair (once): auction sales recorded before Prophet 1.3.0 have a quantity of 0 (the count
-- was read from the wrong place) and some were recorded twice (once before the buyer's name
-- had loaded, once after). Duplicates go; quantities come from TSM's own sales records where
-- TSM is installed, else count as 1 and are marked qx (quantity unknown).
---------------------------------------------------------------------------

local function split(line)
  local f = {}
  for x in (line .. ","):gmatch("([^,]*),") do f[#f + 1] = x end
  return f
end

-- TSM's auction sales: { id, q, p (each, after the cut), t (when the mail was read) }
local function tsmSales()
  local db = _G.TradeSkillMasterDB
  local out = {}
  if type(db) ~= "table" then return out end
  for k, v in pairs(db) do
    if type(k) == "string" and type(v) == "string" and k:find("@internalData@csvSales$") then
      local first = true
      for line in v:gmatch("[^\r\n]+") do
        if first then first = false else
          -- itemString,stackSize,quantity,price,otherPlayer,player,time,source
          local f = split(line)
          local id = tonumber((f[1] or ""):match("^i:(%d+)"))
          if id and f[8] == "Auction" then
            out[#out + 1] = { id = id, q = tonumber(f[3]), p = tonumber(f[4]), t = tonumber(f[7]) }
          end
        end
      end
    end
  end
  return out
end
Ledger.TSMSales = tsmSales

local function itemIdOf(name)
  local id = ns.db and ns.db.ids and ns.db.ids[name]
  if not id and C_Item and C_Item.GetItemInfoInstant then
    local ok, i = pcall(C_Item.GetItemInfoInstant, name)
    if ok then id = i end
  end
  return tonumber(id)
end

function Ledger.Repair()
  local l = store()
  if (l.fixed or 0) >= 1 then return end
  local function empty(b) return b == nil or b == "" end
  -- 1. Duplicates: the same sale twice, once with a buyer and once without.
  local keep, kept, removed = {}, {}, 0
  for _, ev in ipairs(l.events) do
    local drop = false
    if ev.k == "sell" and (ev.q or 0) == 0 then
      local key = ev.n .. "|" .. ev.g
      kept[key] = kept[key] or {}
      for _, p in ipairs(kept[key]) do
        if not p.paired and math.abs(ev.t - p.t) < 3 * 86400 and empty(ev.buyer) ~= empty(p.buyer) then
          drop, p.paired = true, true
          if empty(p.buyer) then p.buyer = ev.buyer end
          break
        end
      end
      if not drop then table.insert(kept[key], ev) end
    end
    if drop then
      removed = removed + 1
      local it = l.items[ev.n]
      if it then it.earned = it.earned - ev.g end
    else
      keep[#keep + 1] = ev
    end
  end
  for _, list in pairs(kept) do for _, ev in ipairs(list) do ev.paired = nil end end
  l.events = keep
  -- 2. Quantities, from TSM's matching sale: same item, recorded around the time the mail
  -- was read, and the same money (TSM's price is each, after the cut, so allow rounding).
  local tsm, fixed, unknown = tsmSales(), 0, 0
  for _, ev in ipairs(l.events) do
    if ev.k == "sell" and (ev.q or 0) == 0 then
      local id, best, bestGap = itemIdOf(ev.n), nil, math.huge
      for _, s in ipairs(id and tsm or {}) do
        if not s.used and s.id == id and s.q and s.p and s.t and s.t <= ev.t + 3 * 86400 and s.t >= ev.t - 31 * 86400 then
          local gap = math.abs(ev.t - s.t)
          if math.abs(s.q * s.p - ev.g) <= math.max(s.q + 2, ev.g * 0.01) and gap < bestGap then
            best, bestGap = s, gap
          end
        end
      end
      if best then
        best.used = true
        ev.q = best.q
        fixed = fixed + 1
      else
        ev.q, ev.qx = 1, true
        unknown = unknown + 1
      end
      local it = l.items[ev.n]
      if it then it.sold = it.sold + ev.q end
    end
  end
  l.fixed = 1
  if removed + fixed + unknown > 0 then
    ns.Print(("Prophet repaired your sales history: %d duplicate sales removed, %d quantities filled in from TSM%s.")
      :format(removed, fixed, unknown > 0 and (", " .. unknown .. " with the quantity unknown (counted as 1)") or ""))
  end
end

---------------------------------------------------------------------------
-- Trades: what you paid and what you sold for, item by item. Each sale is matched to the
-- oldest copies still unsold (first in, first out), so profit compares like with like. Crafted
-- copies count too, at their material value, so selling crafts doesn't use up bought ones.
---------------------------------------------------------------------------

local AH_CUT = 0.05

-- How many you own across characters. With TSM installed: its counts for every character
-- (bags, bank, mail and auctions), never less than this character's own count now. Without:
-- this character's bags, bank and mailbox, plus the others as of CraftPath's last-logout
-- snapshot (which covers crafting items).
local HOLD_KINDS = { bagQuantity = true, bankQuantity = true, reagentBankQuantity = true, mailQuantity = true,
  auctionQuantity = true }
local function holdings()
  local byId, tsm = {}, false
  local db = _G.TradeSkillMasterDB
  if type(db) == "table" then
    for k, v in pairs(db) do
      local kind = type(k) == "string" and k:match("^s@.-@internalData@(%a+)$")
      if kind and HOLD_KINDS[kind] and type(v) == "table" then
        tsm = true
        for item, n in pairs(v) do
          local id = type(item) == "string" and tonumber(item:match("^i:(%d+)$"))
          if id and type(n) == "number" then byId[id] = (byId[id] or 0) + n end
        end
      end
    end
  end
  return function(name)
    if not (ns.Game and ns.Game.Owned) then return nil end
    local n = ns.Game.Owned(name) or 0
    if tsm then
      local id = itemIdOf(name)
      return math.max(n, id and byId[id] or 0)
    end
    local mine = charKey()
    for who, snap in pairs(ns.db and ns.db.stock or {}) do
      local c = who ~= mine and type(snap) == "table" and snap.items and snap.items[name]
      if type(c) == "table" then n = n + (c[1] or 0) + (c[2] or 0) + (c[3] or 0) end
    end
    return n
  end
end

function Ledger.Trades(since)
  local per = {}
  local function get(n)
    local e = per[n]
    if not e then
      e = { name = n, lots = {}, bought = 0, spent = 0, sold = 0, earned = 0, matched = 0, matchedCost = 0,
        matchedEarned = 0, unknownQty = false }
      per[n] = e
    end
    return e
  end
  for _, ev in ipairs(store().events) do
    local inPeriod = not since or ev.t >= since
    if (ev.k == "buy" or ev.k == "vbuy" or ev.k == "craft") and (ev.q or 0) > 0 then
      local e = get(ev.n)
      e.lots[#e.lots + 1] = { q = ev.q, each = -ev.g / ev.q }
      if ev.k == "buy" then
        e.ah = true
        e.lastBuy = ev.t
        if inPeriod then e.bought = e.bought + ev.q; e.spent = e.spent - ev.g; e.active = true end
      end
    elseif (ev.k == "sell" or ev.k == "vsell") and (ev.q or 0) > 0 then
      local e = get(ev.n)
      local left, cost, got = ev.q, 0, 0
      while left > 0 and e.lots[1] do
        local lot = e.lots[1]
        local take = math.min(left, lot.q)
        cost, got, left, lot.q = cost + take * lot.each, got + take, left - take, lot.q - take
        if lot.q <= 0 then table.remove(e.lots, 1) end
      end
      if ev.k == "sell" then e.lastSell = ev.t end
      if inPeriod then
        e.sold, e.earned, e.active = e.sold + ev.q, e.earned + ev.g, true
        e.matched, e.matchedCost = e.matched + got, e.matchedCost + cost
        e.matchedEarned = e.matchedEarned + ev.g * got / ev.q
        if ev.qx then e.unknownQty = true end
      end
    end
  end
  local list, owned = {}, holdings()
  for _, e in pairs(per) do
    if e.ah and e.active then
      e.avgBuy = e.bought > 0 and e.spent / e.bought or nil
      e.avgSell = e.sold > 0 and e.earned / e.sold or nil
      e.profit = e.matched > 0 and (e.matchedEarned - e.matchedCost) or nil
      -- Copies used for crafting or otherwise gone aren't unsold: keep only as many as you own
      -- (the newest copies, as the oldest went first).
      local have = owned(e.name)
      if have then
        local total = 0
        for _, lot in ipairs(e.lots) do total = total + lot.q end
        local extra = total - have
        while extra > 0 and e.lots[1] do
          local lot = e.lots[1]
          local take = math.min(extra, lot.q)
          lot.q, extra = lot.q - take, extra - take
          if lot.q <= 0 then table.remove(e.lots, 1) end
        end
      end
      local open, openCost = 0, 0
      for _, lot in ipairs(e.lots) do open, openCost = open + lot.q, openCost + lot.q * lot.each end
      e.open, e.openEach = open, open > 0 and openCost / open or nil
      e.now = ns.Prices.AH(e.name)
      if open > 0 and e.now then e.unrealised = open * (e.now * (1 - AH_CUT) - e.openEach) end
      e.last = math.max(e.lastBuy or 0, e.lastSell or 0)
      e.lots = nil
      list[#list + 1] = e
    end
  end
  table.sort(list, function(a, b) return a.last > b.last end)
  return list
end

-- One item's unsold copies and what they cost on average (all time), for tooltips.
function Ledger.Paid(name)
  if not tradeCache or time() - tradeCacheAt > 30 then
    tradeCache, tradeCacheAt = {}, time()
    for _, e in ipairs(Ledger.Trades(nil)) do tradeCache[e.name] = e end
  end
  return tradeCache[name]
end

-- Crafting: the recipe that was cast, and the market value of the materials it used.
local byName
local function recipeFor(spellName)
  if not byName then
    byName = {}
    for _, prof in ipairs(ns.Recipes.Professions()) do
      for _, r in ipairs(ns.Recipes.Load(prof).list) do byName[r.name] = byName[r.name] or r end
    end
  end
  return byName[spellName]
end

function Ledger.Crafted(spellName)
  local r = recipeFor(spellName)
  if not r then return end
  local value = 0
  for _, g in ipairs(r.reagents) do
    local p = ns.Prices.AH(g.name) or ns.Prices.Vendor(g.name) or ns.RawData.VendorItems[g.name]
      or (ns.RawData.VendorGoods or {})[g.name] or 0
    value = value + g.qty * p
  end
  return Ledger.Add("craft", r.name, r.makes, -value, { p = r.profession })
end

local lastSkill = {}
local function onSkillMessage(msg)
  -- "Your skill in Blacksmithing has increased to 120."
  local prof, to = (msg or ""):match("[Yy]our skill in (.-) has increased to (%d+)")
  if not prof then return end
  to = tonumber(to)
  Ledger.Add("skill", prof, to, 0, { from = lastSkill[prof] or (to - 1) })
  lastSkill[prof] = to
end
Ledger.OnSkillMessage = onSkillMessage

ns.On("PLAYER_LOGIN", function()
  Ledger.Hook()
  local ok, err = pcall(Ledger.Repair)
  if not ok then ns.Print("Prophet couldn't repair the sales history: " .. tostring(err)) end
end)
ns.On("MERCHANT_SHOW", snapBags)
ns.On("BAG_UPDATE_DELAYED", function() if MerchantFrame and MerchantFrame:IsShown() then snapBags() end end)
ns.On("MAIL_INBOX_UPDATE", readInvoices)
ns.On("CHAT_MSG_SKILL", onSkillMessage)
-- Which recipe a successful cast was, or nil if it wasn't a craft. Crafting needs the
-- profession window open, and the game knows every recipe spell; that keeps out spells that
-- share a name with an item (drinking a Healing Potion, say).
local function windowOpen()
  local f = _G.ProfessionsFrame or _G.TradeSkillFrame
  return f and f.IsShown and f:IsShown()
end

function Ledger.RecipeForCast(spellID, spellName)
  if not windowOpen() then return nil end
  local api = C_TradeSkillUI
  if api and api.GetRecipeInfo then
    local ok, info = pcall(api.GetRecipeInfo, spellID)
    if not (ok and info) then return nil end
    spellName = spellName or info.name
  end
  local r = spellName and recipeFor(spellName)
  if r then return r end
  if api and api.GetRecipeOutputItemData then -- "Smelt Copper" makes Copper Bar
    local ok, out = pcall(api.GetRecipeOutputItemData, spellID)
    local n = ok and out and (out.hyperlink and out.hyperlink:match("%[(.-)%]")
      or (out.itemID and C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(out.itemID)))
    r = n and recipeFor(n)
    if r then return r end
  end
  local metal = spellName and spellName:match("^Smelt (.+)$")
  return metal and (recipeFor(metal .. " Bar") or recipeFor(metal))
end

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
  if unit ~= "player" or not spellID then return end
  local name
  if C_Spell and C_Spell.GetSpellName then name = C_Spell.GetSpellName(spellID)
  elseif GetSpellInfo then name = GetSpellInfo(spellID) end
  local r = Ledger.RecipeForCast(spellID, name)
  if r then Ledger.Crafted(r.name) end
end)

-- Tooltip: what you paid for the copies you haven't sold yet, so you know what to list above.
function Ledger.TooltipLine(name)
  local e = name and Ledger.Paid(name)
  if not (e and e.open > 0 and e.openEach) then return nil end
  return ns.Prices.Money(e.openEach) .. " each |cff999999(" .. e.open .. " unsold)|r"
end

ns.On("PLAYER_LOGIN", function()
  if not (TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item) then return end
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
    if not data or not data.id or not ns.pdb then return end
    local ok, name = pcall(C_Item.GetItemInfo, data.id)
    local text = ok and Ledger.TooltipLine(name)
    if text then tooltip:AddDoubleLine("|cff33bbffProphet|r you paid", text, 1, 1, 1, 1, 1, 1) end
  end)
end)
