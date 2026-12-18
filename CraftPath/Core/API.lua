-- CraftPath: the public API for other addons (Prophet, AltStock, StudyYield, ReelProfit, ...).
--
-- Everything here is on CraftPathAPI (= this addon's namespace) and is kept stable: new
-- things get added, existing names keep working. docs/API.md describes each call. Older
-- fields (CraftPathAPI.Prices.AH, .db.ids, .Planner.Plan, ...) still work too.
--
--   local CP = CraftPathAPI
--   if CP and (CP.API_VERSION or 1) >= 2 then
--     local price, source = CP.Price("Black Lotus")
--     CP.Listen("PRICES_UPDATED", function(kind) ... end)
--   end

local _, ns = ...

ns.API_VERSION = 2

---------------------------------------------------------------------------
-- Events between addons. Not WoW events: CraftPath's own, fired by name.
--   PRICES_UPDATED (kind)        a scan or TSM refresh changed prices: "full", "list", "tsm"
--   SCAN_STATUS (text)           the scanner's status line changed
--   PLAN_UPDATED (plan)          the levelling route was worked out again
--   COOLDOWN_READY (entry)       a tracked cooldown is ready (see Cooldowns.lua)
--   COOLDOWNS_CHANGED ()         a cooldown was read, used or set
--   CHARACTER_UPDATED (key)      this character's level, professions or skills changed
--   MARKET_DATA (source)         market signals were (re)loaded: "dashboard" or "game"
---------------------------------------------------------------------------

local listeners = {}

-- Listen(event, fn [, owner]): fn(...) runs when the event fires. Returns a handle for Unlisten.
function ns.Listen(event, fn, owner)
  listeners[event] = listeners[event] or {}
  local h = { fn = fn, owner = owner }
  table.insert(listeners[event], h)
  return h
end

function ns.Unlisten(event, handleOrOwner)
  local list = listeners[event]
  if not list then return end
  for i = #list, 1, -1 do
    if list[i] == handleOrOwner or (handleOrOwner ~= nil and list[i].owner == handleOrOwner) then table.remove(list, i) end
  end
end

-- Fire(event, ...): one listener's error never stops the others.
function ns.Fire(event, ...)
  local list = listeners[event]
  if not list then return end
  for _, h in ipairs({ unpack(list) }) do
    local ok, err = pcall(h.fn, ...)
    if not ok then geterrorhandler()(err) end
  end
end

---------------------------------------------------------------------------
-- Characters: every character that has logged in with CraftPath, with level, class and
-- professions. CraftPathDB.chars[key] = { name, realm, class, level, faction, seen,
-- profs = { [profession] = { skill, max } } }. key = "Name-Realm".
---------------------------------------------------------------------------

function ns.CharKey()
  return (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "")
end

local function professionList()
  local out = {}
  if GetProfessions and GetProfessionInfo then
    local ok, p1, p2, p3, p4, p5 = pcall(GetProfessions)
    if ok then
      for _, idx in pairs({ p1, p2, p3, p4, p5 }) do
        local ok2, name, _, skill, maxSkill = pcall(GetProfessionInfo, idx)
        if ok2 and name then out[name] = { skill or 0, maxSkill or 0 } end
      end
    end
  end
  -- Professions CraftPath plans that GetProfessions doesn't list (it misses some on Forever)
  for _, prof in ipairs(ns.Recipes and ns.Recipes.Professions() or {}) do
    if not out[prof] and ns.Game then
      local skill, max = ns.Game.GetSkill(prof)
      if skill and skill > 0 then out[prof] = { skill, max or 0 } end
    end
  end
  return out
end

function ns.UpdateCharacter()
  if not ns.db then return end
  ns.db.chars = ns.db.chars or {}
  local key = ns.CharKey()
  local c = ns.db.chars[key] or {}
  ns.db.chars[key] = c
  c.name = UnitName and UnitName("player") or "?"
  c.realm = GetRealmName and GetRealmName() or ""
  c.level = UnitLevel and UnitLevel("player") or c.level
  if UnitClass then
    local _, class = UnitClass("player")
    c.class = class or c.class
  end
  c.faction = UnitFactionGroup and UnitFactionGroup("player") or c.faction
  c.profs = professionList()
  c.seen = time()
  ns.Fire("CHARACTER_UPDATED", key)
  return c
end

-- Characters(): list of { key, name, realm, class, level, faction, profs, seen, me }, you first.
function ns.Characters()
  local out, me = {}, ns.CharKey()
  for key, c in pairs(ns.db and ns.db.chars or {}) do
    local e = {}
    for k, v in pairs(c) do e[k] = v end
    e.key, e.me = key, key == me
    out[#out + 1] = e
  end
  table.sort(out, function(a, b)
    if a.me ~= b.me then return a.me end
    return (a.name or "") < (b.name or "")
  end)
  return out
end

-- Class colour for a character's name ("|cffrrggbbName|r"), or the name as it is.
function ns.ClassName(c)
  local colors = RAID_CLASS_COLORS and c and c.class and RAID_CLASS_COLORS[c.class]
  if colors and colors.colorStr then return "|c" .. colors.colorStr .. (c.name or "?") .. "|r" end
  return c and c.name or "?"
end

ns.On("PLAYER_LOGIN", function() ns.UpdateCharacter() end)
for _, ev in ipairs({ "SKILL_LINES_CHANGED", "PLAYER_LEVEL_UP", "TRADE_SKILL_SHOW" }) do
  ns.On(ev, function() if ns.db then ns.UpdateCharacter() end end)
end

---------------------------------------------------------------------------
-- Items and prices
---------------------------------------------------------------------------

-- ItemID(name) / ItemName(id): from scans and the game's item cache.
function ns.ItemID(name)
  local id = ns.db and ns.db.ids[name]
  if not id and C_Item and C_Item.GetItemInfoInstant then
    local ok, i = pcall(C_Item.GetItemInfoInstant, name)
    if ok then id = i end
  end
  return tonumber(id)
end

function ns.ItemName(id)
  for n, i in pairs(ns.db and ns.db.ids or {}) do if i == id then return n end end
  if C_Item and C_Item.GetItemNameByID then
    local ok, n = pcall(C_Item.GetItemNameByID, id)
    if ok and n and n ~= "" then return n end
  end
end

-- ItemIcon(name) -> texture, or nil before the game knows the item.
function ns.ItemIcon(name)
  local id = ns.ItemID(name)
  if id and C_Item and C_Item.GetItemIconByID then
    local ok, icon = pcall(C_Item.GetItemIconByID, id)
    if ok then return icon end
  end
end

-- Price(name) -> copper, source: your scan from the last week, else TSM's. source is "scan" or TSM's.
function ns.Price(name)
  return ns.Prices.AH(name), ns.Prices.Source(name)
end

-- PriceInfo(name): everything CraftPath knows about an item's auction price, or nil.
-- { now, source, age (seconds), listed, low, median, high (last week of your scans), days,
--   soldPerDay (region, TSM), vendor (what a vendor pays), market (dashboard signals, if any) }
function ns.PriceInfo(name)
  local now, source = ns.Price(name)
  local e = ns.db and ns.db.prices[name]
  local st = ns.Prices.Stats(name)
  local sales = ns.TSM and ns.TSM.Sales(name)
  local info = {
    now = now, source = source, age = e and e.t and (time() - e.t) or nil, listed = ns.Prices.Listed(name),
    low = st and st.low, median = st and st.median, high = st and st.high, days = st and st.days,
    soldPerDay = sales and sales.perDay, vendor = ns.SellPrice(name),
    market = ns.Market and ns.Market.Item(name) or nil,
  }
  if not (info.now or info.low or info.vendor or info.market) then return nil end
  return info
end

---------------------------------------------------------------------------
-- Holdings: what you own across characters.
-- With TradeSkillMaster: its counts for every character (bags, bank, mail, auctions).
-- Without: this character live, others as of their last logout (CraftPathDB.stock).
---------------------------------------------------------------------------

local HOLD_KINDS = { bagQuantity = "bags", bankQuantity = "bank", reagentBankQuantity = "bank",
  mailQuantity = "mail", auctionQuantity = "auctions" }
local tsmHold, tsmHoldAt

local function readTSMHoldings()
  if tsmHold and time() - tsmHoldAt < 30 then return tsmHold end
  tsmHold, tsmHoldAt = nil, time()
  local db = _G.TradeSkillMasterDB
  if type(db) ~= "table" then return nil end
  local out = {}
  for k, v in pairs(db) do
    local who, kind
    if type(k) == "string" then who, kind = k:match("^s@(.-)@internalData@(%a+)$") end
    local where = kind and HOLD_KINDS[kind]
    if where and type(v) == "table" then
      who = who:match("^(.-) %- ") or who
      for item, n in pairs(v) do
        local id = type(item) == "string" and tonumber(item:match("^i:(%d+)$"))
        if id and type(n) == "number" and n > 0 then
          out[id] = out[id] or {}
          out[id][who] = out[id][who] or { bags = 0, bank = 0, mail = 0, auctions = 0 }
          out[id][who][where] = out[id][who][where] + n
        end
      end
    end
  end
  tsmHold = out
  return out
end

-- Holdings(name) -> total, byCharacter, source
--   byCharacter = { [character name] = { bags, bank, mail, auctions } }; source "tsm" or "craftpath"
function ns.Holdings(name)
  local by, total = {}, 0
  local me = UnitName and UnitName("player") or "?"
  local id = ns.ItemID(name)
  local t = id and readTSMHoldings()
  if t then
    for who, h in pairs(t[id] or {}) do
      by[who] = { bags = h.bags, bank = h.bank, mail = h.mail, auctions = h.auctions }
    end
  else
    for key, snap in pairs(ns.db and ns.db.stock or {}) do
      local c = type(snap) == "table" and snap.items and snap.items[name]
      local who = key:match("^(.-)%-") or key
      if c and who ~= me then by[who] = { bags = c[1] or 0, bank = c[2] or 0, mail = c[3] or 0, auctions = 0 } end
    end
  end
  -- This character: live counts (TSM's can be minutes old)
  if ns.Game then
    local bags = ns.Game.Bags(name)
    local bank = math.max(0, ns.Game.BagsAndBank(name) - bags)
    local mail = ns.Game.Mail(name)
    local mine = by[me] or { bags = 0, bank = 0, mail = 0, auctions = 0 }
    mine.bags, mine.bank, mine.mail = bags, bank, mail
    if bags + bank + mail + mine.auctions > 0 then by[me] = mine else by[me] = nil end
  end
  for _, h in pairs(by) do total = total + h.bags + h.bank + h.mail + h.auctions end
  return total, by, t and "tsm" or "craftpath"
end

function ns.ForgetHoldings() tsmHold = nil end

---------------------------------------------------------------------------
-- Status: where prices come from, for the window's status bar and other addons.
---------------------------------------------------------------------------

-- PriceStatus() -> { lastFullScan (time or nil), scanText, tsm (bool), tsmTime (time or nil) }
function ns.PriceStatus()
  local out = { lastFullScan = ns.db and ns.db.lastFullScan ~= 0 and ns.db.lastFullScan or nil,
    scanText = ns.Scanner and ns.Scanner.status or "", tsm = ns.TSM and ns.TSM.Available() or false }
  -- TSM AppHelper data carries the time the TSM app last refreshed it.
  local app = _G.TSM_APPHELPER_DOWNLOAD_TIME or (ns.TSM and ns.TSM.DataTime and ns.TSM.DataTime())
  out.tsmTime = tonumber(app)
  return out
end
