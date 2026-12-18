-- CraftPath: the shared look. Two themes: "dark" (the default, dark panels with gold) and "light" (soft grey panels,
-- near-black text, blue highlights, a clean sans-serif font with no shadows) and "dark"
-- (dark panels with gold). Flat buttons, switches, headings, figure boxes and a fast list.
-- Every tab in the CraftPath window is built from these, and other addons can use them too
-- (CraftPathAPI.Kit). Colour names are roles: "gold" is the accent (blue in the light theme).
--
-- Frames are our own (never parented to Blizzard's), so nothing here can taint the game UI.

local _, ns = ...
local K = {}
ns.Kit = K

local WHITE = "Interface\\Buttons\\WHITE8x8"

local function rgb(hex)
  return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }
end

-- Each theme: text colours as hex (also used inline), surfaces as { r, g, b, a }.
K.THEMES = {
  light = {
    hex = { gold = "0071e3", goldDim = "7fb0ea", text = "1d1d1f", strong = "000000", mute = "5e5e63", white = "1d1d1f",
      green = "1f7a35", red = "c4000f", orange = "b05000", purple = "7d3ba0", blue = "0066cc", onAccent = "ffffff",
      sub = "636366", edge = "b9b9c0", title = "1d1d1f" },
    -- Soft greys (macOS window greys), not white: easier on the eyes next to the game.
    goldLine = { 0.74, 0.74, 0.77, 1 },
    bg = { 0.886, 0.886, 0.902, 1 }, header = { 0.925, 0.925, 0.937, 1 }, panel = { 0.851, 0.851, 0.871, 1 },
    box = { 0.945, 0.945, 0.953, 1 }, button = { 0.953, 0.953, 0.961, 1 }, line = { 0.725, 0.725, 0.753, 1 },
    hover = { 0.82, 0.871, 0.953, 1 }, sel = { 0.769, 0.843, 0.953, 1 }, stripe = { 0, 0, 0, 0.04 },
    shadow = false, font = "Fonts\\ARIALN.TTF",
  },
  dark = {
    hex = { gold = "ffd24c", goldDim = "b8913a", text = "ded6c4", strong = "ffffff", mute = "8f877a", white = "ffffff",
      green = "70d670", red = "e66b5c", orange = "e6a84c", purple = "b38cf0", blue = "73b3ff", onAccent = "1a1408",
      sub = "b8913a", edge = "b8913a", title = "ffd24c" },
    goldLine = { 0.42, 0.34, 0.16, 1 },
    bg = { 0.045, 0.040, 0.034, 0.97 }, header = { 0.075, 0.063, 0.045, 1 }, panel = { 0.065, 0.058, 0.050, 1 },
    box = { 0.075, 0.066, 0.055, 1 }, button = { 0.085, 0.076, 0.062, 1 }, line = { 0.23, 0.21, 0.17, 1 },
    hover = { 0.13, 0.11, 0.075, 1 }, sel = { 0.17, 0.135, 0.07, 1 }, stripe = { 1, 1, 1, 0.018 },
    shadow = true, font = nil,
  },
}

K.C, K.HEX = {}, {}
K.theme = "dark"

-- Colour codes the older lists use, mapped to the theme (white text on a white panel would vanish).
local RECOLOR = {
  ffffd100 = "gold", ffffd24c = "gold", ffffffff = "strong", ff999999 = "mute", ff555555 = "mute", ff33ff33 = "green",
  ffff9933 = "orange", ff66ccff = "blue", ff33bbff = "blue", ffff6060 = "red", ff888888 = "mute", ffaaaaaa = "mute",
}

-- Fonts: our own font objects, so the light theme can use a plain sans-serif with no shadow.
local SIZES = { small = 12, normal = 14, large = 17, title = 21 }
-- Settings "Text size": added to every size
K.TEXT_SIZES = { { "small", "Smaller", -1 }, { "normal", "Normal", 0 }, { "large", "Larger", 1 }, { "huge", "Largest", 2 } }
local function textBump()
  local want = ns.db and ns.db.settings and ns.db.settings.textSize or "normal"
  for _, t in ipairs(K.TEXT_SIZES) do if t[1] == want then return t[3] end end
  return 0
end
local BASE = { small = "GameFontHighlightSmall", normal = "GameFontHighlight", large = "GameFontHighlightLarge", title = "GameFontNormalLarge" }
K.FONT = {}

