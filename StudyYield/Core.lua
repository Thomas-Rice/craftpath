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
-- You can mark a lot as used (kept for your own crafting) from the window; it then counts at
-- what it was worth when you got it.
--
-- Prices: CraftPath's own auction scans first (with TradeSkillMaster where CraftPath has no
-- recent scan), then TradeSkillMaster directly if CraftPath isn't installed, then the vendor.
-- Nothing is ever thrown away: StudyYieldDB keeps every cast, lot and sale.

local addonName, SY = ...
_G.StudyYield = SY

SY.SPELL = "Dedicated Study"
SY.COOLDOWN = 23 * 3600
local CAPTURE_SECONDS = 8 -- loot from the cast arrives within this time after it finishes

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

-- Bag contents: [itemID] = { n = name, q = count }
local function bagCounts()
  local out = {}
  if not (C_Container and C_Container.GetContainerNumSlots) then return out end
  for bag = 0, 5 do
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
    { "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "You receive item: %sx%d." },
    { "LOOT_ITEM_SELF_MULTIPLE", "You receive loot: %sx%d." },
    { "LOOT_ITEM_CREATED_SELF_MULTIPLE", "You create: %sx%d." },
    { "LOOT_ITEM_PUSHED_SELF", "You receive item: %s." },
    { "LOOT_ITEM_SELF", "You receive loot: %s." },
    { "LOOT_ITEM_CREATED_SELF", "You create: %s." },
  }
  for _, e in ipairs(names) do
    local fmt = _G[e[1]] or e[2]
    lootPatterns[#lootPatterns + 1] = toPattern(fmt)
  end
  return lootPatterns
end

function SY.ParseLoot(msg)
  for _, p in ipairs(patterns()) do
    local link, q = msg:match(p)
    if link then
      local n = link:match("%[(.-)%]") or link
      local id = tonumber(link:match("item:(%d+)"))
      return { n = n, id = id, q = tonumber(q) or 1 }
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
  local list = pending and pending.items or castLoot
  if not list or type(msg) ~= "string" then return end
  local it = SY.ParseLoot(msg)
  if it then addLoot(list, it) end
end)

SY.On("CHAT_MSG_SKILL", function(msg)
  if pending and type(msg) == "string" then pending.skill = msg end
end)

---------------------------------------------------------------------------
-- Sales: matched to the oldest unsold lots
---------------------------------------------------------------------------

-- name, quantity sold, total copper received (after the auction cut), "ah" or "vendor".
-- Returns how many came from Dedicated Study.
function SY.RecordSale(name, q, total, how, opts)
  local db = SY.db
  if not db or not name or not q or q <= 0 then return 0 end
  opts = opts or {}
  local me, t = opts.ch or SY.CharKey(), opts.t or time()
  local each = (total or 0) / q
  local mine, others = {}, {}
  for _, lot in ipairs(lotsOf(name)) do
    if SY.Open(lot) > 0 then
      if lot.ch == me then mine[#mine + 1] = lot elseif db.settings.matchAcross then others[#others + 1] = lot end
    end
  end
  local byTime = function(a, b) if a.t ~= b.t then return a.t < b.t end return a.id < b.id end
  table.sort(mine, byTime); table.sort(others, byTime)
  local left = q
  for _, list in ipairs({ mine, others }) do
    for _, lot in ipairs(list) do
      if left <= 0 then break end
      local take = math.min(left, SY.Open(lot))
      lot.sold = (lot.sold or 0) + take
      lot.sales[#lot.sales + 1] = { t = t, q = take, g = round(each * take), how = how, ch = me }
      left = left - take
    end
  end
  local matched = q - left
  if matched > 0 and SY.UI and SY.UI.Refresh then SY.UI.Refresh() end
  return matched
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

local function studyItem(name)
  for _, lot in ipairs(SY.db.lots) do if lot.n == name then return true end end
  return false
end

-- Auction sales: each "Auction successful" mail has an invoice (item, price, cut, count).
-- Each mail counts once; its expiry time (worked out from "days left") identifies it.
function SY.ReadInvoices()
  local db = SY.db
  if not (db and GetInboxNumItems and GetInboxInvoiceInfo and GetInboxHeaderInfo) then return end
  local now = time()
  for i = 1, GetInboxNumItems() or 0 do
    local ok, kind, itemName, _, bid, _, _, cut, _, _, _, count = pcall(GetInboxInvoiceInfo, i)
    if ok and kind == "seller" and itemName and bid and studyItem(itemName) then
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
  for bag = 0, 5 do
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
    if not e or not studyItem(e.n) then return end
    local each = vendorPrice(e.n, e.id)
    if each then SY.RecordSale(e.n, e.q, each * e.q, "vendor") end
  end)
end

SY.On("MAIL_INBOX_UPDATE", function() SY.ReadInvoices() end)
SY.On("MERCHANT_SHOW", snapSlots)
SY.On("BAG_UPDATE_DELAYED", function() if MerchantFrame and MerchantFrame:IsShown() then snapSlots() end end)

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
  for _, lot in ipairs(db.lots) do
    if not ch or lot.ch == ch then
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
  if not (TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item) then return end
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
    if not (SY.db and SY.db.settings.tooltip and data and data.id) then return end
    local open = 0
    for _, lot in ipairs(SY.db.lots) do if lot.item == data.id then open = open + SY.Open(lot) end end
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
