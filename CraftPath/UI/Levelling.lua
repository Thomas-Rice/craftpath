-- CraftPath window, Levelling tab: the cheapest route to level a profession at today's prices,
-- with the shopping list and buying. Same planner and lists as before, in the new look.

local _, ns = ...
local K = ns.Kit
local Hub = ns.Hub

local L = {}
ns.Levelling = L

local PROF_ICONS = {
  Alchemy = "Interface\\Icons\\Trade_Alchemy", Blacksmithing = "Interface\\Icons\\Trade_BlackSmithing",
  Cooking = "Interface\\Icons\\INV_Misc_Food_15", Enchanting = "Interface\\Icons\\Trade_Engraving",
  Engineering = "Interface\\Icons\\Trade_Engineering", ["First Aid"] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
  Leatherworking = "Interface\\Icons\\INV_Misc_ArmorKit_17", Mining = "Interface\\Icons\\Trade_Mining",
  Tailoring = "Interface\\Icons\\Trade_Tailoring",
}
function ns.ProfessionIcon(prof) return PROF_ICONS[prof] or "Interface\\Icons\\INV_Misc_QuestionMark" end

local RANGES = { { "1–300", 1, 300 }, { "1–75", 1, 75 }, { "75–150", 75, 150 }, { "150–225", 150, 225 }, { "225–300", 225, 300 } }
local Money = function(c) return ns.Prices.Money(c) end
local w = {}            -- widgets
local section = "route"

local function settings() return ns.db.settings end
local function replan() if ns.UI and ns.UI.Replan then ns.UI.Replan() end end

---------------------------------------------------------------------------
-- Rows from the planner's lists
---------------------------------------------------------------------------