function K.ApplyTheme(name)
  local t = K.THEMES[name] or K.THEMES.light
  K.theme = K.THEMES[name] and name or "light"
  wipe(K.HEX); wipe(K.C)
  for k, v in pairs(t.hex) do K.HEX[k] = v; K.C[k] = rgb(v) end
  for _, k in ipairs({ "goldLine", "bg", "header", "panel", "box", "button", "line", "hover", "sel", "stripe" }) do K.C[k] = t[k] end
  for size, px in pairs(SIZES) do
    local fname = "CraftPathFont_" .. size
    local obj = CreateFont and (_G[fname] or CreateFont(fname))
    if obj and obj.SetFont then
      local base = _G[BASE[size]]
      local path, _, flags = base and base.GetFont and base:GetFont()
      obj:SetFont(t.font or path or "Fonts\\FRIZQT__.TTF", px + textBump(), t.font and "" or (flags or ""))
      if obj.SetShadowOffset then obj:SetShadowOffset(t.shadow and 1 or 0, t.shadow and -1 or 0) end
      K.FONT[size] = fname
    else
      K.FONT[size] = BASE[size]
    end
  end
end
K.ApplyTheme("dark")
-- The saved choice (Settings): frames are built after login, so they all get it.
ns.On("ADDON_LOADED", function()
  if ns.db and ns.db.settings then K.ApplyTheme(ns.db.settings.look or "dark") end
end)

-- Crisp lines: the size of one screen pixel in the window's units, so borders and dividers
-- land exactly on a pixel instead of being blurred across two (or vanishing).
K.scale = 1 -- the CraftPath window's own scale (Settings "Window size")
function K.Px()
  local ok, factor = pcall(function()
    if PixelUtil and PixelUtil.GetPixelToUIUnitFactor then return PixelUtil.GetPixelToUIUnitFactor() end
    local _, h = GetPhysicalScreenSize()
    return 768 / h
  end)
  local ui = UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
  if not ok or type(factor) ~= "number" or type(ui) ~= "number" or ui <= 0 then return 1 end
  return factor / (ui * (K.scale or 1))
end

function K.Hex(color, text)
  return "|cff" .. (K.HEX[color] or color) .. tostring(text) .. "|r"
end

-- Recolor("|cffffd100Heading|r") → the theme's accent, etc. Leaves other colours alone.
function K.Recolor(text)
  if type(text) ~= "string" or K.theme == "dark" then return text end
  return (text:gsub("|c(%x%x%x%x%x%x%x%x)", function(code)
    local role = RECOLOR[code:lower()]
    return role and ("|cff" .. K.HEX[role]) or nil
  end))
end

function K.Money(c) return ns.Prices.Money(c) end

-- Sizes in tests and before layout are tables or 0; fall back to a sensible number.
function K.W(f, default) local w = f and f.GetWidth and f:GetWidth(); return (type(w) == "number" and w > 0) and w or default end
function K.H(f, default) local h = f and f.GetHeight and f:GetHeight(); return (type(h) == "number" and h > 0) and h or default end

---------------------------------------------------------------------------
-- Basics
---------------------------------------------------------------------------

function K.Skin(f, bg, border)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = K.Px() })
    f:SetBackdropColor(unpack(bg or K.C.panel))
    f:SetBackdropBorderColor(unpack(border or K.C.line))
  end
  return f
end

function K.Frame(parent, bg, border, name, kind)
  local f = CreateFrame(kind or "Frame", name, parent, "BackdropTemplate")
  return K.Skin(f, bg, border)
end

-- size: "small", "normal", "large" or "title"
function K.Text(parent, size, color, layer)
  local fs = parent:CreateFontString(nil, layer or "OVERLAY", K.FONT[size or "normal"])
  fs:SetTextColor(unpack(color or K.C.text))
  fs:SetJustifyH("LEFT")
  fs:SetWordWrap(false)
  return fs
end

function K.Fill(parent, color, layer)
  local t = parent:CreateTexture(nil, layer or "ARTWORK")
  t:SetColorTexture(unpack(color))
  return t
end

-- Gradient(texture, "HORIZONTAL" or "VERTICAL", fromColor, toColor): a two-colour fill,
-- on any client (falls back to the first colour).
function K.Gradient(t, orient, c1, c2)
  t:SetColorTexture(1, 1, 1, 1)
  local a1, a2 = c1[4] or 1, c2[4] or 1
  local ok = CreateColor and pcall(t.SetGradient, t, orient, CreateColor(c1[1], c1[2], c1[3], a1), CreateColor(c2[1], c2[2], c2[3], a2))
  if not ok and t.SetGradientAlpha then
    ok = pcall(t.SetGradientAlpha, t, orient, c1[1], c1[2], c1[3], a1, c2[1], c2[2], c2[3], a2)
  end
  if not ok then t:SetColorTexture(c1[1], c1[2], c1[3], a1) end
  return t
end

-- A colour with a new alpha: K.A(K.C.gold, 0.3)
function K.A(c, a) return { c[1], c[2], c[3], a } end

