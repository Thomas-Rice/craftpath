-- Prophet's tab in the CraftPath window: what to craft for a profit, your ore, and the history
-- of what you've bought, sold and crafted. The same numbers as Prophet's own windows
-- (/prophet), which still work.
--
-- This is also the example of a companion addon adding a tab: CraftPathAPI.Hub.RegisterModule.

local ns = CraftPathAPI
if not (ns and ns.Hub and ns.Kit) then return end -- an older CraftPath: Prophet's own windows only
local K, Hub = ns.Kit, ns.Hub
local P, L = ns.ProfitUI, ns.LedgerUI

local w = {}
local section = "craft"
local LEDGER = { summary = true, items = true, trades = true, history = true }
local TITLES = { craft = "What to craft today for a profit", summary = "Money in and out", items = "Item by item",
  trades = "Your auction trades", history = "Everything, newest first" }

local function layoutOf(cols, base)
  return { base = base, x = cols.x, w = cols.w, right = cols.right }
end

-- Old-window rows → the CraftPath list: headings become sections, items look up on click.
local function convert(list, layout)
  local out = {}
  for _, r in ipairs(list or {}) do
    local only = r[1] and not r[2]
    local gold = only and type(r[1]) == "string" and r[1]:match("^|cffffd100(.-)|r$")
    if gold then
      out[#out + 1] = { section = gold }
    elseif only and r[1] == "" then
      out[#out + 1] = { section = "" }
    else
      local row = { layout = layout, tip = r.tip }
      for c = 1, 8 do row[c] = r[c] end
      if only then
        row.layout = { base = layout.base, x = { layout.x[1] }, w = { layout.base - 8 }, right = {} }
      end
      local item = r.item
      if item then
        row.icon = ns.ItemIcon and ns.ItemIcon(item) or nil
        row.onClick = function(_, btn)
          if btn == "RightButton" or not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
            Hub.Open("market", "lookup")
            local m = Hub.Module("market")
            if m and m.search then m.search(item) end
          else
            ns.UI.SearchAH(item)
          end
        end
        if row.tip then
          local tip = {}
          for i, t in ipairs(row.tip) do tip[i] = t end
          tip[#tip + 1] = "Click: search the auction house (or look it up when it's closed). Right-click: look it up."
          row.tip = tip
        end
      end
      out[#out + 1] = row
    end
  end
  return out
end

local function render()
  if not (w.c and w.c:IsShown()) then return end
  local ledger = LEDGER[section]
  w.head:SetText(TITLES[section] or "")
  w.sort:SetShown(not ledger); w.unknown:SetShown(not ledger); w.refresh:SetShown(not ledger)
  w.period:SetShown(ledger); w.mine:SetShown(ledger)
  if ledger then
    local s = ns.pdb.settings
    w.period:SetLabel(L.PERIOD_LABEL[s.ledgerPeriod or "week"])
    w.mine:Sync()
    local rows, layout, status = L.Build(section)
    w.status:SetText(K.Recolor(status or ""))
    w.list:SetData(convert(rows, layoutOf(layout, L.ROWS_W)), true)
  else
    local s = ns.pdb.settings
    w.sort:SetLabel(P.SORT_LABEL[s.profitSort or "safe"])
    w.unknown:Sync()
    local has = P.HasResults()
    if not has then P.Recompute() end
    local rows, status = P.Build()
    w.status:SetText(K.Recolor(status or ""))
    w.list:SetData(rows and convert(rows, layoutOf(P.COLS, P.ROWS_W))
      or { { section = "Working out today's profits…" } }, true)
  end
end

local function build(c)
  w.c = c
  w.head = K.Section(c, "")
  w.head:SetPoint("TOPLEFT", 0, 0)
  w.head:SetPoint("RIGHT", c, "RIGHT", -330, 0)

  -- Craft view: sort, other professions, refresh (right of the heading)
  w.refresh = K.Button(c, "Refresh", 80, function() P.Recompute() end, "Refresh",
    "Work the list out again from your latest prices. Scan the auction house from the Levelling tab for fresh prices.")
  w.refresh:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, 2)
  w.sort = K.Button(c, "", 140, function()
    local s = ns.pdb.settings
    local cur = s.profitSort or "safe"
    for i, v in ipairs(P.SORTS) do if v == cur then s.profitSort = P.SORTS[i % #P.SORTS + 1] break end end
    render()
  end, "Sort", "Safe profit: at the week's lowest price (allows for prices moving). Profit now: today's lowest price. "
    .. "Vendor profit: selling to a vendor. Margin: profit as a share of the cost. Sells most: profit times how many sell a day.")
  w.sort:SetPoint("RIGHT", w.refresh, "LEFT", -6, 0)
  w.unknown = K.Toggle(c, "Other professions", nil, function() return ns.pdb.settings.profitUnknown end,
    function(v) ns.pdb.settings.profitUnknown = v; render() end, 150)
  w.unknown:SetPoint("RIGHT", w.sort, "LEFT", -8, 0)

  -- History views: period and this character
  w.mine = K.Toggle(c, "This character", nil, function() return ns.pdb.settings.ledgerMine end,
    function(v) ns.pdb.settings.ledgerMine = v; render() end, 130)
  w.mine:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, 0)
  w.period = K.Button(c, "", 120, function()
    local s = ns.pdb.settings
    local cur = s.ledgerPeriod or "week"
    for i, v in ipairs(L.PERIODS) do if v == cur then s.ledgerPeriod = L.PERIODS[i % #L.PERIODS + 1] break end end
    render()
  end, "Period", "Click to cycle: today, the last 7 days, the last 30 days, all time.")
  w.period:SetPoint("RIGHT", w.mine, "LEFT", -8, 0)

  w.status = K.Text(c, "small", K.C.mute)
  w.status:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -24)
  w.status:SetPoint("RIGHT", c, "RIGHT", 0, 0)
  w.status:SetWordWrap(false)

  w.list = K.Rows(c, { layout = layoutOf(P.COLS, P.ROWS_W), rowH = 22 })
  w.list:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -44)
  w.list:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", 0, 0)
end

Hub.RegisterModule({
  id = "profit", title = "Profit", icon = "Interface\\Icons\\INV_Misc_Coin_02", order = 20,
  tip = "Prophet: what to craft today for a profit, and what you've made.",
  sections = {
    { id = "craft", label = "Craft for profit", icon = "Interface\\Icons\\INV_Misc_Coin_02",
      tip = "Everything you can craft that sells for more than its materials cost today." },
    { id = "summary", label = "Summary", icon = "Interface\\Icons\\INV_Misc_Note_01",
      tip = "Money in and out, crafting profit and skill-ups for the period." },
    { id = "items", label = "Items", icon = "Interface\\Icons\\INV_Misc_Bag_10", tip = "Made, bought and sold, item by item." },
    { id = "trades", label = "Trades", icon = "Interface\\Icons\\INV_Misc_Coin_17",
      tip = "What you paid and sold for on the auction house, with profit (oldest copies first)." },
    { id = "history", label = "History", icon = "Interface\\Icons\\INV_Misc_Book_09", tip = "Every event, newest first." },
  },
  build = build,
  show = function(sec)
    section = sec or "craft"
    P.inHub = true
    render()
  end,
  hide = function() P.inHub = nil end,
  refresh = function(sec) section = sec or section; render() end,
})

-- New results or new history: redraw if shown
P.onUpdate = function() render() end
L.onUpdate = function() render() end
ns.Listen("PRICES_UPDATED", function() if P.inHub then P.Recompute() end end, "Prophet")
