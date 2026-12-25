-- A stand-in for the WoW client, just enough to load the whole addon and open every window (Lua 5.1).
-- CHAR (set by smoke.py) says who is playing. It is forgiving where the game is not: passing here is needed, not proof.
WORLD = CHAR
REG = {}
MISSING = {}
PRINTS = {}
local realprint = print
function print(...)
  local t = {}
  for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end
  PRINTS[#PRINTS + 1] = table.concat(t, " ")
end
local objmt = {}
local function newObj(kind, parent, name)
  local o = { kind = kind, parent = parent, pts = {}, w = 0, h = 0, shown = true, scripts = {}, color = { 1, 1, 1, 1 }, text = "", level = 1, name = name, attrs = {} }
  REG[#REG + 1] = o
  return setmetatable(o, objmt)
end
NEWOBJ = newObj
local M = {}
objmt.__index = function(t, k)
  local f = M[k]
  if f then return f end
  if type(k) == "string" then
    if k:match("^Create") then return function(self) return newObj("frame", self) end end
    if k:match("^Is") or k:match("^Has") or k:match("^Can") then return function() return false end end
    if k:match("^Get") then return function() return nil end end
    if k:match("^%u") then return function() end end
  end
  return nil
end
function M.SetPoint(self, p, rel, rp, x, y)
  if type(rel) == "number" then x, y, rel, rp = rel, rp, nil, p end
  if type(rel) == "string" then rel = _G[rel] end
  if type(rp) == "number" then x, y, rp = rp, x, p end
  self.pts[#self.pts + 1] = { p, rel, rp or p, x or 0, y or 0 }
end
function M.ClearAllPoints(self) self.pts = {} end
function M.SetAllPoints(self, other) self.pts = { { "TOPLEFT", other or self.parent, "TOPLEFT", 0, 0 } }; self.all = true end
function M.GetPoint(self, i) local p = self.pts[i or 1]; if p then return p[1], p[2], p[3], p[4], p[5] end end
function M.GetNumPoints(self) return #self.pts end
function M.SetSize(self, w, h) self.w, self.h = w or 0, h or 0 end
function M.SetWidth(self, w) self.w = w or 0 end
function M.SetHeight(self, h) self.h = h or 0 end
function M.GetWidth(self) return self.w end
function M.GetHeight(self)
  if self.kind == "txt" then
    local w = (self.w and self.w > 0) and self.w or 400
    local plain = tostring(self.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "xx")
    local lines = 0
    for seg in (plain .. "\n"):gmatch("(.-)\n") do lines = lines + math.max(1, math.ceil(#seg * 6 / w)) end
    return lines * 12
  end
  return self.h
end
function M.GetSize(self) return self.w, self.h end
function M.GetStringWidth(self) local plain = tostring(self.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "xx"); return #plain * 6 end
M.GetUnboundedStringWidth = M.GetStringWidth
function M.GetStringHeight(self) return M.GetHeight(self) end
function M.GetNumLines(self) return math.max(1, math.floor(M.GetHeight(self) / 12)) end
function M.GetLeft() return 100 end
function M.GetRight(self) return 100 + (self.w or 0) end
function M.GetTop() return 700 end
function M.GetBottom(self) return 700 - (self.h or 0) end
function M.GetCenter() return 500, 400 end
function M.GetScale() return 1 end
function M.GetEffectiveScale() return 1 end
function M.GetAlpha() return 1 end
function M.Show(self) local was = self.shown; self.shown = true; if not was and self.scripts.OnShow then self.scripts.OnShow(self) end end
function M.Hide(self) local was = self.shown; self.shown = false; if was and self.scripts.OnHide then self.scripts.OnHide(self) end end
function M.SetShown(self, v) if v then M.Show(self) else M.Hide(self) end end
function M.IsShown(self) return self.shown end
function M.IsVisible(self) local p = self; while p do if not p.shown then return false end; p = p.parent end; return true end
function M.SetColorTexture(self, r, g, b, a) self.color = { r, g, b, a or 1 }; self.tex = nil end
function M.SetVertexColor(self, r, g, b, a) self.vcolor = { r, g, b, a or 1 } end
function M.SetTexture(self, p) self.tex = p end
function M.GetTexture(self) return self.tex end
function M.SetAtlas(self, p) self.tex = "atlas:" .. tostring(p) end
function M.SetMask(self, p) self.mask = p end
function M.SetTexCoord(self, ...) if self.mask then error("Cannot set tex coords when texture has mask") end; self.coord = { ... } end
function M.SetText(self, t) self.text = t or "" end
function M.GetText(self) return self.text end
function M.SetFormattedText(self, f, ...) self.text = f:format(...) end
function M.SetTextColor(self, r, g, b) self.tcolor = { r, g, b } end
function M.SetJustifyH(self, j) self.justify = j end
function M.SetFontObject(self, f) self.font = f end
function M.GetFontObject(self) return self.font end
function M.SetFont(self, path, size) self.size = size; return true end
function M.GetFont(self) return "Fonts\\FRIZQT__.TTF", self.size or 12, "" end
function M.SetParent(self, p) self.parent = p end
function M.GetParent(self) return self.parent end
function M.GetName(self) return self.name end
function M.SetDrawLayer(self, l) self.layer = l end
function M.SetScript(self, k, fn) self.scripts[k] = fn end
function M.GetScript(self, k) return self.scripts[k] end
function M.HookScript(self, k, fn) local old = self.scripts[k]; self.scripts[k] = function(...) if old then old(...) end; return fn(...) end end
function M.CreateTexture(self, n, layer) local t = newObj("tex", self, n); t.layer = layer; if n then _G[n] = t end; return t end
function M.CreateFontString(self, n, layer, inherit) local t = newObj("txt", self, n); if n then _G[n] = t end; return t end
function M.CreateMaskTexture(self) return newObj("mask", self) end
function M.CreateAnimationGroup(self) return newObj("anim", self) end
function M.CreateAnimation(self) return newObj("anim", self) end
function M.GetFrameLevel(self) return self.level end
function M.SetFrameLevel(self, l) self.level = l end
function M.GetFrameStrata() return "MEDIUM" end
function M.HasFocus() return false end
function M.RegisterEvent(self, e) self.events = self.events or {}; self.events[e] = true end
function M.UnregisterEvent(self, e) if self.events then self.events[e] = nil end end
function M.RegisterForClicks() end
function M.RegisterForDrag() end
function M.SetAttribute(self, k, v) self.attrs[k] = v end
function M.GetAttribute(self, k) return self.attrs[k] end
function M.SetScrollChild(self, c) self.child = c end
function M.GetScrollChild(self) return self.child end
function M.SetVerticalScroll(self, v) self.vscroll = v end
function M.GetVerticalScroll(self) return self.vscroll or 0 end
function M.GetVerticalScrollRange(self) return 1000 end
function M.SetMinMaxValues(self, a, b) self.min, self.max = a, b end
function M.SetValue(self, v) self.value = v end
function M.GetValue(self) return self.value or 0 end
function M.SetChecked(self, v) self.checked = v and true or false end
function M.GetChecked(self) return self.checked or false end
function M.GetFontString(self) self.fs = self.fs or newObj("txt", self); return self.fs end
function M.GetNormalTexture(self) self.nt = self.nt or newObj("tex", self); return self.nt end
function M.GetPushedTexture(self) self.pt = self.pt or newObj("tex", self); return self.pt end
function M.GetHighlightTexture(self) self.ht = self.ht or newObj("tex", self); return self.ht end
function M.GetDisabledTexture(self) self.dt = self.dt or newObj("tex", self); return self.dt end
function M.GetStatusBarTexture(self) self.sbt = self.sbt or newObj("tex", self); return self.sbt end
function M.SetOwner(self) self.lines = {} end
function M.AddLine(self, t) self.lines = self.lines or {}; self.lines[#self.lines + 1] = tostring(t) end
function M.AddDoubleLine(self, a, b) self.lines = self.lines or {}; self.lines[#self.lines + 1] = tostring(a) .. " | " .. tostring(b) end
function M.NumLines(self) return self.lines and #self.lines or 0 end
function M.IsObjectType(self, t) return false end
function M.GetObjectType(self) return "Frame" end
function M.GetChildren() end
function M.GetRegions() end
function M.IsForbidden() return false end
function M.IsEnabled() return true end
function M.IsMouseOver() return false end

local templates = {}
function CreateFrame(kind, name, parent, template)
  local o = newObj("frame", parent, name)
  o.ftype = kind
  o.template = template
  if name then _G[name] = o end
  if template and type(template) == "string" then
    if template:find("UIPanelScrollFrameTemplate") and name then _G[name .. "ScrollBar"] = newObj("frame", o) end
    if template:find("ButtonFrameTemplate") then
      o.TitleText = newObj("txt", o); o.portrait = newObj("tex", o); o.CloseButton = newObj("frame", o); o.Inset = newObj("frame", o)
      o.TitleContainer = newObj("frame", o); o.TitleContainer.TitleText = o.TitleText
      o.PortraitContainer = newObj("frame", o); o.PortraitContainer.portrait = o.portrait
      o.NineSlice = newObj("frame", o); o.Bg = newObj("tex", o)
    end
    if template:find("UICheckButtonTemplate") or template:find("CheckButton") then o.Text = newObj("txt", o); o.text = "" end
    if template:find("PanelTopTabButtonTemplate") or template:find("TabButtonTemplate") then o.Text = newObj("txt", o) end
  end
  return o
end
function CreateFont(name) local f = newObj("font"); _G[name] = f; return f end
UIParent = newObj("frame", nil, "UIParent"); UIParent.w, UIParent.h = 1920, 1080
WorldFrame = newObj("frame")
Minimap = newObj("frame", UIParent, "Minimap"); Minimap.w, Minimap.h = 140, 140
GameTooltip = newObj("frame", UIParent, "GameTooltip")
ItemRefTooltip = newObj("frame", UIParent)
for _, n in ipairs({ "GameFontNormal", "GameFontHighlight", "GameFontHighlightSmall", "GameFontNormalSmall", "GameFontNormalLarge", "GameFontDisable", "GameFontDisableSmall",
  "QuestTitleFont", "QuestFont", "GameFontNormalHuge", "GameFontHighlightLarge", "SystemFont_Shadow_Large", "NumberFontNormal", "GameFontGreenSmall", "GameFontRedSmall", "GameTooltipText", "GameFontNormalMed3", "QuestFontNormalSmall", "GameFontBlack" }) do
  _G[n] = newObj("font", nil, n)
end
UISpecialFrames = {}
SlashCmdList = {}
StaticPopupDialogs = {}
function StaticPopup_Show() end
BackdropTemplateMixin = {}
Enum = { BagIndex = { CharacterBankTab_1 = 6, Bank = -1, ReagentBag = 5 } }
RAID_CLASS_COLORS = {}
ITEM_QUALITY_COLORS = {}
for q = 0, 7 do ITEM_QUALITY_COLORS[q] = { r = 1, g = 1, b = 1, hex = "|cffffffff" } end
NUM_BAG_SLOTS = 4
MAX_PLAYER_LEVEL = 60

NOW = NOW or 1797689000
function time() return NOW end
function GetTime() return GT or 1000 end
function GetServerTime() return NOW end
local realdate = os.date
function date(f, t) if not f then return realdate("!%c", (t or NOW) - 5 * 3600) end; return realdate("!" .. f, (t or NOW) - 5 * 3600) end
function debugstack() return "" end
function debugprofilestop() return 0 end
function geterrorhandler() return function(e) ERRS = (ERRS or 0) + 1; PRINTS[#PRINTS + 1] = "ERRHANDLER " .. tostring(e) end end
function hooksecurefunc() end
function InCombatLockdown() return COMBAT or false end
function UnitAffectingCombat() return COMBAT or false end
TIMERS = {}
C_Timer = {
  After = function(d, f) TIMERS[#TIMERS + 1] = f end,
  NewTicker = function(d, f) TICKERS = TICKERS or {}; TICKERS[#TICKERS + 1] = f; return { Cancel = function() end } end,
  NewTimer = function(d, f) TIMERS[#TIMERS + 1] = f; return { Cancel = function() end } end,
}
function RunTimers(rounds)
  for _ = 1, rounds or 6 do
    local t = TIMERS; TIMERS = {}
    for _, f in ipairs(t) do local ok, e = pcall(f); if not ok then ERRS = (ERRS or 0) + 1; PRINTS[#PRINTS + 1] = "TIMER ERR " .. tostring(e) end end
    if #TIMERS == 0 then break end
  end
end
function RunTickers()
  for _, f in ipairs(TICKERS or {}) do local ok, e = pcall(f); if not ok then ERRS = (ERRS or 0) + 1; PRINTS[#PRINTS + 1] = "TICKER ERR " .. tostring(e) end end
end
function FireEvent(e, ...)
  for i = 1, #REG do
    local o = REG[i]
    if o.events and o.events[e] and o.scripts.OnEvent then
      local ok, err = pcall(o.scripts.OnEvent, o, e, ...)
      if not ok then ERRS = (ERRS or 0) + 1; PRINTS[#PRINTS + 1] = "EVENT ERR " .. e .. " " .. tostring(err) end
    end
  end
end

-- world state from the saved character
local W = WORLD or {}
local function bagCount(id)
  local n = 0
  for _, key in ipairs({ "bags", "bank", "reagent" }) do
    for _, it in pairs(type(W[key]) == "table" and W[key] or {}) do
      if type(it) == "table" and tonumber(it.id) == id then n = n + (tonumber(it.count) or 1) end
    end
  end
  for id2, c in pairs(EXTRA_ITEMS or {}) do if id2 == id then n = n + c end end
  return n
end
function GetItemCount(id, bank) if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) end; return bagCount(tonumber(id) or 0) end
function GetMoney() return MONEY or W.money or 0 end
function UnitLevel() return W.level or 60 end
function UnitName() return "Tester" end
function UnitClass() return W.class, W.class:upper(), 1 end
function UnitRace() return "Orc", "Orc", 2 end
function UnitFactionGroup() return W.faction, W.faction end
function UnitXP() return 0 end
function UnitXPMax() return 217400 end
function UnitExists() return false end
function UnitIsDead() return false end
function UnitGUID() return "Player-1-0001" end
function UnitBuff() return nil end
function UnitOnTaxi() return false end
function GetXPExhaustion() return 0 end
function GetRealmName() return "" end
function GetRealZoneText() return ZONE or W.zone or "Orgrimmar" end
function GetZoneText() return ZONE or W.zone or "Orgrimmar" end
function GetSubZoneText() return W.subZone or "" end
function GetMinimapZoneText() return W.subZone or "" end
function GetBindLocation() return "Orgrimmar" end
function IsInInstance() return INSTANCE and true or false, INSTANCE and "party" or "none" end
function GetInstanceInfo() return INSTANCE or "Kalimdor", INSTANCE and "party" or "none", 1, "", 5 end
function IsResting() return true end
function GetBuildInfo() return "1.16.0", "60000", "Dec 1 2026", 16001 end
function GetLocale() return "enUS" end
function GetNumQuestLogEntries() return #(W.questLog or {}), #(W.questLog or {}) end
local doneQ = {}
for _, q in pairs(W.completedQuests or {}) do doneQ[tonumber(q) or -1] = true end
DONEQ = doneQ
local logQ = {}
for _, l in pairs(W.questLog or {}) do if type(l) == "table" and l.id then logQ[tonumber(l.id)] = l end end
LOGQ = logQ
C_QuestLog = {
  IsQuestFlaggedCompleted = function(q) return doneQ[q] or false end,
  IsOnQuest = function(q) return logQ[q] ~= nil end,
  IsComplete = function(q) local l = logQ[q]; return l and (l.isComplete == true or l.isComplete == 1) or false end,
  GetQuestObjectives = function(q)
    local l = logQ[q]
    if not l then return nil end
    local out = {}
    for _, o in ipairs(l.objectives or {}) do out[#out + 1] = { text = o.text, finished = o.finished, numFulfilled = o.have, numRequired = o.need, type = o.type } end
    return out
  end,
  GetNumQuestLogEntries = function() return #(W.questLog or {}), #(W.questLog or {}) end,
  GetInfo = function(i) local l = (W.questLog or {})[i]; if l then return { title = l.title, questID = l.id, level = l.level, isHeader = false, isComplete = l.isComplete } end end,
  GetLogIndexForQuestID = function(q) for i, l in ipairs(W.questLog or {}) do if l.id == q then return i end end end,
  GetAllCompletedQuestIDs = function() local t = {}; for q in pairs(doneQ) do t[#t + 1] = q end; return t end,
  GetTitleForQuestID = function(q) local l = logQ[q]; return l and l.title or nil end,
  GetQuestInfo = function(q) local l = logQ[q]; return l and l.title or nil end,
}
ITEMS = ITEMS or {}
local function iinfo(id)
  if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) or id end
  local it = ITEMS[id]
  if it then return it end
  if type(id) == "number" then return { "Item " .. id, 1, "Interface\\Icons\\INV_Misc_QuestionMark", id, 60 } end
end
function GetItemInfo(id)
  local it = iinfo(id)
  if not it then return nil end
  return it[1], "|cffffffff|Hitem:" .. it[4] .. "::::::::60:::::|h[" .. it[1] .. "]|h|r", it[2], it[5] or 60, 55, "Armor", "Mail", 1, it[6] or "", it[3], 1000, 4, 3
end
function GetItemInfoInstant(id) local it = iinfo(id); if it then return it[4], "Armor", "Mail", it[6] or "", it[3], 4, 3 end end
function GetItemIcon(id) local it = iinfo(id); return it and it[3] end
function GetItemQualityColor(q) return 1, 1, 1, "ffffffff" end
function GetItemStats() return {} end
C_Item = { GetItemInfo = GetItemInfo, GetItemIconByID = GetItemIcon, RequestLoadItemDataByID = function() end, GetItemInfoInstant = GetItemInfoInstant, GetItemCount = GetItemCount, IsItemDataCachedByID = function() return true end, GetItemStats = GetItemStats }
function GetInventoryItemLink(unit, inv)
  local g = W.gear and (W.gear[inv] or W.gear[tostring(inv)])
  if type(g) == "table" then return g.link or ("|cffffffff|Hitem:" .. tostring(g.id) .. "::::::::60:::::|h[" .. tostring(g.name) .. "]|h|r") end
end
function GetInventoryItemID(unit, inv) local g = W.gear and (W.gear[inv] or W.gear[tostring(inv)]); return type(g) == "table" and g.id or nil end
function GetInventoryItemTexture() return "Interface\\Icons\\x" end
function GetInventorySlotInfo(n) return 1 end
function GetNumFactions() return #(W.reputation or {}) end
function GetFactionInfo(i)
  local r = (W.reputation or {})[i]
  if not r then return nil end
  return r.name, "", r.standingID or r.standing or 4, r.min or 0, r.max or 3000, r.value or 0, false, false, false, false, true, false, false, r.id or r.factionID
end
function GetFactionInfoByID(id)
  for _, r in ipairs(W.reputation or {}) do if (r.id or r.factionID) == id then return r.name, "", r.standingID or 4, r.min or 0, r.max or 3000, r.value or 0 end end
end
function ExpandFactionHeader() end
function GetNumSkillLines() return #(W.skills or {}) end
function GetSkillLineInfo(i) local s = (W.skills or {})[i]; if s then return s.name, false, true, s.rank, 0, 0, s.max or 300 end end
C_CurrencyInfo = { GetCurrencyInfo = function(id) return { quantity = REALS or 61, name = "Undermine Real", maxQuantity = 165, iconFileID = 1 } end }
C_DateAndTime = { GetSecondsUntilWeeklyReset = function() return WEEKLEFT or 250000 end }
C_Map = { GetBestMapForUnit = function() return 1454 end, GetPlayerMapPosition = function() return { GetXY = function() return 0.5, 0.5 end } end, GetMapInfo = function(id) return { name = "Orgrimmar", mapID = id, mapType = 3 } end, GetMapWorldSize = function() return 1000, 700 end }
C_Container = {
  GetContainerNumSlots = function() return 0 end, GetContainerItemInfo = function() return nil end, GetContainerItemLink = function() return nil end,
  GetItemCooldown = function() return 0, 0, 1 end, GetContainerItemID = function() return nil end,
}
C_Spell = { GetSpellCooldown = function() return { startTime = 0, duration = 0, isEnabled = true } end, GetSpellInfo = function(id) return { name = "Spell " .. tostring(id), iconID = 1 } end }
function GetSpellCooldown() return 0, 0, 1 end
function GetSpellInfo(id) return "Spell " .. tostring(id), nil, 1 end
function IsSpellKnown() return true end
function IsPlayerSpell() return true end
function GetNumSavedInstances() return SAVED and #SAVED or 0 end
function GetSavedInstanceInfo(i) local s = SAVED[i]; return s.name, 1, s.reset or 200000, 1, true, false, 0, true, s.max or 10, "Normal", #s.bosses, s.killed end
function GetSavedInstanceEncounterInfo(i, j) local s = SAVED[i]; local b = s.bosses[j]; if b then return b[1], nil, b[2] end end
function RequestRaidInfo() end
function GetNumTalentTabs() return 3 end
function GetTalentTabInfo(i) return "Tree" .. i, nil, 10 end
function GetNumTalents() return 0 end
function PlaySound() end
function PlaySoundFile() end
function SetPortraitTexture() end
function SetPortraitToTexture() end
function IsShiftKeyDown() return false end
function IsControlKeyDown() return false end
function IsAltKeyDown() return false end
function IsModifiedClick() return false end
function HandleModifiedItemClick() return false end
function GetCursorPosition() return 0, 0 end
function GetScreenWidth() return 1920 end
function GetScreenHeight() return 1080 end
function Screenshot() end
function ReloadUI() end
function GetNumGroupMembers() return 0 end
function IsInGroup() return false end
function IsInRaid() return false end
function GetLootRollItemInfo() return nil end
function GetNumLootItems() return 0 end
function CanMerchantRepair() return false end
function GetContainerNumSlots() return 0 end
function GetNumBankSlots() return 0, false end
function GetInboxNumItems() return 0 end
function SecondsToTime(s) return tostring(s) .. "s" end
function strsplit(sep, s) local out = {}; for p in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = p end; return unpack(out) end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function tContains(t, v) for _, x in pairs(t) do if x == v then return true end end return false end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function CopyTable(t) local o = {}; for k, v in pairs(t) do o[k] = type(v) == "table" and CopyTable(v) or v end return o end
function Mixin(o, ...) for i = 1, select("#", ...) do for k, v in pairs((select(i, ...))) do o[k] = v end end return o end
function GetCVar() return "1" end
function SetCVar() end
function InterfaceOptions_AddCategory() end
function GetAddOnMetadata() return "0" end
function IsAddOnLoaded() return false end
C_AddOns = { IsAddOnLoaded = function() return false end, GetAddOnMetadata = function() return "0" end }
format = string.format; strfind = string.find; strsub = string.sub; strlower = string.lower; strupper = string.upper; strmatch = string.match; strlen = string.len; gsub = string.gsub; strrep = string.rep
floor = math.floor; ceil = math.ceil; min = math.min; max = math.max; abs = math.abs
tinsert = table.insert; tremove = table.remove; sort = table.sort
math.log10 = math.log10 or function(x) return math.log(x) / math.log(10) end
bit = bit or { band = function(a, b) local r, m = 0, 1; while a > 0 and b > 0 do if a % 2 == 1 and b % 2 == 1 then r = r + m end; a = math.floor(a / 2); b = math.floor(b / 2); m = m * 2 end; return r end }

setmetatable(_G, { __index = function(t, k) if type(k) == "string" and not MISSING[k] then MISSING[k] = true end return nil end })

-- Time, and a simulated auction house.
GT = 1000
local timers, simq = {}, {}
C_Timer.After = function(d, f) timers[#timers + 1] = { at = GT + (d or 0), f = f } end
C_Timer.NewTimer = function(d, f) timers[#timers + 1] = { at = GT + (d or 0), f = f }; return { Cancel = function() end } end
local function fail(what, e) ERRS = (ERRS or 0) + 1; PRINTS[#PRINTS + 1] = what .. " ERR " .. tostring(e) end
local frac = 0
function Frame()
  GT = GT + 1 / 60
  frac = frac + 1 / 60
  if frac >= 1 then NOW = NOW + 1; frac = frac - 1 end
  local due, keep = {}, {}
  for _, t in ipairs(timers) do if t.at <= GT then due[#due + 1] = t else keep[#keep + 1] = t end end
  timers = keep
  for _, t in ipairs(due) do local ok, e = pcall(t.f); if not ok then fail("TIMER", e) end end
  local d2, k2 = {}, {}
  for _, t in ipairs(simq) do if t.at <= GT then d2[#d2 + 1] = t else k2[#k2 + 1] = t end end
  simq = k2
  for _, t in ipairs(d2) do local ok, e = pcall(t.f); if not ok then fail("SIM", e) end end
  local D = NS.Desk
  if D and D.ev and D.ev.scripts.OnUpdate then local ok, e = pcall(D.ev.scripts.OnUpdate, D.ev, 1 / 60); if not ok then fail("TICK", e) end end
  local P = _G.ClaudeDeskPanel
  if P and P.shown and P.scripts.OnUpdate then local ok, e = pcall(P.scripts.OnUpdate, P, 1 / 60); if not ok then fail("PANEL", e) end end
end
function Advance(sec) for _ = 1, math.floor(sec * 60 + 0.5) do Frame() end end

BAGS = {}
GetItemCount = nil      -- the real client has no bare global
C_Item.GetItemCount = function(id) return BAGS[id] or 0 end
function GetPhysicalScreenSize() return 5120, 2160 end
SHOTS = 0
function Screenshot() SHOTS = SHOTS + 1; if not NOSHOT_EVENT then simq[#simq + 1] = { at = GT + 0.05, f = function() FireEvent("SCREENSHOT_SUCCEEDED") end } end end
Enum.AuctionHouseSortOrder = { Price = 0, Name = 1 }
AuctionHouseFrame = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
AuctionHouseFrame.w, AuctionHouseFrame.h = 890, 610
AuctionHouseFrame.IsMouseOver = function() return MOUSE_ON_AH or false end
Auctionator = { API = { v1 = { MultiSearchExact = function(caller, terms) SEARCHED = terms[1] end } } }

MARKET = {}
AHSIM = { ready = true, latency = 0.35, results = {}, calls = 0, more = 0, noAnswer = {}, slowInfo = {}, infoCalls = {}, open = false, log = {} }
local function after(d, f) simq[#simq + 1] = { at = GT + d, f = f } end
AHSIM.after = after
C_AuctionHouse = {
  IsThrottledMessageSystemReady = function() return AHSIM.ready end,
  MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
  GetItemKeyInfo = function(key)
    local id = key.itemID
    AHSIM.infoCalls[id] = (AHSIM.infoCalls[id] or 0) + 1
    if AHSIM.slowInfo[id] and AHSIM.infoCalls[id] < AHSIM.slowInfo[id] then return nil end
    return { itemID = id, isCommodity = not (MARKET[id] and MARKET[id].item) }
  end,
  SendSearchQuery = function(key, sorts, sep)
    if type(key) ~= "table" or type(sorts) ~= "table" or sep ~= true then error("bad arguments to SendSearchQuery") end
    if AHSIM.badSorts and #sorts > 0 then error("bad sorts") end
    if not AHSIM.open then error("auction house is closed") end
    AHSIM.calls = AHSIM.calls + 1
    local id = key.itemID
    AHSIM.log[#AHSIM.log + 1] = { t = GT, id = id }
    if not AHSIM.ready then AHSIM.notReady = (AHSIM.notReady or 0) + 1; FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED"); return end
    AHSIM.ready = false
    if AHSIM.syncSent then FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT") else after(0, function() FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT") end) end
    local function deliver()
      AHSIM.ready = true
      if AHSIM.noAnswer[id] then FireEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") return end
      local m = MARKET[id]
      local rows = m and m.rows or {}
      AHSIM.results[id] = { rows = rows, loaded = math.min(#rows, AHSIM.page or 1e9) }
      if m and m.item then FireEvent("ITEM_SEARCH_RESULTS_UPDATED", key) else FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id) end
      if AHSIM.double then FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id) end
      FireEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
    end
    if AHSIM.syncResult then deliver() else after(AHSIM.latency, deliver) end
  end,
  GetNumCommoditySearchResults = function(id) local r = AHSIM.results[id]; return r and r.loaded or 0 end,
  GetCommoditySearchResultInfo = function(id, i)
    local r = AHSIM.results[id]
    local row = r and i <= r.loaded and r.rows[i]
    if not row then return nil end
    return { itemID = id, unitPrice = row[1], quantity = row[2], numOwnerItems = row[3] or 0, containsOwnerItem = (row[3] or 0) > 0 }
  end,
  HasFullCommoditySearchResults = function(id) local r = AHSIM.results[id]; return (not r) or r.loaded >= #r.rows end,
  RequestMoreCommoditySearchResults = function(id)
    local r = AHSIM.results[id]
    if not r or r.loaded >= #r.rows then return true end
    AHSIM.more = AHSIM.more + 1
    AHSIM.ready = false
    after(AHSIM.latency, function()
      r.loaded = math.min(#r.rows, r.loaded + (AHSIM.page or 1e9)); AHSIM.ready = true
      if not AHSIM.moreSilent then FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id) end
    end)
    return false
  end,
  GetCommoditySearchResultsQuantity = function(id)
    local r = AHSIM.results[id]; local s = 0
    if r then for i = 1, #r.rows do s = s + r.rows[i][2] end end
    return s
  end,
  GetNumItemSearchResults = function(key) local r = AHSIM.results[key.itemID]; return r and r.loaded or 0 end,
  GetItemSearchResultInfo = function(key, i)
    local r = AHSIM.results[key.itemID]
    local row = r and r.rows[i]
    if not row then return nil end
    return { buyoutAmount = row[1] * row[2], quantity = row[2], containsOwnerItem = (row[3] or 0) > 0 }
  end,
}
-- you click an item in Auctionator: a request of your own, then its answer
function UserSearch(id)
  AHSIM.ready = false
  FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  after(0.3, function()
    local m = MARKET[id]
    AHSIM.results[id] = { rows = m and m.rows or {}, loaded = m and #m.rows or 0 }
    AHSIM.ready = true
    FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
    FireEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  end)
end
function OpenAH() AHSIM.open = true; AuctionHouseFrame.shown = true; FireEvent("AUCTION_HOUSE_SHOW") end
function CloseAH() AHSIM.open = false; AuctionHouseFrame.shown = false; FireEvent("AUCTION_HOUSE_CLOSED") end
AuctionHouseFrame.shown = false

DEFAULT_CHAT_FRAME = { AddMessage = function(self, m) PRINTS[#PRINTS + 1] = "CHAT " .. tostring(m) end }

do
  local W = WORLD
  function GetNumTalentTabs() return 3 end
  function GetNumTalents(i) return 1 end
  function GetTalentInfo(i,j) return "T", 1, 1, 1, W.trees and W.trees[i] and W.trees[i][2] or 0, 60 end
  local SL={HeadSlot=1,NeckSlot=2,ShoulderSlot=3,ShirtSlot=4,ChestSlot=5,WaistSlot=6,LegsSlot=7,FeetSlot=8,WristSlot=9,HandsSlot=10,Finger0Slot=11,Finger1Slot=12,Trinket0Slot=13,Trinket1Slot=14,BackSlot=15,MainHandSlot=16,SecondaryHandSlot=17,RangedSlot=18,TabardSlot=19}
  function GetInventorySlotInfo(n) return SL[n] or SL[n.."Slot"] or 1 end
  function GetTalentTabInfo(i) return W.trees and W.trees[i] and W.trees[i][1] or ("Tree"..i), nil, W.trees and W.trees[i] and W.trees[i][2] or 0 end
end
-- what the character wears
do
  local W = WORLD
  local slot = { Head = 1, Neck = 2, Shoulder = 3, Shirt = 4, Chest = 5, Waist = 6, Legs = 7, Feet = 8, Wrist = 9, Hands = 10, Finger1 = 11, Finger2 = 12, Trinket1 = 13, Trinket2 = 14, Back = 15, MainHand = 16, OffHand = 17, SecondaryHand = 17, Ranged = 18, Tabard = 19 }
  local inv, cnt = {}, {}
  for k, v in pairs(W.gear or {}) do if slot[k] then inv[slot[k]] = v end end
  for _, b in ipairs({ "bags", "reagent", "bank" }) do for id, v in pairs(W[b] or {}) do if type(v) == "table" and v.count then cnt[tonumber(id)] = (cnt[tonumber(id)] or 0) + v.count end end end
  for _, v in pairs(inv) do cnt[v.id] = (cnt[v.id] or 0) + 1 end
  GetInventoryItemLink = function(u, i) return inv[i] and inv[i].link end
  GetInventoryItemID = function(u, i) return inv[i] and inv[i].id end
  GetItemCount = nil
  C_Item = C_Item or {}; C_Item.GetItemCount = function(id) return cnt[tonumber(id)] or 0 end
  GetMoney = function() return W.money end
end