-- A line that fades out to the right, under or beside a heading.
function K.FadeLine(parent, color)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetColorTexture(1, 1, 1, 1)
  local c = color or K.C.goldLine
  local ok = CreateColor and pcall(t.SetGradient, t, "HORIZONTAL", CreateColor(c[1], c[2], c[3], 1), CreateColor(c[1], c[2], c[3], 0))
  if not ok then t:SetColorTexture(c[1], c[2], c[3], 0.8) end
  t:SetHeight(K.Px())
  return t
end

-- Tooltip: K.Tip(widget, title, lines) where lines is a string or a list of strings.
function K.Tip(widget, title, lines)
  widget.tipTitle, widget.tipLines = title, lines
  if widget.__kitTip then return end
  widget.__kitTip = true
  widget:HookScript("OnEnter", function(self)
    if not self.tipTitle then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.tipTitle, 1, 0.82, 0.3)
    local l = self.tipLines
    if type(l) == "string" then l = { l } end
    for _, line in ipairs(l or {}) do
      if line and line ~= "" then GameTooltip:AddLine(line, 1, 1, 1, true) end
    end
    GameTooltip:Show()
  end)
  widget:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------

-- K.Button(parent, label, width, onClick, tipTitle, tipLines, opts)
-- opts: { h = 22, icon = texture, tab = true (gold underline when active), small = true }
function K.Button(parent, label, w, onClick, tipTitle, tipLines, opts)
  opts = opts or {}
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(w, opts.h or 22)
  K.Skin(b, K.C.button, K.C.line)
  local fs = b:CreateFontString(nil, "OVERLAY", K.FONT.normal)
  fs:SetWordWrap(false)
  b:SetFontString(fs)
  b.label = fs
  local left = 6
  if opts.icon then
    local ic = b:CreateTexture(nil, "ARTWORK")
    ic:SetSize((opts.h or 22) - 8, (opts.h or 22) - 8)
    ic:SetPoint("LEFT", 5, 0)
    ic:SetTexture(opts.icon)
    if ic.SetTexCoord then ic:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    b.icon = ic
    left = (opts.h or 22) + 1
  end
  fs:ClearAllPoints()
  fs:SetPoint("LEFT", b, "LEFT", left, 0)
  fs:SetPoint("RIGHT", b, "RIGHT", -6, 0)
  fs:SetJustifyH(opts.icon and "LEFT" or "CENTER")
  if opts.tab then
    local u = b:CreateTexture(nil, "OVERLAY")
    u:SetColorTexture(unpack(K.C.gold))
    u:SetHeight(2)
    u:SetPoint("BOTTOMLEFT", 1, 1)
    u:SetPoint("BOTTOMRIGHT", -1, 1)
    u:Hide()
    b.underline = u
  end
  local function look(self)
    local hover = self.__hover and self:IsEnabled() ~= false
    if self.active then
      self:SetBackdropColor(unpack(K.C.sel)); self:SetBackdropBorderColor(unpack(K.C.goldDim))
      fs:SetTextColor(unpack(K.C.gold))
    else
      self:SetBackdropColor(unpack(hover and K.C.hover or K.C.button))
      self:SetBackdropBorderColor(unpack(hover and K.C.goldDim or K.C.line))
      fs:SetTextColor(unpack(self:IsEnabled() == false and K.C.mute or K.C.text))
    end
    if self.underline then self.underline:SetShown(self.active and true or false) end
  end
  b.Look = look
  function b:SetLabel(t) self:SetText(t); fs:SetText(t) end
  function b:SetActive(on) self.active = on and true or false; look(self) end
  b:SetLabel(label or "")
  b:SetScript("OnEnter", function(self) self.__hover = true; look(self) end)
  b:SetScript("OnLeave", function(self) self.__hover = false; look(self) end)
  b:SetScript("OnEnable", look)
  b:SetScript("OnDisable", look)
  b:SetScript("OnClick", function(self, button) if onClick then onClick(self, button) end end)
  if tipTitle then K.Tip(b, tipTitle, tipLines) end
  look(b)
  return b
end

