-- CraftPath window, Cooldowns tab: every character's profession cooldowns with a live
-- countdown, which cooldown craft is worth the most per day, and the alert settings.

local _, ns = ...
local K = ns.Kit
local Hub = ns.Hub
local CD = ns.Cooldowns

local w = {}
local section = "timers"
local Money = function(c) return ns.Prices.Money(c) end

-- Timers: Character | Cooldown | Profession | Ready in | Recipes
local TIMER_LAYOUT = { base = 720, x = { 4, 150, 380, 500, 600 }, w = { 140, 224, 114, 94, 116 },
  right = { false, false, false, true, false } }
-- What to make: Makes | From | Materials | Sells for | Profit | Cooldown | Per day | Sold/day
local MAKE_LAYOUT = { base = 720, x = { 4, 150, 350, 420, 490, 560, 610, 668 }, w = { 142, 196, 66, 66, 66, 46, 54, 50 },
  right = { false, false, true, true, true, true, true, true } }

local function who(e)
  if e.char then return ns.ClassName(e.char) end
  return e.charKey:match("^(.-)%-") or e.charKey
end

local function recipesText(e)
  if not e.recipes then return "" end
  local n, first = 0, nil
  for name in pairs(e.recipes) do n = n + 1; first = first or name end
  if n <= 1 then return K.Hex("mute", first or "") end
  return K.Hex("mute", n .. " recipes")
end

