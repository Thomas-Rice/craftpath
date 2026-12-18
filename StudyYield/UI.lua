-- StudyYield window (/sy).
--
-- Summary     lifetime earnings, how they split (sold, used, still held) and month by month
-- Items       per item: how many Dedicated Study gave, sold, used, held, and what each earned
-- Characters  per character: casts, earnings, and when Dedicated Study is ready again
-- History     every item each cast gave, newest first: worth then, and when and for how much
--             it sold. Right-click a row to mark what's left as used yourself (or undo).

local _, SY = ...
SY.UI = {}
local UI = SY.UI

local W, H = 648, 500
local ROW_H, ROWS_W = 18, 600

local LAYOUTS = {
  summary = { x = { 4, 250, 420 }, w = { 240, 160, 170 }, right = { false, true, true } },
  -- item | got | sold | sold for | used | held | worth now | earned
  items = { x = { 4, 176, 220, 264, 346, 390, 434, 516 }, w = { 168, 40, 40, 78, 40, 40, 78, 80 },
    right = { false, true, true, true, true, true, true, true } },
  -- character | casts | got | sold for | held, worth now | earned | ready
  chars = { x = { 4, 164, 214, 264, 350, 436, 520 }, w = { 156, 46, 46, 82, 82, 80, 76 },
    right = { false, true, true, true, true, true, true } },
  -- when | character | item | qty | worth then | what happened
  history = { x = { 4, 92, 206, 352, 388, 470 }, w = { 84, 110, 142, 32, 78, 126 },
    right = { false, false, false, true, true, false } },
}
local VIEWS = { { "summary", "Summary" }, { "items", "Items" }, { "chars", "Characters" }, { "history", "History" } }

local frame, rows, widgets = nil, {}, {}

local function settings() return SY.db.settings end
local Money = SY.Money
local function grey(t) return "|cff999999" .. t .. "|r" end
local function good(c) return c and c > 0 and ("|cff33ff33" .. Money(c) .. "|r") or Money(c) end
local function shortName(ch) return (ch or "?"):match("^[^-]+") or ch end

local function addTip(widget, title, body)
  widget:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(title)
    if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  widget:SetScript("OnLeave", GameTooltip_Hide)
end

local function button(parent, text, w, onClick, tipTitle, tipBody)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22)
  b:SetText(text)
  local fs = b.GetFontString and b:GetFontString()
  if fs then fs:SetWidth(w - 14); fs:SetWordWrap(false) end
  b:SetScript("OnClick", onClick)
  addTip(b, tipTitle or text, tipBody)
  return b
end

local function when(t)
  local d = math.floor((t - time()) / 60)
  if d <= 0 then return "|cff33ff33ready|r" end
  if d < 60 then return d .. "m" end
  return math.floor(d / 60) .. "h " .. (d % 60) .. "m"
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local function getRow(i)
  local r = rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, widgets.content)
  r:SetSize(ROWS_W, ROW_H)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r:RegisterForClicks("RightButtonUp")
  r.cols = {}
  for c = 1, 8 do
    local fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetWordWrap(false)
    r.cols[c] = fs
  end
  r:SetScript("OnEnter", function(self)
    if not self.tip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.tip[1])
    for j = 2, #self.tip do GameTooltip:AddLine(self.tip[j], 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", GameTooltip_Hide)
  r:SetScript("OnClick", function(self) if self.onRight then self.onRight() end end)
  rows[i] = r
  return r
end

