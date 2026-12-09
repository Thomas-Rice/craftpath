-- Prophet Timing: when in the day and week each material is usually cheapest.
-- Opens with /prophet timing and the Timing button in Profits. CraftPath's Core/Timing.lua
-- records the prices; this only draws them.
--
-- Left: "All materials" and every material with prices, cheapest-pattern first (search box
-- on top). Right: the best and worst time to buy, a 24-hour chart and a day-of-week chart
-- (green bars: cheaper than usual, red: dearer), and the last two weeks of prices.

local ns = CraftPathAPI
ns.TimingUI = {}
local UI = ns.TimingUI
local Timing = ns.Timing

local W, H = 660, 500
local LIST_W, ROW_H, ROWS = 220, 18, 21
local CHART_X, CHART_W = 248, 390
local ALL = "All materials"
local DAY_ORDER = { 2, 3, 4, 5, 6, 7, 1 } -- Monday first

local frame, widgets = nil, {}
local rows, hourBars, dayBars, dots = {}, {}, {}, {}
local selected, filter, offset, entries = ALL, "", 0, {}

local Money = function(c) return ns.Prices.Money(c) end

local GREEN, RED, GREY = { 0.2, 0.8, 0.2 }, { 0.9, 0.3, 0.25 }, { 0.5, 0.5, 0.5 }

local function addTip(widget, title, body)
  widget:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(title)
    if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Every material with prices noted, those with a clear cheap time first.
