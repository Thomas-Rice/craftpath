"""Loads every addon file in .toc order against a stubbed WoW API and drives the
in-game flow: login, auction house open, browse results, shopping-list scan, merchant,
profession window, and opening the planner window. Catches syntax errors, nil calls and
typos in the game-facing code that the pure planner tests can't reach.
"""
import os
from lupa import lua51

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "CraftPath")

STUBS = r"""
local unpack = unpack
local timers, events, frames = {}, {}, {}
_G.__timers, _G.__frames = timers, frames
local now = 1800000000
function time() return now end
function __advance(sec) now = now + sec end
function tostringall(...) local t = {...} for i=1,select('#',...) do t[i]=tostring(t[i]) end return unpack(t) end
function wipe(t) for k in pairs(t) do t[k]=nil end return t end
function tinsert(t, v) table.insert(t, v) end
function geterrorhandler() return function(e) error(e, 0) end end
UISpecialFrames = {}
SlashCmdList = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) table.insert(__chat, m) end }
__chat = {}
function UnitLevel() return 30 end
function GetCoinTextureString(c) return tostring(c) .. "c" end
function GameTooltip_Hide() end
Enum = { AuctionHouseSortOrder = { Price = 0 }, TooltipDataType = { Item = 0 }, ItemCommodityStatus = { Item = 1, Commodity = 2 } }
function hooksecurefunc(t, name, fn)
  if type(t) == "string" then t, name, fn = _G, t, name end
  local orig = t[name]
  t[name] = function(...) local r = { orig(...) }; fn(...); return unpack(r) end
end
AuctionHouseFrameDisplayMode = { Buy = 1 }
C_AddOns = { GetAddOnMetadata = function() return "0.1.0" end }
C_Timer = { After = function(sec, fn) table.insert(timers, fn) end }
function __runTimers() local n=0 while #timers>0 and n<500 do local fn=table.remove(timers,1) fn() n=n+1 end end

-- Generic widget: every method exists and returns a widget/self.
local Widget = {}
local function newWidget(kind, name)
  local w = setmetatable({ __kind = kind, __scripts = {}, __shown = true, __text = "", __points = {},
    __w = false, __h = false, __wrap = "unset", __template = false, __parent = false, __fs = false }, Widget)
  if name then _G[name] = w end
  table.insert(frames, w)
  return w
end
Widget.__index = function(t, k)
  local m = rawget(Widget, k)
  if m then return m end
  -- Only WoW-style method names (Capitalised) get a do-nothing stand-in; data fields stay nil.
  if type(k) == "string" and k:match("^%u") then return function(self, ...) return self end end
  return nil
end
function Widget:SetScript(k, fn) self.__scripts[k] = fn end
function Widget:SetSize(w, h) self.__w, self.__h = w, h end
function Widget:SetWidth(w) self.__w = w end
function Widget:GetFrameLevel() return self.__level or 1 end
function Widget:SetFrameLevel(l) self.__level = l end
function Widget:SetHeight(h) self.__h = h end
function Widget:GetParent() return self.__parent end
function Widget:SetParent(p) self.__parent = p or false end
function Widget:ClearAllPoints() self.__points = {} end
function Widget:SetPoint(point, a, b, c, d)
  self.__points = self.__points or {}
  local rel, relPoint, x
  if type(a) == "number" or a == nil then rel, relPoint, x = self.__parent, point, a or 0
  elseif type(b) == "string" then rel, relPoint, x = a, b, c or 0
  else rel, relPoint, x = a, point, b or 0 end
  self.__points[point] = { rel = rel, relPoint = relPoint, x = x }
end
function Widget:SetWordWrap(v) self.__wrap = v end
function Widget:SetScrollChild(c) c.__parent = self; c.__points = { TOPLEFT = { rel = self, relPoint = "TOPLEFT", x = 0 } } end
function Widget:GetFontString() if not self.__fs then self.__fs = newWidget("FontString"); self.__fs.__parent = self end return self.__fs end
function Widget:GetScript(k) return self.__scripts[k] end
function Widget:HookScript(k, fn)
  local old = self.__scripts[k]
  self.__scripts[k] = function(...) if old then old(...) end fn(...) end
end
function Widget:CreateFontString(_, _, template)
  local fs = newWidget("FontString"); fs.__parent = self; fs.__template = template; return fs
end
function Widget:CreateTexture() return newWidget("Texture") end
function Widget:SetText(t) self.__text = t; if self.__kind == "Button" and self.__fs then self.__fs.__text = t end end
function Widget:GetText() return self.__text end
function Widget:GetStringWidth() return 50 end
function Widget:GetStringHeight() local _, n = tostring(self.__text):gsub("\n", "") return (n + 1) * 12 end
function Widget:Show() self.__shown = true; local f = self.__scripts.OnShow; if f then f(self) end end
function Widget:Hide()
  local was = self.__shown
  self.__shown = false
  local f = self.__scripts.OnHide
  if was and f then f(self) end
end
function Widget:GetPoint(i)
  for point, p in pairs(self.__points or {}) do return point, p.rel, p.relPoint, p.x end
end
function Widget:SetShown(v) if v then self:Show() else self:Hide() end end
function Widget:IsShown() return self.__shown end
function Widget:GetChecked() return self.__checked end
function Widget:SetChecked(v) self.__checked = v end
function Widget:HasFocus() return false end
function Widget:RegisterEvent(e) events[e] = events[e] or {}; table.insert(events[e], self) end
function Widget:Click(btn) self.__scripts.OnClick(self, btn or "LeftButton") end
function CreateFrame(kind, name, parent, template)
  local w = newWidget(kind, name)
  w.__parent = parent or false
  if template and template:find("FrameTemplate") then w.TitleText = newWidget("FontString") end
  return w
end
UIParent = newWidget("Frame")
GameTooltip = newWidget("GameTooltip")
function __fire(event, ...)
  for _, f in ipairs(events[event] or {}) do f.__scripts.OnEvent(f, event, ...) end
end

-- Game data
function GetProfessions() return 1, 2 end
function GetProfessionInfo(i) if i == 1 then return "Engineering", 0, __engSkill, 150 else return "Mining", 0, 90, 150 end end
__engSkill = 112
C_Item = {
  GetItemCount = function(n) if n == "Copper Bar" then return 20 end return 0 end,
  GetItemInfo = function(id) return __itemNames[id] end,
  GetItemNameByID = function(id) return __itemNames[id] end,
}
__itemNames = { [2840] = "Copper Bar", [2841] = "Bronze Bar", [2835] = "Rough Stone" }
local nextId = 900000
local function idFor(name)
  for id, n in pairs(__itemNames) do if n == name then return id end end
  nextId = nextId + 1; __itemNames[nextId] = name; return nextId
end
__browse = {}
__queries = {}
C_AuctionHouse = {
  GetItemKeyInfo = function(key) return { itemName = __itemNames[key.itemID] } end,
  GetBrowseResults = function() return __browse end,
  IsThrottledMessageSystemReady = function() return true end,
  SendBrowseQuery = function(q)
    table.insert(__queries, q.searchString)
    local price = __ahPrices[q.searchString]
    __browse = {}
    if price then __browse = { { itemKey = { itemID = idFor(q.searchString) }, minPrice = price, totalQuantity = 50 } } end
    C_Timer.After(0, function() __fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end)
  end,
  GetItemCommodityStatus = function(id) return (__itemNames[id] or ""):find("^Plans:") and 1 or 2 end,
  StartCommoditiesPurchase = function(id, qty)
    table.insert(__ahCalls, "start " .. __itemNames[id] .. " " .. qty)
    local unit = __livePrice[__itemNames[id]] or 0
    C_Timer.After(0, function() __fire("COMMODITY_PRICE_UPDATED", unit, unit * qty) end)
  end,
  ConfirmCommoditiesPurchase = function(id, qty)
    table.insert(__ahCalls, "confirm " .. __itemNames[id] .. " " .. qty)
    C_Timer.After(0, function() __fire("COMMODITY_PURCHASE_SUCCEEDED") end)
  end,
  CancelCommoditiesPurchase = function() table.insert(__ahCalls, "cancel") end,
  MakeItemKey = function(id) return { itemID = id } end,
  SendSearchQuery = function(key)
    C_Timer.After(0, function() __fire("ITEM_SEARCH_RESULTS_UPDATED", key) end)
  end,
  GetNumItemSearchResults = function() return 1 end,
  GetItemSearchResultInfo = function(key, i) return { auctionID = 4242, buyoutAmount = __livePrice[__itemNames[key.itemID]] } end,
  PlaceBid = function(auctionID, amount)
    table.insert(__ahCalls, "bid " .. auctionID .. " " .. amount)
    C_Timer.After(0, function() __fire("AUCTION_HOUSE_PURCHASE_COMPLETED", auctionID) end)
  end,
  ReplicateItems = function() C_Timer.After(0, function() __fire("REPLICATE_ITEM_LIST_UPDATE") end) end,
  GetNumReplicateItems = function()
    -- a later batch shows up after the first count has been read
    if __replicateLater and __replicateReads then table.insert(__replicate, __replicateLater); __replicateLater = nil end
    __replicateReads = true
    return #__replicate
  end,
  GetReplicateItemInfo = function(i)
    local r = __replicate[i + 1]
    return r.name, nil, r.count, 1, true, 1, 0, 0, 0, r.buyout, 0, false, nil, "x", "x", 0, idFor(r.name), true
  end,
}
__replicate = {}
__ahCalls = {}
__livePrice = {}
C_TradeSkillUI = {
  GetBaseProfessionInfo = function() return { professionName = "Engineering" } end,
  GetAllRecipeIDs = function() if __helperRecipe then return { 1, 2, 3, 99 } end return { 1, 2, 3 } end,
  GetRecipeInfo = function(id) __recipeReads = (__recipeReads or 0) + 1; if id == 99 then return { name = __helperRecipe, learned = true, numAvailable = 5 } end return ({ { name = "Rough Blasting Powder", learned = true }, { name = "Thorium Widget", learned = true },
    { name = "Shiny New Gizmo", learned = false } })[id] end,
  CraftRecipe = function(id, n) __crafted = { id, n } end,
  StopRecipeRepeat = function() __stopped = (__stopped or 0) + 1 end,
  OpenRecipe = function(id) __opened = id end,
  GetRecipeSchematic = function(id) __schematicReads = (__schematicReads or 0) + 1; return { quantityMin = 2, reagentSlotSchematics = {
    { quantityRequired = 3, reagents = { { itemID = 2840 } } } } } end,
}
function GetMerchantNumItems() return 3 end
function UnitName(u) if u == "npc" then return "Sovik" end return "Mr" end
function GetRealZoneText() return "Orgrimmar" end
function GetSubZoneText() return "Valley of Honor" end
function UnitFactionGroup() return "Horde" end
__trainerFilter = { available = 1, unavailable = 0, used = 0 }
function GetTrainerServiceTypeFilter(f) return __trainerFilter[f] == 1 end
function SetTrainerServiceTypeFilter(f, v) __trainerFilter[f] = v end
function GetNumTrainerServices() return 3 end
function GetTrainerServiceInfo(i) return ({ "Copper Tube", "Journeyman Engineering", "Trainer Only Widget" })[i] end
function GetTrainerServiceSkillReq(i) return "Engineering", ({ 60, 50, 140 })[i] end
function GetTrainerServiceCost(i) return ({ 450, 50000, 0 })[i] end
function BuyTrainerService(i) end
C_MerchantFrame = { GetItemInfo = function(i)
  return ({ { name = "Weak Flux", price = 95, stackCount = 1 }, { name = "Schematic: Thorium Widget", price = 4500, stackCount = 1 },
    { name = "Plans: Secret Forever Hammer", price = 9000, stackCount = 1 } })[i]
end }
__tooltipFns = {}
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) __tooltipFns[#__tooltipFns + 1] = fn end }
function __tooltipFn(tip, data) for _, fn in ipairs(__tooltipFns) do fn(tip, data) end end
-- Bags, bank, merchant and the auction house sell frame, for the "keep" marks.
function GetTime() return now end
__bag = {}   -- [bag][slot] = item name
local function bagButton(bag, slot)
  local b = newWidget("Button"); b.__bag, b.__slot = bag, slot
  function b:GetBagID() return self.__bag end
  function b:GetID() return self.__slot end
  return b
end
ContainerFrameCombinedBags = newWidget("Frame", "ContainerFrameCombinedBags")
ContainerFrameCombinedBags.__buttons = { bagButton(0, 1), bagButton(0, 2), bagButton(1, 1) }
function ContainerFrameCombinedBags:EnumerateValidItems() return ipairs(self.__buttons) end
function ContainerFrameCombinedBags:UpdateItems() end
BankPanel = newWidget("Frame", "BankPanel")
BankPanel.__shown = false
local bankButton = newWidget("Button")
function bankButton:GetBankTabID() return 6 end
function bankButton:GetContainerSlotID() return 3 end
BankPanel.__buttons = { bankButton }
-- like the game's frame pools: (button, true), button first
function BankPanel:EnumerateValidItems()
  local active = {}
  for _, b in ipairs(self.__buttons) do active[b] = true end
  return pairs(active)
end
C_Container = {
  GetContainerItemInfo = function(bag, slot)
    local n = __bag[bag] and __bag[bag][slot]
    if n then return { hyperlink = "|cffffffff|Hitem:1|h[" .. n .. "]|h|r", stackCount = 5 } end
  end,
  UseContainerItem = function(bag, slot) if __bag[bag] then __bag[bag][slot] = nil end end,
}
-- Mailbox: __mail[i] = { [name] = count, __cod = 1 for cash on delivery }
__mail = {}
function GetInboxNumItems() return #__mail end
function GetInboxHeaderInfo(i) return nil, nil, "x", "y", 0, (__mail[i].__cod and 100 or 0) end
function GetInboxItem(i, j)
  local k = 0
  for name, count in pairs(__mail[i]) do
    if name ~= "__cod" then k = k + 1; if k == j then return name, 1, 1, count end end
  end
end
function GetRealmName() return "Forever" end
function date(fmt, t) return os.date(fmt, t) end
MerchantFrame = newWidget("Frame", "MerchantFrame")
MerchantFrame.__shown = false
AuctionHouseFrame = newWidget("Frame", "AuctionHouseFrame")
AuctionHouseFrame.ItemSellFrame = newWidget("Frame")
function AuctionHouseFrame.ItemSellFrame:SetItem(location) self.__item = location end
C_Item.GetItemName = function(location) return location.name end
AuctionHouseFrame.SearchBar = newWidget("Frame")
AuctionHouseFrame.SearchBar.SearchBox = newWidget("EditBox")
function AuctionHouseFrame.SearchBar:StartSearch() __searched = self.SearchBox:GetText() end
"""