local function timerRows()
  local list = CD.List()
  local out = {}
  if #list == 0 then
    out[1] = { section = "No cooldowns yet" }
    out[2] = { "", "Open a profession window on each character once (Alchemy, Tailoring...). CraftPath reads every recipe with a cooldown from it." }
    return out
  end
  local ready, waiting = {}, {}
  for _, e in ipairs(list) do if e.left == 0 then ready[#ready + 1] = e else waiting[#waiting + 1] = e end end
  local function row(e)
    local names = {}
    for name in pairs(e.recipes or {}) do names[#names + 1] = name end
    table.sort(names)
    return {
      who(e), e.label, e.prof or "", e.left == 0 and K.Hex("green", "Ready") or CD.LeftText(e.left), recipesText(e),
      icon = e.icon or ns.ProfessionIcon(e.prof), bar = e.left == 0 and "green" or (e.label == "Transmute" and "purple" or nil),
      tip = { e.label, (e.me and "This character" or ("On " .. (e.char and e.char.name or e.charKey))),
        e.left == 0 and "Ready now." or ("Ready in " .. CD.LeftText(e.left) .. (date and (" (" .. date("%a %H:%M", e.ready) .. ")") or "")),
        e.dur and ("Cooldown: " .. ns.Recipes.CooldownText(e.dur)) or nil,
        #names > 0 and ("Recipes: " .. table.concat(names, ", ")) or nil,
        "Right-click: stop tracking" },
      onClick = function(_, btn)
        if btn == "RightButton" then CD.Forget(e.charKey, e.key); w.render() end
      end,
    }
  end
  if #ready > 0 then
    out[#out + 1] = { section = "Ready now (" .. #ready .. ")" }
    for _, e in ipairs(ready) do out[#out + 1] = row(e) end
  end
  if #waiting > 0 then
    out[#out + 1] = { section = "Waiting" }
    for _, e in ipairs(waiting) do out[#out + 1] = row(e) end
  end
  out[#out + 1] = { section = "" }
  out[#out + 1] = { "", K.Hex("mute", "Columns: character, cooldown, profession, time left, recipes known. Right-click a row to stop tracking it."),
    layout = { base = 720, x = { 4, 4 }, w = { 0, 700 }, right = {} } }
  return out
end

-- Every cooldown craft in the data, valued at today's prices.
local function makeRows()
  local out, list = {}, {}
  local knownBy = {}
  for _, e in ipairs(CD.List()) do
    for name in pairs(e.recipes or {}) do
      knownBy[name] = knownBy[name] or {}
      table.insert(knownBy[name], e.char and e.char.name or e.charKey)
    end
  end
  for prof, crafts in pairs(ns.RawData.Cooldowns or {}) do
    local data = ns.Recipes.Load(prof)
    for name, cd in pairs(crafts) do
      local r = data and data.byName[name]
      if r and cd[1] >= 3600 then
        local cost, missing, from = 0, false, {}
        for _, g in ipairs(r.reagents) do
          local p = ns.Prices.AH(g.name) or ns.Prices.Vendor(g.name)
          if p then cost = cost + p * g.qty else missing = true end
          from[#from + 1] = (g.qty > 1 and (g.qty .. "× ") or "") .. g.name
        end
        local each = ns.Prices.AH(name)
        local sells = each and each * 0.95 * (r.makes or 1)
        local profit = sells and not missing and (sells - cost) or nil
        local perDay = profit and profit * 86400 / cd[1]
        local sales = ns.TSM and ns.TSM.Sales(name)
        list[#list + 1] = { name = name, prof = prof, from = table.concat(from, " + "), cost = not missing and cost or nil,
          sells = sells, profit = profit, cd = cd[1], perDay = perDay, perDaySold = sales and sales.perDay, shared = cd[2] ~= "" }
      end
    end
  end
  table.sort(list, function(a, b) return (a.perDay or -1e12) > (b.perDay or -1e12) end)
  out[#out + 1] = { K.Hex("mute", "Makes"), K.Hex("mute", "From"), K.Hex("mute", "Materials"), K.Hex("mute", "Sells for"),
    K.Hex("mute", "Profit"), K.Hex("mute", "Cooldown"), K.Hex("gold", "Per day"), K.Hex("mute", "Sold/day"), layout = MAKE_LAYOUT }
  for _, m in ipairs(list) do
    local function tone(v) return v and ((v >= 0 and K.Hex("green", Money(v))) or K.Hex("red", "-" .. Money(-v))) or "—" end
    local known = knownBy[m.name] or (m.shared and knownBy["Transmute: " .. m.name:gsub(" Bar$", "")])
    out[#out + 1] = {
      m.name, K.Hex("mute", m.from), m.cost and Money(m.cost) or "—", m.sells and Money(m.sells) or "—", tone(m.profit),
      ns.Recipes.CooldownText(m.cd) or "", tone(m.perDay), m.perDaySold and tostring(math.floor(m.perDaySold + 0.5)) or "",
      layout = MAKE_LAYOUT, icon = ns.ProfessionIcon(m.prof), bar = m.shared and "purple" or nil, item = m.name,
      tip = { m.name, m.prof .. (m.shared and ", shares the transmute cooldown" or ""),
        "Materials: " .. m.from .. (m.cost and (" = " .. Money(m.cost)) or " (some have no price)"),
        m.sells and ("Sells for " .. Money(m.sells) .. " after the 5% cut") or "No auction price yet",
        m.perDay and ("About " .. Money(math.abs(m.perDay)) .. (m.perDay >= 0 and " profit" or " loss") .. " per day of cooldown") or nil,
        known and ("Known by: " .. table.concat(known, ", ")) or nil, "Click: search the auction house" },
      onClick = function() ns.UI.SearchAH(m.name) end,
    }
  end
  out[#out + 1] = { section = "" }
  out[#out + 1] = { "", K.Hex("mute", "Profit = sale price after the 5% cut minus materials at today's lowest price. Shared cooldowns (purple) are compared per day, since you can only do one of them."),
    layout = { base = 720, x = { 4, 4 }, w = { 0, 710 }, right = {} } }
  return out
end

local function render()
  if not (w.c and w.c:IsShown()) then return end
  local alerts = section == "alerts"
  w.list:SetShown(not alerts)
  w.alerts:SetShown(alerts)
  w.head:SetText(({ timers = "Cooldowns on every character", make = "What to make with your cooldowns", alerts = "Alerts" })[section])
  if alerts then
    for _, t in ipairs(w.toggles) do t:Sync() end
    return
  end
  w.list:SetData(section == "make" and makeRows() or timerRows(), true)
end
w.render = render

local function build(c)
  w.c = c
  w.head = K.Section(c, "")
  w.head:SetPoint("TOPLEFT", 0, 0)
  w.head:SetPoint("RIGHT", c, "RIGHT", 0, 0)
  w.list = K.Rows(c, { layout = TIMER_LAYOUT, rowH = 22 })
  w.list:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -26)
  w.list:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", 0, 0)

  local a = CreateFrame("Frame", nil, c)
  a:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -30)
  a:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", 0, 0)
  w.alerts = a
  local s = function() return ns.db.settings end
  local defs = {
    { "Alert when a cooldown is ready", "A message in chat, plus the options below, the moment a cooldown is ready.", "cdAlerts" },
    { "Pop-up", "A notice at the top of the screen for this character's cooldowns.", "cdToast" },
    { "Sound", "Play the ready-check sound for this character's cooldowns.", "cdSound" },
    { "Alts too", "A chat line when a cooldown is ready on another character (so you know to log in).", "cdAlts" },
  }
  w.toggles = {}
  for i, d in ipairs(defs) do
    local t = K.Toggle(a, d[1], d[2], function() return s()[d[3]] ~= false end, function(v) s()[d[3]] = v end, 520)
    t:SetPoint("TOPLEFT", a, "TOPLEFT", 0, -(i - 1) * 40)
    w.toggles[i] = t
  end
  local test = K.Button(a, "Test alert", 100, function()
    if K.Toast then K.Toast("Transmute ready", "This is what an alert looks like.", "Interface\\Icons\\Trade_Alchemy") end
    if s().cdSound ~= false and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.READY_CHECK) or 8960, "Master") end
  end, "Test alert", "Show the pop-up and play the sound.")
  test:SetPoint("TOPLEFT", a, "TOPLEFT", 0, -(#defs * 40 + 8))
  local note = K.Text(a, "small", K.C.mute)
  note:SetPoint("TOPLEFT", test, "BOTTOMLEFT", 0, -12)
  note:SetPoint("RIGHT", a, "RIGHT", 0, 0)
  note:SetWordWrap(true)
  note:SetText("Other addons can add their own timers here (StudyYield's Dedicated Study, for example) with CraftPathAPI.Cooldowns.Set.")

  -- Live countdown while shown
  local since = 0
  c:SetScript("OnUpdate", function(_, elapsed)
    since = since + (elapsed or 0)
    if since >= 1 and section == "timers" then since = 0; render() end
  end)
end

Hub.RegisterModule({
  id = "cooldowns", title = "Cooldowns", icon = "Interface\\Icons\\INV_Misc_PocketWatch_01", order = 30,
  tip = "Transmutes, Mooncloth and every other profession cooldown on all your characters.",
  sections = {
    { id = "timers", label = "Timers", icon = "Interface\\Icons\\INV_Misc_PocketWatch_01", count = function() return CD.ReadyCount() end,
      tip = "Every character's cooldowns, soonest first." },
    { id = "make", label = "What to make", icon = "Interface\\Icons\\Trade_Alchemy",
      tip = "Each cooldown craft valued at today's prices, per day of cooldown." },
    { id = "alerts", label = "Alerts", icon = "Interface\\Icons\\INV_Misc_Bell_01", tip = "When and how you're told a cooldown is ready." },
  },
  badge = function() local n = CD.ReadyCount(); return n > 0 and n or nil end,
  build = build,
  show = function(sec) section = sec or "timers"; render() end,
  refresh = function(sec) section = sec or section; render() end,
})

ns.Listen("COOLDOWNS_CHANGED", function() render() end)
