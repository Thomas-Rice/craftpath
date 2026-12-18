-- CraftPath: the main window. A header, a row of tabs (one per module), a list of sections
-- on the left, the module's content, and a status bar. Modules add themselves with
-- Hub.RegisterModule (CraftPathAPI.Hub.RegisterModule from another addon):
--
--   CraftPathAPI.Hub.RegisterModule({
--     id = "profit", title = "Profit", icon = "Interface\\Icons\\INV_Misc_Coin_02", order = 50,
--     sections = { { id = "today", label = "Craft today", count = function() return 3 end } },  -- optional
--     build = function(content) ... end,         -- once, the first time it's shown
--     show = function(sectionId, content) ... end, -- every time it's shown or a section is picked
--     iconOnly = true (a tab with just its icon), hide = function() end, badge = function() return 2 end, status = function() return "..." end,
--     search = function(text) end,               -- the header's search box goes to this module
--   })

local _, ns = ...
local K = ns.Kit
local Hub = { modules = {}, order = {} }
ns.Hub = Hub

local HEADER_H, TABS_H, FOOTER_H, SIDEBAR_W = 62, 32, 22, 186
local DEFAULT_W, DEFAULT_H, MIN_W, MIN_H = 940, 620, 780, 480
local frame, header, tabBar, sidebar, body, footer
local tabButtons, sideButtons, contents = {}, {}, {}
local current, currentSection = nil, {}

local function db()
  ns.db.hub = ns.db.hub or {}
  return ns.db.hub
end

---------------------------------------------------------------------------
-- Modules
---------------------------------------------------------------------------

function Hub.RegisterModule(def)
  assert(type(def) == "table" and def.id and def.title, "CraftPath Hub.RegisterModule needs id and title")
  if Hub.modules[def.id] then
    for i, m in ipairs(Hub.order) do if m.id == def.id then table.remove(Hub.order, i) break end end
  end
  def.order = def.order or 50
  Hub.modules[def.id] = def
  table.insert(Hub.order, def)
  table.sort(Hub.order, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.id < b.id end)
  if frame then Hub.BuildTabs() end
  return def
end

function Hub.Module(id) return Hub.modules[id] end
function Hub.IsShown() return frame and frame:IsShown() or false end
function Hub.Current() return current, current and currentSection[current] end
function Hub.Frame() return frame end

---------------------------------------------------------------------------
-- Status bar: where the prices come from, or a module's own line.
---------------------------------------------------------------------------

local function clockText(t)
  if not t then return nil end
  local age = time() - t
  if age < 86400 and date then return date("%H:%M", t) end
  if date then return date("%a %H:%M", t) end
  return tostring(t)
end

function Hub.SetStatus(text)
  if footer then footer.left:SetText(text or "") end
end