local function buildEntries()
  entries = { { name = ALL } }
  local list = {}
  for name in pairs((ns.db and ns.db.timing) or {}) do
    if filter == "" or name:lower():find(filter, 1, true) then
      local b, p = Timing.Best(name)
      list[#list + 1] = { name = name, best = b, n = p and p.n or 0 }
    end
  end
  table.sort(list, function(a, b)
    if (a.best ~= nil) ~= (b.best ~= nil) then return a.best ~= nil end
    if a.best and b.best and a.best.best.pct ~= b.best.best.pct then return a.best.best.pct < b.best.best.pct end
    if a.n ~= b.n then return a.n > b.n end
    return a.name < b.name
  end)
  for _, e in ipairs(list) do entries[#entries + 1] = e end
end

local function colour(pct)
  if pct <= -0.02 then return GREEN elseif pct >= 0.02 then return RED end
  return GREY
end

-- Bars around a middle line: below for cheaper, above for dearer. values[i] = pct or nil.
local function drawBars(bars, values, x, y, w, h, scale)
  local n = #bars
  local bw = w / n
  for i, bar in ipairs(bars) do
    local pct = values[i]
    if pct then
      local len = math.max(1, math.min(1, math.abs(pct) / scale) * (h / 2))
      local c = colour(pct)
      bar:SetColorTexture(c[1], c[2], c[3], 0.9)
      bar:ClearAllPoints()
      bar:SetSize(math.max(2, bw - 3), len)
      if pct < 0 then
        bar:SetPoint("TOPLEFT", frame, "TOPLEFT", x + (i - 1) * bw, y - h / 2)
      else
        bar:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", x + (i - 1) * bw, y - h / 2)
      end
      bar:Show()
    else
      bar:Hide()
    end
  end
end

local function makeBars(list, n, label, tipFor)
  for i = 1, n do
    local hit = CreateFrame("Frame", nil, frame)
    local bar = frame:CreateTexture(nil, "ARTWORK")
    list[i] = bar
    bar.hit = hit
    hit:EnableMouse(true)
    hit:SetScript("OnEnter", function(self)
      local text = tipFor(i)
      if not text then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(label(i))
      GameTooltip:AddLine(text, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
end

local function placeHits(list, x, y, w, h)
  local bw = w / #list
  for i, bar in ipairs(list) do
    bar.hit:ClearAllPoints()
    bar.hit:SetSize(bw, h)
    bar.hit:SetPoint("TOPLEFT", frame, "TOPLEFT", x + (i - 1) * bw, y)
  end
end

local profile -- the one on show
local HOUR_Y, HOUR_H = -132, 110
local DAY_Y, DAY_H = -278, 80
local LINE_Y, LINE_H = -396, 70

local function drawDots()
  for _, d in ipairs(dots) do d:Hide() end
  local e = selected ~= ALL and ns.db.timing and ns.db.timing[selected]
  widgets.lineTitle:SetText(e and "Last two weeks (each dot: the lowest price in an hour)" or "")
  if not e or #e.pts == 0 then return end
  local lo, hi, t0, t1 = math.huge, 0, math.huge, 0
  for _, p in ipairs(e.pts) do
    lo, hi = math.min(lo, p[2]), math.max(hi, p[2])
    t0, t1 = math.min(t0, p[1]), math.max(t1, p[1])
  end
  if hi == lo then hi = lo + 1 end
  if t1 == t0 then t1 = t0 + 1 end
  for i, p in ipairs(e.pts) do
    local d = dots[i]
    if not d then d = frame:CreateTexture(nil, "ARTWORK"); dots[i] = d end
    d:SetColorTexture(1, 0.82, 0, 0.9)
    d:SetSize(3, 3)
    d:ClearAllPoints()
    local x = CHART_X + (p[1] - t0) / (t1 - t0) * (CHART_W - 4)
    local y = LINE_Y - 16 - (1 - (p[2] - lo) / (hi - lo)) * (LINE_H - 20)
    d:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y)
    d:Show()
  end
  widgets.lineRange:SetText(("%s – %s"):format(Money(lo), Money(hi)))
end

function UI.Refresh()
  if not (frame and frame:IsShown()) then return end
  buildEntries()
  offset = math.max(0, math.min(offset, #entries - ROWS))
  for i = 1, ROWS do
    local r, e = rows[i], entries[i + offset]
    if e then
      local tag = ""
      if e.name == ALL then tag = ""
      elseif e.best then tag = " |cff33ff33" .. Timing.PctText(e.best.best.pct) .. "|r"
      else tag = " |cff999999(" .. e.n .. ")|r" end
      r.text:SetText((e.name == selected and "|cffffd100" or "") .. e.name .. tag)
      r.name = e.name
      r:Show()
    else
      r:Hide()
    end
  end

  local name = selected ~= ALL and selected or nil
  local b, p = Timing.Best(name)
  profile = p
  widgets.title:SetText(selected)
  if not p then
    widgets.summary:SetText("No prices noted yet. Scan the auction house, or log in with TSM running, and they're noted from then on.")
  elseif not b then
    widgets.summary:SetText(("Not enough yet: %d prices over %d days. It needs %d prices over %d days; keep scanning at different times of day.")
      :format(p.n, p.nd or 0, Timing.MIN_OBS, Timing.MIN_DAYS))
  else
    local lines = {}
    lines[1] = ("Usually cheapest: |cff33ff33%s (%s)|r   dearest: |cffff6060%s (%s)|r"):format(
      Timing.WindowText(b.best), Timing.PctText(b.best.pct), Timing.WindowText(b.worst), Timing.PctText(b.worst.pct))
    if b.bestDay then
      lines[2] = ("Best day: |cff33ff33%s (%s)|r   worst day: |cffff6060%s (%s)|r"):format(
        Timing.DAYS[b.bestDay.day], Timing.PctText(b.bestDay.pct), Timing.DAYS[b.worstDay.day], Timing.PctText(b.worstDay.pct))
    end
    lines[#lines + 1] = ("|cff999999From %d prices over %d days, compared with each item's usual price. Your local time.|r"):format(p.n, p.nd or 0)
    widgets.summary:SetText(table.concat(lines, "\n"))
  end

  local hv, dv, scale = {}, {}, 0.05
  if p then
    for hr = 0, 23 do
      if p.hours[hr] then hv[hr + 1] = p.hours[hr] / p.mean - 1; scale = math.max(scale, math.abs(hv[hr + 1])) end
    end
    for i, d in ipairs(DAY_ORDER) do
      if p.days[d] then dv[i] = p.days[d] / p.mean - 1; scale = math.max(scale, math.abs(dv[i])) end
    end
  end
  drawBars(hourBars, hv, CHART_X, HOUR_Y - 16, CHART_W, HOUR_H - 30, scale)
  drawBars(dayBars, dv, CHART_X, DAY_Y - 16, CHART_W, DAY_H - 30, scale)
  drawDots()
end

function UI.Select(name)
  selected = name or ALL
  UI.Refresh()
end

local function create()
  frame = CreateFrame("Frame", "ProphetTimingFrame", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(W, H)
  frame:SetPoint("CENTER", 60, 0)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetFrameStrata("HIGH")
  frame:SetClampedToScreen(true)
  tinsert(UISpecialFrames, "ProphetTimingFrame")
  local t = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  t:SetPoint("TOP", 0, -5)
  t:SetText("Prophet — best time to buy")

  local search = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
  search:SetSize(LIST_W - 10, 20)
  search:SetPoint("TOPLEFT", 18, -32)
  search:SetAutoFocus(false)
  search:SetScript("OnTextChanged", function(self)
    if SearchBoxTemplate_OnTextChanged then SearchBoxTemplate_OnTextChanged(self) end
    filter = (self:GetText() or ""):lower()
    offset = 0
    UI.Refresh()
  end)
  widgets.search = search

  for i = 1, ROWS do
    local r = CreateFrame("Button", nil, frame)
    r:SetSize(LIST_W, ROW_H)
    r:SetPoint("TOPLEFT", 14, -58 - (i - 1) * ROW_H)
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.text:SetPoint("LEFT", 4, 0)
    r.text:SetWidth(LIST_W - 8)
    r.text:SetJustifyH("LEFT")
    r.text:SetWordWrap(false)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)
    r:SetScript("OnClick", function(self) UI.Select(self.name) end)
    rows[i] = r
  end
  frame:EnableMouseWheel(true)
  frame:SetScript("OnMouseWheel", function(_, delta)
    offset = math.max(0, offset - delta * 3)
    UI.Refresh()
  end)

  widgets.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  widgets.title:SetPoint("TOPLEFT", CHART_X, -32)
  widgets.summary = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  widgets.summary:SetPoint("TOPLEFT", CHART_X, -54)
  widgets.summary:SetWidth(CHART_W)
  widgets.summary:SetJustifyH("LEFT")

  local function heading(text, y)
    local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("TOPLEFT", CHART_X, y)
    fs:SetText(text)
    local mid = frame:CreateTexture(nil, "BORDER")
    return fs, mid
  end
  local _, hourMid = heading("By hour of day (green: cheaper than usual, red: dearer)", HOUR_Y)
  local _, dayMid = heading("By day of week", DAY_Y)
  for _, m in ipairs({ { hourMid, HOUR_Y, HOUR_H }, { dayMid, DAY_Y, DAY_H } }) do
    m[1]:SetColorTexture(1, 1, 1, 0.25)
    m[1]:SetSize(CHART_W, 1)
    m[1]:SetPoint("TOPLEFT", frame, "TOPLEFT", CHART_X, m[2] - 16 - (m[3] - 30) / 2)
  end
  makeBars(hourBars, 24, function(i) return ("%02d:00–%02d:00"):format(i - 1, i % 24) end, function(i)
    local hr = i - 1
    if not (profile and profile.hours[hr]) then return nil end
    return ("%s than usual, from %d prices"):format(Timing.PctText(profile.hours[hr] / profile.mean - 1), profile.hourN[hr])
  end)
  makeBars(dayBars, 7, function(i) return Timing.DAYS[DAY_ORDER[i]] end, function(i)
    local d = DAY_ORDER[i]
    if not (profile and profile.days[d]) then return nil end
    return ("%s than usual, from %d prices"):format(Timing.PctText(profile.days[d] / profile.mean - 1), profile.dayN[d])
  end)
  placeHits(hourBars, CHART_X, HOUR_Y - 16, CHART_W, HOUR_H - 30)
  placeHits(dayBars, CHART_X, DAY_Y - 16, CHART_W, DAY_H - 30)
  for i, label in ipairs({ "00", "06", "12", "18" }) do
    local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    fs:SetPoint("TOPLEFT", CHART_X + (i - 1) * 6 * CHART_W / 24, HOUR_Y - HOUR_H + 12)
    fs:SetText(label)
  end
  for i, d in ipairs(DAY_ORDER) do
    local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    fs:SetPoint("TOPLEFT", CHART_X + (i - 1) * CHART_W / 7 + 6, DAY_Y - DAY_H + 12)
    fs:SetText(Timing.DAYS[d])
  end

  widgets.lineTitle = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  widgets.lineTitle:SetPoint("TOPLEFT", CHART_X, LINE_Y)
  widgets.lineRange = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  widgets.lineRange:SetPoint("TOPRIGHT", frame, "TOPLEFT", CHART_X + CHART_W, LINE_Y)

  local help = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  help:SetPoint("BOTTOMLEFT", 16, 12)
  help:SetWidth(W - 32)
  help:SetJustifyH("LEFT")
  help:SetText("Prices are noted from your scans and searches, and from TSM each time you log in or /reload. The more times of day you scan, the sharper this gets.")

  frame:SetScript("OnShow", function() UI.Refresh() end)
  frame:Hide()
end

function UI.Toggle()
  if not frame then create() end
  if frame:IsShown() then frame:Hide() else frame:Show() end
end

function UI.Show()
  if not frame then create() end
  frame:Show()
  UI.Refresh()
end
