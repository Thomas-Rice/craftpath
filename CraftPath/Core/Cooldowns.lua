-- CraftPath: profession cooldowns on every character (transmutes, Mooncloth, Salt Shaker, ...),
-- with an alert when one is ready.
--
-- Read from the game whenever a profession window is open (any learned recipe with a
-- cooldown is tracked by itself, no list to set up), and after each craft. Transmutes share
-- one cooldown, so they're kept as one entry. Other addons can add their own timers with
-- Cooldowns.Set (StudyYield's Dedicated Study, for example).
--
-- CraftPathDB.cooldowns[charKey][key] = { label, prof, ready (time), dur, recipes = {..}, alerted }

local _, ns = ...
ns.Cooldowns = {}
local CD = ns.Cooldowns

local TRANSMUTE = "Transmute"
CD.CHECK_EVERY = 20 -- seconds between checks for something that became ready

local function store()
  ns.db.cooldowns = ns.db.cooldowns or {}
  return ns.db.cooldowns
end

local function mine()
  local all = store()
  local key = ns.CharKey()
  all[key] = all[key] or {}
  return all[key]
end

-- The shared cooldown a recipe belongs to: transmutes all share one.
local function groupOf(prof, name)
  local raw = ((ns.RawData.Cooldowns or {})[prof] or {})[name]
  if raw and raw[2] and raw[2] ~= "" then
    return raw[2]:find("^Transmute") and TRANSMUTE or raw[2], raw[1]
  end
  if name:find("^Transmute") then
    return TRANSMUTE, nil
  end
  return nil, raw and raw[1]
end

-- How long a cooldown lasts, for timers started by a cast (from the data, else the last seen).
local function durationOf(prof, name, old)
  local raw = ((ns.RawData.Cooldowns or {})[prof] or {})[name]
  return raw and raw[1] or (old and old.dur)
end

-- Set(charKey, key, ready, info): add or move a timer. info = { label, prof, dur, icon }.
-- Another addon's timer: CraftPathAPI.Cooldowns.Set(CraftPathAPI.CharKey(), "Dedicated Study",
--   time() + 86400, { label = "Dedicated Study", prof = "Legacy" })
function CD.Set(charKey, key, ready, info)
  if not ns.db then return end
  local all = store()
  all[charKey] = all[charKey] or {}
  local e = all[charKey][key] or {}
  all[charKey][key] = e
  info = info or {}
  e.label = info.label or e.label or key
  e.prof = info.prof or e.prof
  e.dur = info.dur or e.dur
  e.icon = info.icon or e.icon
  if info.recipe then
    e.recipes = e.recipes or {}
    e.recipes[info.recipe] = true
  end
  if e.ready ~= ready then
    e.ready = ready
    e.alerted = ready <= time() and e.alerted or nil
  end
  e.seen = time()
  ns.Fire("COOLDOWNS_CHANGED")
  return e
end

-- Forget(charKey, key): stop tracking a timer (a recipe unlearned, a character deleted).
function CD.Forget(charKey, key)
  local all = store()
  if all[charKey] then all[charKey][key] = nil end
  ns.Fire("COOLDOWNS_CHANGED")
end

-- Read every learned recipe of the open profession for a cooldown.
function CD.ReadOpen()
  if not (ns.db and C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeCooldown) then return end
  local prof = ns.Game.OpenProfession()
  if not prof then return end
  local okIds, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
  if not okIds or not ids then return end
  local me, now = ns.CharKey(), time()
  local tracked = mine()
  local found = {}
  for _, id in ipairs(ids) do
    local okR, r = pcall(C_TradeSkillUI.GetRecipeInfo, id)
    if okR and r and r.name and r.learned then
      local okC, cd = pcall(C_TradeSkillUI.GetRecipeCooldown, id)
      cd = okC and tonumber(cd) or 0
      local group, dur = groupOf(prof, r.name)
      local key = group or r.name
      -- A recipe with a cooldown running, or one the data says has a long one (so "ready"
      -- shows too), or one already tracked.
      if cd > 0 or (dur and dur >= 3600) or group or tracked[key] then
        local ready = now + math.max(0, cd)
        -- Shared transmutes: the longest wait wins (they all show the same timer anyway)
        if not found[key] or ready > found[key].ready then
          found[key] = { ready = ready, label = group == TRANSMUTE and "Transmute" or (group or r.name),
            dur = dur or (tracked[key] and tracked[key].dur) or (cd > 0 and cd or nil), recipe = r.name,
            icon = r.icon }
        end
        found[key].recipes = found[key].recipes or {}
        found[key].recipes[r.name] = true
      end
    end
  end
  for key, f in pairs(found) do
    local e = CD.Set(me, key, f.ready, { label = f.label, prof = prof, dur = f.dur, icon = f.icon })
    e.recipes = f.recipes
  end
end