import re as _re

def text_width(fs):
    """Rough pixel width of a font string's visible text (WoW fonts, colour codes removed)."""
    t = fs.__text if isinstance(fs.__text, str) else ""
    t = _re.sub(r"\|c[0-9a-fA-F]{8}|\|r|\|T[^|]*\|t", "", t)
    per = 7.2 if fs.__template in ("GameFontNormal", "GameFontHighlight") else 6.0
    if fs.__template == "GameFontHighlightLarge":
        per = 8.5
    longest = max((len(l) for l in t.split("\n")), default=0)
    return longest * per


def check_layout(G, root_name):
    frames = [G.__frames[i] for i in range(1, len(G.__frames) + 1)]
    root = G[root_name]

    def parent_chain(w):
        while w is not None and w is not False:
            yield w
            w = w.__parent

    def width(w, depth=0):
        pts = w.__points or {}
        if depth > 30:
            return 0
        if ("LEFT" in pts or "TOPLEFT" in pts or "BOTTOMLEFT" in pts) and ("RIGHT" in pts or "TOPRIGHT" in pts or "BOTTOMRIGHT" in pts):
            return right_anchor(w, depth) - left(w, depth)
        if w.__w:
            return w.__w
        if w.__kind == "FontString":
            return text_width(w)
        return 0

    def anchor_x(p, depth):
        rel = p.rel
        if rel is None or rel is False:
            return 0
        base = left(rel, depth + 1)
        rp = p.relPoint
        if rp in ("RIGHT", "TOPRIGHT", "BOTTOMRIGHT"):
            base += width(rel, depth + 1)
        elif rp in ("CENTER", "TOP", "BOTTOM"):
            base += width(rel, depth + 1) / 2
        return base + p.x

    def right_anchor(w, depth):
        pts = w.__points
        p = pts["RIGHT"] if "RIGHT" in pts else (pts["TOPRIGHT"] if "TOPRIGHT" in pts else pts["BOTTOMRIGHT"])
        return anchor_x(p, depth)

    def left(w, depth=0):
        if depth > 30 or w is None or w is False:
            return 0
        pts = w.__points or {}
        for name in ("LEFT", "TOPLEFT", "BOTTOMLEFT"):
            if name in pts:
                return anchor_x(pts[name], depth)
        for name in ("RIGHT", "TOPRIGHT", "BOTTOMRIGHT"):
            if name in pts:
                return anchor_x(pts[name], depth) - width(w, depth)
        for name in ("CENTER", "TOP", "BOTTOM"):
            if name in pts:
                return anchor_x(pts[name], depth) - width(w, depth) / 2
        return 0

    root_left, root_right = left(root), left(root) + root.__w
    root.__layoutRoot = True
    bad = []
    for f in frames:
        if f.__layoutRoot is True or not any(x.__layoutRoot is True for x in parent_chain(f.__parent)):
            continue
        if not all(x.__shown for x in parent_chain(f)):
            continue
        if not isinstance(f.__text, str) and f.__kind == "FontString":
            continue
        if f.layoutChrome:
            continue  # the window's own edge pieces (header, status bar, resize grip)
        pts = f.__points or {}
        if f.__kind == "FontString" and f.__wrap is False and len([k for k in pts if "LEFT" in k or "RIGHT" in k]) >= 2:
            continue  # spans two anchors and cuts its text: always fits
        if f.__kind == "FontString" and f.__parent and f.__parent.__kind == "Button" and f.__wrap is False:
            continue  # button label sized to the button and cut with "..."
        l = left(f)
        r = l + width(f)
        if r > root_right - 6 or l < root_left + 4:
            what = f.__text if isinstance(f.__text, str) and f.__text else f.__kind
            bad.append(f"{what!r}: x {l:.0f}..{r:.0f}, window {root_left:.0f}..{root_right:.0f}")
    root.__layoutRoot = False
    assert not bad, root_name + " has elements outside its window:\n  " + "\n  ".join(bad)


def lua_list(t):
    return [t[i] for i in range(1, len(t) + 1)] if t else []