-- K.Tab(parent, label, icon, onClick): a window tab (OneForAll style). The chosen tab is
-- lighter, edged in the accent colour, with a glowing line along its foot.
-- tab:SetActive(on), tab:SetLabel(text), tab:FitWidth() sizes it to its label.
function K.Tab(parent, label, icon, onClick, tipTitle, tipLines, h)
  h = h or 30
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetHeight(h)
  K.Skin(b, K.C.panel, K.C.line)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(h - 12, h - 12)
  b.icon:SetPoint("LEFT", 10, 0)
  if b.icon.SetTexCoord then b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
  b.icon:SetTexture(icon)
  b.icon:SetShown(icon ~= nil)
  local fs = K.Text(b, "normal")
  fs:SetPoint("LEFT", icon and b.icon or b, icon and "RIGHT" or "LEFT", icon and 7 or 12, 0)
  b.label = fs
  -- the glow under the chosen tab: a bright line and a soft fade up into the tab
  b.glow = b:CreateTexture(nil, "ARTWORK")
  b.glow:SetPoint("BOTTOMLEFT", 1, 1); b.glow:SetPoint("BOTTOMRIGHT", -1, 1)
  b.glow:SetHeight(h * 0.55)
  b.foot = b:CreateTexture(nil, "OVERLAY")
  b.foot:SetPoint("BOTTOMLEFT", 6, 1); b.foot:SetPoint("BOTTOMRIGHT", -6, 1)
  b.foot:SetHeight(2)
  local function look(self)
    local hover = self.__hover
    if self.active then
      self:SetBackdropColor(unpack(K.C.box)); self:SetBackdropBorderColor(unpack(K.C.gold))
      fs:SetTextColor(unpack(K.C.gold))
      K.Gradient(self.glow, "VERTICAL", K.A(K.C.gold, 0.22), K.A(K.C.gold, 0))
      self.foot:SetColorTexture(unpack(K.C.gold))
      self.glow:Show(); self.foot:Show()
      self.icon:SetDesaturated(false); self.icon:SetAlpha(1)
    else
      self:SetBackdropColor(unpack(hover and K.C.hover or K.C.panel))
      self:SetBackdropBorderColor(unpack(hover and K.C.goldDim or K.C.line))
      fs:SetTextColor(unpack(hover and K.C.strong or K.C.text))
      self.glow:Hide(); self.foot:Hide()
      self.icon:SetDesaturated(not hover); self.icon:SetAlpha(hover and 1 or 0.8)
    end
  end
  function b:SetActive(on) self.active = on and true or false; look(self) end
  function b:SetLabel(t) fs:SetText(t) end
  function b:FitWidth(min)
    local tw = fs.GetStringWidth and fs:GetStringWidth()
    if type(tw) ~= "number" or tw <= 0 then tw = 7.5 * #(fs:GetText() or "") end
    local w = math.max(min or 70, math.floor(tw + (icon and h + 14 or 24) + 0.5))
    self:SetWidth(w)
    return w
  end
  b:SetScript("OnEnter", function(self) self.__hover = true; look(self) end)
  b:SetScript("OnLeave", function(self) self.__hover = false; look(self) end)
  b:SetScript("OnClick", function(self, button) if onClick then onClick(self, button) end end)
  if tipTitle then K.Tip(b, tipTitle, tipLines) end
  b:SetLabel(label or "")
  look(b)
  return b
end

-- A square gold-edged icon button (header: search, settings, close).
function K.IconButton(parent, icon, tipTitle, tipLines, onClick, size)
  size = size or 24
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(size, size)
  K.Skin(b, K.C.button, K.C.edge)
  local t = b:CreateTexture(nil, "ARTWORK")
  t:SetPoint("TOPLEFT", 4, -4)
  t:SetPoint("BOTTOMRIGHT", -4, 4)
  t:SetTexture(icon)
  if t.SetTexCoord then t:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
  b.icon = t
  b:SetScript("OnEnter", function(self) self:SetBackdropBorderColor(unpack(K.C.gold)); self:SetBackdropColor(unpack(K.C.hover)) end)
  b:SetScript("OnLeave", function(self) self:SetBackdropBorderColor(unpack(K.C.edge)); self:SetBackdropColor(unpack(K.C.button)) end)
  b:SetScript("OnClick", function(self, button) if onClick then onClick(self, button) end end)
  if tipTitle then K.Tip(b, tipTitle, tipLines) end
  return b
end

-- A switch with a title and a line of explanation (OneForAll style).
-- get() returns the current value; set(v) stores it. Returns the row (height 32).
function K.Toggle(parent, title, desc, get, set, width)
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(width or 400, desc and 32 or 22)
  local sw = CreateFrame("Button", nil, row, "BackdropTemplate")
  sw:SetSize(34, 16)
  sw:SetPoint("TOPLEFT", 0, -2)
  K.Skin(sw, K.C.button, K.C.line)
  local knob = sw:CreateTexture(nil, "OVERLAY")
  knob:SetSize(12, 12)
  knob:SetColorTexture(unpack(K.C.mute))
  local t = K.Text(row, "normal", K.C.strong)
  t:SetPoint("TOPLEFT", sw, "TOPRIGHT", 10, 1)
  t:SetPoint("RIGHT", row, "RIGHT", 0, 0)
  t:SetText(title)
  if desc then
    local d = K.Text(row, "small", K.C.mute)
    d:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -2)
    d:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    d:SetText(desc)
  end
  function row:Sync()
    local on = get() and true or false
    knob:ClearAllPoints()
    knob:SetPoint(on and "RIGHT" or "LEFT", sw, on and "RIGHT" or "LEFT", on and -2 or 2, 0)
    knob:SetColorTexture(unpack(on and K.C.onAccent or K.C.mute))
    sw:SetBackdropColor(unpack(on and K.C.gold or K.C.button))
    sw:SetBackdropBorderColor(unpack(on and K.C.gold or K.C.line))
  end
  sw:SetScript("OnClick", function() set(not get()); row:Sync() end)
  row.switch = sw
  row:Sync()
  return row