local function setRows(list, layout)
  for i, data in ipairs(list) do
    local r = getRow(i)
    for c = 1, 8 do
      local fs = r.cols[c]
      if layout.x[c] then
        fs:ClearAllPoints()
        fs:SetPoint("LEFT", layout.x[c], 0)
        fs:SetWidth((c == 1 and not data[2]) and (ROWS_W - 8) or layout.w[c])
        fs:SetJustifyH(layout.right[c] and "RIGHT" or "LEFT")
        fs:SetText(data[c] or "")
        fs:Show()
      else
        fs:SetText(""); fs:Hide()
      end
    end
    r.tip, r.onRight = data.tip, data.onRight
    r:Show()
  end
  for i = #list + 1, #rows do rows[i]:Hide(); rows[i].tip = nil; rows[i].onRight = nil end
  widgets.content:SetHeight(math.max(1, #list * ROW_H))
end

---------------------------------------------------------------------------
-- Views
---------------------------------------------------------------------------

local function sortedKeys(t, by)
  local out = {}
  for k in pairs(t) do out[#out + 1] = k end
  table.sort(out, by or function(a, b) return a < b end)
  return out
end

local function summaryRows(s)
  local out = {
    { "|cffffd100Earned by " .. SY.SPELL .. "|r", "|cffffd100" .. Money(s.earned) .. "|r", "",
      tip = { "Earned", "What you sold it for (after the auction cut), plus what you used yourself at its value that day, plus what you still hold at today's price." } },
    { "   Sold", good(s.soldFor), grey(s.sold .. " items") },
    { "   Used yourself", Money(s.usedValue), grey(s.used .. " items") },
    { "   Still held, at today's price", Money(s.heldNow), grey(s.held .. " items") },
    { "Worth on the day you got it", Money(s.valueThen), grey(s.got .. " items") },
    { "Casts", tostring(s.casts), grey(s.itemCasts .. " gave items, " .. s.skillCasts .. " skill-ups") },
  }
  if s.other and s.other.got > 0 then
    out[#out + 1] = { "Essences from elsewhere (not counted)", grey(s.other.held .. " held"), grey(s.other.got .. " seen"),
      tip = { "Essences from elsewhere", "Bought, made, looted, or already in your bags and bank when StudyYield started. They're tracked so they don't get mixed in: sales and crafts use up the oldest essences first, whatever their source, and only Dedicated Study's count here." } }
  end
  if s.sold > 0 then
    out[#out + 1] = { "Average sale", Money(s.soldFor / s.sold) .. " each", "" }
  end
  if s.itemCasts > 0 then
    out[#out + 1] = { "Per cast that gave items", Money(s.earned / s.itemCasts), "" }
  end
  out[#out + 1] = { " " }
  out[#out + 1] = { "|cffffd100Month|r", "|cffffd100Got (worth then)|r", "|cffffd100Sold for|r" }
  local months = sortedKeys(s.months, function(a, b) return a > b end)
  for _, m in ipairs(months) do
    local e = s.months[m]
    local y, mo = m:match("(%d+)-(%d+)")
    out[#out + 1] = { date("%B %Y", time({ year = tonumber(y), month = tonumber(mo), day = 1, hour = 12 })), Money(e.got), good(e.sold) }
  end
  if #months == 0 then
    out[#out + 1] = { grey("Nothing yet. Cast " .. SY.SPELL .. " (it's in your spellbook) and what it gives is recorded here.") }
  end
  return out
end

local function itemRows(s)
  local out = { { "|cffffd100Item|r", "|cffffd100Got|r", "|cffffd100Sold|r", "|cffffd100Sold for|r",
    "|cffffd100Used|r", "|cffffd100Held|r", "|cffffd100Worth now|r", "|cffffd100Earned|r" } }
  local names = sortedKeys(s.items, function(a, b) return s.items[a].earned > s.items[b].earned end)
  for _, n in ipairs(names) do
    local e = s.items[n]
    local tip = { n, ("Got %d, worth %s on the days you got them."):format(e.got, Money(e.valueThen)) }
    if e.sold > 0 then tip[#tip + 1] = ("Sold %d for %s (%s each)."):format(e.sold, Money(e.soldFor), Money(e.soldFor / e.sold)) end
    if e.priceNow then tip[#tip + 1] = "Price now: " .. Money(e.priceNow) .. " each" end
    out[#out + 1] = { n, tostring(e.got), tostring(e.sold), good(e.soldFor), tostring(e.used), tostring(e.held),
      Money(e.heldNow), Money(e.earned), tip = tip }
  end
  if #names == 0 then out[#out + 1] = { grey("No items yet.") } end
  return out
end

local function charRows(s)
  local out = { { "|cffffd100Character|r", "|cffffd100Casts|r", "|cffffd100Got|r", "|cffffd100Sold for|r",
    "|cffffd100Held now|r", "|cffffd100Earned|r", "|cffffd100Next cast|r" } }
  local names = sortedKeys(SY.db.chars)
  local me = SY.CharKey()
  for _, ch in ipairs(names) do
    if not settings().mine or ch == me then
      local e = s.chars[ch] or { casts = 0, got = 0, soldFor = 0, heldNow = 0, earned = 0 }
      local c = SY.db.chars[ch]
      local ready = SY.ReadyAt(ch)
      local tip = { ch }
      if c.lastCast then tip[#tip + 1] = "Last cast " .. date("%d %b %H:%M", c.lastCast) end
      tip[#tip + 1] = "The cooldown is 23 hours, so it comes round a little earlier each day."
      out[#out + 1] = { (ch == me and "|cff33bbff" or "") .. ch .. (ch == me and "|r" or ""), tostring(e.casts), tostring(e.got),
        good(e.soldFor), Money(e.heldNow), Money(e.earned), ready and when(ready) or grey("—"), tip = tip }
    end
  end
  return out
end

local function historyRows()
  local out = { { "|cffffd100When|r", "|cffffd100Character|r", "|cffffd100Item|r", "|cffffd100Qty|r",
    "|cffffd100Worth then|r", "|cffffd100What happened|r" } }
  local me, mine = SY.CharKey(), settings().mine
  local lots = SY.db.lots
  local shown = 0
  -- skill-up casts (no items) are listed too
  local entries = {}
  for _, lot in ipairs(lots) do if SY.IsStudyLot(lot) and (not mine or lot.ch == me) then entries[#entries + 1] = { t = lot.t, lot = lot } end end
  for _, c in ipairs(SY.db.casts) do
    if (not c.items or #c.items == 0) and (not mine or c.ch == me) then entries[#entries + 1] = { t = c.t, cast = c } end
  end
  table.sort(entries, function(a, b)
    if a.t ~= b.t then return a.t > b.t end
    return (a.lot and a.lot.id or 0) > (b.lot and b.lot.id or 0)
  end)
  for _, e in ipairs(entries) do
    shown = shown + 1
    if shown > 1000 then break end
    if e.cast then
      out[#out + 1] = { date("%d %b %H:%M", e.t), shortName(e.cast.ch), grey("skill-up"), "", "",
        grey(e.cast.skill or ""), tip = { "Skill-up", e.cast.skill } }
    else
      local lot = e.lot
      local open = SY.Open(lot)
      local soldFor = 0
      for _, sale in ipairs(lot.sales) do soldFor = soldFor + sale.g end
      local status
      if lot.sold > 0 and open == 0 and lot.used == 0 then
        status = "|cff33ff33sold|r " .. Money(soldFor)
      elseif lot.sold > 0 then
        status = ("|cff33ff33%d sold|r %s"):format(lot.sold, Money(soldFor))
      elseif lot.used > 0 and open == 0 then
        status = "|cff66ccffused|r"
      else
        status = grey("held")
      end
      local tip = { lot.q .. "× " .. lot.n, "From " .. SY.SPELL .. " on " .. date("%d %b %Y %H:%M", lot.t) .. ", " .. lot.ch }
      if lot.v then tip[#tip + 1] = ("Worth %s each then (%s)."):format(Money(lot.v), lot.src or "?") end
      for _, sale in ipairs(lot.sales) do
        tip[#tip + 1] = ("Sold %d on %s for %s%s%s"):format(sale.q, date("%d %b %Y", sale.t), Money(sale.g),
          sale.how == "vendor" and " (vendor)" or " (auction, after the cut)",
          sale.ch ~= lot.ch and (" by " .. shortName(sale.ch)) or "")
      end
      if lot.used > 0 then tip[#tip + 1] = lot.used .. " used" .. (lot.usedFor and (" in " .. lot.usedFor) or " yourself") end
      if open > 0 then tip[#tip + 1] = "|cff999999Right-click: mark the " .. open .. " left as used yourself|r"
      elseif lot.used > 0 then tip[#tip + 1] = "|cff999999Right-click: undo 'used'|r" end
      out[#out + 1] = { date("%d %b %H:%M", lot.t), shortName(lot.ch), lot.n, tostring(lot.q),
        lot.v and Money(lot.v * lot.q) or grey("no price"), status, tip = tip,
        onRight = function() if open > 0 then SY.MarkUsed(lot) elseif lot.used > 0 then SY.UnmarkUsed(lot) end end }
    end
  end
  if #entries == 0 then out[#out + 1] = { grey("Nothing yet.") } end
  return out
end

function UI.Refresh()
  if not frame or not frame:IsShown() then return end
  local s = settings()
  local view = s.view or "summary"
  widgets.mine:SetChecked(s.mine and true or false)
  for k, b in pairs(widgets.tabs) do
    if b.LockHighlight then if k == view then b:LockHighlight() else b:UnlockHighlight() end end
  end
  local sum = SY.Summary(s.mine and SY.CharKey() or nil)
  if view == "items" then setRows(itemRows(sum), LAYOUTS.items)
  elseif view == "chars" then setRows(charRows(sum), LAYOUTS.chars)
  elseif view == "history" then setRows(historyRows(), LAYOUTS.history)
  else setRows(summaryRows(sum), LAYOUTS.summary) end
  widgets.status:SetText(("%s: earned %s from %d casts.  Sold %s,  holding %d worth %s."):format(
    s.mine and shortName(SY.CharKey()) or "All characters", Money(sum.earned), sum.casts,
    Money(sum.soldFor), sum.held, Money(sum.heldNow)))
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local function create()
  frame = CreateFrame("Frame", "StudyYieldFrame", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(W, H)
  frame:SetPoint("CENTER", 20, 0)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetClampedToScreen(true)
  frame:SetFrameStrata("HIGH")
  tinsert(UISpecialFrames, "StudyYieldFrame")
  if frame.TitleText then frame.TitleText:SetText("StudyYield — what Dedicated Study earns you") end

  widgets.tabs = {}
  local prev
  for _, v in ipairs(VIEWS) do
    local b = button(frame, v[2], 92, function() settings().view = v[1]; UI.Refresh() end)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 12, -30) end
    widgets.tabs[v[1]] = b
    prev = b
  end
  local mine = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
  mine:SetSize(24, 24)
  mine:SetPoint("TOPRIGHT", -112, -29)
  local fs = mine:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("LEFT", mine, "RIGHT", 1, 0)
  fs:SetText("This character")
  mine:SetHitRectInsets(0, -fs:GetStringWidth() - 4, 0, 0)
  mine:SetScript("OnClick", function(self) settings().mine = self:GetChecked() and true or false; UI.Refresh() end)
  addTip(mine, "This character only", "Untick to add up every character on this account.")
  widgets.mine = mine

  widgets.status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  widgets.status:SetPoint("TOPLEFT", 16, -62)
  widgets.status:SetPoint("RIGHT", frame, "RIGHT", -14, 0)
  widgets.status:SetJustifyH("LEFT")
  widgets.status:SetWordWrap(false)
  local help = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  help:SetPoint("TOPLEFT", 16, -78)
  help:SetPoint("RIGHT", frame, "RIGHT", -14, 0)
  help:SetJustifyH("LEFT")
  help:SetWordWrap(false)
  help:SetText("Bought and made essences are kept apart; sales use your oldest first. Open your mailbox after selling.")

  local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -98)
  scroll:SetPoint("BOTTOMRIGHT", -32, 12)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(ROWS_W, 1)
  scroll:SetScrollChild(content)
  widgets.content = content

  frame:SetScript("OnShow", function() UI.Refresh() end)
  frame:Hide()
end

function UI.Toggle()
  if not SY.db then return end
  if not frame then create() end
  frame:SetShown(not frame:IsShown())
end
