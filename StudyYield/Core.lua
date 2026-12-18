-- StudyYield: what the Legacy perk Dedicated Study earns you, per character, for good.
--
-- Dedicated Study is a 25-second cast on a 23-hour cooldown. Until all five tradeskills are at
-- 300 it raises the lowest one by 1; after that it gives 2-4 random Elemental Essences.
--
-- Recorded automatically:
--   cast   every Dedicated Study cast: who, when, and what it gave (items, or a skill-up)
--   lot    each item a cast gave: quantity, its value that day and where the price came from
--   sale   auction sales (read from "Auction successful" mail) and vendor sales of those items,
--          matched to the oldest unsold lots: this character's first, then your other
--          characters' (you may mail essences to one character to sell)
-- Essences that didn't come from Dedicated Study are tracked too, so they never get mixed in:
--   bought  auction house purchases (CraftPath's purchase tracking, or StudyYield's own)
--   made    essences you create (transmutes)
--   looted  essences from mobs and chests
--   before  what each character already had the first time StudyYield saw its bags and bank
-- Sales and crafting use up the oldest essences first, whatever their source (first in, first
-- out), and only the Dedicated Study ones count towards what the perk earned.
-- Essences used in a craft (a transmute, say) count as used, at what they were worth when you got
-- them; you can also mark a lot as used yourself from the window.
--
-- Prices: CraftPath's own auction scans first (with TradeSkillMaster where CraftPath has no
-- recent scan), then TradeSkillMaster directly if CraftPath isn't installed, then the vendor.
-- Nothing is ever thrown away: StudyYieldDB keeps every cast, lot and sale.

local addonName, SY = ...
_G.StudyYield = SY

SY.SPELL = "Dedicated Study"
SY.COOLDOWN = 23 * 3600
local CAPTURE_SECONDS = 8 -- loot from the cast arrives within this time after it finishes

-- The random Elemental Essences Dedicated Study gives (anything else it gives is tracked too).
SY.ESSENCES = { ["Essence of Fire"] = true, ["Essence of Earth"] = true, ["Essence of Air"] = true,
  ["Essence of Water"] = true, ["Essence of Undeath"] = true, ["Living Essence"] = true }

local DEFAULTS = { announce = true, matchAcross = true, tooltip = true, view = "summary", mine = false }

---------------------------------------------------------------------------
-- Basics
---------------------------------------------------------------------------

function SY.Print(...)
  local parts = { ... }
  for i = 1, select("#", ...) do parts[i] = tostring(parts[i]) end
  DEFAULT_CHAT_FRAME:AddMessage("|cff9d7dffStudyYield|r: " .. table.concat(parts, " "))
end

function SY.CharKey()
  return (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "")
end

function SY.Money(c)
  if not c then return "—" end
  local neg = c < 0
  c = math.floor(math.abs(c) + 0.5)
  local g, s, cu = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local t
  if g > 0 then t = g .. "|cffffd100g|r" .. (s > 0 and (" " .. s .. "|cffc7c7cfs|r") or "")
  elseif s > 0 then t = s .. "|cffc7c7cfs|r" .. (cu > 0 and (" " .. cu .. "|cffeda55fc|r") or "")
  else t = cu .. "|cffeda55fc|r" end
  return (neg and "-" or "") .. t
end

local function round(x) return math.floor((x or 0) + 0.5) end

-- Tiny event bus.
local frame = CreateFrame("Frame")
local handlers = {}
function SY.On(event, fn)
  if not handlers[event] then
    handlers[event] = {}
    frame:RegisterEvent(event)
  end
  table.insert(handlers[event], fn)
end
frame:SetScript("OnEvent", function(_, event, ...)
  for _, fn in ipairs(handlers[event] or {}) do
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
  end
end)