function Hub.DefaultStatus()
  local st = ns.PriceStatus()
  local parts = {}
  local scan = clockText(st.lastFullScan)
  parts[#parts + 1] = scan and ("Your full scan " .. scan) or "No full scan yet"
  if st.tsm then parts[#parts + 1] = "TSM prices on" end
  if ns.Market and ns.Market.SourceText then
    local m = ns.Market.SourceText()
    if m then parts[#parts + 1] = m end
  end
  return K.Hex("green", "■ ") .. table.concat(parts, "  ·  ")
end

function Hub.RefreshStatus()
  if not footer then return end
  local m = current and Hub.modules[current]
  local text = m and m.status and m.status()
  footer.left:SetText(text or Hub.DefaultStatus())
end

---------------------------------------------------------------------------
-- Tabs and sections
---------------------------------------------------------------------------

local function tabLabel(m)
  local badge = m.badge and m.badge()
  if badge and badge ~= 0 and badge ~= "" then
    return m.title .. "  " .. K.Hex(type(badge) == "number" and "green" or "gold", badge)
  end
  return m.title
end

function Hub.BuildTabs()
  for _, b in pairs(tabButtons) do b:Hide() end
  local x = 0
  for _, m in ipairs(Hub.order) do
    local b = tabButtons[m.id]
    if not b then
      b = K.Tab(tabBar, m.title, m.icon, function() Hub.Select(m.id) end, m.title, m.tip, TABS_H)
      tabButtons[m.id] = b
    end
    local w
    if m.iconOnly then
      b:SetLabel("")
      b.icon:ClearAllPoints(); b.icon:SetPoint("CENTER")
      w = TABS_H + 8
      b:SetWidth(w)
    else
      b:SetLabel(tabLabel(m))
      w = b:FitWidth(84)
    end
    b:ClearAllPoints()
    b:SetPoint("BOTTOMLEFT", tabBar, "BOTTOMLEFT", x, 0)
    b:SetActive(m.id == current)
    b:Show()
    x = x + w + 5
  end
end

local function sectionCount(s)
  local ok, n = pcall(function() return s.count and s.count() end)
  if ok and n and n ~= 0 and n ~= "" then return tostring(n) end
  return ""
end

local function buildSidebar(m)
  for _, b in ipairs(sideButtons) do b:Hide() end
  if not m.sections or #m.sections == 0 then
    sidebar:Hide()
    body:ClearAllPoints()
    body:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -(HEADER_H + TABS_H + 14))
    body:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -10, FOOTER_H + 6)
    return
  end
  sidebar:Show()
  body:ClearAllPoints()
  body:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 10, 0)
  body:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -10, FOOTER_H + 6)
  sidebar.icon:SetTexture(m.icon)
  sidebar.title:SetText(m.title)
  local sel = currentSection[m.id] or m.sections[1].id
  for i, s in ipairs(m.sections) do
    local b = sideButtons[i]
    if not b then
      b = CreateFrame("Button", nil, sidebar)
      b:SetHeight(28)
      b.bg = b:CreateTexture(nil, "BACKGROUND"); b.bg:SetAllPoints()
      b.bar = b:CreateTexture(nil, "ARTWORK"); b.bar:SetWidth(3)
      b.bar:SetPoint("TOPLEFT"); b.bar:SetPoint("BOTTOMLEFT")
      b.bar:SetColorTexture(unpack(K.C.gold))
      b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetSize(20, 20); b.icon:SetPoint("LEFT", 9, 0)
      if b.icon.SetTexCoord then b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
      b.text = K.Text(b, "normal"); b.text:SetPoint("LEFT", b.icon, "RIGHT", 8, 0); b.text:SetPoint("RIGHT", b, "RIGHT", -36, 0)
      b.count = K.Text(b, "small", K.C.mute); b.count:SetPoint("RIGHT", -9, 0); b.count:SetJustifyH("RIGHT")
      b:SetScript("OnEnter", function(self)
        if not self.on then K.Gradient(self.bg, "HORIZONTAL", K.A(K.C.gold, 0.10), K.A(K.C.gold, 0.02)) end
      end)
      b:SetScript("OnLeave", function(self) if not self.on then self.bg:SetColorTexture(0, 0, 0, 0) end end)
      sideButtons[i] = b
    end
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 6, -48 - (i - 1) * 30)
    b:SetPoint("RIGHT", sidebar, "RIGHT", -6, 0)
    b.icon:SetTexture(s.icon or m.icon)
    b.text:SetText(s.label)
    b.count:SetText(sectionCount(s))
    b.on = s.id == sel
    if b.on then
      K.Gradient(b.bg, "HORIZONTAL", K.A(K.C.gold, 0.22), K.A(K.C.gold, 0.03))
    else
      b.bg:SetColorTexture(0, 0, 0, 0)
    end
    b.bar:SetShown(b.on)
    b.text:SetTextColor(unpack(b.on and K.C.gold or K.C.text))
    b:SetScript("OnClick", function() Hub.Select(m.id, s.id) end)
    if s.tip then K.Tip(b, s.label, s.tip) end
    b:Show()
  end
end

