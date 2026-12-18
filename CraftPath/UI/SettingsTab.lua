-- CraftPath window, Settings tab: the look, the minimap button, the levelling helpers, and the
-- modules plugged into the window.

local _, ns = ...
local K = ns.Kit
local Hub = ns.Hub

local w = {}
local section = "general"

local function s() return ns.db.settings end

local function toggles(parent, defs)
  local list = {}
  for i, d in ipairs(defs) do
    local t = K.Toggle(parent, d[1], d[2], d[3], d[4], 560)
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(i - 1) * 40)
    list[i] = t
  end
  return list
end

local function page(c)
  local f = CreateFrame("Frame", nil, c)
  f:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -30)
  f:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", 0, 0)
  f:Hide()
  return f
end

local function build(c)
  w.c = c
  w.head = K.Section(c, "")
  w.head:SetPoint("TOPLEFT", 0, 0)
  w.head:SetPoint("RIGHT", c, "RIGHT", 0, 0)
  w.pages = {}

  -- General
  local g = page(c)
  w.pages.general = g
  local tl = K.Text(g, "normal", K.C.strong)
  tl:SetPoint("TOPLEFT", 0, 0)
  tl:SetText("Theme")
  local light = K.Button(g, "Light", 90, function() s().theme = "light"; w.sync() end, "Light", "Soft grey panels, dark text, blue highlights.")
  light:SetPoint("TOPLEFT", 0, -20)
  local dark = K.Button(g, "Dark & gold", 110, function() s().theme = "dark"; w.sync() end, "Dark & gold", "Dark panels with gold, like the game's own windows.")
  dark:SetPoint("LEFT", light, "RIGHT", 4, 0)
  local reload = K.Button(g, "Reload to apply", 130, function() if ReloadUI then ReloadUI() end end, "Reload", "The theme changes when the interface reloads.")
  reload:SetPoint("LEFT", dark, "RIGHT", 12, 0)
  w.light, w.dark, w.reload = light, dark, reload

  -- Window size and text size: bigger is sharper (more screen pixels per letter)
  local sl = K.Text(g, "normal", K.C.strong)
  sl:SetPoint("TOPLEFT", 0, -56)
  sl:SetText("Window size")
  w.scales = {}
  local prev
  for _, v in ipairs({ 0.9, 1, 1.1, 1.25, 1.4 }) do
    local b = K.Button(g, math.floor(v * 100 + 0.5) .. "%", 62, function() Hub.SetScale(v); w.sync() end,
      "Window size", "The whole CraftPath window, bigger or smaller. Bigger is also sharper if your interface scale is small.")
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 0, -76) end
    b.value, prev = v, b
    w.scales[#w.scales + 1] = b
  end
  local tl2 = K.Text(g, "normal", K.C.strong)
  tl2:SetPoint("TOPLEFT", 0, -112)
  tl2:SetText("Text size")
  w.texts = {}
  prev = nil
  for _, t in ipairs(K.TEXT_SIZES) do
    local b = K.Button(g, t[2], 80, function()
      s().textSize = t[1]
      K.ApplyTheme(K.theme)
      w.sync()
      Hub.Refresh()
    end, "Text size", "Text in the CraftPath window. Long names are cut with ... if they no longer fit.")
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 0, -132) end
    b.value, prev = t[1], b
    w.texts[#w.texts + 1] = b
  end

  local holder = CreateFrame("Frame", nil, g)
  holder:SetPoint("TOPLEFT", 0, -172)
  holder:SetPoint("RIGHT", g, "RIGHT", 0, 0)
  holder:SetHeight(200)
  w.general = toggles(holder, {
    { "Minimap button", "Left-click opens CraftPath, right-click opens these settings. Takes effect after a reload.",
      function() return not (ns.db.hub and ns.db.hub.hideMini) end,
      function(v) ns.db.hub = ns.db.hub or {}; ns.db.hub.hideMini = not v or nil end },
    { "Item tooltips", "CraftPath's lines on item tooltips: price, usual price and when it's cheapest.",
      function() return s().tooltip ~= false end, function(v) s().tooltip = v end },
    { "Crafting helper", "A panel beside the profession window: the next step of your route and what's missing.",
      function() return s().craftHelper end, function(v) s().craftHelper = v; if ns.CraftHelper then ns.CraftHelper.Update() end end },
    { "Mark items in bags", "Mark materials you need for your route in your bags and bank.",
      function() return s().markBags end, function(v) s().markBags = v end },
  })

  -- Modules and API
  local m = page(c)
  w.pages.modules = m
  w.modList = K.Rows(m, { layout = { base = 720, x = { 4, 200, 320 }, w = { 190, 110, 390 }, right = {} }, rowH = 22 })
  w.modList:SetPoint("TOPLEFT", 0, 0)
  w.modList:SetPoint("BOTTOMRIGHT", 0, 0)

  function w.sync()
    w.light:SetActive((s().theme or "light") == "light")
    w.dark:SetActive(s().theme == "dark")
    w.reload:SetShown((s().theme or "light") ~= K.theme)
    for _, b in ipairs(w.scales) do b:SetActive(math.abs((s().hubScale or 1) - b.value) < 0.01) end
    for _, b in ipairs(w.texts) do b:SetActive((s().textSize or "normal") == b.value) end
    for _, t in ipairs(w.general) do t:Sync() end
  end
end

local function modulesRows()
  local out = { { section = "Tabs in this window" } }
  for _, m in ipairs(Hub.order) do
    out[#out + 1] = { m.title, K.Hex("mute", m.id), K.Hex("mute", m.tip or ""), icon = m.icon }
  end
  out[#out + 1] = { section = "Addons using CraftPath's core" }
  local known = { "Prophet", "AltStock", "StudyYield", "SupplyRun", "BargainHunter", "ReelProfit" }
  for _, a in ipairs(known) do
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(a)
    out[#out + 1] = { a, loaded and K.Hex("green", "loaded") or K.Hex("mute", "not loaded") }
  end
  out[#out + 1] = { section = "For addon authors" }
  out[#out + 1] = { "CraftPathAPI", K.Hex("mute", "API version " .. tostring(ns.API_VERSION)),
    K.Hex("mute", "Prices, holdings, characters, cooldowns, events and tabs. See docs/API.md.") }
  return out
end

Hub.RegisterModule({
  id = "settings", title = "Settings", icon = "Interface\\Icons\\INV_Misc_Gear_01", order = 99, iconOnly = true,
  sections = {
    { id = "general", label = "General", icon = "Interface\\Icons\\INV_Misc_Gear_01" },
    { id = "alerts", label = "Cooldown alerts", icon = "Interface\\Icons\\INV_Misc_PocketWatch_01" },
    { id = "modules", label = "Modules", icon = "Interface\\Icons\\INV_Misc_EngGizmos_20" },
  },
  build = build,
  show = function(sec)
    section = sec or "general"
    if section == "alerts" then Hub.Select("cooldowns", "alerts"); return end
    for id, p in pairs(w.pages) do p:SetShown(id == section) end
    w.head:SetText(section == "modules" and "Modules" or "General")
    if section == "modules" then w.modList:SetData(modulesRows()) else w.sync() end
  end,
})