local function setup()
  StudyYieldDB = StudyYieldDB or {}
  local db = StudyYieldDB
  db.settings = db.settings or {}
  for k, v in pairs(DEFAULTS) do if db.settings[k] == nil then db.settings[k] = v end end
  db.chars = db.chars or {}   -- [Name-Realm] = { casts, lastCast, class }
  db.casts = db.casts or {}   -- { t, ch, items = { {n, id, q} }, skill = text, manual = true }
  db.lots = db.lots or {}     -- { id, t, ch, n, item, q, v (each, then), src, sold, used, sales = { {t, q, g, how, ch} } }
  db.seenMail = db.seenMail or {}
  db.nextLot = db.nextLot or (#db.lots + 1)
  SY.db = db
  local me = db.chars[SY.CharKey()] or { casts = 0 }
  db.chars[SY.CharKey()] = me
  if UnitClass then me.class = select(2, UnitClass("player")) or me.class end
end

---------------------------------------------------------------------------
-- Prices
---------------------------------------------------------------------------

local function tsmValue(source, id)
  local api = _G.TSM_API
  if not (id and type(api) == "table" and type(api.GetCustomPriceValue) == "function") then return nil end
  local ok, v = pcall(api.GetCustomPriceValue, source, "i:" .. id)
  if ok and type(v) == "number" and v > 0 then return v end
end

local function itemID(name)
  local cp = _G.CraftPathAPI
  local id = cp and cp.db and cp.db.ids and cp.db.ids[name]
  if not id and C_Item and C_Item.GetItemInfoInstant then
    local ok, got = pcall(C_Item.GetItemInfoInstant, name)
    if ok and type(got) == "number" then id = got end
  end
  return id
end

local function vendorPrice(name, id)
  if not (C_Item and C_Item.GetItemInfo) then return nil end
  local ok, n, _, _, _, _, _, _, _, _, _, sell = pcall(C_Item.GetItemInfo, id or name)
  if ok and n and type(sell) == "number" and sell > 0 then return sell end
end

-- What one is worth now: copper and where the number came from.
function SY.Price(name, id)
  id = id or itemID(name)
  local cp = _G.CraftPathAPI
  if cp and cp.Prices and cp.Prices.AH then
    if id and cp.db and cp.db.ids and not cp.db.ids[name] then cp.db.ids[name] = id end
    local p = cp.Prices.AH(name)
    if p and p > 0 then
      local src = cp.Prices.Source and cp.Prices.Source(name) or "scan"
      return p, src == "scan" and "CraftPath scan" or src
    end
  else
    local p = tsmValue("DBMinBuyout", id)
    if p then return p, "TSM realm lowest" end
    p = tsmValue("DBMarket", id)
    if p then return p, "TSM realm market value" end
    p = tsmValue("DBRegionMarketAvg", id)
    if p then return p, "TSM region market value" end
  end
  local v = vendorPrice(name, id)
  if v then return v, "vendor" end
  return nil, nil
end

---------------------------------------------------------------------------
-- Recording a cast
---------------------------------------------------------------------------

local function lotsOf(name)
  local out = {}
  for _, lot in ipairs(SY.db.lots) do if lot.n == name then out[#out + 1] = lot end end
  return out
end

function SY.Open(lot) return lot.q - (lot.sold or 0) - (lot.used or 0) end
function SY.IsStudyLot(lot) return lot.from == nil or lot.from == "study" end

-- Is this an item StudyYield keeps track of? (the essences, and anything Dedicated Study gave)
local function tracked(name)
  if not name then return false end
  if SY.ESSENCES[name] then return true end
  for _, lot in ipairs(SY.db.lots) do if lot.n == name then return true end end
  return false
end
SY.Tracked = tracked

-- Essences that didn't come from Dedicated Study: from = "bought", "made", "looted" or "before".
-- each = what you paid for one (bought); otherwise the price that day.
function SY.AddOther(name, id, q, from, each, opts)
  local db = SY.db
  if not (db and name and q and q > 0) then return end
  opts = opts or {}
  local src
  if not each then each, src = SY.Price(name, id) else src = "paid" end
  local lot = { id = db.nextLot, t = opts.t or time(), ch = opts.ch or SY.CharKey(), n = name, item = id or itemID(name),
    q = q, v = each and round(each) or nil, src = src, from = from, sold = 0, used = 0, sales = {} }
  db.nextLot = db.nextLot + 1
  db.lots[#db.lots + 1] = lot
  if SY.UI and SY.UI.Refresh then SY.UI.Refresh() end
  return lot
end

-- items = { { n = name, id = itemID, q = count }, ... }
function SY.RecordCast(items, skill, opts)
  local db = SY.db
  if not db then return end
  opts = opts or {}
  local ch, t = opts.ch or SY.CharKey(), opts.t or time()
  local cast = { t = t, ch = ch, items = {}, skill = skill, manual = opts.manual or nil }
  local worth = 0
  for _, it in ipairs(items or {}) do
    local each, src = SY.Price(it.n, it.id)
    cast.items[#cast.items + 1] = { n = it.n, id = it.id, q = it.q }
    db.lots[#db.lots + 1] = { id = db.nextLot, t = t, ch = ch, n = it.n, item = it.id, q = it.q,
      v = each and round(each) or nil, src = src, sold = 0, used = 0, sales = {} }
    db.nextLot = db.nextLot + 1
    worth = worth + (each or 0) * it.q
  end
  db.casts[#db.casts + 1] = cast
  local c = db.chars[ch] or { casts = 0 }
  db.chars[ch] = c
  c.casts = (c.casts or 0) + 1
  if not opts.manual then c.lastCast = math.max(c.lastCast or 0, t) end
  if db.settings.announce and not opts.quiet then
    if #cast.items > 0 then
      local parts = {}
      for _, it in ipairs(cast.items) do parts[#parts + 1] = it.q .. "× " .. it.n end
      SY.Print(("%s gave %s, worth %s. Lifetime: %s."):format(SY.SPELL, table.concat(parts, ", "),
        SY.Money(worth), SY.Money(SY.Summary().earned)))
    elseif skill then
      SY.Print(SY.SPELL .. ": " .. skill)
    end
  end
  if SY.UI and SY.UI.Refresh then SY.UI.Refresh() end
  return cast
end

-- Backpack and bags (and the reagent bag where the client has one), not the bank.
local BAGS = {}
for b = 0, (_G.NUM_BAG_SLOTS or 4) do BAGS[#BAGS + 1] = b end
if Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag then BAGS[#BAGS + 1] = Enum.BagIndex.ReagentBag end

-- Bag contents (or the given containers'): [itemID] = { n = name, q = count }
local function bagCounts(containers)
  local out = {}
  if not (C_Container and C_Container.GetContainerNumSlots) then return out end
  for _, bag in ipairs(containers or BAGS) do
    local okN, slots = pcall(C_Container.GetContainerNumSlots, bag)
    for slot = 1, (okN and slots) or 0 do
      local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
      if ok and info then
        local link = info.hyperlink
        local id = info.itemID or (link and tonumber(link:match("item:(%d+)")))
        local n = link and link:match("%[(.-)%]")
        if id and n then
          local e = out[id] or { n = n, q = 0 }
          e.q = e.q + (info.stackCount or 1)
          out[id] = e
        end
      end
    end
  end
  return out
end
SY.BagCounts = bagCounts

-- "You receive item: %sx%d." and friends, from the game's own (localised) strings.
local lootPatterns
local function toPattern(fmt)
  local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
  p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. p .. "$"
end
local function patterns()
  if lootPatterns then return lootPatterns end
  lootPatterns = {}
  local names = {
    -- "receive item" also covers mail and purchases, which are counted elsewhere: only a
    -- Dedicated Study cast takes it ("pushed" isn't recorded on its own)
    { "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "You receive item: %sx%d.", "pushed" },
    { "LOOT_ITEM_SELF_MULTIPLE", "You receive loot: %sx%d.", "looted" },
    { "LOOT_ITEM_CREATED_SELF_MULTIPLE", "You create: %sx%d.", "made" },
    { "LOOT_ITEM_PUSHED_SELF", "You receive item: %s.", "pushed" },
    { "LOOT_ITEM_SELF", "You receive loot: %s.", "looted" },
    { "LOOT_ITEM_CREATED_SELF", "You create: %s.", "made" },
  }
  for _, e in ipairs(names) do
    local fmt = _G[e[1]] or e[2]
    lootPatterns[#lootPatterns + 1] = { toPattern(fmt), e[3] }
  end
  return lootPatterns
end

function SY.ParseLoot(msg)
  for _, p in ipairs(patterns()) do
    local link, q = msg:match(p[1])
    if link then
      local n = link:match("%[(.-)%]") or link
      local id = tonumber(link:match("item:(%d+)"))
      return { n = n, id = id, q = tonumber(q) or 1 }, p[2]
    end
  end
end

local function isStudy(spellID)
  if SY.db and SY.db.spellID and spellID == SY.db.spellID then return true end
  local name
  if C_Spell and C_Spell.GetSpellName then
    local ok, n = pcall(C_Spell.GetSpellName, spellID); if ok then name = n end
  end
  if not name and C_Spell and C_Spell.GetSpellInfo then
    local ok, info = pcall(C_Spell.GetSpellInfo, spellID); if ok and type(info) == "table" then name = info.name end
  end
  if not name and GetSpellInfo then
    local ok, n = pcall(GetSpellInfo, spellID); if ok then name = n end
  end
  if name == SY.SPELL then
    if SY.db then SY.db.spellID = spellID end
    return true
  end
  return false
end
SY.IsStudy = isStudy

local snapshot, pending, castLoot

local function addLoot(list, it)
  for _, have in ipairs(list) do
    if have.n == it.n then have.q = have.q + it.q; return end
  end
  list[#list + 1] = it
end

local function finish()
  local p = pending
  pending = nil
  if not p then return end
  local items = p.items
  if #items == 0 and p.snap then
    -- No loot message seen: use what appeared in the bags during the cast.
    for id, e in pairs(bagCounts()) do
      local before = p.snap[id] and p.snap[id].q or 0
      if e.q > before then items[#items + 1] = { n = e.n, id = id, q = e.q - before } end
    end
    table.sort(items, function(a, b) return a.n < b.n end)
  end
  SY.RecordCast(items, p.skill, { t = p.t })
end
SY.FinishCapture = finish

SY.On("UNIT_SPELLCAST_START", function(unit, _, spellID)
  if unit == "player" and isStudy(spellID) then snapshot, castLoot = bagCounts(), {} end
end)

SY.On("UNIT_SPELLCAST_INTERRUPTED", function(unit, _, spellID)
  if unit == "player" and isStudy(spellID) then snapshot, castLoot = nil, nil end
end)

SY.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
  if unit ~= "player" or not isStudy(spellID) or pending then return end
  -- the item can be handed over just before the cast reports success
  pending = { t = time(), items = castLoot or {}, snap = snapshot }
  snapshot, castLoot = nil, nil
  C_Timer.After(CAPTURE_SECONDS, finish)
end)

SY.On("CHAT_MSG_LOOT", function(msg)
  if type(msg) ~= "string" or not SY.db then return end
  local it, kind = SY.ParseLoot(msg)
  if not it then return end
  local list = pending and pending.items or castLoot
  if list then addLoot(list, it)
  elseif kind ~= "pushed" and tracked(it.n) then SY.AddOther(it.n, it.id, it.q, kind) end
end)

SY.On("CHAT_MSG_SKILL", function(msg)
  if pending and type(msg) == "string" then pending.skill = msg end
end)

---------------------------------------------------------------------------
-- Sales: matched to the oldest unsold lots
---------------------------------------------------------------------------

-- Uses up q of an item, oldest first: this character's, then (matchAcross) your others'.
-- fn(lot, take) records what happened to each. Returns how many came from Dedicated Study.
local function takeOldest(name, q, me, fn)
  local db = SY.db
  local mine, others = {}, {}
  for _, lot in ipairs(lotsOf(name)) do
    if SY.Open(lot) > 0 then
      if lot.ch == me then mine[#mine + 1] = lot elseif db.settings.matchAcross then others[#others + 1] = lot end
    end
  end
  local byTime = function(a, b) if a.t ~= b.t then return a.t < b.t end return a.id < b.id end
  table.sort(mine, byTime); table.sort(others, byTime)
  local left, study = q, 0
  for _, list in ipairs({ mine, others }) do
    for _, lot in ipairs(list) do
      if left <= 0 then break end
      local take = math.min(left, SY.Open(lot))
      fn(lot, take)
      if SY.IsStudyLot(lot) then study = study + take end
      left = left - take
    end
  end
  if q > left and SY.UI and SY.UI.Refresh then SY.UI.Refresh() end
  return study
end

-- name, quantity sold, total copper received (after the auction cut), "ah" or "vendor".
-- Returns how many came from Dedicated Study.
function SY.RecordSale(name, q, total, how, opts)
  if not SY.db or not name or not q or q <= 0 then return 0 end
  opts = opts or {}
  local me, t = opts.ch or SY.CharKey(), opts.t or time()
  local each = (total or 0) / q
  return takeOldest(name, q, me, function(lot, take)
    lot.sold = (lot.sold or 0) + take
    lot.sales[#lot.sales + 1] = { t = t, q = take, g = round(each * take), how = how, ch = me }
  end)
end

-- Used in a craft (what = the spell's name).
function SY.RecordUsed(name, q, what)
  if not SY.db or not name or not q or q <= 0 then return 0 end
  local t = time()
  return takeOldest(name, q, SY.CharKey(), function(lot, take)
    lot.used = (lot.used or 0) + take
    lot.usedAt = t
    lot.usedFor = what or lot.usedFor
  end)
end

function SY.MarkUsed(lot, q)
  q = math.min(q or SY.Open(lot), SY.Open(lot))
  if q <= 0 then return end
  lot.used = (lot.used or 0) + q
  lot.usedAt = time()
  if SY.UI and SY.UI.Refresh then SY.UI.Refresh() end
end

function SY.UnmarkUsed(lot)
  lot.used, lot.usedAt = 0, nil
  if SY.UI and SY.UI.Refresh then SY.UI.Refresh() end
end


-- Auction sales: each "Auction successful" mail has an invoice (item, price, cut, count).
-- Each mail counts once; its expiry time (worked out from "days left") identifies it.
function SY.ReadInvoices()
  local db = SY.db
  if not (db and GetInboxNumItems and GetInboxInvoiceInfo and GetInboxHeaderInfo) then return end
  local now = time()
  for i = 1, GetInboxNumItems() or 0 do
    local ok, kind, itemName, _, bid, _, _, cut, _, _, _, count = pcall(GetInboxInvoiceInfo, i)
    if ok and kind == "seller" and itemName and bid and tracked(itemName) then
      count = (type(count) == "number" and count > 0) and count or 1
      local daysLeft = select(7, GetInboxHeaderInfo(i))
      local expires = now + (daysLeft or 0) * 86400
      local key = itemName .. "|" .. bid .. "|" .. count
      local seen = db.seenMail[key]
      if type(seen) ~= "table" then seen = { x = {} }; db.seenMail[key] = seen end
      local dup = false
      for _, x in ipairs(seen.x) do if math.abs(x - expires) < 1800 then dup = true break end end
      if not dup then
        seen.x[#seen.x + 1] = math.floor(expires)
        seen.t = now
        SY.RecordSale(itemName, count, bid - (cut or 0), "ah")
      end
    end
  end
  for k, v in pairs(db.seenMail) do
    if type(v) ~= "table" or now - (v.t or 0) > 40 * 86400 then db.seenMail[k] = nil end
  end
end

-- Vendor sales: what was in the slot just before you right-clicked it at a merchant.
local bagSnap = {}
local function snapSlots()
  if not (C_Container and C_Container.GetContainerNumSlots) then return end
  wipe(bagSnap)
  for _, bag in ipairs(BAGS) do
    local okN, slots = pcall(C_Container.GetContainerNumSlots, bag)
    for slot = 1, (okN and slots) or 0 do
      local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
      if ok and info and info.hyperlink then
        local n = info.hyperlink:match("%[(.-)%]")
        if n then bagSnap[bag .. ":" .. slot] = { n = n, q = info.stackCount or 1, id = info.itemID } end
      end
    end
  end
end

local function hookVendor()
  if SY.hooked or not (C_Container and C_Container.UseContainerItem) then return end
  SY.hooked = true
  hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot)
    if not (MerchantFrame and MerchantFrame:IsShown()) then return end
    local e = bagSnap[bag .. ":" .. slot]
    bagSnap[bag .. ":" .. slot] = nil
    if not e or not tracked(e.n) then return end
    local each = vendorPrice(e.n, e.id)
    if each then SY.RecordSale(e.n, e.q, each * e.q, "vendor") end
  end)
end

SY.On("MAIL_INBOX_UPDATE", function() SY.ReadInvoices() end)
SY.On("MERCHANT_SHOW", snapSlots)
SY.On("BAG_UPDATE_DELAYED", function() if MerchantFrame and MerchantFrame:IsShown() then snapSlots() end end)

---------------------------------------------------------------------------
-- Essences from elsewhere: bought, used in crafts, and what you had already
---------------------------------------------------------------------------

-- [name] = count of tracked items in the bags (or containers)
local function trackedCounts(containers)
  local out = {}
  for _, e in pairs(bagCounts(containers)) do
    if tracked(e.n) then out[e.n] = (out[e.n] or 0) + e.q end
  end
  return out
end

-- Crafting with an essence (a transmute, say): what left the bags during the cast is used.
local craftSnap
SY.On("UNIT_SPELLCAST_START", function(unit, _, spellID)
  if unit == "player" and SY.db and not isStudy(spellID) then craftSnap = trackedCounts() end
end)
SY.On("UNIT_SPELLCAST_INTERRUPTED", function(unit) if unit == "player" then craftSnap = nil end end)
SY.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
  if unit ~= "player" or not craftSnap or isStudy(spellID) then return end
  local before = craftSnap
  craftSnap = nil
  local what
  if C_Spell and C_Spell.GetSpellName then
    local ok, n = pcall(C_Spell.GetSpellName, spellID); if ok then what = n end
  end
  C_Timer.After(1, function()
    local now = trackedCounts()
    for n, q in pairs(before) do
      local after = now[n] or 0
      if after < q then SY.RecordUsed(n, q - after, what) end
    end
  end)
end)

-- Auction house purchases: CraftPath already watches them (any window); without CraftPath,
-- StudyYield watches commodity purchases itself.
local commodity
local function nameOf(id)
  if id and C_Item and C_Item.GetItemNameByID then
    local ok, n = pcall(C_Item.GetItemNameByID, id); if ok and n then return n end
  end
end
local function hookPurchases()
  if SY.purchaseHooked then return end
  SY.purchaseHooked = true
  local cp = _G.CraftPathAPI
  if cp and cp.Shopping and cp.Shopping.Record then
    hooksecurefunc(cp.Shopping, "Record", function(name, qty, total)
      if tracked(name) and qty and qty > 0 then SY.AddOther(name, nil, qty, "bought", total and total / qty or nil) end
    end)
    return
  end
  if not C_AuctionHouse then return end
  if C_AuctionHouse.StartCommoditiesPurchase then
    hooksecurefunc(C_AuctionHouse, "StartCommoditiesPurchase", function(id, qty) commodity = { id = id, qty = qty } end)
  end
  if C_AuctionHouse.ConfirmCommoditiesPurchase then
    hooksecurefunc(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(id, qty)
      if commodity and commodity.id == id then commodity.ok, commodity.qty = true, qty or commodity.qty
      else commodity = { id = id, qty = qty, ok = true } end
    end)
  end
  SY.On("COMMODITY_PRICE_UPDATED", function(unit, total) if commodity then commodity.unit, commodity.total = unit, total end end)
  SY.On("COMMODITY_PURCHASE_FAILED", function() commodity = nil end)
  SY.On("COMMODITY_PURCHASE_SUCCEEDED", function()
    local c = commodity
    commodity = nil
    if not (c and c.ok and c.qty and c.qty > 0) then return end
    local name = nameOf(c.id)
    local total = c.total or (c.unit and c.unit * c.qty)
    if tracked(name) then SY.AddOther(name, c.id, c.qty, "bought", total and total / c.qty or nil) end
  end)
end

-- What each character already had the first time StudyYield sees its bags (at login) and its
-- bank (when you open it): unknown origin, used up first.
local function baseline(key, containers)
  local me = SY.db.chars[SY.CharKey()]
  if me[key] then return end
  me[key] = true
  for n, q in pairs(trackedCounts(containers)) do SY.AddOther(n, nil, q, "before") end
end

SY.On("BANKFRAME_OPENED", function()
  if not SY.db then return end
  local bank = { _G.BANK_CONTAINER or -1 }
  local first = (_G.NUM_BAG_SLOTS or 4) + 1
  for b = first, first + (_G.NUM_BANKBAGSLOTS or 7) - 1 do bank[#bank + 1] = b end
  baseline("bankBaseline", bank)
end)

---------------------------------------------------------------------------
-- Adding up
---------------------------------------------------------------------------

-- Everything, or one character's (ch). Earned = sold for + used (at its value then) + still held
-- (at today's price, or its value then if there's no price now).
function SY.Summary(ch)
  local db = SY.db
  local s = { casts = 0, itemCasts = 0, skillCasts = 0, got = 0, valueThen = 0, sold = 0, soldFor = 0,
    used = 0, usedValue = 0, held = 0, heldNow = 0, items = {}, chars = {}, months = {} }
  if not db then s.earned = 0; return s end
  local function per(tbl, key, init)
    local e = tbl[key]
    if not e then e = init(); tbl[key] = e end
    return e
  end
  local function blank() return { casts = 0, got = 0, valueThen = 0, sold = 0, soldFor = 0, used = 0, usedValue = 0, held = 0, heldNow = 0 } end
  for _, c in ipairs(db.casts) do
    if not ch or c.ch == ch then
      s.casts = s.casts + 1
      if c.items and #c.items > 0 then s.itemCasts = s.itemCasts + 1 else s.skillCasts = s.skillCasts + 1 end
      per(s.chars, c.ch, blank).casts = per(s.chars, c.ch, blank).casts + 1
    end
  end
  local priceNow = {}
  s.other = { held = 0, got = 0 }
  for _, lot in ipairs(db.lots) do
    if (not ch or lot.ch == ch) and not SY.IsStudyLot(lot) then
      s.other.got = s.other.got + lot.q
      s.other.held = s.other.held + SY.Open(lot)
    end
    if (not ch or lot.ch == ch) and SY.IsStudyLot(lot) then
      if priceNow[lot.n] == nil then priceNow[lot.n] = SY.Price(lot.n, lot.item) or false end
      local now = priceNow[lot.n] or lot.v or 0
      local open = SY.Open(lot)
      local soldFor = 0
      for _, sale in ipairs(lot.sales or {}) do
        soldFor = soldFor + sale.g
        local m = per(s.months, date("%Y-%m", sale.t), function() return { got = 0, sold = 0 } end)
        m.sold = m.sold + sale.g
      end
      local m = per(s.months, date("%Y-%m", lot.t), function() return { got = 0, sold = 0 } end)
      m.got = m.got + (lot.v or 0) * lot.q
      for _, bucket in ipairs({ s, per(s.items, lot.n, blank), per(s.chars, lot.ch, blank) }) do
        bucket.got = bucket.got + lot.q
        bucket.valueThen = bucket.valueThen + (lot.v or 0) * lot.q
        bucket.sold = bucket.sold + (lot.sold or 0)
        bucket.soldFor = bucket.soldFor + soldFor
        bucket.used = bucket.used + (lot.used or 0)
        bucket.usedValue = bucket.usedValue + (lot.v or 0) * (lot.used or 0)
        bucket.held = bucket.held + open
        bucket.heldNow = bucket.heldNow + now * open
      end
      local it = s.items[lot.n]
      it.priceNow = priceNow[lot.n] or nil
    end
  end
  local function earned(b) b.earned = b.soldFor + b.usedValue + b.heldNow end
  earned(s)
  for _, b in pairs(s.items) do earned(b) end
  for _, b in pairs(s.chars) do earned(b) end
  return s
end

-- When a character can cast again (nil if never seen casting).
function SY.ReadyAt(ch)
  local c = SY.db and SY.db.chars[ch]
  return c and c.lastCast and (c.lastCast + SY.COOLDOWN) or nil
end

---------------------------------------------------------------------------
-- Tooltip, slash commands
---------------------------------------------------------------------------

SY.On("PLAYER_LOGIN", function()
  hookVendor()
  hookPurchases()
  if SY.db then baseline("baseline") end
  if not (TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item) then return end
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
    if not (SY.db and SY.db.settings.tooltip and data and data.id) then return end
    local open = 0
    for _, lot in ipairs(SY.db.lots) do if lot.item == data.id and SY.IsStudyLot(lot) then open = open + SY.Open(lot) end end
    if open > 0 then tooltip:AddDoubleLine("|cff9d7dffStudyYield|r", open .. " from " .. SY.SPELL .. " unsold", 1, 1, 1, 1, 1, 1) end
  end)
end)

SY.On("ADDON_LOADED", function(name)
  if name == addonName then setup() end
end)

local function findLink(text)
  local id = tonumber(text:match("item:(%d+)"))
  local n = text:match("%[(.-)%]")
  return n, id
end

function SY.Slash(msg)
  msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local cmd, rest = msg:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "add" then
    -- /sy add 3 Essence of Fire   (or a shift-clicked link): a cast StudyYield didn't see
    local q, what = rest:match("^(%d+)%s*[xX×]?%s+(.+)$")
    if not q then SY.Print("/sy add <count> <item name or link> — record a cast StudyYield missed (today, this character)"); return end
    local n, id = findLink(what)
    n = n or what
    SY.RecordCast({ { n = n, id = id or itemID(n), q = tonumber(q) } }, nil, { manual = true })
  elseif cmd == "announce" then
    SY.db.settings.announce = not SY.db.settings.announce
    SY.Print("chat message after each cast " .. (SY.db.settings.announce and "on" or "off"))
  elseif cmd == "across" then
    SY.db.settings.matchAcross = not SY.db.settings.matchAcross
    SY.Print("sales matched to other characters' essences too: " .. (SY.db.settings.matchAcross and "on" or "off"))
  elseif cmd == "total" then
    local s = SY.Summary()
    SY.Print(("%d casts. Earned %s: sold %s, used %s, still held %s (%d items)."):format(s.casts,
      SY.Money(s.earned), SY.Money(s.soldFor), SY.Money(s.usedValue), SY.Money(s.heldNow), s.held))
  elseif cmd == "help" then
    SY.Print("/sy — open the window")
    SY.Print("/sy total — lifetime earnings in chat")
    SY.Print("/sy add <count> <item> — record a cast it missed")
    SY.Print("/sy announce — chat message after each cast on/off")
    SY.Print("/sy across — match sales to other characters' essences on/off (for selling from one character)")
  else
    if SY.UI then SY.UI.Toggle() end
  end
end

SLASH_STUDYYIELD1 = "/sy"
SLASH_STUDYYIELD2 = "/studyyield"
SlashCmdList.STUDYYIELD = function(msg) SY.Slash(msg) end

function StudyYield_OnAddonCompartmentClick()
  if SY.UI then SY.UI.Toggle() end
end