-- Select(moduleId [, sectionId]): show a module (and one of its sections).
function Hub.Select(id, section)
  local m = Hub.modules[id] or Hub.order[1]
  if not m or not frame then return end
  if current and current ~= m.id then
    local old = Hub.modules[current]
    if old and old.hide then pcall(old.hide) end
    if contents[current] then contents[current]:Hide() end
  end
  current = m.id
  if section then currentSection[m.id] = section end
  if m.sections and #m.sections > 0 and not currentSection[m.id] then currentSection[m.id] = m.sections[1].id end
  db().tab, db().sections = current, currentSection
  buildSidebar(m)
  local c = contents[m.id]
  if not c then
    c = CreateFrame("Frame", nil, body)
    c:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    c:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
    contents[m.id] = c
    if m.build then
      local ok, err = pcall(m.build, c, Hub)
      if not ok then geterrorhandler()(err) end
    end
  end
  c:Show()
  if m.show then
    local ok, err = xpcall(function() return m.show(currentSection[m.id], c) end, debugstack and function(e) return e .. "\n" .. debugstack(2) end or (debug and debug.traceback) or tostring)
    if not ok then geterrorhandler()(err) end
  end
  Hub.BuildTabs()
  Hub.RefreshStatus()
end

-- Refresh(): counts, badges and the status bar; and the shown module if it has refresh().
function Hub.Refresh()
  if not (frame and frame:IsShown()) then return end
  Hub.BuildTabs()
  local m = current and Hub.modules[current]
  if m then
    if m.sections then
      for i, s in ipairs(m.sections) do if sideButtons[i] then sideButtons[i].count:SetText(sectionCount(s)) end end
    end
    if m.refresh then pcall(m.refresh, currentSection[m.id], contents[m.id]) end
  end
  Hub.RefreshStatus()
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local function savedSize()
  local d = db()
  return math.max(MIN_W, d.w or DEFAULT_W), math.max(MIN_H, d.h or DEFAULT_H)
end