-- The old window's rows: { col, col, ..., layout, tip, item, onClick(btn) }. Gold one-column
-- rows become headings; items search the auction house (right-click ticks them off).
local function convert(list)
  local out = {}
  for _, r in ipairs(list) do
    local only = r[1] and not r[2] and not r[3] and not r.layout
    local gold = only and type(r[1]) == "string" and r[1]:match("^|cffffd100(.-)|r$")
    if gold then
      out[#out + 1] = { section = gold }
    else
      local row = {}
      for k, v in pairs(r) do row[k] = v end
      local click = r.onClick
      row.onClick = nil
      if click then
        row.onClick = function(_, btn) click(btn) end
      elseif r.item then
        row.onClick = function(_, btn)
          if btn == "RightButton" then
            ns.db.done[r.item] = not ns.db.done[r.item] or nil
            L.Render()
          else
            ns.UI.SearchAH(r.item)
          end
        end
      end
      if r.item and ns.db.done[r.item] then row.bar = "green" end
      out[#out + 1] = row
    end
  end
  return out
end

---------------------------------------------------------------------------
-- Controls
---------------------------------------------------------------------------

local function myProfessions()
  local out, seen = {}, {}
  for _, prof in ipairs(ns.Recipes.Professions()) do
    local skill = ns.Game.GetSkill(prof)
    if skill and skill > 0 then out[#out + 1] = prof; seen[prof] = true end
  end
  local cur = settings().profession
  if cur and not seen[cur] then out[#out + 1] = cur end
  return out
end

local function syncProfButtons()
  local profs = myProfessions()
  local x = 0
  for _, b in pairs(w.profs) do b:Hide() end
  for _, prof in ipairs(profs) do
    local b = w.profs[prof]
    if not b then
      b = K.Button(w.c, prof, 130, function() settings().profession = prof; replan() end, prof,
        "Plan the cheapest way to level " .. prof .. ".", { icon = ns.ProfessionIcon(prof), h = 24 })
      w.profs[prof] = b
    end
    local skill = ns.Game.GetSkill(prof)
    b:SetLabel(skill and skill > 0 and (prof .. "  " .. K.Hex("mute", skill)) or prof)
    b:SetWidth(skill and 138 or 118)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", w.c, "TOPLEFT", x, 0)
    b:SetActive(prof == settings().profession)
    b:Show()
    x = x + (skill and 138 or 118) + 4
  end
  w.other:ClearAllPoints()
  w.other:SetPoint("TOPLEFT", w.c, "TOPLEFT", x, 0)
end

local function syncRange()
  local s = settings()
  w.mine:SetActive(s.useMySkill)
  local live = ns.Game.GetSkill(s.profession)
  w.mine:SetLabel(live and ("My skill " .. live .. "+") or "My skill")
  for _, b in ipairs(w.ranges) do
    b:SetActive(not s.useMySkill and tonumber(s.from) == b.from and tonumber(s.to) == b.to)
  end
  if not w.fromBox:HasFocus() then w.fromBox:SetText(tostring(s.useMySkill and (live or s.from) or s.from)) end
  if not w.toBox:HasFocus() then w.toBox:SetText(tostring(s.to)) end
end

local function syncOptions()
  local s = settings()
  for _, b in ipairs(w.opts) do b:SetActive(s[b.key] and true or false) end
  w.resale:SetLabel(({ off = "Sell: off", vendor = "Sell: vendor", auction = "Sell: vendor + AH" })[s.resale or "vendor"])
  w.spec:SetShown(s.profession == "Engineering")
  w.spec:SetLabel(({ none = "No specialisation", goblin = "Goblin", gnomish = "Gnomish" })[s.spec] or "No specialisation")
end

local function syncKPIs(plan)
  if not plan or plan.error then
    for _, k in ipairs(w.kpis) do k:Set("—", "mute") end
    return
  end
  w.kpis[1]:Set(Money(plan.total), "gold", true)
  if plan.resaleTotal and plan.resaleTotal > 0 then
    w.kpis[2]:Set(plan.netTotal < 0 and ("+" .. Money(-plan.netTotal)) or Money(plan.netTotal), plan.netTotal < 0 and "green" or "text")
  else
    w.kpis[2]:Set("—", "mute")
  end
  w.kpis[3]:Set(Money(plan.buyTotal), "text")
  w.kpis[4]:Set(Money(plan.learnTotal or 0), (plan.learnTotal or 0) > 0 and "orange" or "text")
  local crafts = 0
  for _, st in ipairs(plan.steps or {}) do crafts = crafts + math.ceil(st.crafts or 0) end
  w.kpis[5]:Set(tostring(crafts), "text")
end

local function syncBuyBar(plan)
  local run = ns.Shopping.Get()
  local onRoute = section == "route" and plan and plan.steps ~= nil
  w.bar:SetShown(onRoute)
  w.list:ClearAllPoints()
  w.list:SetPoint("TOPLEFT", w.c, "TOPLEFT", 0, onRoute and -176 or -146)
  w.list:SetPoint("BOTTOMRIGHT", w.c, "BOTTOMRIGHT", 0, 0)
  if not onRoute then return end
  w.run:SetLabel(run and "Finish buying" or "Start buying")
  w.buy:SetShown(run ~= nil)
  w.skip:SetShown(run ~= nil)
  w.buy:SetLabel(ns.Buyer.ButtonText())
  w.buy:SetEnabled(ns.Scanner.atAH and ns.Buyer.state ~= "quoting" and ns.Buyer.state ~= "buying")
  if run then
    local t = ns.Shopping.Totals()
    w.barText:SetText(run.stale and K.Hex("orange", "List locked while buying. Finish buying to use your new range.")
      or ("Spent %s of %s  ·  %s left, about %s"):format(Money(t.spent), Money(t.planned), K.Hex("gold", t.leftItems), Money(t.leftCost)))
  else
    w.barText:SetText(K.Hex("mute", "Locks this list and counts every purchase. Click an item to search the auction house; right-click to tick it off."))
  end
  w.barText:ClearAllPoints()
  w.barText:SetPoint("LEFT", run and w.skip or w.run, "RIGHT", 10, 0)
  w.barText:SetPoint("RIGHT", w.bar, "RIGHT", 0, 0)
end

---------------------------------------------------------------------------
-- Render
---------------------------------------------------------------------------

function L.Render()
  if not (w.c and w.c:IsShown()) then return end
  syncProfButtons(); syncRange(); syncOptions()
  local plan = ns.lastPlan
  syncKPIs(plan)
  syncBuyBar(plan)
  local rows
  if not plan then
    rows = { { section = "Working out the route…" } }
  elseif section == "notes" then
    rows = convert(ns.UI.NoteRows(plan))
  elseif plan.error then
    rows = { { section = plan.error }, { "", "Scan the auction house so CraftPath knows what's for sale, or see Recipes & notes." } }
  else
    rows = convert(plan.steps and ns.UI.RouteRows(plan) or {})
  end
  w.list:SetData(rows, true)
  Hub.RefreshStatus()
end

local function build(c)
  w.c = c
  w.profs = {}
  w.other = K.Button(c, "All professions", 118, function() w.menu:SetShown(not w.menu:IsShown()) end,
    "All professions", "Plan any profession, including ones this character doesn't have.", { h = 24 })
  -- Profession menu
  local menu = K.Frame(c, K.C.header, K.C.edge)
  menu:SetFrameLevel(c:GetFrameLevel() + 30)
  local profs = ns.Recipes.Professions()
  menu:SetSize(2 * 150 + 18, 12 + 28 * math.ceil(#profs / 2))
  menu:SetPoint("TOPLEFT", w.other, "BOTTOMLEFT", 0, -2)
  for i, prof in ipairs(profs) do
    local b = K.Button(menu, prof, 148, function() settings().profession = prof; menu:Hide(); replan() end,
      prof, nil, { icon = ns.ProfessionIcon(prof), h = 24 })
    b:SetPoint("TOPLEFT", 6 + ((i - 1) % 2) * 154, -6 - math.floor((i - 1) / 2) * 28)
  end
  menu:Hide()
  w.menu = menu

  -- Scan buttons (right of the skill range row)
  w.fullScan = K.Button(c, "Full scan", 84, function() ns.Scanner.FullScan() end, "Full auction house scan",
    "At the auction house: read every auction in one go. Blizzard allows it once every 15 minutes.", { h = 24 })
  w.fullScan:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, -30)
  w.scanList = K.Button(c, "Scan this list", 104, function() ns.Scanner.ScanShoppingList() end, "Scan this route's prices",
    "At the auction house: search every material and recipe this profession uses (about a minute).", { h = 24 })
  w.scanList:SetPoint("RIGHT", w.fullScan, "LEFT", -4, 0)

  -- Skill range
  w.mine = K.Button(c, "My skill", 96, function() settings().useMySkill = true; replan() end, "From my skill",
    "Plan from your character's real skill.")
  w.mine:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -30)
  w.ranges = {}
  local prev = w.mine
  for _, r in ipairs(RANGES) do
    local b = K.Button(c, r[1], 56, function()
      local s = settings(); s.useMySkill, s.from, s.to = false, r[2], r[3]; replan()
    end)
    b.from, b.to = r[2], r[3]
    b:SetPoint("LEFT", prev, "RIGHT", 4, 0)
    w.ranges[#w.ranges + 1] = b
    prev = b
  end
  local function box(key, minV, maxV)
    local e = K.Input(c, 46, "")
    e:SetNumeric(true); e:SetMaxLetters(3)
    e:SetScript("OnEnterPressed", function(self)
      local v = math.max(minV, math.min(maxV, tonumber(self:GetText()) or settings()[key]))
      settings()[key] = v
      if key == "from" then settings().useMySkill = false end
      self:ClearFocus(); replan()
    end)
    return e
  end
  local orL = K.Text(c, "small", K.C.mute); orL:SetPoint("LEFT", prev, "RIGHT", 10, 0); orL:SetText("or")
  w.fromBox = box("from", 1, 299); w.fromBox:SetPoint("LEFT", orL, "RIGHT", 8, 0)
  local dash = K.Text(c, "small", K.C.mute); dash:SetPoint("LEFT", w.fromBox, "RIGHT", 4, 0); dash:SetText("–")
  w.toBox = box("to", 2, 300); w.toBox:SetPoint("LEFT", dash, "RIGHT", 4, 0)
  K.Tip(w.fromBox, "Starting skill", "Type a skill and press Enter to plan from it.")
  K.Tip(w.toBox, "Target skill", "The skill you want to reach (up to 300). Press Enter.")

  -- Route options (toggle buttons)
  local opts = {
    { "Bought recipes", "allowRecipeItems", "Use schematics and plans bought from a vendor or the auction house." },
    { "Favor recipes", "allowFavor", "Use recipes bought with Merchant's Favor (no gold, but some need reputation)." },
    { "Use my stock", "useOwned", "Count materials you already own as free, and only buy what's missing." },
    { "Stop at level cap", "capToLevel", "Only plan as far as your level lets you train." },
  }
  w.opts = {}
  prev = nil
  for _, o in ipairs(opts) do
    local b = K.Button(c, o[1], 112, function() settings()[o[2]] = not settings()[o[2]]; replan() end, o[1], o[3])
    b.key = o[2]
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -58) end
    w.opts[#w.opts + 1] = b
    prev = b
  end
  w.resale = K.Button(c, "Sell: vendor", 120, function()
    local order, cur = { "off", "vendor", "auction" }, settings().resale or "vendor"
    for i, v in ipairs(order) do if v == cur then settings().resale = order[i % #order + 1] break end end
    replan()
  end, "Sell what you craft", "Count what you get back for the items you make: off, a vendor's price, or also the auction price at the week's low after the 5% cut.")
  w.resale:SetPoint("LEFT", prev, "RIGHT", 4, 0)
  w.spec = K.Button(c, "No specialisation", 120, function()
    local specs, cur = { "none", "goblin", "gnomish" }, settings().spec
    for i, v in ipairs(specs) do if v == cur then settings().spec = specs[i % #specs + 1] break end end
    replan()
  end, "Engineering specialisation", "Goblin and Gnomish recipes are only used if you have that specialisation.")
  w.spec:SetPoint("LEFT", w.resale, "RIGHT", 4, 0)

  -- Figures
  local labels = {
    { "Total to spend", "Materials plus recipes and training, for the whole route." },
    { "Net after selling", "What it costs once you sell what you craft (with Sell on)." },
    { "Materials", "What to buy, after what you already own." },
    { "Recipes & training", "Recipe items and trainer fees." },
    { "Crafts", "About how many crafts the route takes." },
  }
  w.kpis = {}
  for i, l in ipairs(labels) do
    local k = K.KPI(c, l[1], 140, l[1], l[2])
    k:SetPoint("TOPLEFT", c, "TOPLEFT", (i - 1) * 146, -88)
    w.kpis[i] = k
  end

  -- Buying bar (Route & shopping)
  local bar = CreateFrame("Frame", nil, c)
  bar:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -142)
  bar:SetPoint("RIGHT", c, "RIGHT", 0, 0)
  bar:SetHeight(26)
  w.bar = bar
  w.run = K.Button(bar, "Start buying", 112, function()
    if ns.Shopping.Get() then ns.Buyer.Cancel(); ns.Shopping.Stop() else ns.Shopping.Start(ns.lastPlan) end
    L.Render()
  end, "Start or finish buying", "Locks this list (quantities and prices) and counts everything you buy. Click again when you're done.", { h = 24 })
  w.run:SetPoint("LEFT", 0, 0)
  w.buy = K.Button(bar, "Get price", 240, function() ns.Buyer.Click() end, "Buy the next item",
    "First click gets the live price; the second buys it. Blizzard needs a click for each purchase.", { h = 24 })
  w.buy:SetPoint("LEFT", w.run, "RIGHT", 6, 0)
  w.skip = K.Button(bar, "Skip", 60, function() ns.Buyer.SkipCurrent(); L.Render() end, "Skip item", "Leave this item for now.", { h = 24 })
  w.skip:SetPoint("LEFT", w.buy, "RIGHT", 6, 0)
  w.barText = K.Text(bar, "small")

  w.list = K.Rows(c, { layout = ns.UI.LAYOUT, base = 556, rowH = 19 })
  w.list:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -176)
  w.list:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", 0, 0)

  -- The old window and the buyer call UI.Refresh when something changes: follow them.
  hooksecurefunc(ns.UI, "Refresh", function() L.Render() end)
end

Hub.RegisterModule({
  id = "levelling", title = "Levelling", icon = "Interface\\Icons\\Trade_Engineering", order = 10,
  tip = "The cheapest way to level a profession at today's prices, with the shopping list.",
  sections = {
    { id = "route", label = "Route & shopping", icon = "Interface\\Icons\\INV_Misc_Note_01",
      tip = "Each step with its materials, what you hold, and the shopping list. Start buying here." },
    { id = "notes", label = "Recipes & notes", icon = "Interface\\Icons\\INV_Scroll_03",
      tip = "Recipes and training to get, things to craft yourself, and new recipes found in game." },
  },
  build = build,
  show = function(sec)
    section = sec or "route"
    replan()
    L.Render()
  end,
  refresh = function(sec) section = sec or section; L.Render() end,
  status = function()
    local s = ns.Scanner.status
    if s and s ~= "" and ns.Scanner.atAH then return K.Hex("gold", "■ ") .. s end
  end,
})

ns.Listen("PLAN_UPDATED", function() if w.c and w.c:IsShown() then L.Render() end end)