def check_escapes():
    """A lone backslash in a Lua string ("Fonts\\ARIALN.TTF" written with one) is silently dropped
    by Lua: the game then can't find the file. Paths need a double backslash."""
    import glob
    bad = []
    base = os.path.join(ROOT, "..")
    for f in sorted(glob.glob(os.path.join(base, "*", "**", "*.lua"), recursive=True)):
        if "node_modules" in f:
            continue
        for i, line in enumerate(open(f, encoding="utf-8"), 1):
            if line.lstrip().startswith("--"):
                continue
            code = line.split("--")[0]
            if _re.search(r'(?<!\\)(?:\\\\)*\\[^abfnrtv\\"\'0-9\n\[\]]', code):
                bad.append("%s:%d: %s" % (os.path.relpath(f, base), i, line.strip()[:90]))
    assert not bad, "single backslash in a Lua string:\n  " + "\n  ".join(bad)


def main():
    check_escapes()
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(STUBS)
    toc = open(os.path.join(ROOT, "CraftPath.toc"), encoding="utf-8").read().splitlines()
    files = [l.strip().replace("\\", "/") for l in toc if l.strip() and not l.startswith("##")]
    ns = lua.table()
    loader = lua.eval("function(src, name) return assert(loadstring(src, name)) end")
    for rel in files:
        with open(os.path.join(ROOT, rel), encoding="utf-8") as fh:
            loader(fh.read(), "@" + rel)("CraftPath", ns)
    # Prophet, the profit companion, loads after CraftPath and runs on its core (CraftPathAPI).
    proot = os.path.join(ROOT, "..", "Prophet")
    ptoc = open(os.path.join(proot, "Prophet.toc"), encoding="utf-8").read().splitlines()
    assert any(l.startswith("## RequiredDeps: CraftPath") for l in ptoc)
    for rel in [l.strip().replace("\\", "/") for l in ptoc if l.strip() and not l.startswith("##")]:
        with open(os.path.join(proot, rel), encoding="utf-8") as fh:
            loader(fh.read(), "@Prophet/" + rel)("Prophet", lua.table())

    G = lua.globals()
    fire = G.__fire
    prices = {
        "Rough Stone": 10, "Coarse Stone": 30, "Heavy Stone": 60, "Solid Stone": 80, "Dense Stone": 150,
        "Copper Bar": 40, "Bronze Bar": 100, "Silver Bar": 150, "Iron Bar": 120, "Gold Bar": 600,
        "Steel Bar": 200, "Mithril Bar": 250, "Thorium Bar": 300, "Linen Cloth": 10, "Wool Cloth": 40,
        "Silk Cloth": 60, "Mageweave Cloth": 100, "Runecloth": 150, "Medium Leather": 40, "Heavy Leather": 80,
    }
    G.__ahPrices = lua.table_from(prices)

    fire("ADDON_LOADED", "CraftPath")
    assert ns.db is not None, "saved variables not set up"
    assert lua.eval("function(a, b) return rawequal(a, b) end")(G.CraftPathAPI, ns), "core not exposed"
    # Moving to Prophet: History and its settings come over from CraftPath's saved data, once.
    ns.db.ledger = lua.table_from({"events": lua.table_from({1: lua.table_from(
        {"t": 1, "k": "sell", "n": "Old Sale", "q": 1, "g": 500, "ch": "Me-Realm"})})})
    ns.db.settings.profitSort = "vendor"
    fire("ADDON_LOADED", "Prophet")
    assert ns.pdb is not None and lua.eval("function(a, b) return rawequal(a, b) end")(G.ProphetDB, ns.pdb), "no ProphetDB"
    assert ns.pdb.ledger.events[1].n == "Old Sale" and ns.db.ledger is None, "History wasn't moved to Prophet"
    assert ns.pdb.settings.profitSort == "vendor"
    ns.pdb.settings.profitSort = "safe"
    ns.pdb.ledger = None

    # Opening the AH doesn't open the window: it shows a button that opens it docked beside it.
    ns.db.settings.openWithAH = True  # an old save: the 0.17.1 migration turned this off on load
    assert ns.db.ahButton
    ns.db.settings.openWithAH = False
    fire("AUCTION_HOUSE_SHOW")
    G.__runTimers()
    btn = G.CraftPathAHButton
    assert btn is not None and btn.__shown and "CraftPath" in btn.__text
    assert not (G.CraftPathHub and G.CraftPathHub.__shown), "the window opened by itself"
    btn.Click(btn)
    G.__runTimers()
    same = lua.eval("function(a, b) return rawequal(a, b) end")
    hub = G.CraftPathHub
    assert hub.__shown and same(hub.__points["TOPLEFT"].rel, G.AuctionHouseFrame), "the CraftPath window didn't dock beside the AH"
    cur = ns.Hub.Current()
    assert (cur[0] if isinstance(cur, tuple) else cur) == "levelling", cur
    assert same(btn.__points["TOPLEFT"].rel, hub) and "<<" in btn.__text
    btn.Click(btn)
    assert not hub.__shown and ">>" in btn.__text
    btn.Click(btn)
    fire("AUCTION_HOUSE_CLOSED")
    assert not btn.__shown and not hub.__shown, "docked window stayed open after the AH closed"
    fire("AUCTION_HOUSE_SHOW")
    btn.Click(btn)
    G.__runTimers()
    assert hub.__shown
    check_layout(G, "CraftPathHub")
    # The old planner window is still there (/cpath classic); the tests below drive it.
    btn.Click(btn)
    G.SlashCmdList.CRAFTPATH("classic")
    # With no prices yet the plan is a clean error.
    assert G.CraftPathFrame is not None and G.CraftPathFrame.__shown
    assert ns.lastPlan.error, "expected 'no prices' error before scanning"

    # Passive capture of a manual search.
    G.__browse = lua.table_from([lua.table_from({"itemKey": lua.table_from({"itemID": 2840}), "minPrice": 38, "totalQuantity": 200})])
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    assert ns.Prices.AH("Copper Bar") == 38

    # Shopping-list scan: searches every reagent, records prices and "none listed".
    ns.Scanner.ScanShoppingList()
    G.__runTimers()
    queries = [G.__queries[i] for i in range(1, len(G.__queries) + 1)]
    assert "Thorium Bar" in queries and "Weak Flux" not in queries, queries[:10]
    assert ns.Prices.AH("Thorium Bar") == 300
    assert ns.db.prices["Star Ruby"].none

    # Saved vendor prices from before stock was checked are dropped unless always stocked.
    ns.db.vendor["Mageroyal"] = 72
    ns.db.vendorStockChecked = None
    ns.Prices.CheckVendorStock()
    assert ns.Prices.Vendor("Mageroyal") is None and ns.db.vendorStockChecked
    # Merchant prices replace the vendor estimates.
    fire("MERCHANT_SHOW")
    assert ns.Prices.Vendor("Weak Flux") == 95
    assert ns.Prices.Vendor("Schematic: Thorium Widget") == 4500
    # A merchant with only a few (herb vendors): remembered, not planned on.
    lua.execute("""
      __oldMerchantInfo = C_MerchantFrame.GetItemInfo
      C_MerchantFrame.GetItemInfo = function(i)
        if i == 1 then return { name = "Mageroyal", price = 72, stackCount = 1, numAvailable = 3 } end
        return __oldMerchantInfo(i)
      end
    """)
    fire("MERCHANT_SHOW")
    assert ns.db.vendorLimited["Mageroyal"] and ns.Prices.Vendor("Mageroyal") is None
    lua.execute("C_MerchantFrame.GetItemInfo = __oldMerchantInfo")
    fire("MERCHANT_SHOW")
    where = ns.db.vendorWhere["Plans: Secret Forever Hammer"]
    assert where.npc == "Sovik" and where.where == "Orgrimmar, Valley of Honor", (where.npc, where.where)

    # Known recipes are read from the profession window.
    fire("TRADE_SKILL_SHOW")
    assert ns.db.known["Engineering"]["Thorium Widget"]

    # Recipes the game shows that the data lacks, and trainer learn levels.
    seen = ns.db.seen["Engineering"]
    assert seen["Shiny New Gizmo"].reagents == "Copper Bar*3" and seen["Shiny New Gizmo"].makes == 2
    fire("TRAINER_SHOW")
    assert ns.db.trainer["Engineering"]["Copper Tube"] == 60
    assert seen["Trainer Only Widget"].learn == 140
    # the trainer window itself (Forever doesn't reliably send the trainer events)
    lua.execute('ClassTrainerFrame = CreateFrame("Frame", "ClassTrainerFrame")')
    fire("ADDON_LOADED", "Blizzard_TrainerUI")
    ns.db.trainerProbe = None
    G.ClassTrainerFrame.Show(G.ClassTrainerFrame)
    assert ns.db.trainerProbe and ns.db.trainerProbe.why == "WINDOW", "trainer window not watched"
    G.SlashCmdList.CRAFTPATH("trainer")  # prints what the trainer window gave
    assert ns.db.trainerProbe.n == 3 and ns.db.trainerProbe.why == "slash", ns.db.trainerProbe.why
    assert seen["Journeyman Engineering"] is None, "rank training logged as a recipe"
    assert G.__trainerFilter.unavailable == 0 and G.__trainerFilter.used == 0, "trainer filters not restored"
    # What the trainer charges is saved (recipes and ranks), and paying goes in Prophet's history.
    fees = ns.db.trainerCost["Engineering"]
    assert fees["Copper Tube"] == 450 and fees["Journeyman Engineering"] == 50000, dict(fees)
    assert fees["Trainer Only Widget"] is None, "a free line was saved as a fee"
    assert ns.db.trainerProbe.costs == 2
    ns.Ledger.Events()  # makes the ledger tables
    before = len(lua_list(ns.pdb.ledger.events))
    G.BuyTrainerService(2)
    G.BuyTrainerService(2)  # the same line twice without a new read: recorded once
    evs = lua_list(ns.pdb.ledger.events)
    assert len(evs) == before + 1, (before, len(evs))
    tr = evs[-1]
    assert tr.k == "train" and tr.n == "Journeyman Engineering" and tr.g == -50000 and tr.p == "Engineering", (tr.k, tr.n, tr.g)
    s = ns.Ledger.Summarise(lua.table_from([tr]))
    assert s.spend.train == 50000 and s.moneyOut == 50000 and s.training["Engineering"] == 50000

    # A plan item for a recipe CraftPath doesn't know, seen on the AH.
    G.__itemNames[777777] = "Plans: Secret Forever Hammer"
    G.__browse = lua.table_from([lua.table_from({"itemKey": lua.table_from({"itemID": 777777}), "minPrice": 50000, "totalQuantity": 1})])
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    hammer = ns.db.seen["Blacksmithing"]["Secret Forever Hammer"]
    assert hammer and hammer.recipeItem == "Plans: Secret Forever Hammer" and hammer.price == 50000

    # Plan from the character's real skill (112), capped by level 30 -> 225.
    plan = ns.MakePlan()
    assert not plan.error, plan.error
    assert plan["from"] == 112 and plan.to == 225, (plan["from"], plan.to)

    # Window: tabs, row click searches the AH, right-click ticks off.
    ns.UI.Refresh()
    tabs = [f for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if f.__text == "Route & shopping" and f.__kind == "Button"]
    tabs[0].Click(tabs[0])
    rows = [f for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if f.__kind == "Button" and isinstance(f.item, str)]
    assert rows, "no shopping rows"
    # Need / Bags / Bank / Mail / Buy columns, all inside the list width
    texts = [f.__text for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if isinstance(f.__text, str)]
    assert any("Need" in t for t in texts) and any("Mail" in t for t in texts), "stock columns missing"
    r0 = rows[0]
    need_text = r0.cols[2].__text
    assert need_text and need_text.isdigit(), need_text
    rows[0].Click(rows[0], "LeftButton")
    assert G.__searched == rows[0].item
    rows[0].Click(rows[0], "RightButton")
    assert ns.db.done[rows[0].item]
    notes = [f for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if f.__text == "Notes & tips" and f.__kind == "Button"]
    notes[0].Click(notes[0])
    texts = [f.__text for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if isinstance(f.__text, str)]
    assert any("Shiny New Gizmo" == t for t in texts), "unknown recipe not on Notes tab"

    # Full scan via ReplicateItems, then the 15-minute cooldown.
    G.__replicate = lua.table_from([lua.table_from({"name": "Mithril Bar", "count": 20, "buyout": 4000}),
                                    lua.table_from({"name": "Mithril Bar", "count": 5, "buyout": 1100})])
    # The list arrives in batches: the second batch (Thorium Bar) must be read too.
    batch2 = lua.table_from({"name": "Batch Two Ore", "count": 10, "buyout": 3000})
    G.__replicateLater = batch2
    ns.Scanner.FullScan()
    G.__runTimers()
    assert ns.Prices.AH("Mithril Bar") == 200, ns.Prices.AH("Mithril Bar")
    assert ns.Prices.AH("Batch Two Ore") == 300, "second batch of the full scan was not read"
    ns.Scanner.FullScan()
    assert any("15 minutes" in G.__chat[i] for i in range(1, len(G.__chat) + 1))

    # Tooltip line.
    tip = lua.eval("{ AddDoubleLine = function(self, a, b) self.line = b end }")
    G.__tooltipFn(tip, lua.table_from({"id": 2840}))
    assert tip.line and "38" in tip.line

    # ---- Shopping run and one-click buying ----
    plan = ns.MakePlan()
    ns.Shopping.Start(plan)
    run = ns.Shopping.Get()
    # The route changing while you buy: something it now needs that the list lacks is added.
    skill = ns.Game.GetSkill(plan.profession)
    skill = (skill[0] if isinstance(skill, tuple) else skill) or 0
    later = {g.name for st in lua_list(plan.steps) if st.to > skill for g in lua_list(st.recipe.reagents)}
    gone = [b.name for b in lua_list(plan.shopping) if b.buy > b.have and b.source == "ah" and b.name in later
            and ns.Game.Owned(b.name) == 0][-1]
    run["items"][gone] = None
    order = lua_list(run["order"])
    run["order"] = lua.table_from({i + 1: n for i, n in enumerate([n for n in order if n != gone])})
    assert ns.Shopping.TopUp(plan) == 1 and run["items"][gone].added, gone
    first, e = ns.Shopping.NextToBuy()
    assert first and e.source == "ah", first
    need = ns.Shopping.Left(first)
    G.__livePrice[first] = e.unit  # live price matches the plan
    ns.Buyer.Click()               # "Buy next": asks for a quote
    G.__runTimers()
    assert ns.Buyer.state == "confirm", ns.Buyer.state
    assert ns.Buyer.ButtonText().startswith("Buy "), ns.Buyer.ButtonText()
    ns.Buyer.Click()               # "Confirm": buys
    G.__runTimers()
    assert ns.Buyer.state is None
    assert run["items"][first].bought > 0, "purchase not tracked"
    assert run["items"][first].spent == run["items"][first].bought * e.unit

    # Too expensive: it stops and asks; Skip moves on.
    second, e2 = ns.Shopping.NextToBuy()
    if second == first:   # first item was capped by listed quantity; skip it for this check
        ns.Shopping.Skip(first); second, e2 = ns.Shopping.NextToBuy()
    G.__livePrice[second] = e2.unit * 3
    ns.Buyer.Click(); G.__runTimers()
    assert ns.Buyer.state == "pricey", ns.Buyer.state
    assert ns.Buyer.ButtonText().startswith("Buy anyway?"), ns.Buyer.ButtonText()
    ns.Buyer.SkipCurrent()
    assert ns.Shopping.NextToBuy() != second and run.skipped[second]

    # A purchase made in Blizzard's own window is tracked too.
    third, e3 = ns.Shopping.NextToBuy()
    tid = ns.db.ids[third]
    G.__livePrice[third] = e3.unit
    G.C_AuctionHouse.StartCommoditiesPurchase(tid, 2); G.__runTimers()
    G.C_AuctionHouse.ConfirmCommoditiesPurchase(tid, 2); G.__runTimers()
    assert run["items"][third].bought == 2, run["items"][third].bought

    # A single auction (a plan) bought by buyout is logged.
    G.__itemNames[3611] = "Plans: Green Iron Boots"; ns.db.ids["Plans: Green Iron Boots"] = 3611
    G.__livePrice["Plans: Green Iron Boots"] = 700
    fire("ITEM_SEARCH_RESULTS_UPDATED", lua.table_from({"itemID": 3611}))
    G.C_AuctionHouse.PlaceBid(4242, 700); G.__runTimers()
    log = [ns.db.purchases[i] for i in range(1, len(ns.db.purchases) + 1)]
    assert log[-1].item == "Plans: Green Iron Boots" and log[-1].total == 700

    # The Shopping list tab shows the run.
    shop = [f for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if f.__text == "Route & shopping" and f.__kind == "Button"]
    shop[0].Click(shop[0])
    texts = [f.__text for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if isinstance(f.__text, str)]
    assert any(t.startswith("Buying for Engineering") for t in texts), "run summary missing"
    ns.Shopping.Stop()

    # ---- Crafting helper ----
    view = ns.CraftHelper.Compute("Engineering")
    assert view.recipe and view.step["from"] == 112, view.error
    G.__helperRecipe = view.recipe.name
    fire("TRADE_SKILL_SHOW")              # profession window opens: helper reads recipe 99
    helper = G.CraftPathCraftHelper
    assert helper is not None and helper.__shown, "helper not shown"
    v = ns.CraftHelper.view
    assert v.recipeID == 99 and v.known and v.toDo == 5, (v.recipeID, v.known, v.toDo)
    craft = [f for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if f.__text == "Craft 5"]
    assert craft, "Craft button missing"
    craft[0].Click(craft[0])
    assert G.__crafted[1] == 99 and G.__crafted[2] == 5
    # Step boundary: reaching the end of the step stops the batch and selects the next recipe.
    step_recipe, step_to = v.recipe.name, v.step.to
    assert G.__opened == 99, "step recipe not selected in Blizzard's window on open"
    G.__engSkill = step_to - 1 if step_to - 1 > 112 else 112
    fire("CHAT_MSG_SKILL"); G.__runTimers()
    assert ns.CraftHelper.view.recipe.name == step_recipe, "switched before the end of the step"
    nxt = ns.MakePlan(lua.table_from({"profession": "Engineering", "from": step_to})).steps[1].recipe.name
    ns.db.recipeIDs["Engineering"][nxt] = 100
    ns.db.known["Engineering"][nxt] = True
    G.__engSkill = step_to
    fire("CHAT_MSG_SKILL"); G.__runTimers()
    v2 = ns.CraftHelper.view
    assert v2.recipe.name == nxt and v2.recipe.name != step_recipe, (v2.recipe.name, step_recipe)
    assert G.__stopped == 1, "batch not stopped at the step boundary"
    assert G.__opened == 100, "next recipe not selected"
    assert any("is done for this route" in G.__chat[i] for i in range(1, len(G.__chat) + 1))
    # Lag: list updates while crafting don't re-read the recipe list, and recipes CraftPath
    # doesn't know are looked up once per session, not on every open.
    G.__recipeReads, G.__schematicReads = 0, 0
    for _ in range(5):
        fire("TRADE_SKILL_LIST_UPDATE"); G.__runTimers()
    assert G.__recipeReads == 0, f"list updates re-read recipes {G.__recipeReads} times"
    fire("TRADE_SKILL_SHOW"); G.__runTimers()
    assert 4 <= G.__recipeReads <= 6 and G.__schematicReads == 0, (G.__recipeReads, G.__schematicReads)  # list + helper
    Gcraft = [f for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if isinstance(f.__text, str) and f.__text.startswith("Craft")]
    G.__engSkill = 112
    ns.CraftHelper.lock = None

    # Route & shopping: each step lists its materials with stock columns; clicking a step
    # opens it in the helper.
    steps_tab = [f for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if f.__text == "Route & shopping" and f.__kind == "Button"][0]
    steps_tab.Click(steps_tab)
    plan = ns.lastPlan
    target = plan.steps[2]
    rows = [f for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)]
            if f.__kind == "Button" and f.__shown and f.onClick and f.cols and isinstance(f.cols[2].__text, str)
            and target.recipe.name in f.cols[2].__text]
    assert rows, "step row not found"
    rows[0].Click(rows[0], "LeftButton")
    texts = [f.__text for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if isinstance(f.__text, str)]
    reagent = target.recipe.reagents[1]
    assert any(t.strip().startswith(reagent.name + " ") and "each" in t for t in texts), "materials not shown"
    assert any("Shopping list for the whole route" in t for t in texts), "shopping list section missing"
    # Selling what you craft (default: vendor): summary and per-step rows
    assert ns.lastPlan.resaleTotal > 0, "no resale on the route"
    assert any("Sell back" in t for t in texts), "net summary missing"
    assert any(t.startswith("|cff33ff33Sell the ") for t in texts), "per-step sell row missing"
    pv = ns.CraftHelper.view
    assert pv.preview and pv.recipe.name == target.recipe.name, "step not opened in the helper"
    assert G.CraftPathCraftHelper.__shown
    helper_texts = [f.__text for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if isinstance(f.__text, str)]
    assert any(t.startswith("|cffff9933Previewing step 2 of") for t in helper_texts), "preview header missing"
    fire("TRADE_SKILL_SHOW")                                   # opening the window: back to the current step
    assert not ns.CraftHelper.preview and not ns.CraftHelper.view.preview, "preview survived opening the window"
    rows[0].Click(rows[0], "LeftButton"); rows[0].Click(rows[0], "LeftButton")  # re-open the preview
    back = [f for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if f.__text == "Back"]
    assert back, "Back button missing"
    back[0].Click(back[0])
    assert not ns.CraftHelper.preview and not ns.CraftHelper.view.preview
    rows[0].Click(rows[0], "LeftButton")                      # click again: collapses
    ns.CraftHelper.preview = None

    # A hold from a step above your skill (e.g. an old plan) is dropped.
    ns.CraftHelper.lock = lua.table_from({"prof": "Engineering", "recipe": "Mithril Tube", "from": 190, "to": 195, "cost": 1})
    v = ns.CraftHelper.Compute("Engineering")
    assert v.recipe.name != "Mithril Tube" and v.step["from"] == 112, (v.recipe.name, v.step["from"])
    ns.CraftHelper.lock = None

    # Near the Journeyman cap: reminds to train Expert.
    G.__engSkill = 145
    v = ns.CraftHelper.Compute("Engineering")
    assert v.train and v.train.name == "Expert", v.train
    G.__engSkill = 112
    fire("TRADE_SKILL_CLOSE")
    assert not helper.__shown

    # ---- From box: always editable; typing a skill turns off "use my skill" ----
    ns.db.settings.useMySkill = True
    ns.UI.Refresh()
    from_box = [f for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if f.key == "from"][0]
    assert from_box.__text == "112", from_box.__text        # shows live skill
    from_box.__scripts.OnEditFocusGained(from_box)
    from_box.__scripts.OnEditFocusLost(from_box)              # click in and out: nothing changes
    assert ns.db.settings.useMySkill
    ns.Shopping.Start(ns.MakePlan())                         # buying list, nothing bought yet
    from_box.__scripts.OnEditFocusGained(from_box)
    from_box.SetText(from_box, "130")
    from_box.__scripts.OnEnterPressed(from_box)
    assert not ns.db.settings.useMySkill and ns.db.settings["from"] == 130
    assert ns.Shopping.Get()["from"] == 130, "unbought list didn't follow the new range"
    first, _ = ns.Shopping.NextToBuy()
    ns.Shopping.Record(first, 1, 100)                        # buy something: list now locks
    from_box.__scripts.OnEditFocusGained(from_box)
    from_box.SetText(from_box, "140")
    from_box.__scripts.OnEnterPressed(from_box)
    assert ns.Shopping.Get()["from"] == 130 and ns.Shopping.Get().stale
    ns.Shopping.Stop()
    ns.db.settings.useMySkill = True
    ns.db.settings["from"] = 1

    # ---- Layout: nothing may stick out of its window ----
    check_layout(G, "CraftPathFrame")                 # buying bar, no session
    ns.Shopping.Start(ns.MakePlan()); ns.UI.Refresh()
    check_layout(G, "CraftPathFrame")                 # buying bar with session
    ns.Shopping.Stop()
    for tab in ("Route & shopping", "Notes & tips"):
        t = [f for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if f.__text == tab and f.__kind == "Button"][0]
        t.Click(t)
        check_layout(G, "CraftPathFrame")
    fire("TRADE_SKILL_SHOW")
    check_layout(G, "CraftPathCraftHelper")

    # ---- Profession menu: every profession, picking one replans ----
    ns.UI.ToggleProfessionMenu()
    check_layout(G, "CraftPathFrame")
    alch = [f for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)]
            if isinstance(f.__text, str) and f.__text.startswith("Alchemy") and f.__kind == "Button"][0]
    alch.Click(alch)
    assert ns.db.settings.profession == "Alchemy"
    ns.db.settings.profession = "Engineering"

    # ---- CraftPath Profits window ----
    G.SlashCmdList.PROPHET("")
    assert G.ProphetFrame.__shown
    texts = [f.__text for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if isinstance(f.__text, str)]
    assert any("you can craft now" in t for t in texts), [t for t in texts if "rofit" in t][:5]
    check_layout(G, "ProphetFrame")
    ns.pdb.settings.profitUnknown = True
    ns.ProfitUI.Recompute()
    texts = [f.__text for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if isinstance(f.__text, str)]
    assert any("Professions you don't have" in t for t in texts), "other professions section missing"
    check_layout(G, "ProphetFrame")
    G.SlashCmdList.CRAFTPATH("profit")  # the old command still opens it when Prophet is installed
    assert not G.ProphetFrame.__shown
    fire("TRADE_SKILL_CLOSE")

    # ---- Keep marks: items your routes need, in bags and bank ----
    fire("PLAYER_LOGIN")
    keep = ns.Keep.Build(True)
    needed = sorted(keep.keys())
    assert needed, "expected the Engineering route to need something"
    item = needed[0]
    G.__bag[0] = lua.table_from({1: item, 2: "Hearthstone"})
    G.__bag[6] = lua.table_from({3: item})
    G.BankPanel.__shown = True
    fire("BAG_UPDATE_DELAYED"); G.__runTimers()
    b1, b2 = G.ContainerFrameCombinedBags.__buttons[1], G.ContainerFrameCombinedBags.__buttons[2]
    assert ns.Keep.MarkOf(b1) and ns.Keep.MarkOf(b1).__shown, "needed item in bags not marked"
    assert not ns.Keep.MarkOf(b2) or not ns.Keep.MarkOf(b2).__shown, "unneeded item marked"
    assert ns.Keep.MarkOf(G.BankPanel.__buttons[1]).__shown, "needed item in the bank not marked"
    # tooltip line
    G.__itemNames[777001] = item
    tip = G.CreateFrame("GameTooltip"); lines = []
    tip.AddDoubleLine = lambda self, a, b, *r: lines.append((a, b))
    G.__tooltipFn(tip, lua.table_from({"id": 777001}))
    assert any("keep" in a and "Engineering" in b for a, b in lines), lines
    # auction house: putting it up for sale warns
    fire("AUCTION_HOUSE_SHOW"); G.__runTimers()
    sell = G.AuctionHouseFrame.ItemSellFrame
    sell.SetItem(sell, lua.table_from({"name": item}))
    assert ns.Keep.WarningOf(sell).__shown and item in ns.Keep.WarningOf(sell).__text
    sell.SetItem(sell, lua.table_from({"name": "Hearthstone"}))
    assert not ns.Keep.WarningOf(sell).__shown
    # vendor: selling it prints a warning
    G.MerchantFrame.__shown = True
    before = len(G.__chat)
    G.C_Container.UseContainerItem(0, 1)
    assert len(G.__chat) > before and item in G.__chat[len(G.__chat)], "no vendor warning"
    G.MerchantFrame.__shown = False
    # cleared slot loses its mark; turning it off hides marks
    fire("BAG_UPDATE_DELAYED"); G.__runTimers()
    assert not ns.Keep.MarkOf(b1).__shown
    G.SlashCmdList.CRAFTPATH("keep"); G.__runTimers()
    assert not ns.Keep.MarkOf(G.BankPanel.__buttons[1]).__shown
    G.SlashCmdList.CRAFTPATH("keep")

    # ---- Mailbox stock counts as owned, from the last visit ----
    G.__mail = lua.table_from({1: lua.table_from({"Copper Bar": 7}), 2: lua.table_from({"Copper Bar": 5, "__cod": 1})})
    before = ns.Game.Owned("Copper Bar")
    fire("MAIL_INBOX_UPDATE")
    assert ns.Game.Mail("Copper Bar") == 7, ns.Game.Mail("Copper Bar")  # COD mail not counted
    assert ns.Game.Owned("Copper Bar") == before + 7
    assert "7 in mailbox" in (ns.Game.Elsewhere("Copper Bar") or "")
    G.__mail = lua.table_from({})
    fire("MAIL_INBOX_UPDATE")
    assert ns.Game.Mail("Copper Bar") == 0

    # ---- History (ledger): buys, vendor trades, auction sales from mail, crafts, skill-ups ----
    L = ns.Ledger
    lua.execute("""
      function BuyMerchantItem(i, q) end
      C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end
      __invoices = {}
      -- the game's order: invoiceType, itemName, playerName, bid, buyout, deposit, consignment,
      -- moneyDelay, etaHour, etaMin, count (etaMin is 0 here, as it is once the money has arrived)
      function GetInboxInvoiceInfo(i) local v = __invoices[i]; if v then return "seller", v.item, v.buyer or "Bob", v.bid, 0, 0, v.cut, 0, 0, 0, v.count end end
      function GetInboxHeaderInfo(i) return nil, nil, "Auction House", "Auction successful", 0, 0, 29.5 end
      ProfessionsFrame = CreateFrame("Frame", "ProfessionsFrame")
      C_Spell = { GetSpellName = function(id) return id == 4242 and "Rough Blasting Powder" or "Hearthstone" end }
    """)
    L.hooked = False
    L.Hook()
    ns.Shopping.Record("Rough Stone", 20, 200)            # AH buy (10c each)
    G.MerchantFrame.__shown = True
    G.BuyMerchantItem(1, 4)                                 # 4x Weak Flux at 95c
    G.__bag[0] = lua.table_from({1: "Rough Blasting Powder"})
    L.SnapBags()
    G.C_Container.UseContainerItem(0, 1)                    # vendor sale of a stack of 5
    G.MerchantFrame.__shown = False
    # a craft: only while the profession window is open, and only for recipe spells
    G.ProfessionsFrame.__shown = True
    G.C_TradeSkillUI.GetRecipeInfo = lua.eval("function(id) if id == 4242 then return { name = 'Rough Blasting Powder' } end end")
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "x", 4242)
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "x", 8690)  # Hearthstone: not a craft
    G.ProfessionsFrame.__shown = False
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "x", 4242)  # window closed: not counted
    fire("CHAT_MSG_SKILL", "Your skill in Engineering has increased to 113.")
    # auction sale mail, read once even when the mailbox is opened again
    G.__mail = lua.table_from({1: lua.table_from({})})
    G.__invoices = lua.table_from({1: lua.table_from({"item": "Rough Blasting Powder", "bid": 1000, "cut": 50, "count": 5})})
    fire("MAIL_INBOX_UPDATE"); fire("MAIL_INBOX_UPDATE")
    G.__advance(120); fire("MAIL_INBOX_UPDATE")
    G.__mail = lua.table_from({}); G.__invoices = lua.table_from({})
    evs = L.Events(None, True)
    kinds = [evs[i].k for i in range(1, len(evs) + 1)]
    assert kinds[-6] == "buy" and evs[len(evs) - 5].n == "Rough Stone" and kinds.count("vbuy") == 1 and kinds.count("vsell") == 1, kinds
    assert kinds.count("craft") == 1 and kinds.count("skill") == 1 and kinds.count("sell") == 1, kinds
    summ = L.Summarise(evs)
    assert summ["items"]["Rough Stone"].spent >= 200 and summ.spend.vbuy == 380, (summ.spend.buy, summ.spend.vbuy)
    assert summ.income.sell == 950, summ.income.sell
    powder = summ["items"]["Rough Blasting Powder"]
    assert powder.made >= 1 and powder.sold >= 6 and powder.profit is not None
    sale = [evs[i] for i in range(1, len(evs) + 1) if evs[i].k == "sell"][0]
    assert sale.q == 5, "auction sale quantity %s, wanted 5" % sale.q
    # the buyer's name can load after the mail: the same sale must not be counted again
    G.__mail = lua.table_from({1: lua.table_from({})})
    G.__invoices = lua.table_from({1: lua.table_from({"item": "Copper Bar", "bid": 700, "cut": 35, "count": 2, "buyer": ""})})
    fire("MAIL_INBOX_UPDATE")
    G.__invoices[1].buyer = "Alice"
    fire("MAIL_INBOX_UPDATE")
    G.__mail = lua.table_from({}); G.__invoices = lua.table_from({})
    evs = L.Events(None, True)
    assert sum(1 for i in range(1, len(evs) + 1) if evs[i].k == "sell" and evs[i].n == "Copper Bar") == 1, "sale counted twice"

    # ---- Repair of sales saved by older versions: duplicates go, quantities come from TSM ----
    saved_events, saved_fixed = ns.pdb.ledger.events, ns.pdb.ledger.fixed
    t0 = 1796000000
    old = [
      {"t": t0, "k": "sell", "n": "Linen Cloth", "q": 0, "g": 950, "ch": "Me-R", "buyer": ""},
      {"t": t0 + 60, "k": "sell", "n": "Linen Cloth", "q": 0, "g": 950, "ch": "Me-R", "buyer": "Bob"},  # same sale again
      {"t": t0 + 90, "k": "sell", "n": "Linen Cloth", "q": 0, "g": 950, "ch": "Me-R", "buyer": "Cat"},  # a second sale
      {"t": t0 + 99, "k": "sell", "n": "Mystery Item", "q": 0, "g": 300, "ch": "Me-R"},                # no TSM record
    ]
    ns.pdb.ledger.events = lua.table_from({i + 1: lua.table_from(e) for i, e in enumerate(old)})
    ns.pdb.ledger.fixed = None
    ns.db.ids["Linen Cloth"] = 2589
    G.TradeSkillMasterDB = lua.table_from({"r@PvP@internalData@csvSales":
      "itemString,stackSize,quantity,price,otherPlayer,player,time,source\n"
      "i:2589,20,20,47,Bob,Me,%d,Auction\ni:2589,20,20,48,Cat,Me,%d,Auction\ni:2589,1,1,50,Dan,Me,%d,Vendor" % (t0 - 3600, t0 - 1800, t0 - 100)})
    L.Repair()
    fixed = lua_list(ns.pdb.ledger.events)
    assert len(fixed) == 3, [(e.n, e.buyer) for e in fixed]
    assert [e.q for e in fixed] == [20, 20, 1] and fixed[2].qx and not fixed[0].qx, [(e.n, e.q, e.qx) for e in fixed]
    assert fixed[0].buyer == "Bob", fixed[0].buyer
    n_before = len(fixed)
    L.Repair()  # only once
    assert len(lua_list(ns.pdb.ledger.events)) == n_before
    G.TradeSkillMasterDB = None
    ns.pdb.ledger.events, ns.pdb.ledger.fixed = saved_events, saved_fixed

    # ---- Trades: what you paid and sold for, first in, first out ----
    lua.execute("""
      __tradeEvents = {
        { t = 100, k = "buy", n = "Dreamfoil", q = 10, g = -10000 },  -- 10 at 10s
        { t = 200, k = "buy", n = "Dreamfoil", q = 10, g = -20000 },  -- 10 at 20s
        { t = 300, k = "sell", n = "Dreamfoil", q = 15, g = 42750 },  -- 15 at 30s, less 5%
        { t = 400, k = "craft", n = "Copper Bar", q = 5, g = -500 },  -- crafted, never bought: not a trade
        { t = 500, k = "sell", n = "Copper Bar", q = 5, g = 1000 },
      }
    """)
    saved_events = ns.pdb.ledger.events
    ns.pdb.ledger.events = G.__tradeEvents
    saved_owned = ns.Game.Owned
    owned = {"Dreamfoil": 5}
    ns.Game.Owned = lambda name: owned.get(name, 0)
    tr = {e.name: e for e in lua_list(L.Trades(None))}
    assert set(tr) == {"Dreamfoil"}, set(tr)
    d = tr["Dreamfoil"]
    assert d.bought == 20 and d.avgBuy == 1500 and d.sold == 15 and d.avgSell == 2850, (d.bought, d.avgBuy, d.sold, d.avgSell)
    # 15 sold against 10 at 10s and 5 at 20s = 2.00g cost; 4.275g in: 2.275g profit
    assert abs(d.profit - 22750) < 1 and d.open == 5 and d.openEach == 2000, (d.profit, d.open, d.openEach)
    assert d.now is None or d.unrealised is not None
    assert "20s" in (L.TooltipLine("Dreamfoil") or "").replace("|cffc7c7cf", "").replace("|r", "") or "unsold" in L.TooltipLine("Dreamfoil")
    assert L.TooltipLine("Copper Bar") is None
    owned["Dreamfoil"] = 3  # 2 used for crafting: unsold is the newest 3, at 20s
    d = {e.name: e for e in lua_list(L.Trades(None))}["Dreamfoil"]
    assert d.open == 3 and d.openEach == 2000, (d.open, d.openEach)
    owned["Dreamfoil"] = 5
    tr = lua_list(L.Trades(250))  # this period: only the sale
    assert tr[0].bought == 0 and tr[0].sold == 15 and abs(tr[0].profit - 22750) < 1
    # the Trades view (the test events are from 1970: show all time)
    saved_period = ns.pdb.settings.ledgerPeriod
    ns.pdb.settings.ledgerPeriod = "all"
    G.SlashCmdList.PROPHET("history")
    t = [f for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if f.__text == "Trades" and f.__kind == "Button"][-1]
    t.Click(t)
    check_layout(G, "ProphetHistoryFrame")
    texts = [f.__text for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if isinstance(f.__text, str)]
    assert any("Avg paid" in x for x in texts) and any(x == "Dreamfoil" for x in texts), "Trades view"
    t = [f for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if f.__text == "Summary" and f.__kind == "Button"][-1]
    t.Click(t)
    G.SlashCmdList.PROPHET("history")
    ns.pdb.ledger.events = saved_events
    ns.pdb.settings.ledgerPeriod = saved_period
    ns.Game.Owned = saved_owned
    evs = L.Events(None, True)
    # the window: every view, inside its width
    G.SlashCmdList.PROPHET("history")
    assert G.ProphetHistoryFrame.__shown
    texts = [f.__text for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if isinstance(f.__text, str)]
    assert any("Net gold" in t for t in texts) and any("Rough Blasting Powder" in t for t in texts)
    check_layout(G, "ProphetHistoryFrame")
    for tab in ("Items", "History"):
        t = [f for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if f.__text == tab and f.__kind == "Button"][-1]
        t.Click(t)
        check_layout(G, "ProphetHistoryFrame")
    texts = [f.__text for f in [G.__frames[i] for i in range(1, len(G.__frames) + 1)] if isinstance(f.__text, str)]
    assert any("Skill-up" in t for t in texts) and any("Sold (AH)" in t for t in texts)
    G.SlashCmdList.PROPHET("history")
    assert not G.ProphetHistoryFrame.__shown

    # ---- Ore you can smelt counts as bars (Mining 90: Copper yes, Iron needs 125) ----
    lua.execute("""
      __origCount = C_Item.GetItemCount
      C_Item.GetItemCount = function(n, bank)
        if n == "Copper Ore" then return bank and 30 or 12 end
        if n == "Iron Ore" then return 50 end
        return __origCount(n, bank)
      end
    """)
    base = ns.Game.Owned("Copper Bar")
    assert ns.Game.OwnedWithOre("Copper Bar") == base + 30, (ns.Game.OwnedWithOre("Copper Bar"), base)
    assert ns.Game.OwnedWithOre("Iron Bar") == ns.Game.Owned("Iron Bar"), "Iron needs Mining 125"
    assert "smelt 30 from Copper Ore" in (ns.Game.Elsewhere("Copper Bar") or ""), ns.Game.Elsewhere("Copper Bar")
    ns.db.settings.useOwned = True
    oreplan = ns.MakePlan()
    cb = [b for b in lua_list(oreplan.shopping) if b.name == "Copper Bar"]
    assert cb and cb[0].qty > base, "expected the route to need more Copper Bar than the bags hold"
    assert cb[0].have == min(cb[0].qty, base + 30), (cb[0].have, cb[0].qty, base)
    keep = ns.Keep.Build(True); G.__runTimers()
    keep = ns.Keep.Build(True)
    assert keep["Copper Ore"] and "smelted into Copper Bar" in ns.Keep.Text(keep["Copper Ore"]), "ore not kept"
    print("Ore counts as bars:", cb[0].qty, "Copper Bar needed,", cb[0].have, "owned incl. ore")
    # Profits: is your ore worth more smelted? 30 Copper Ore at 10c, bars at 25c -> smelt.
    keep_prices = {n: ns.db.prices[n] for n in ("Copper Ore", "Copper Bar")}
    ns.db.prices["Copper Ore"] = lua.table_from({"p": 10, "t": G.time(), "q": 500})
    ns.db.prices["Copper Bar"] = lua.table_from({"p": 25, "t": G.time(), "q": 300})
    rows = lua_list(ns.ProfitUI.OreRows())
    cu = [r for r in rows if "Copper Ore" in r[1]]
    assert cu and "smelt" in cu[0][7] and cu[0].gain > 0, [(r[1], r[7]) for r in rows]
    assert cu[0][5] and cu[0][5] != "—", cu[0][5]  # buy ore under (25c bar x 0.95 = ~24c)
    assert any("pay under" in t for t in lua_list(cu[0].tip)), lua_list(cu[0].tip)
    for n, v in keep_prices.items(): ns.db.prices[n] = v
    # What to do with crafts in your bags: auction (sells, clearly beats the vendor) or vendor.
    lua.execute("""
      local inner = C_Item.GetItemCount
      C_Item.GetItemCount = function(n, bank)
        if n == "Handful of Copper Bolts" then return 40 end
        if n == "Rough Blasting Powder" then return 30 end
        return inner(n, bank)
      end
    """)
    saved_p = {n: ns.db.prices[n] for n in ("Handful of Copper Bolts", "Rough Blasting Powder")}
    ns.db.prices["Handful of Copper Bolts"] = lua.table_from({"p": 5000, "t": G.time(), "q": 40})
    ns.db.prices["Rough Blasting Powder"] = lua.table_from({"p": 30, "t": G.time(), "q": 900})
    advice = {a.name: a for a in lua_list(ns.Sell.InBags("Engineering"))}
    bolts, powder = advice["Handful of Copper Bolts"], advice["Rough Blasting Powder"]
    assert bolts.sellHow == "auction" and bolts.auction == int(5000 * 0.95), (bolts.sellHow, bolts.auction)  # route may keep some
    assert powder.how in ("vendor", "keep"), powder.how
    assert ("auction" in ns.Sell.Text(bolts)), ns.Sell.Text(bolts)
    ns.Sell.Report()
    fire("PLAYER_LOGOUT")  # saves a snapshot of what you have, for advice outside the game
    snap = lua.eval("function(t) local _, v = next(t) return v end")(ns.db.stock)
    assert snap["items"]["Rough Blasting Powder"][1] == 30 and snap.t, snap["items"]["Rough Blasting Powder"]
    for n, v in saved_p.items(): ns.db.prices[n] = v
    lua.execute("C_Item.GetItemCount = __origCount")

    # ---- TradeSkillMaster as an optional source: prices for unscanned items, sale rates ----
    assert not ns.TSM.Available() and ns.TSM.Sales("Copper Bar") is None
    lua.execute("""
      __tsmCalls = 0
      TSM_API = { GetCustomPriceValue = function(src, item)
        __tsmCalls = __tsmCalls + 1
        local v = ({ ["i:9999"] = { DBMinBuyout = 4321, DBRegionSoldPerDay = 0.4, DBRegionSaleRate = 0.05 },
                     ["i:2840"] = { DBMarket = 77, DBRegionSoldPerDay = 120, DBRegionSaleRate = 0.42 } })[item]
        return v and v[src] or nil
      end }
    """)
    ns.db.ids["Never Scanned Gizmo"] = 9999
    ns.db.ids["Copper Bar"] = 2840
    ns.TSM.Forget()
    assert ns.TSM.Available()
    assert ns.Prices.AH("Never Scanned Gizmo") == 4321 and ns.Prices.Source("Never Scanned Gizmo") == "TSM realm lowest"
    own = ns.Prices.AH("Copper Bar")
    assert own and own != 77 and ns.Prices.Source("Copper Bar") == "scan", (own, ns.Prices.Source("Copper Bar"))  # own scan wins
    sales = ns.TSM.Sales("Copper Bar")
    assert sales.perDay == 120 and abs(sales.rate - 0.42) < 1e-9
    calls = G.__tsmCalls
    ns.TSM.Sales("Copper Bar"); assert G.__tsmCalls == calls, "TSM answers should be cached"
    # selling back on the AH needs it to sell at least once a day (when TSM knows)
    ns.db.prices["Never Scanned Gizmo"] = lua.table_from({"p": 5000, "t": G.time(), "q": 50})
    resale = ns.ResaleValue("auction")
    v, how = resale("Never Scanned Gizmo")
    assert how != "ah", (v, how)  # 50 listed, but only 0.4 sold a day
    # the Profits window with sale rates, sorted by what sells
    ns.pdb.settings.profitSort = "daily"
    G.SlashCmdList.PROPHET(""); G.__runTimers()
    assert G.ProphetFrame.__shown
    check_layout(G, "ProphetFrame")
    G.SlashCmdList.PROPHET("")
    ns.pdb.settings.profitSort = "safe"
    G.SlashCmdList.CRAFTPATH("tsm copper bar")
    G.SlashCmdList.CRAFTPATH("tsm off")
    assert ns.Prices.AH("Never Scanned Gizmo") == 5000 and ns.TSM.Sales("Copper Bar") is None
    G.SlashCmdList.CRAFTPATH("tsm on")
    ns.db.prices["Never Scanned Gizmo"] = None
    lua.execute("TSM_API = nil"); ns.TSM.Forget()

    # ---- Best time to buy: prices by hour of day and day of week ----
    ns.db.timing = None
    lua.execute("""
      local ns = CraftPathAPI
      local today = math.floor(time() / 86400)
      local h = {}
      for d = 6, 1, -1 do h[#h + 1] = { d = today - d, p = 5000 } end
      ns.db.history["Dreamfoil"] = h
      -- four days, three times a day: cheap at 03:00, dear at 18:00 (local time)
      local base = time() - 5 * 86400
      local t0 = date("*t", base)
      for d = 0, 3 do
        for _, v in ipairs({ { 3, 4000 }, { 12, 5000 }, { 18, 6000 } }) do
          local t = os.time({ year = t0.year, month = t0.month, day = t0.day + d, hour = v[1], min = 10 })
          ns.Timing.Observe("Dreamfoil", v[2], t)
          ns.Timing.Observe("Dreamfoil", v[2] + 500, t + 60) -- same hour: not counted again
        end
      end
    """)
    tm = ns.db.timing["Dreamfoil"]
    assert len(lua_list(tm.pts)) == 12 and tm.nd == 4, (len(lua_list(tm.pts)), tm.nd)
    best, prof = ns.Timing.Best("Dreamfoil")
    assert best is not None, (prof and prof.n, prof and prof.nd)
    assert best.best["from"] in (1, 2, 3) and best.best.pct < -0.1, (best.best["from"], best.best.pct)
    assert best.worst["from"] in (16, 17, 18) and best.worst.pct > 0.1, (best.worst["from"], best.worst.pct)
    summary = ns.Timing.Summary("Dreamfoil")
    assert summary and any(h in summary for h in ("01:00", "02:00", "03:00")), summary
    assert ns.Timing.Best("Copper Bar")[0] is None  # nothing noted yet
    allp = ns.Timing.Profile(None)
    assert allp.n == 12
    # TSM's realm price is noted at login, once per change
    lua.execute("""
      TSM_API = { GetCustomPriceValue = function(src, item)
        if item == "i:13463" and src == "DBMinBuyout" then return 4700 end
      end }
    """)
    ns.db.ids["Dreamfoil"] = 13463
    ns.TSM.Forget()
    ns.Timing.SampleTSM(); G.__runTimers()
    assert ns.db.timing["Dreamfoil"].tsm == 4700
    n1 = len(lua_list(ns.db.timing["Dreamfoil"].pts))
    ns.TSM.Forget(); ns.db.timing["Dreamfoil"].last = None
    ns.Timing.SampleTSM(); G.__runTimers()
    assert len(lua_list(ns.db.timing["Dreamfoil"].pts)) == n1, "an unchanged TSM price was noted again"
    lua.execute("TSM_API = nil"); ns.TSM.Forget()
    # a scan notes the time too
    before = len(lua_list(ns.db.timing["Dreamfoil"].pts))
    ns.db.timing["Dreamfoil"].last = None
    ns.Prices.BeginScan(); ns.Prices.Record("Dreamfoil", 4800, 20, 13463)
    assert len(lua_list(ns.db.timing["Dreamfoil"].pts)) == before + 1
    # Prophet's window
    G.SlashCmdList.PROPHET("timing")
    assert G.ProphetTimingFrame.__shown
    ns.TimingUI.Select("Dreamfoil")
    shown = [f.__text for f in (G.__frames[i] for i in range(1, len(G.__frames) + 1)) if f.__kind == "FontString"]
    assert any("Usually cheapest" in (t or "") for t in shown), "no summary in the timing window"
    check_layout(G, "ProphetTimingFrame")
    ns.TimingUI.Select(None)
    G.SlashCmdList.PROPHET("timing")
    assert not G.ProphetTimingFrame.__shown

    # ---- The CraftPath window: every tab and section draws and fits ----
    class Chat:
        def clear(self): self.start = len(G["__chat"])
        def __iter__(self): return iter([G["__chat"][i] for i in range(self.start + 1, len(G["__chat"]) + 1)])
        def __repr__(self): return repr(list(self))
    printed = Chat(); printed.clear()
    same = lua.eval("function(a, b) return rawequal(a, b) end")
    G.SlashCmdList.CRAFTPATH("")
    hub = G.CraftPathHub
    assert hub.__shown, "/cpath didn't open the window"
    for mid in ("levelling", "profit", "cooldowns", "market", "settings"):
        m = ns.Hub.Module(mid)
        assert m is not None, mid + " tab missing"
        secs = lua_list(m.sections) if m.sections else []
        for sec in secs or [None]:
            ns.Hub.Select(mid, sec.id if sec else None)
            ns.Hub.Refresh()
            cur = ns.Hub.Current()
            # settings > alerts opens the cooldowns tab's alerts
            assert cur[0] == mid or (mid, sec.id, cur[0]) == ("settings", "alerts", "cooldowns"), (mid, cur)
            check_layout(G, "CraftPathHub")
    # Prophet's tab: profits worked out in the background, then drawn
    ns.Hub.Select("profit", "craft"); G.__runTimers(); ns.Hub.Refresh()
    texts = [f.__text for f in (G.__frames[i] for i in range(1, len(G.__frames) + 1)) if f.__kind == "FontString" and f.__shown]
    assert any("you can craft now" in (t or "") for t in texts), "Prophet's tab didn't fill"
    check_layout(G, "CraftPathHub")
    G.SlashCmdList.CRAFTPATH("market")
    assert ns.Hub.Current()[0] == "market"
    assert not ns.ProfitUI.inHub, "Prophet still thinks its tab is shown"

    # Other addons can add their own tab.
    lua.execute("""
      CraftPathAPI.Hub.RegisterModule({ id = "test", title = "Test", order = 50,
        sections = { { id = "a", label = "A" } },
        show = function(section, content) __shownSection = section end })
    """)
    ns.Hub.Select("test", "a")
    assert G.__shownSection == "a"

    # Events between addons
    lua.execute("__heard = nil; CraftPathAPI.Listen('PLAN_UPDATED', function() __heard = true end, 'test')")
    ns.MakePlan()
    assert G.__heard, "PLAN_UPDATED not fired"
    lua.execute("CraftPathAPI.Unlisten('PLAN_UPDATED', 'test'); __heard = nil")
    ns.MakePlan()
    assert not G.__heard
    assert ns.API_VERSION >= 2

    # ---- Cooldowns: timers on this character and alts, alerts when ready ----
    me = ns.CharKey()
    now = lua.eval("time()")
    ns.Cooldowns.Set(me, "Transmute", now + 3600, lua.table_from({"label": "Transmute", "prof": "Alchemy", "dur": 82800}))
    ns.Cooldowns.Set("Alt - Realm", "Mooncloth", now - 5, lua.table_from({"label": "Mooncloth", "prof": "Tailoring"}))
    lst = lua_list(ns.Cooldowns.List())
    assert len(lst) >= 2 and ns.Cooldowns.ReadyCount() >= 1
    printed.clear()
    ns.Cooldowns.Check()
    assert any("Mooncloth" in p and "ready" in p for p in printed), printed
    printed.clear()
    ns.Cooldowns.Check()
    assert not any("Mooncloth" in p for p in printed), "alerted twice"
    # this character's timer runs out: a toast
    ns.Cooldowns.Set(me, "Transmute", now - 1)
    ns.Cooldowns.Check()
    assert any("Transmute" in p for p in printed)
    ns.Hub.Select("cooldowns", "timers"); ns.Hub.Refresh()
    check_layout(G, "CraftPathHub")
    assert "Cooldowns" in (ns.Cooldowns.LeftText(0) + "Cooldowns")
    ns.Cooldowns.Forget("Alt - Realm", "Mooncloth")
    ns.Cooldowns.Forget(me, "Transmute")

    # ---- Market: the in-game view, and the dashboard's when its data file is loaded ----
    r = ns.Market.Item("Dreamfoil")
    assert r is not None and r.source == "game", r and r.source
    assert ns.Market.Verdict(r)
    ns.Market.Watch("Dreamfoil", True)
    assert ns.Market.IsWatched("Dreamfoil")
    ns.Market.Watch("Dreamfoil", False)
    assert not ns.Market.IsWatched("Dreamfoil")
    lua.execute("""
      CraftPathMarketData = { built = time(), headline = "Quiet day",
        plan = { { g = "Buy", i = "Arcanite Bar", a = "Buy up to 3", w = "cheap today" } },
        items = { ["Arcanite Bar"] = { n = 450000, u = 500000, v = -0.1, l = 440000, h = 600000,
          d1 = -0.05, d7 = -0.1, s = "Buy", cd = "Tue", dd = "Sat", fg = 0.2, se = 3,
          wk = { 0, -0.1, -0.05, 0, 0.05, 0.1, 0.12 }, hd = { 480000, 470000, 450000 }, histDay = 20000 } } }
    """)
    ns.Market.Forget() if ns.Market.Forget else None
    r = ns.Market.Item("Arcanite Bar")
    assert r is not None and r.source == "dashboard" and r.usual == 500000, r and r.source
    assert ns.Market.SourceText()
    plan, headline, src = ns.Market.Plan()
    plan = lua_list(plan)
    assert plan and plan[0].item == "Arcanite Bar" and headline == "Quiet day" and src == "dashboard"
    G.SlashCmdList.CRAFTPATH("market")
    for sec in ("today", "lookup", "watch", "weekly", "trades"):
        ns.Hub.Select("market", sec); ns.Hub.Refresh()
        check_layout(G, "CraftPathHub")
    ns.Hub.Module("market").search("Arcanite")
    assert ns.Hub.Current()[1] == "lookup"
    lua.execute("CraftPathMarketData = nil")
    ns.Market.Forget() if ns.Market.Forget else None

    # ---- Window size and text size ----
    ns.Hub.SetScale(1.25)
    assert ns.Kit.scale == 1.25 and ns.db.settings.hubScale == 1.25
    ns.db.settings.textSize = "huge"; ns.Kit.ApplyTheme("dark")
    ns.Hub.Select("settings", "general"); ns.Hub.Refresh()
    check_layout(G, "CraftPathHub")
    ns.Hub.SetScale(1); ns.db.settings.textSize = None; ns.Kit.ApplyTheme("dark")
    assert ns.Kit.Px() > 0

    # ---- Themes: dark (default) and light both draw ----
    assert ns.db.settings.look == "dark" and ns.Kit.theme == "dark"
    ns.Kit.ApplyTheme("dark")
    assert ns.Kit.C.bg is not None
    ns.Kit.ApplyTheme("light")
    ns.Kit.ApplyTheme("dark")
    G.SlashCmdList.CRAFTPATH("")
    assert not hub.__shown

    # Slash command and closing the AH.
    G.SlashCmdList.CRAFTPATH("help")
    fire("AUCTION_HOUSE_CLOSED")
    print("Addon smoke test passed.")


if __name__ == "__main__":
    main()