local function create()
  currentSection = db().sections or currentSection
  -- Settings "Window size": set first, so borders come out one screen pixel wide
  K.scale = (ns.db.settings and ns.db.settings.hubScale) or 1
  frame = K.Frame(UIParent, K.C.bg, K.C.edge, "CraftPathHub")
  frame:SetScale(K.scale)
  frame:SetSize(savedSize())
  frame:SetPoint("CENTER")
  frame:SetFrameStrata("HIGH")
  frame:SetToplevel(true)
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:SetResizable(true)
  if frame.SetResizeBounds then frame:SetResizeBounds(MIN_W, MIN_H, 1600, 1100)
  elseif frame.SetMinResize then frame:SetMinResize(MIN_W, MIN_H) end
  frame:EnableMouse(true)
  tinsert(UISpecialFrames, "CraftPathHub")

  -- Header: emblem, title, icon buttons. Drag it to move the window.
  header = K.Frame(frame, K.C.header, K.C.line)
  header:SetPoint("TOPLEFT", 1, -1)
  header:SetPoint("TOPRIGHT", -1, -1)
  header:SetHeight(HEADER_H)
  header.layoutChrome = true
  header:EnableMouse(true)
  header:RegisterForDrag("LeftButton")
  header:SetScript("OnDragStart", function() frame:StartMoving() end)
  header:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)
  -- a wash of the accent colour from the left, and a bright line along the foot
  local tint = header:CreateTexture(nil, "BACKGROUND", nil, 2)
  tint:SetPoint("TOPLEFT", 1, -1); tint:SetPoint("BOTTOMRIGHT", -1, 1)
  K.Gradient(tint, "HORIZONTAL", K.A(K.C.gold, 0.16), K.A(K.C.gold, 0))
  local foot = K.FadeLine(header, K.C.gold)
  foot:SetHeight(2)
  foot:SetPoint("BOTTOMLEFT", 1, 0); foot:SetPoint("BOTTOMRIGHT", -1, 0)
  -- round emblem in an accent ring
  local ring = CreateFrame("Frame", nil, header)
  ring:SetSize(44, 44)
  ring:SetPoint("LEFT", 12, 0)
  local function round(t)
    if ring.CreateMaskTexture and t.AddMaskTexture then
      local m = ring:CreateMaskTexture()
      m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
      m:SetAllPoints(t)
      t:AddMaskTexture(m)
    end
  end
  local disc = ring:CreateTexture(nil, "BACKGROUND")
  disc:SetAllPoints()
  disc:SetColorTexture(unpack(K.C.gold))
  round(disc)
  local emblem = ring:CreateTexture(nil, "ARTWORK")
  emblem:SetPoint("TOPLEFT", 2.5, -2.5)
  emblem:SetPoint("BOTTOMRIGHT", -2.5, 2.5)
  emblem:SetTexture("Interface\\Icons\\Trade_Engineering")
  if emblem.SetTexCoord then emblem:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
  round(emblem)
  local title = K.Text(header, "title", K.C.title)
  title:SetPoint("TOPLEFT", ring, "TOPRIGHT", 12, -2)
  title:SetText("CraftPath")
  local sub = K.Text(header, "small", K.C.sub)
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
  sub:SetText("FOREVER PROFESSIONS")

  local close = K.IconButton(header, "Interface\\Buttons\\UI-StopButton", "Close", nil, function() frame:Hide() end)
  close:SetPoint("RIGHT", -12, 0)
  local settings = K.IconButton(header, "Interface\\Icons\\INV_Misc_Gear_01", "Settings", "Alerts, the window, and every module's options.",
    function() Hub.Select("settings") end)
  settings:SetPoint("RIGHT", close, "LEFT", -6, 0)
  local search = K.Input(header, 220, "Look up any item…", function(text)
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return end
    local target = Hub.modules.market or Hub.modules[current]
    if target and target.search then
      if target.id ~= current then Hub.Select(target.id) end
      target.search(text)
    end
  end)
  search:SetPoint("RIGHT", settings, "LEFT", -12, 0)
  K.Tip(search, "Look up an item", "Type an item's name and press Enter: its prices, history and when to buy or sell it.")
  Hub.searchBox = search

  -- Tabs
  tabBar = CreateFrame("Frame", nil, frame)
  tabBar:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 9, -8)
  tabBar:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", -9, -8)
  tabBar:SetHeight(TABS_H)
  local tabLine = K.Fill(frame, K.C.line)
  tabLine:SetHeight(K.Px())
  tabLine:SetPoint("TOPLEFT", tabBar, "BOTTOMLEFT", -9, 0)
  tabLine:SetPoint("TOPRIGHT", tabBar, "BOTTOMRIGHT", 9, 0)

  -- Sections on the left
  sidebar = K.Frame(frame, K.C.panel, K.C.line)
  sidebar:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -(HEADER_H + TABS_H + 14))
  sidebar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 10, FOOTER_H + 6)
  sidebar:SetWidth(SIDEBAR_W)
  sidebar.icon = sidebar:CreateTexture(nil, "ARTWORK")
  sidebar.icon:SetSize(28, 28)
  sidebar.icon:SetPoint("TOPLEFT", 10, -9)
  if sidebar.icon.SetTexCoord then sidebar.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
  sidebar.title = K.Text(sidebar, "large", K.C.gold)
  sidebar.title:SetPoint("LEFT", sidebar.icon, "RIGHT", 8, 0)
  sidebar.title:SetPoint("RIGHT", sidebar, "RIGHT", -8, 0)
  local sideLine = K.FadeLine(sidebar)
  sideLine:SetPoint("TOPLEFT", 8, -42)
  sideLine:SetPoint("TOPRIGHT", -8, -42)

  body = CreateFrame("Frame", nil, frame)
  body:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 10, 0)
  body:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -10, FOOTER_H + 6)

  -- Status bar and resize grip
  footer = K.Frame(frame, K.C.header, K.C.line)
  footer:SetPoint("BOTTOMLEFT", 1, 1)
  footer:SetPoint("BOTTOMRIGHT", -1, 1)
  footer:SetHeight(FOOTER_H)
  footer.layoutChrome = true
  footer.left = K.Text(footer, "small", K.C.text)
  footer.left:SetPoint("LEFT", 10, 0)
  footer.left:SetPoint("RIGHT", footer, "RIGHT", -120, 0)
  footer.right = K.Text(footer, "small", K.C.mute)
  footer.right:SetPoint("RIGHT", -26, 0)
  footer.right:SetJustifyH("RIGHT")
  footer.right:SetText("v" .. tostring(ns.version))
  local grip = CreateFrame("Button", nil, frame)
  grip:SetSize(16, 16)
  grip.layoutChrome = true
  grip:SetPoint("BOTTOMRIGHT", -2, 2)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function()
    frame:StopMovingOrSizing()
    db().w, db().h = K.W(frame, DEFAULT_W), K.H(frame, DEFAULT_H)
  end)

  frame:SetScript("OnShow", function()
    Hub.Select(current or db().tab or (Hub.order[1] and Hub.order[1].id))
  end)
  frame:SetScript("OnHide", function()
    local m = current and Hub.modules[current]
    if m and m.hide then pcall(m.hide) end
  end)
  -- Badges and the status bar keep up while open (cooldowns count down, scans finish).
  local since = 0
  frame:SetScript("OnUpdate", function(_, elapsed)
    since = since + (elapsed or 0)
    if since < 5 then return end
    since = 0
    Hub.BuildTabs()
    Hub.RefreshStatus()
  end)
  frame:Hide()
  Hub.BuildTabs()