end

-- A gold heading with a fading line to the right. Returns the row (height 18).
function K.Section(parent, text)
  local row = CreateFrame("Frame", nil, parent)
  row:SetHeight(18)
  local t = K.Text(row, "normal", K.C.title)
  t:SetPoint("LEFT", 0, 0)
  t:SetText(text)
  local line = K.FadeLine(row)
  line:SetPoint("LEFT", t, "RIGHT", 8, 0)
  line:SetPoint("RIGHT", row, "RIGHT", 0, 0)
  row.text = t
  function row:SetText(s) t:SetText(s) end
  return row
end

-- A figure box: small grey label over a large number (CraftCompass's "Total to spend").
function K.KPI(parent, label, w, tipTitle, tipLines)
  local f = K.Frame(parent, K.C.box, K.C.line)
  f:SetSize(w or 130, 42)
  local l = K.Text(f, "small", K.C.mute)
  l:SetPoint("TOPLEFT", 7, -6)
  l:SetPoint("RIGHT", f, "RIGHT", -6, 0)
  l:SetText(label)
  local v = K.Text(f, "large", K.C.gold)
  v:SetPoint("BOTTOMLEFT", 7, 6)
  v:SetPoint("RIGHT", f, "RIGHT", -6, 0)
  v:SetText("—")
  f.label, f.value = l, v
  function f:Set(text, color, highlight)
    v:SetText(text or "—")
    v:SetTextColor(unpack(K.C[color or "gold"] or K.C.gold))
    self:SetBackdropBorderColor(unpack(highlight and K.C.goldDim or K.C.line))
  end
  if tipTitle then f:EnableMouse(true); K.Tip(f, tipTitle, tipLines) end
  return f
end

-- A text box with a grey hint while empty. onEnter(text) on Enter; onChange(text) as you type.
function K.Input(parent, w, hint, onEnter, onChange)
  local e = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
  e:SetSize(w, 22)
  K.Skin(e, K.C.box, K.C.edge)
  e:SetFontObject(_G[K.FONT.normal] or ChatFontNormal or GameFontHighlight)
  e:SetTextColor(unpack(K.C.text))
  e:SetTextInsets(7, 7, 0, 0)
  e:SetAutoFocus(false)
  local h = K.Text(e, "small", K.C.mute)
  h:SetPoint("LEFT", 8, 0)
  h:SetText(hint or "")
  local function hintShown() h:SetShown((e:GetText() or "") == "" and not e:HasFocus()) end
  e:SetScript("OnEditFocusGained", hintShown)
  e:SetScript("OnEditFocusLost", hintShown)
  e:SetScript("OnTextChanged", function(self, user) hintShown(); if user and onChange then onChange(self:GetText() or "") end end)
  e:SetScript("OnEnterPressed", function(self) if onEnter then onEnter(self:GetText() or "") end; self:ClearFocus() end)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e.hint = h
  return e
end

---------------------------------------------------------------------------
-- Rows: a fast scrolling list. Only the visible rows exist, so long lists cost nothing.
--
-- list:SetData(rows) where each row is:
--   { "col 1", "col 2", ...,              text per column
--     layout = { x = {..}, w = {..}, right = {..}, base = 556 },  columns (else the list's)
--     section = "Heading",                 a gold heading row instead of columns
--     tip = { title, line, line... },      tooltip
--     icon = texture, bar = "purple",     an icon before column 1; a coloured bar at the left
--     selected = true, onClick = fn(row, button) }
-- Column positions are given for `base` pixels and stretched to the list's width.
---------------------------------------------------------------------------

local MAX_COLS = 8

function K.Rows(parent, opts)
  opts = opts or {}
  local rowH = opts.rowH or 20
  local f = CreateFrame("Frame", nil, parent)
  f:EnableMouseWheel(true)
  f.rows, f.data, f.offset = {}, {}, 0
  local track = f:CreateTexture(nil, "ARTWORK")
  track:SetColorTexture(1, 1, 1, 0.04)
  track:SetWidth(4)
  track:SetPoint("TOPRIGHT", 0, 0)
  track:SetPoint("BOTTOMRIGHT", 0, 0)
  local thumb = f:CreateTexture(nil, "OVERLAY")
  thumb:SetColorTexture(unpack(K.C.goldDim))
  thumb:SetWidth(4)

  local function visible() return math.max(1, math.floor(K.H(f, 400) / rowH)) end

  local function makeRow(i)
    local r = CreateFrame("Button", nil, f)
    r:SetHeight(rowH)
    r:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(i - 1) * rowH)
    r:SetPoint("RIGHT", f, "RIGHT", -8, 0)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.bar = r:CreateTexture(nil, "ARTWORK")
    r.bar:SetWidth(3)
    r.bar:SetPoint("TOPLEFT", 0, -1)
    r.bar:SetPoint("BOTTOMLEFT", 0, 1)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(rowH - 4, rowH - 4)
    if r.icon.SetTexCoord then r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    r.cells = {}
    for c = 1, MAX_COLS do
      local fs = r:CreateFontString(nil, "OVERLAY", K.FONT.normal)
      fs:SetWordWrap(false)
      fs:SetTextColor(unpack(K.C.text))
      r.cells[c] = fs
    end
    r.section = K.Section(r, "")
    r.section:SetPoint("LEFT", 4, -2)
    r.section:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r:SetScript("OnEnter", function(self)
      local d = self.d
      if not d or d.section then return end
      if not d.selected then self.bg:SetColorTexture(unpack(K.C.hover)) end
      local tip = d.tip
      if tip then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(tip[1] or "", 1, 0.82, 0.3)
        for k = 2, #tip do if tip[k] and tip[k] ~= "" then GameTooltip:AddLine(tip[k], 1, 1, 1, true) end end
        GameTooltip:Show()
      end
      if opts.onEnter then opts.onEnter(d, self) end
    end)
    r:SetScript("OnLeave", function(self)
      GameTooltip:Hide()
      if self.d then f.Paint(self, self.d, self.index) end
    end)
    r:SetScript("OnClick", function(self, button)
      local d = self.d
      if not d or d.section then return end
      if d.onClick then d.onClick(d, button) elseif opts.onClick then opts.onClick(d, button) end
    end)
    f.rows[i] = r
    return r
  end

  function f.Paint(r, d, index)
    if d.selected then r.bg:SetColorTexture(unpack(K.C.sel))
    elseif index % 2 == 0 and not d.section then r.bg:SetColorTexture(unpack(K.C.stripe))
    else r.bg:SetColorTexture(0, 0, 0, 0) end
    local bar = d.bar or (d.selected and "gold")
    if bar then r.bar:SetColorTexture(unpack(K.C[bar] or K.C.gold)); r.bar:Show() else r.bar:Hide() end
  end

  local function fill(r, d, index)
    r.d, r.index = d, index
    f.Paint(r, d, index)
    if d.section then
      r.section:Show(); r.section:SetText(d.section)
      for c = 1, MAX_COLS do r.cells[c]:Hide() end
      r.icon:Hide()
      return
    end
    r.section:Hide()
    local layout = d.layout or opts.layout
    local width = K.W(f, 560) - 12
    local scale = width / (layout.base or opts.base or 556)
    local shift = 0
    if d.icon then
      r.icon:SetTexture(d.icon); r.icon:ClearAllPoints()
      r.icon:SetPoint("LEFT", r, "LEFT", (layout.x[1] or 4) * scale + 2, 0)
      r.icon:Show()
      shift = rowH
    else
      r.icon:Hide()
    end
    for c = 1, MAX_COLS do
      local fs = r.cells[c]
      local text = d[c]
      if text ~= nil and text ~= "" and layout.x[c] then
        fs:ClearAllPoints()
        local x = layout.x[c] * scale + (c == 1 and shift or 0)
        fs:SetPoint("LEFT", r, "LEFT", x + 4, 0)
        fs:SetWidth(math.max(8, (layout.w[c] or 100) * scale - (c == 1 and shift or 0)))
        fs:SetJustifyH(layout.right and layout.right[c] and "RIGHT" or "LEFT")
        fs:SetText(K.Recolor(text))
        fs:SetTextColor(unpack(K.C.text))
        fs:Show()
      else
        fs:Hide()
      end
    end
  end

  function f:Render()
    local n = visible()
    local total = #self.data
    self.offset = math.max(0, math.min(self.offset, total - n))
    for i = 1, n do
      local r = self.rows[i] or makeRow(i)
      local d = self.data[self.offset + i]
      if d then fill(r, d, self.offset + i); r:Show() else r.d = nil; r:Hide() end
    end
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
    if total > n then
      local h = K.H(self, 400)
      local th = math.max(20, h * n / total)
      thumb:SetHeight(th)
      thumb:ClearAllPoints()
      thumb:SetPoint("TOPRIGHT", self, "TOPRIGHT", 0, -(h - th) * self.offset / (total - n))
      thumb:Show(); track:Show()
    else
      thumb:Hide(); track:Hide()
    end
  end

  function f:SetData(rows, keepScroll)
    self.data = rows or {}
    if not keepScroll then self.offset = 0 end
    self:Render()
  end

  function f:ScrollTo(index)
    local n = visible()
    if index <= self.offset or index > self.offset + n then self.offset = math.max(0, index - 3) end
    self:Render()
  end

  f:SetScript("OnMouseWheel", function(self, delta)
    self.offset = self.offset - delta * 3
    self:Render()
  end)
  f:SetScript("OnSizeChanged", function(self) self:Render() end)
  return f
end

---------------------------------------------------------------------------
-- A toast at the top of the screen (cooldown ready, scan done...). Hides after a few seconds.
---------------------------------------------------------------------------

local toast
function K.Toast(title, text, icon, seconds)
  if not toast then
    toast = K.Frame(UIParent, K.C.header, K.C.edge, "CraftPathToast")
    toast:SetSize(300, 52)
    toast:SetPoint("TOP", UIParent, "TOP", 0, -140)
    toast:SetFrameStrata("DIALOG")
    toast.icon = toast:CreateTexture(nil, "ARTWORK")
    toast.icon:SetSize(34, 34)
    toast.icon:SetPoint("LEFT", 9, 0)
    if toast.icon.SetTexCoord then toast.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    toast.title = K.Text(toast, "normal", K.C.gold)
    toast.title:SetPoint("TOPLEFT", toast.icon, "TOPRIGHT", 10, -2)
    toast.title:SetPoint("RIGHT", toast, "RIGHT", -10, 0)
    toast.text = K.Text(toast, "small", K.C.text)
    toast.text:SetPoint("TOPLEFT", toast.title, "BOTTOMLEFT", 0, -4)
    toast.text:SetPoint("RIGHT", toast, "RIGHT", -10, 0)
    toast:EnableMouse(true)
    toast:SetScript("OnMouseUp", function(self) self:Hide() end)
  end
  toast.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_PocketWatch_01")
  toast.title:SetText(title or "")
  toast.text:SetText(text or "")
  toast:Show()
  toast.shownAt = time()
  local at = toast.shownAt
  if C_Timer then C_Timer.After(seconds or 8, function() if toast.shownAt == at then toast:Hide() end end) end
  return toast
end

---------------------------------------------------------------------------
-- Charts: a price line over days, and bars around zero (weekday or hour patterns).
---------------------------------------------------------------------------

local function newLine(f, layer)
  if not f.CreateLine then return nil end
  local l = f:CreateLine(nil, layer or "ARTWORK")
  return l
end

-- K.LineChart(parent): chart:SetSeries(points, ref) with points = { {x, y}, ... } in order
-- (x: any number, e.g. a day), ref = a reference value drawn as a thin line (the usual price).
function K.LineChart(parent)
  local f = K.Frame(parent, K.C.box, K.C.line)
  f.segs, f.dots = {}, {}
  local PADL, PADR, PADT, PADB = 58, 10, 10, 18
  f.msg = K.Text(f, "small", K.C.mute); f.msg:SetPoint("CENTER")
  f.top = K.Text(f, "small", K.C.mute); f.top:SetPoint("TOPLEFT", 6, -PADT + 4)
  f.bottom = K.Text(f, "small", K.C.mute); f.bottom:SetPoint("BOTTOMLEFT", 6, PADB - 4)
  f.first = K.Text(f, "small", K.C.mute); f.first:SetPoint("BOTTOMLEFT", PADL, 3)
  f.last = K.Text(f, "small", K.C.mute); f.last:SetPoint("BOTTOMRIGHT", -PADR, 3); f.last:SetJustifyH("RIGHT")
  f.ref = f:CreateTexture(nil, "ARTWORK"); f.ref:SetHeight(K.Px()); f.ref:SetColorTexture(unpack(K.C.mute))
  f.refText = K.Text(f, "small", K.C.mute)
  f:SetScript("OnSizeChanged", function(self)
    local a = self.drawn
    if a then self:SetSeries(a[1], a[2], a[3], a[4]) end
  end)
  function f:SetSeries(points, ref, fmtY, fmtX)
    self.drawn = { points, ref, fmtY, fmtX }
    for _, s in ipairs(self.segs) do s:Hide() end
    for _, d in ipairs(self.dots) do d:Hide() end
    self.ref:Hide(); self.refText:Hide()
    fmtY = fmtY or K.Money
    if not points or #points < 2 then
      self.msg:SetText(#(points or {}) == 1 and "One day of prices so far." or "No price history yet.")
      self.msg:Show(); self.top:SetText(""); self.bottom:SetText(""); self.first:SetText(""); self.last:SetText("")
      return
    end
    self.msg:Hide()
    local W, H = K.W(self, 600), K.H(self, 160)
    local minX, maxX, minY, maxY = points[1][1], points[#points][1], math.huge, 0
    for _, p in ipairs(points) do minY = math.min(minY, p[2]); maxY = math.max(maxY, p[2]) end
    if ref then minY = math.min(minY, ref); maxY = math.max(maxY, ref) end
    local span = math.max(1, maxY - minY)
    minY, maxY = math.max(0, minY - span * 0.08), maxY + span * 0.08
    local function X(x) return PADL + (W - PADL - PADR) * (maxX == minX and 0.5 or (x - minX) / (maxX - minX)) end
    local function Y(y) return PADB + (H - PADT - PADB) * (y - minY) / (maxY - minY) end
    self.top:SetText(fmtY(maxY)); self.bottom:SetText(fmtY(minY))
    self.first:SetText(fmtX and fmtX(minX) or ""); self.last:SetText(fmtX and fmtX(maxX) or "")
    if ref then
      self.ref:ClearAllPoints()
      self.ref:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", PADL, Y(ref))
      self.ref:SetPoint("BOTTOMRIGHT", self, "BOTTOMLEFT", W - PADR, Y(ref))
      self.ref:Show()
      self.refText:ClearAllPoints(); self.refText:SetPoint("BOTTOMRIGHT", self, "BOTTOMLEFT", W - PADR, Y(ref) + 2)
      self.refText:SetText("usual"); self.refText:Show()
    end
    for i, p in ipairs(points) do
      if i > 1 then
        local s = self.segs[i - 1] or newLine(self)
        if s then
          self.segs[i - 1] = s
          if s.SetThickness then s:SetThickness(2) end
          s:SetColorTexture(unpack(K.C.gold))
          s:SetStartPoint("BOTTOMLEFT", self, X(points[i - 1][1]), Y(points[i - 1][2]))
          s:SetEndPoint("BOTTOMLEFT", self, X(p[1]), Y(p[2]))
          s:Show()
        end
      end
      local d = self.dots[i] or self:CreateTexture(nil, "OVERLAY")
      self.dots[i] = d
      d:SetSize(4, 4)
      d:SetColorTexture(unpack(K.C.gold))
      d:ClearAllPoints()
      d:SetPoint("CENTER", self, "BOTTOMLEFT", X(p[1]), Y(p[2]))
      d:Show()
    end
  end
  return f
end

-- K.BarChart(parent): chart:SetValues(values, labels) with values[i] = a fraction around 0
-- (-0.08 = 8% cheaper than usual), or nil. Below zero is green (cheaper), above red.
function K.BarChart(parent)
  local f = K.Frame(parent, K.C.box, K.C.line)
  f.bars, f.texts = {}, {}
  f.msg = K.Text(f, "small", K.C.mute); f.msg:SetPoint("CENTER")
  f.zero = f:CreateTexture(nil, "ARTWORK"); f.zero:SetHeight(K.Px()); f.zero:SetColorTexture(unpack(K.C.line))
  function f:SetValues(values, labels, empty)
    self.drawn = { values, labels, empty }
    local W, H = K.W(self, 240), K.H(self, 100)
    local n, max = #labels, 0.05
    local any = false
    for i = 1, n do if values[i] then any = true; max = math.max(max, math.abs(values[i])) end end
    self.msg:SetShown(not any)
    self.msg:SetText(empty or "Not enough prices yet.")
    local mid = (H - 14) / 2 + 14
    self.zero:ClearAllPoints()
    self.zero:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", 6, mid)
    self.zero:SetPoint("BOTTOMRIGHT", self, "BOTTOMLEFT", W - 6, mid)
    local slot = (W - 12) / n
    for i = 1, n do
      local b = self.bars[i] or self:CreateTexture(nil, "ARTWORK")
      self.bars[i] = b
      local t = self.texts[i] or K.Text(self, "small", K.C.mute)
      self.texts[i] = t
      t:ClearAllPoints(); t:SetPoint("BOTTOM", self, "BOTTOMLEFT", 6 + slot * (i - 0.5), 2)
      t:SetText(labels[i])
      local v = values[i]
      if v and any then
        local h = math.max(1, math.abs(v) / max * ((H - 14) / 2 - 6))
        b:SetColorTexture(unpack(v < 0 and K.C.green or K.C.red))
        b:SetSize(math.max(3, slot * 0.6), h)
        b:ClearAllPoints()
        b:SetPoint(v < 0 and "TOP" or "BOTTOM", self, "BOTTOMLEFT", 6 + slot * (i - 0.5), mid)
        b:Show()
      else
        b:Hide()
      end
    end
  end
  -- Drawn to the frame's size: draw again when the window is resized.
  f:SetScript("OnSizeChanged", function(self)
    local a = self.drawn
    if a then self:SetValues(a[1], a[2], a[3]) end
  end)
  return f
end