-- After a craft: start the timer straight away (the profession window may be closed).
local function onCast(spellID)
  if not ns.db then return end
  local name
  if C_Spell and C_Spell.GetSpellName then
    local ok, n = pcall(C_Spell.GetSpellName, spellID); if ok then name = n end
  elseif GetSpellInfo then
    local ok, n = pcall(GetSpellInfo, spellID); if ok then name = n end
  end
  if not name then return end
  local tracked = mine()
  for key, e in pairs(tracked) do
    if (e.recipes and e.recipes[name]) or e.label == name or key == name then
      local dur = e.dur or durationOf(e.prof, name, e)
      if dur then CD.Set(ns.CharKey(), key, time() + dur) end
    end
  end
  -- The window is open: read the exact time too.
  if ns.Game.OpenProfession() and C_Timer then C_Timer.After(1, CD.ReadOpen) end
end

-- List(): every timer on every character, soonest first.
-- { charKey, char (CraftPathDB.chars entry or nil), key, label, prof, ready, left (seconds, 0 = ready), dur, recipes, me }
function CD.List()
  local out, now, me = {}, time(), ns.CharKey()
  local chars = ns.db and ns.db.chars or {}
  for charKey, list in pairs(store()) do
    for key, e in pairs(list) do
      out[#out + 1] = { charKey = charKey, char = chars[charKey], key = key, label = e.label or key, prof = e.prof,
        ready = e.ready or 0, left = math.max(0, (e.ready or 0) - now), dur = e.dur, recipes = e.recipes,
        icon = e.icon, me = charKey == me }
    end
  end
  table.sort(out, function(a, b)
    if a.left ~= b.left then return a.left < b.left end
    if a.me ~= b.me then return a.me end
    return a.label < b.label
  end)
  return out
end

function CD.ReadyCount()
  local n = 0
  for _, e in ipairs(CD.List()) do if e.left == 0 then n = n + 1 end end
  return n
end

-- "Ready", "3h 20m", "2d 4h"
function CD.LeftText(left)
  if not left or left <= 0 then return "Ready" end
  local d, h, m = math.floor(left / 86400), math.floor(left % 86400 / 3600), math.floor(left % 3600 / 60)
  if d > 0 then return ("%dd %dh"):format(d, h) end
  if h > 0 then return ("%dh %dm"):format(h, m) end
  return ("%dm"):format(math.max(1, m))
end

local function whoText(e)
  local name = e.char and e.char.name or (e.charKey:match("^(.-)%-") or e.charKey)
  return e.char and ns.ClassName(e.char) or name
end

-- Alerts: a toast (and sound) for this character, a chat line for alts.
local function alert(e)
  local s = ns.db.settings
  local text = e.me and (e.label .. " is ready") or (e.label .. " is ready on " .. whoText(e))
  if e.me and s.cdToast ~= false and ns.Kit and ns.Kit.Toast then
    ns.Kit.Toast(e.label .. " ready", e.me and "Your cooldown is ready to use." or ("On " .. whoText(e)), e.icon)
  end
  if e.me and s.cdSound ~= false and PlaySound then
    pcall(PlaySound, (SOUNDKIT and SOUNDKIT.READY_CHECK) or 8960, "Master")
  end
  ns.Print("|cff33ff33" .. text .. ".|r")
  ns.Fire("COOLDOWN_READY", e)
end

function CD.Check(quiet)
  if not ns.db or ns.db.settings.cdAlerts == false then return end
  local all = store()
  for _, e in ipairs(CD.List()) do
    local raw = all[e.charKey] and all[e.charKey][e.key]
    if raw and e.left == 0 and not raw.alerted then
      raw.alerted = true
      if not quiet and (e.me or ns.db.settings.cdAlts ~= false) then alert(e) end
    end
  end
end

-- At login: one line for everything ready, then alerts for what becomes ready later.
local function loginSummary()
  if not ns.db or ns.db.settings.cdAlerts == false then return end
  local ready = {}
  for _, e in ipairs(CD.List()) do
    if e.left == 0 then ready[#ready + 1] = e.label .. " (" .. whoText(e) .. ")" end
  end
  CD.Check(true)
  if #ready > 0 then ns.Print("|cff33ff33Cooldowns ready:|r " .. table.concat(ready, ", ")) end
end

local function tick()
  pcall(CD.Check)
  if C_Timer then C_Timer.After(CD.CHECK_EVERY, tick) end
end

ns.On("PLAYER_LOGIN", function()
  if not C_Timer then return end
  C_Timer.After(8, function() loginSummary(); tick() end)
end)
ns.On("TRADE_SKILL_SHOW", function() if C_Timer then C_Timer.After(1, CD.ReadOpen) end end)
-- The list updates many times while you craft: read it at most every few seconds.
local lastRead = -1e9
ns.On("TRADE_SKILL_LIST_UPDATE", function()
  local now = GetTime and GetTime() or time()
  if not ns.db or now - lastRead < 5 then return end
  lastRead = now
  pcall(CD.ReadOpen)
end)
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
  if unit == "player" and spellID then pcall(onCast, spellID) end
end)