end

-- Open([moduleId [, sectionId]]): show the window, optionally at a module.
function Hub.Open(id, section)
  if not ns.db then return end
  if not frame then create() end
  if frame:IsShown() then
    Hub.Select(id or current, section)
  else
    -- OnShow selects the saved tab; point it at the one asked for first
    if id then
      if section then currentSection[id] = section end
      if current and current ~= id then
        local old = Hub.modules[current]
        if old and old.hide then pcall(old.hide) end
        if contents[current] then contents[current]:Hide() end
      end
      current = id
    end
    frame:Show()
  end
end

function Hub.Toggle(id, section)
  if not ns.db then return end
  if not frame then create() end
  if frame:IsShown() and (not id or id == current) then frame:Hide() else Hub.Open(id, section) end
end

-- Put the window beside another frame (the auction house).
function Hub.DockTo(other)
  if not frame then create() end
  if other then
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", other, "TOPRIGHT", 4, 0)
  end
end

function Hub.Close() if frame then frame:Hide() end end

-- SetScale(1.1): the window's size (Settings). Borders sharpen fully after a reload.
function Hub.SetScale(v)
  ns.db.settings.hubScale = v
  K.scale = v
  if frame then frame:SetScale(v) end
end

---------------------------------------------------------------------------
-- Minimap button (drag it around the minimap; right-click for settings)
---------------------------------------------------------------------------

local function placeMini(b)
  local angle = math.rad(db().mini or 210)
  b:ClearAllPoints()
  b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * 80, math.sin(angle) * 80)
end

function Hub.MinimapButton()
  if not Minimap or Hub.mini or db().hideMini then return Hub.mini end
  local b = CreateFrame("Button", "CraftPathMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  local icon = b:CreateTexture(nil, "BACKGROUND")
  icon:SetSize(20, 20)
  icon:SetPoint("TOPLEFT", 7, -5)
  icon:SetTexture("Interface\\Icons\\Trade_Engineering")
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  b:SetScript("OnClick", function(_, button)
    if button == "RightButton" then Hub.Open("settings") else Hub.Toggle() end
  end)
  b:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local px, py = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      if type(mx) == "number" and type(px) == "number" then
        db().mini = math.deg(math.atan2(py / scale - my, px / scale - mx))
        placeMini(self)
      end
    end)
  end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  K.Tip(b, "CraftPath", { "Left-click: open or close", "Right-click: settings", "Drag: move this button" })
  placeMini(b)
  Hub.mini = b
  return b
end

ns.On("PLAYER_LOGIN", function()
  if ns.db then pcall(Hub.MinimapButton) end
end)
-- Keep counts fresh while the window is open
for _, ev in ipairs({ "COOLDOWNS_CHANGED", "PRICES_UPDATED", "SCAN_STATUS", "MARKET_DATA", "PLAN_UPDATED" }) do
  ns.Listen(ev, function() Hub.Refresh() end)
end
