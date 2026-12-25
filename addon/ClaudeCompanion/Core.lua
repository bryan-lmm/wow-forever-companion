-- Claude Companion, core: reads your character, saves it, and holds the look shared by every window.
-- Snapshots your character into SavedVariables (ClaudeCompanionDB) so it can be read outside the game.
-- WoW only writes SavedVariables to disk on logout, /reload, or exit.
--
-- WoW Forever's addon API is not documented anywhere we could find, so every section below
-- feature-detects: it tries the modern C_* API first, then the classic global API.
-- Lines marked GUESS are places where we don't know which API Forever exposes.
-- Every section runs inside pcall; a failure is recorded in snapshot.errors instead of breaking the rest.

local ADDON, ns = ...
ns = ns or {}
local VERSION = "1.0.0"
ns.VERSION = VERSION

local f = CreateFrame("Frame")
local db, char -- set on ADDON_LOADED

local function now() return time() end
ns.now = now

-- Timestamped log of what happened this session and before (newest last, capped).
local MAX_EVENTS = 400
local function logEvent(kind, a, b)
  if not char then return end
  local ev = char.events
  if not ev then ev = {}; char.events = ev end
  ev[#ev + 1] = { t = now(), e = kind, a = a, b = b, zone = GetRealZoneText and GetRealZoneText() or nil, level = UnitLevel("player") }
  while #ev > MAX_EVENTS do table.remove(ev, 1) end
end
ns.logEvent = logEvent

-- Errors in our own code are kept in the save so your assistant can read them, and shown once each.
local shownErr = {}
local function recordError(where, err)
  local msg = tostring(err)
  if db then
    db.errorLog = db.errorLog or {}
    local log = db.errorLog
    log[#log + 1] = { t = now(), where = where, err = msg, stack = debugstack and debugstack(3, 6, 0) or nil, v = VERSION }
    while #log > 30 do table.remove(log, 1) end
  end
  if not shownErr[where] then
    shownErr[where] = true
    print("|cffd97757Claude Companion|r: error in " .. where .. " (saved in errorLog): " .. msg)
  end
end
ns.recordError = recordError
-- Wraps a function so an error in it is recorded instead of breaking the caller.
function ns.safe(where, fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then recordError(where, err) end
  end
end
-- The rule that matters most for how the game feels:
-- in combat nothing heavy runs. ns.Busy() says so; ns.Defer(name, fn) runs fn once, 1.5 s after combat ends.
function ns.Busy()
  if InCombatLockdown then local ok, v = pcall(InCombatLockdown); if ok and v then return true end end
  if UnitAffectingCombat then local ok, v = pcall(UnitAffectingCombat, "player"); if ok and v then return true end end
  return false
end
-- Undermine Reals balance over time (char.realsLog = { {t, q} }), so the History tab can count each run's Reals.
-- One cheap currency read per currency event; a row only when the number changed.
function ns.RecordReals()
  local c = ns.char
  if type(c) ~= "table" then return end
  local q
  if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then
    local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, 3469)
    if ok and type(info) == "table" then q = tonumber(info.quantity) end
  end
  if not q then return end
  c.realsLog = c.realsLog or {}
  local log = c.realsLog
  local last = log[#log]
  if last and last.q == q then return end
  log[#log + 1] = { t = time(), q = q }
  while #log > 500 do table.remove(log, 1) end
end
local deferred, deferOrder = {}, {}
function ns.Defer(name, fn)
  if not deferred[name] then deferOrder[#deferOrder + 1] = name end
  deferred[name] = fn
end
do
  local rf = CreateFrame("Frame")
  pcall(rf.RegisterEvent, rf, "PLAYER_REGEN_ENABLED")
  rf:SetScript("OnEvent", function()
    if C_Timer and C_Timer.After then
      C_Timer.After(1.5, function()
        if ns.Busy() then return end
        local list = deferOrder
        deferOrder = {}
        for _, name in ipairs(list) do
          local fn = deferred[name]
          deferred[name] = nil
          if fn then local ok, err = pcall(fn); if not ok and ns.recordError then ns.recordError("deferred " .. name, err) end end
        end
      end)
    end
  end)
end
local function hook(name, ...)
  if ns.Busy() and name ~= "OnLogin" then
    local args = { ... }
    ns.Defer("hook " .. name, function() local fn = ns[name]; if fn then fn(unpack(args)) end end)
    return
  end
  local fn = ns[name]
  if fn then
    local ok, err = pcall(fn, ...)
    if not ok then recordError(name, err) end
  end
end

-- boss kills, for the weekly raid lists (Goals.lua RD.week). Names can be "secret" values on this client,
-- so every read is under pcall and only a plain copy is kept. One small row per boss; nothing else runs here.
function ns.RecordRaidKill(name, id)
  if not char then return end
  local ok, plain = pcall(function() return name .. "" end)
  if not ok or type(plain) ~= "string" or plain == "" then return end
  local inInst, kind
  if IsInInstance then local ok2, a, b = pcall(IsInInstance); if ok2 then inInst, kind = a, b end end
  if not inInst then return end
  local inst
  if GetInstanceInfo then
    local ok3, nm = pcall(GetInstanceInfo)
    if ok3 then local ok4, p = pcall(function() return nm .. "" end); if ok4 then inst = p end end
  end
  if type(char.raidKills) ~= "table" then char.raidKills = {} end
  local list, t = char.raidKills, now()
  for i = #list, math.max(1, #list - 3), -1 do
    if list[i].n == plain and t - (list[i].t or 0) < 300 then return end   -- BOSS_KILL and ENCOUNTER_END both fire
  end
  list[#list + 1] = { n = plain, id = (type(id) == "number") and id or nil, t = t, inst = inst, kind = (type(kind) == "string") and kind or nil }
  while #list > 300 do table.remove(list, 1) end
  if ns.Goals and ns.Goals._RD then pcall(ns.Goals._RD.reset) end
  hook("RedrawPanel", true)
end

local function try(name, fn)
  local ok, err = pcall(fn)
  if not ok and char then
    char.errors = char.errors or {}
    char.errors[name] = tostring(err)
  elseif ok and char and char.errors then
    char.errors[name] = nil
  end
end

local function itemIDFromLink(link)
  if not link then return nil end
  local id = link:match("item:(%d+)")
  return id and tonumber(id) or nil
end

local function stripLink(link)
  if not link then return nil end
  return link:match("%[(.-)%]") or link
end

------------------------------------------------------------------------
-- Character basics
------------------------------------------------------------------------
local function snapBasics()
  -- While the UI is being torn down (logout, /reload) the client answers 0 for everything. Never save that.
  if (UnitXPMax("player") or 0) == 0 and (UnitLevel("player") or 0) < 60 then return end
  local name, realm = UnitName("player"), GetRealmName()
  local _, classFile = UnitClass("player")
  local version, build, date, toc = GetBuildInfo()
  char.name = name
  char.realm = realm
  char.class = classFile
  char.race = select(2, UnitRace("player"))
  char.faction = UnitFactionGroup("player")
  char.level = UnitLevel("player")
  char.xp = UnitXP("player")
  char.xpMax = UnitXPMax("player")
  char.restedXP = GetXPExhaustion and GetXPExhaustion() or nil
  char.money = GetMoney() -- copper
  char.zone = GetRealZoneText and GetRealZoneText() or GetZoneText()
  char.subZone = GetSubZoneText()
  char.client = { version = version, build = build, date = date, interface = toc }
  char.addonVersion = VERSION
  char.updated = now()
end

------------------------------------------------------------------------
-- Quest log
------------------------------------------------------------------------
local function questObjectivesModern(questID)
  local out = {}
  local objs = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(questID)
  if objs then
    for _, o in ipairs(objs) do
      out[#out + 1] = {
        text = o.text, type = o.type, done = o.finished,
        have = o.numFulfilled, need = o.numRequired,
      }
    end
  end
  return out
end

local function questObjectivesClassic(logIndex)
  local out = {}
  local n = GetNumQuestLeaderBoards and GetNumQuestLeaderBoards(logIndex) or 0
  for i = 1, n do
    local text, objType, done = GetQuestLogLeaderBoard(i, logIndex)
    local have, need = nil, nil
    if text then
      local a, b = text:match("(%d+)%s*/%s*(%d+)")
      have, need = tonumber(a), tonumber(b)
    end
    out[#out + 1] = { text = text, type = objType, done = done and true or false, have = have, need = need }
  end
  return out
end

local function snapQuestLog()
  local quests = {}
  if C_QuestLog and C_QuestLog.GetInfo and C_QuestLog.GetNumQuestLogEntries then
    -- Modern API (retail and newer Classic clients). GUESS: Forever may use this path.
    local header
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
      local info = C_QuestLog.GetInfo(i)
      if info then
        if info.isHeader then
          header = info.title
        elseif not info.isHidden then
          local q = {
            id = info.questID, title = info.title, level = info.level,
            suggestedGroup = info.suggestedGroup, zone = header,
            isComplete = C_QuestLog.IsComplete and C_QuestLog.IsComplete(info.questID) or nil,
            failed = C_QuestLog.IsFailed and C_QuestLog.IsFailed(info.questID) or nil,
            frequency = info.frequency,
            objectives = questObjectivesModern(info.questID),
          }
          if C_QuestLog.GetQuestTagInfo then
            local tag = C_QuestLog.GetQuestTagInfo(info.questID)
            if tag then q.tag = tag.tagName end
          end
          quests[#quests + 1] = q
        end
      end
    end
    char.questApi = "C_QuestLog"
  else
    -- Classic global API.
    local header
    local n = GetNumQuestLogEntries()
    for i = 1, n do
      local title, level, groupOrTag, isHeader, _, isComplete, frequency, questID = GetQuestLogTitle(i)
      if isHeader then
        header = title
      elseif title then
        quests[#quests + 1] = {
          id = questID, title = title, level = level, zone = header,
          tag = type(groupOrTag) == "string" and groupOrTag or nil,
          suggestedGroup = type(groupOrTag) == "number" and groupOrTag or nil,
          isComplete = isComplete == 1 or isComplete == true,
          failed = isComplete == -1,
          frequency = frequency,
          objectives = questObjectivesClassic(i),
        }
      end
    end
    char.questApi = "GetQuestLogTitle"
  end
  char.questLog = quests
  char.questLogUpdated = now()
  local byId = {}
  for _, q in ipairs(quests) do if q.id then byId[q.id] = q end end
  ns.logById = byId
end

------------------------------------------------------------------------
-- Completed quests
------------------------------------------------------------------------
local function snapCompleted()
  local ids
  if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
    ids = C_QuestLog.GetAllCompletedQuestIDs()
    char.completedApi = "C_QuestLog.GetAllCompletedQuestIDs"
  elseif GetQuestsCompleted then
    -- Very old API: returns a table keyed by questID.
    ids = {}
    for id in pairs(GetQuestsCompleted()) do ids[#ids + 1] = id end
    char.completedApi = "GetQuestsCompleted"
  end
  if ids then
    table.sort(ids)
    char.completedQuests = ids
    char.completedCount = #ids
    char.completedUpdated = now()
  end
end

------------------------------------------------------------------------
-- Talents
------------------------------------------------------------------------
local function snapTalentsClassic()
  local t = { api = "GetTalentInfo", trees = {} }
  local group = GetActiveTalentGroup and GetActiveTalentGroup() or nil -- dual spec, GUESS: Forever has dual spec at 40
  t.activeGroup = group
  t.numGroups = GetNumTalentGroups and GetNumTalentGroups() or nil
  for tab = 1, GetNumTalentTabs() do
    -- GetTalentTabInfo's return order differs between clients; keep the raw values too.
    local raw = { GetTalentTabInfo(tab) }
    local tree = { raw = {} , talents = {} }
    for k, v in ipairs(raw) do
      if type(v) ~= "table" then tree.raw[k] = v end
      if type(v) == "string" and not tree.name and not v:find("[/\\]") and #v < 40 then tree.name = v end
    end
    local spent = 0
    for i = 1, GetNumTalents(tab) do
      local name, _, tier, column, rank, maxRank = GetTalentInfo(tab, i)
      if name then
        tree.talents[#tree.talents + 1] = { name = name, tier = tier, column = column, rank = rank, max = maxRank }
        spent = spent + (rank or 0)
      end
    end
    tree.spent = spent
    t.trees[#t.trees + 1] = tree
  end
  t.unspent = UnitCharacterPoints and UnitCharacterPoints("player") or nil
  return t
end

local function snapTalentsModern()
  -- Retail-style trait trees. GUESS: Forever's "Legacy Talents" may not use this.
  local t = { api = "C_ClassTalents" }
  local configID = C_ClassTalents.GetActiveConfigID()
  if not configID then return nil end
  t.configID = configID
  local info = C_Traits.GetConfigInfo(configID)
  if info then t.loadoutName = info.name end
  t.nodes = {}
  for _, treeID in ipairs(info and info.treeIDs or {}) do
    for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID)) do
      local node = C_Traits.GetNodeInfo(configID, nodeID)
      if node and node.currentRank and node.currentRank > 0 then
        local entryID = node.activeEntry and node.activeEntry.entryID
        local name
        if entryID then
          local entry = C_Traits.GetEntryInfo(configID, entryID)
          if entry and entry.definitionID then
            local def = C_Traits.GetDefinitionInfo(entry.definitionID)
            if def and def.spellID then
              name = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(def.spellID)) or (GetSpellInfo and GetSpellInfo(def.spellID))
            end
          end
        end
        t.nodes[#t.nodes + 1] = { node = nodeID, rank = node.currentRank, max = node.maxRanks, name = name }
      end
    end
  end
  return t
end

local function snapTalents()
  local t
  if GetNumTalentTabs and GetTalentInfo and GetNumTalentTabs() > 0 then
    t = snapTalentsClassic()
  elseif C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits then
    t = snapTalentsModern()
  end
  if t then
    t.updated = now()
    char.talents = t
  end
end

------------------------------------------------------------------------
-- Reputation
------------------------------------------------------------------------
local STANDING = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

local function snapReputation()
  local reps = {}
  local header
  if C_Reputation and C_Reputation.GetNumFactions and C_Reputation.GetFactionDataByIndex then
    for i = 1, C_Reputation.GetNumFactions() do
      local d = C_Reputation.GetFactionDataByIndex(i)
      if d then
        if d.isHeader and not d.isHeaderWithRep then
          header = d.name
        else
          reps[#reps + 1] = {
            id = d.factionID, name = d.name, group = header,
            standing = STANDING[d.reaction] or d.reaction,
            value = d.currentStanding - d.currentReactionThreshold,
            max = d.nextReactionThreshold - d.currentReactionThreshold,
            atWar = d.atWarWith, collapsed = d.isCollapsed,
          }
        end
      end
    end
  else
    for i = 1, GetNumFactions() do
      local name, _, standingID, barMin, barMax, barValue, atWar, _, isHeader, isCollapsed, hasRep, _, _, factionID = GetFactionInfo(i)
      if isHeader and not hasRep then
        header = name
      elseif name then
        reps[#reps + 1] = {
          id = factionID, name = name, group = header,
          standing = STANDING[standingID] or standingID,
          value = barValue - barMin, max = barMax - barMin,
          atWar = atWar, collapsed = isCollapsed,
        }
      end
    end
  end
  -- Factions inside collapsed headers in your reputation pane are not listed by the game; expand them to include them.
  char.reputation = reps
  char.reputationUpdated = now()
end

------------------------------------------------------------------------
-- Equipped gear
------------------------------------------------------------------------
local SLOTS = {
  [1] = "Head", [2] = "Neck", [3] = "Shoulder", [4] = "Shirt", [5] = "Chest", [6] = "Waist",
  [7] = "Legs", [8] = "Feet", [9] = "Wrist", [10] = "Hands", [11] = "Finger1", [12] = "Finger2",
  [13] = "Trinket1", [14] = "Trinket2", [15] = "Back", [16] = "MainHand", [17] = "OffHand",
  [18] = "Ranged", [19] = "Tabard",
}

local function itemLevel(link)
  if not link then return nil end
  if C_Item and C_Item.GetDetailedItemLevelInfo then return C_Item.GetDetailedItemLevelInfo(link) end
  if GetDetailedItemLevelInfo then return GetDetailedItemLevelInfo(link) end
  return select(4, GetItemInfo(link))
end

local function snapGear()
  local gear = {}
  for slot, slotName in pairs(SLOTS) do
    local link = GetInventoryItemLink("player", slot)
    if link then
      local cur, max = GetInventoryItemDurability(slot)
      gear[slotName] = {
        id = GetInventoryItemID("player", slot) or itemIDFromLink(link),
        name = stripLink(link), link = link, ilvl = itemLevel(link),
        durability = cur, durabilityMax = max,
      }
    end
  end
  if next(gear) == nil and char.gear and next(char.gear) ~= nil and (UnitXPMax("player") or 0) == 0 then return end -- client not answering
  char.gear = gear
  char.gearUpdated = now()
  pcall(ns.RememberSet)
end

------------------------------------------------------------------------
-- Which gear the Goals and Gear pages judge. A character can have two sets, "main" and "off" (Profile.lua). The pages
-- judge the main set: while you wear the off set they use the main pieces as last seen on you, and the other way round.
-- Which one is on: the shield tells, when one of the two specs is marked set = "shield"; else /fc set main | off.
------------------------------------------------------------------------
do
  local JUDGED = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
  local function equipLoc(link)
    if not link then return nil end
    local ok, loc = pcall(function()
      if C_Item and C_Item.GetItemInfoInstant then return select(4, C_Item.GetItemInfoInstant(link)) end
      if GetItemInfoInstant then return select(4, GetItemInfoInstant(link)) end
      return select(9, GetItemInfo(link))
    end)
    return ok and loc or nil
  end
  local function store()
    local d = ClaudeCompanionDB
    if type(d) ~= "table" then return nil end
    d.ui = d.ui or {}
    return d.ui
  end
  -- true while the off set is on
  function ns.OffSetOn()
    local off = ns.P.Spec("off")
    if not off then return false end
    local main = ns.P.Spec("main")
    if off.set == "shield" or main.set == "shield" then
      local link = GetInventoryItemLink and GetInventoryItemLink("player", 17)
      local shield = equipLoc(link) == "INVTYPE_SHIELD"
      if off.set == "shield" then return shield end
      return not shield
    end
    local u = store()
    return u ~= nil and u.wearing == "off"
  end
  -- remember the set you have on
  function ns.RememberSet()
    local u = store()
    if not u then return end
    local set = {}
    for _, inv in ipairs(JUDGED) do set[inv] = (GetInventoryItemLink and GetInventoryItemLink("player", inv)) or false end
    u.sets = type(u.sets) == "table" and u.sets or {}
    u.sets[ns.OffSetOn() and "off" or "main"] = { t = time(), g = set }
  end
  -- the piece of one set ("main" or "off") in a slot: worn when that set is on, else the remembered one, else what you
  -- wear now. The second value says it is a stand-in.
  local function piece(spec, inv)
    local worn = GetInventoryItemLink and GetInventoryItemLink("player", inv)
    if (spec == "off") == ns.OffSetOn() then return worn, false end
    local u = store()
    local s = u and type(u.sets) == "table" and u.sets[spec]
    local e = type(s) == "table" and type(s.g) == "table" and s.g[inv]
    if e == nil or type(s) ~= "table" then return worn, false end
    if e == false then return nil, true end
    return e, true
  end
  function ns.SpecLink(spec, inv) return (piece(spec, inv)) end
  function ns.GearLink(inv) return piece("main", inv) end
  function ns.GearID(inv)
    local link, swapped = ns.GearLink(inv)
    if not swapped then
      local id = GetInventoryItemID and GetInventoryItemID("player", inv)
      if type(id) == "number" then return id, false end
    end
    return link and tonumber(link:match("item:(%d+)")) or nil, swapped
  end
end

------------------------------------------------------------------------
-- Bags and bank (counts by item ID, for economy advice)
------------------------------------------------------------------------
local function containerSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) end
  return GetContainerNumSlots(bag)
end

local function containerItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if info then return info.itemID, info.stackCount, info.hyperlink end
    return nil
  end
  local _, count, _, _, _, _, link, _, _, id = GetContainerItemInfo(bag, slot)
  return id or itemIDFromLink(link), count, link
end

local function scanBags(bags)
  local items = {}
  for _, bag in ipairs(bags) do
    for slot = 1, (containerSlots(bag) or 0) do
      local id, count, link = containerItem(bag, slot)
      if id then
        local e = items[id]
        if not e then
          e = { name = stripLink(link), count = 0 }
          items[id] = e
        end
        e.count = e.count + (count or 1)
      end
    end
  end
  return items
end

-- on Forever bag 5 is the REAGENT bag and the bank is bank tabs (Enum.BagIndex.CharacterBankTab_1..9),
-- not the classic -1 plus bags 5 to 11. Older versions saved only the reagent bag as "bank". (Syndicator does the same.)
local BI = Enum and Enum.BagIndex or {}
local REAGENT = BI.ReagentBag
local bankOpen = false

local function snapBags()
  local bags = scanBags({ 0, 1, 2, 3, 4 })
  if type(bags) == "table" and next(bags) == nil and char.bags and next(char.bags) ~= nil and (UnitXPMax("player") or 0) == 0 then return end
  char.bags = bags
  if REAGENT then char.reagent = scanBags({ REAGENT }) end
  char.bagsUpdated = now()
end

local function bankIndexes()
  local out = {}
  if BI.CharacterBankTab_1 then
    for i = 1, 9 do local b = BI["CharacterBankTab_" .. i]; if b then out[#out + 1] = b end end
  else
    out[1] = BI.Bank or -1
    local first = (NUM_BAG_SLOTS or 4) + 1
    for b = first, first + 6 do out[#out + 1] = b end
  end
  return out
end

local function snapBank()
  -- Bank is only readable while the bank window is open.
  local list = bankIndexes()
  local slots = 0
  for _, b in ipairs(list) do slots = slots + (containerSlots(b) or 0) end
  if slots == 0 then return end -- bank not readable right now: keep the last good copy
  char.bank = scanBags(list)
  char.bankBags = list
  char.bankUpdated = now()
end

------------------------------------------------------------------------
-- Professions / skills
------------------------------------------------------------------------
local function snapSkills()
  local skills = {}
  if GetNumSkillLines and GetSkillLineInfo then
    local header
    for i = 1, GetNumSkillLines() do
      local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
      if isHeader then header = name
      elseif name then skills[#skills + 1] = { name = name, group = header, rank = rank, max = maxRank } end
    end
  elseif GetProfessions then
    for _, idx in ipairs({ GetProfessions() }) do
      if idx then
        local name, _, rank, maxRank = GetProfessionInfo(idx)
        skills[#skills + 1] = { name = name, rank = rank, max = maxRank }
      end
    end
  end
  char.skills = skills
  char.skillsUpdated = now()
end

------------------------------------------------------------------------
-- Travel: hearth bind, Hearthstone and Astral Recall cooldowns, position, RestedXP step
------------------------------------------------------------------------
local HEARTHSTONE_ITEM, HEARTHSTONE_SPELL, ASTRAL_RECALL = 6948, 8690, 556

-- On Forever the cooldown API can hand back "secret" numbers (in combat) that raise an error when compared or added.
-- Then the cooldown is unknown (nil) and the rest of the travel section still saves.
local function cdMath(start, duration)
  if not start or start == 0 or not duration or duration <= 1.5 then return 0 end
  local r = start + duration - GetTime()
  return r > 0 and math.floor(r) or 0
end
local function cdRemaining(start, duration)
  local ok, r = pcall(cdMath, start, duration)
  if ok then return r end
  return nil
end

local function spellCooldown(id)
  if C_Spell and C_Spell.GetSpellCooldown then
    local info = C_Spell.GetSpellCooldown(id)
    if type(info) == "table" then return cdRemaining(info.startTime, info.duration) end
  end
  if GetSpellCooldown then
    local s, d = GetSpellCooldown(id)
    return cdRemaining(s, d)
  end
end

local function itemCooldown(id)
  local fn = (C_Container and C_Container.GetItemCooldown) or (C_Item and C_Item.GetItemCooldown) or GetItemCooldown
  if fn then
    local s, d = fn(id)
    return cdRemaining(s, d)
  end
end

local function spellKnown(id)
  if IsPlayerSpell then return IsPlayerSpell(id) and true or false end
  if IsSpellKnown then return IsSpellKnown(id) and true or false end
end

local function snapTravel()
  local t = { updated = now() }
  t.hearth = GetBindLocation and GetBindLocation() or nil
  t.hearthCD = itemCooldown(HEARTHSTONE_ITEM)            -- seconds left, 0 = ready
  if t.hearthCD then t.hearthReadyAt = now() + t.hearthCD end
  t.astralRecallKnown = spellKnown(ASTRAL_RECALL)
  t.astralRecallCD = spellCooldown(ASTRAL_RECALL)
  if t.astralRecallCD then t.astralRecallReadyAt = now() + t.astralRecallCD end
  t.onTaxi = UnitOnTaxi and UnitOnTaxi("player") and true or false
  t.zone = GetRealZoneText and GetRealZoneText() or GetZoneText()
  t.subZone = GetSubZoneText()
  if IsInInstance then
    local inInstance, instanceType = IsInInstance()
    t.inInstance = inInstance and true or false
    t.instanceType = instanceType
    if inInstance and GetInstanceInfo then t.instanceName = GetInstanceInfo() end
  end
  if C_Map and C_Map.GetBestMapForUnit then
    local mapID = C_Map.GetBestMapForUnit("player")
    t.mapID = mapID
    if mapID then
      local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
      if info then t.mapName = info.name end
      local pos = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapID, "player")
      if pos then
        local x, y = pos:GetXY()
        if x and y then t.x = math.floor(x * 10000 + 0.5) / 100; t.y = math.floor(y * 10000 + 0.5) / 100 end
      end
    end
  end
  if UnitPosition then
    -- World coordinates, the same frame RestedXP's .goto lines use.
    local wy, wx, _, instanceID = UnitPosition("player")
    if wx then t.worldX = math.floor(wx * 10 + 0.5) / 10; t.worldY = math.floor(wy * 10 + 0.5) / 10; t.worldMap = instanceID end
  end
  char.travel = t

  -- RestedXP keeps its position in a per-character global. GUESS: field names are from its saved file.
  local rx = _G.RXPCData
  if type(rx) == "table" then
    char.rxp = {
      guide = rx.currentGuideName, group = rx.currentGuideGroup,
      step = rx.currentStep, stepId = rx.currentStepId, updated = now(),
    }
    if type(rx.flightPaths) == "table" then
      local fp = {}
      for id, name in pairs(rx.flightPaths) do fp[id] = name end
      char.rxpFlightPaths = fp
    end
  end
end
ns.snapTravel = function() try("travel", snapTravel) end

-- Flight paths are only readable while a flight master's map is open.
local function snapFlightPaths()
  local known = char.flightPaths or {}
  local seen = 0
  if C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and C_Map and C_Map.GetBestMapForUnit then
    local mapID = C_Map.GetBestMapForUnit("player")
    local nodes = mapID and C_TaxiMap.GetAllTaxiNodes(mapID)
    if nodes then
      for _, n in ipairs(nodes) do
        -- state: 0 current, 1 reachable, 2 unreachable (not learned)
        if n.name then
          known[n.name] = { id = n.nodeID, state = n.state, known = n.state ~= 2, seen = now() }
          seen = seen + 1
        end
      end
    end
  end
  if seen == 0 and NumTaxiNodes and TaxiNodeName then
    for i = 1, NumTaxiNodes() do
      local name = TaxiNodeName(i)
      local kind = TaxiNodeGetType and TaxiNodeGetType(i) or nil -- CURRENT, REACHABLE, DISTANT, NONE
      if name then known[name] = { state = kind, known = kind ~= "DISTANT" and kind ~= "NONE", seen = now() } end
    end
  end
  char.flightPaths = known
  char.flightPathsUpdated = now()
end

------------------------------------------------------------------------
-- Snapshot driver
------------------------------------------------------------------------
------------------------------------------------------------------------
-- Profession recipes: read while a profession window is open, so the crafting page knows what you can make.
------------------------------------------------------------------------
local function snapRecipes()
  local list, prof = {}, nil
  if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs then
    local ids = C_TradeSkillUI.GetAllRecipeIDs()
    for _, id in ipairs(ids or {}) do
      local info = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(id)
      if info and info.learned then
        list[#list + 1] = { id = id, name = info.name, diff = info.difficulty or info.relativeDifficulty, n = info.numAvailable }
      end
    end
    local base = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
    if base then prof = base.professionName end
    if not prof and C_TradeSkillUI.GetTradeSkillLine then prof = select(7, C_TradeSkillUI.GetTradeSkillLine()) or select(2, C_TradeSkillUI.GetTradeSkillLine()) end
  end
  if #list == 0 and GetNumTradeSkills then
    for i = 1, GetNumTradeSkills() do
      local name, kind, numAvailable = GetTradeSkillInfo(i)
      if name and kind ~= "header" then
        local link = GetTradeSkillItemLink and GetTradeSkillItemLink(i)
        list[#list + 1] = { name = name, diff = kind, n = numAvailable, item = itemIDFromLink(link) }
      end
    end
    if GetTradeSkillLine then prof = GetTradeSkillLine() end
  end
  if #list == 0 then return end
  prof = (type(prof) == "string" and prof ~= "" and prof ~= "UNKNOWN") and prof or "Profession"
  char.recipes = char.recipes or {}
  char.recipes[prof] = { t = now(), count = #list, list = list }
end
ns.snapRecipes = function() try("recipes", snapRecipes) end

local function snapAll()
  try("basics", snapBasics)
  try("questLog", snapQuestLog)
  try("completed", snapCompleted)
  try("talents", snapTalents)
  try("reputation", snapReputation)
  try("gear", snapGear)
  try("bags", snapBags)
  try("skills", snapSkills)
  try("travel", snapTravel)
end
ns.snapAll = snapAll

-- Coalesce bursts of events into one update.
local pending = {}
local function schedule(name, fn)
  if pending[name] then return end
  pending[name] = true
  C_Timer.After(1, function()
    pending[name] = nil
    if ns.Busy() then
      ns.Defer("snap " .. name, function() try(name, fn); if char then char.updated = now() end end)
      return
    end
    try(name, fn)
    if char then char.updated = now() end
  end)
end

local function onQuestTurnedIn(questID)
  if not questID then return end
  char.turnedIn = char.turnedIn or {}
  char.turnedIn[#char.turnedIn + 1] = { id = questID, t = now(), level = UnitLevel("player") }
  logEvent("turnin", questID)
end

local function onQuestAccepted(a, b)
  -- Classic passes (logIndex, questID); retail passes (questID). Handle both.
  local questID = b or a
  char.accepted = char.accepted or {}
  char.accepted[#char.accepted + 1] = { id = questID, t = now(), level = UnitLevel("player") }
  logEvent("accept", questID)
  hook("OnQuestAccepted", questID)
end

local function onQuestRemoved(questID)
  -- Fires for both turn-ins and abandons; we can tell them apart later by checking turnedIn.
  if not questID then return end
  char.removed = char.removed or {}
  char.removed[#char.removed + 1] = { id = questID, t = now() }
  logEvent("removed", questID)
end

------------------------------------------------------------------------
-- Save now: the game only writes our file on /reload, logout or exit.
------------------------------------------------------------------------
local function saveNow(reason)
  if not char then return end
  if InCombatLockdown and InCombatLockdown() then
    print("|cffd97757Claude Companion|r: in combat, not reloading. Try again after the fight.")
    return
  end
  snapAll()
  char.lastSave = { t = now(), reason = reason or "manual" }
  logEvent("save", reason or "manual")
  ReloadUI()
end
ns.saveNow = saveNow
function ClaudeCompanion_SaveNow() saveNow("keybind") end
BINDING_HEADER_CLAUDECOMPANION = "Claude Companion"
BINDING_NAME_CLAUDECOMPANION_SAVE = "Save now (reloads the UI)"
BINDING_NAME_CLAUDECOMPANION_NOTES = "Show or hide the route"
BINDING_NAME_CLAUDECOMPANION_SNAP = "Snapshot (no reload)"
_G["BINDING_NAME_CLICK ClaudeCompanionTargetButton:LeftButton"] = "Target and star the person of the current step"
_G["BINDING_NAME_CLICK ClaudeCompanionRareButton:LeftButton"] = "Target the important rares of this zone"

local lastAutoReload = 0
local function maybeAutoReloadOnTaxi()
  -- EXPERIMENTAL and off by default: the client may refuse a reload that no key press started.
  if not (db and db.settings and db.settings.autoReloadOnTaxi) then return end
  if not (UnitOnTaxi and UnitOnTaxi("player")) then return end
  if GetTime() - lastAutoReload < 300 then return end
  lastAutoReload = GetTime()
  saveNow("taxi")
end

local function onEvent(self, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= ADDON then return end
    ClaudeCompanionDB = ClaudeCompanionDB or { characters = {} }
    db = ClaudeCompanionDB
    db.characters = db.characters or {}
    db.schema = 4
    db.settings = db.settings or {}
    if db.settings.autoArrow == nil then db.settings.autoArrow = true end
    ns.db = db
    return
  end

  if event == "PLAYER_LOGIN" then
    local key = (GetRealmName() or "?") .. "-" .. (UnitName("player") or "?")
    db.characters[key] = db.characters[key] or {}
    char = db.characters[key]
    char.sessions = (char.sessions or 0) + 1
    ns.char = char
    logEvent("login")
    if C_Timer.NewTicker then C_Timer.NewTicker(30, function() if not ns.Busy() then try("travel", snapTravel) end end) end
    C_Timer.After(4, function() hook("OnLogin") end)
    C_Timer.After(3, snapAll) -- give the client a moment to load quest and item data
    C_Timer.After(5, function() pcall(ns.RecordReals) end)
    C_Timer.After(8, function() if RequestRaidInfo and not ns.Busy() then pcall(RequestRaidInfo) end end)   -- fills the lockout list
    return
  end

  if not char then return end

  if event == "QUEST_LOG_UPDATE" then
    schedule("questLog", snapQuestLog)
    C_Timer.After(1.2, function() hook("OnQuestsChanged") end)
  elseif event == "QUEST_TURNED_IN" then
    onQuestTurnedIn(...)
    schedule("completed", snapCompleted)
    schedule("basics", snapBasics)
    local turnedIn = ...
    C_Timer.After(0.5, function() hook("OnQuestTurnedIn", turnedIn) end)
  elseif event == "QUEST_ACCEPTED" then onQuestAccepted(...)
  elseif event == "QUEST_REMOVED" then onQuestRemoved(...)
  elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "UPDATE_INVENTORY_DURABILITY" then schedule("gear", snapGear)
  elseif event == "UPDATE_FACTION" then schedule("reputation", snapReputation)
  elseif event == "CHARACTER_POINTS_CHANGED" or event == "PLAYER_TALENT_UPDATE" or event == "TRAIT_CONFIG_UPDATED"
      or event == "ACTIVE_TALENT_GROUP_CHANGED" then schedule("talents", snapTalents)
  elseif event == "PLAYER_LEVEL_UP" then
    logEvent("level", (...))
    schedule("basics", snapBasics)
  elseif event == "ZONE_CHANGED_NEW_AREA" then
    schedule("basics", snapBasics)
    schedule("travel", snapTravel)
    C_Timer.After(1.5, function()
      logEvent("zone")
      hook("OnZoneChanged")
    end)
  elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
    C_Timer.After(0.5, function() hook("OnSubZoneChanged") end)
  elseif event == "PLAYER_XP_UPDATE" or event == "PLAYER_MONEY" then schedule("basics", snapBasics)
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    local unit, _, spellID = ...
    if unit == "player" and (spellID == HEARTHSTONE_SPELL or spellID == ASTRAL_RECALL) then
      logEvent(spellID == ASTRAL_RECALL and "astralrecall" or "hearthstone", char.travel and char.travel.hearth)
      C_Timer.After(8, function() try("travel", snapTravel) end)
    end
  elseif event == "HEARTHSTONE_BOUND" then
    C_Timer.After(1, function() try("travel", snapTravel); logEvent("bind", char.travel and char.travel.hearth) end)
  elseif event == "TAXIMAP_OPENED" then schedule("flightPaths", snapFlightPaths)
  elseif event == "PLAYER_CONTROL_LOST" then
    C_Timer.After(2, function()
      if UnitOnTaxi and UnitOnTaxi("player") then
        logEvent("taxi")
        try("travel", snapTravel)
        maybeAutoReloadOnTaxi()
      end
    end)
  elseif event == "CURRENCY_DISPLAY_UPDATE" then ns.RecordReals()
  elseif event == "BOSS_KILL" then
    local id, name = ...
    ns.RecordRaidKill(name, id)
  elseif event == "ENCOUNTER_END" then
    local id, name, _, _, success = ...
    if success == 1 or success == true then ns.RecordRaidKill(name, id) end
  elseif event == "UPDATE_INSTANCE_INFO" then
    if ns.Goals and ns.Goals._RD then pcall(ns.Goals._RD.reset) end
  elseif event == "PLAYER_DEAD" then logEvent("death")
  elseif event == "BAG_UPDATE_DELAYED" then
    schedule("bags", snapBags)
    if bankOpen then schedule("bank", snapBank) end
  elseif event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" then
    if event == "BANKFRAME_OPENED" then bankOpen = true end
    schedule("bank", snapBank)
  elseif event == "BANKFRAME_CLOSED" then bankOpen = false
  elseif event == "SKILL_LINES_CHANGED" then schedule("skills", snapSkills)
  elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_UPDATE" then
    schedule("recipes", snapRecipes)
    C_Timer.After(1.5, function() hook("OnRecipes") end)
  elseif event == "PLAYER_LOGOUT" then
    -- Nothing is read here on purpose: at logout and /reload the client answers 0 xp, no gear and empty bags,
    -- and an early version saved exactly that over good data. The event-driven snapshots are already up to date.
    char.loggedOut = now()
  end
end
f:SetScript("OnEvent", function(self, event, ...)
  local ok, err = pcall(onEvent, self, event, ...)
  if not ok then recordError("event " .. tostring(event), err) end
end)

local EVENTS = {
  "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_LOGOUT",
  "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED",
  "PLAYER_EQUIPMENT_CHANGED", "UPDATE_INVENTORY_DURABILITY", "UPDATE_FACTION",
  "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED", "ACTIVE_TALENT_GROUP_CHANGED",
  "PLAYER_LEVEL_UP", "PLAYER_XP_UPDATE", "PLAYER_MONEY", "ZONE_CHANGED_NEW_AREA",
  "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "SKILL_LINES_CHANGED",
  "UNIT_SPELLCAST_SUCCEEDED", "HEARTHSTONE_BOUND", "TAXIMAP_OPENED", "PLAYER_CONTROL_LOST", "PLAYER_DEAD",
  "ZONE_CHANGED", "ZONE_CHANGED_INDOORS",
  "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_UPDATE", "CURRENCY_DISPLAY_UPDATE",
  "BOSS_KILL", "ENCOUNTER_END", "UPDATE_INSTANCE_INFO",
}
for _, e in ipairs(EVENTS) do
  -- Some events may not exist on Forever's client; registering an unknown event errors, so guard it.
  pcall(f.RegisterEvent, f, e)
end

------------------------------------------------------------------------
-- /fc            summary of what was captured
-- /fc save       snapshot and reload so the file is written (also /fcs, or bind a key)
-- /fc show       show or hide the panel          /fc help  lists the rest
-- /fc auto on|off   EXPERIMENTAL: reload by itself when a flight starts
------------------------------------------------------------------------
local function summary()
  snapAll()
  local gearCount = 0
  for _ in pairs(char.gear or {}) do gearCount = gearCount + 1 end
  print(("|cffd97757Claude Companion|r v%s: %d quests in log, %s completed, %d gear slots, %d reputations. Client %s (interface %s).")
    :format(VERSION, #(char.questLog or {}), tostring(char.completedCount or "?"), gearCount,
      #(char.reputation or {}), tostring(char.client and char.client.version), tostring(char.client and char.client.interface)))
  local t = char.travel or {}
  print(("  Hearth: %s (%s). Astral Recall: %s. Position: %s %s, %s. RestedXP: %s step %s.")
    :format(tostring(t.hearth or "?"), t.hearthCD == 0 and "ready" or (tostring(t.hearthCD or "?") .. "s"),
      t.astralRecallKnown == false and "not known" or (t.astralRecallCD == 0 and "ready" or (tostring(t.astralRecallCD or "?") .. "s")),
      tostring(t.mapName or t.zone or "?"), tostring(t.x or "?"), tostring(t.y or "?"),
      tostring(char.rxp and char.rxp.guide or "?"), tostring(char.rxp and char.rxp.step or "?")))
  local errs = 0
  for k, v in pairs(char.errors or {}) do
    errs = errs + 1
    print("|cffff5555  " .. k .. " failed:|r " .. v)
  end
  if errs == 0 then print("  All sections OK. Type /fc save to write it to disk now.") end
end

ns.summary = summary

SLASH_CLAUDECOMPANION1 = "/fc"
SLASH_CLAUDECOMPANION2 = "/cc"
SLASH_CLAUDECOMPANION3 = "/claude"
SlashCmdList.CLAUDECOMPANION = function(msg)
  if not char then print("|cffd97757Claude Companion|r: not ready yet.") return end
  msg = (msg or ""):lower():match("^%s*(.-)%s*$")
  if msg == "save" then saveNow("slash")
  elseif msg == "notes" or msg == "route" or msg == "show" then hook("ToggleNotes")
  elseif msg == "way" or msg == "arrow" then hook("PointArrow", true)
  elseif msg == "arrow on" or msg == "arrow off" then
    db.settings.autoArrow = (msg == "arrow on")
    print("|cffd97757Claude Companion|r: arrow follows the route: " .. (db.settings.autoArrow and "on" or "off") .. ".")
    hook("PointArrow")
  elseif msg == "snap" then hook("Snap", "manual")
  elseif msg == "snap auto on" or msg == "snap auto off" then
    db.settings.autoSnap = (msg == "snap auto on")
    print("|cffd97757Claude Companion|r: automatic snapshots on quest accept and turn-in: " .. (db.settings.autoSnap and "on" or "off") .. ".")
  elseif msg:sub(1, 2) == "q " or msg:sub(1, 5) == "find " then hook("Find", msg:gsub("^%S+%s+", ""))
  elseif msg == "now" or msg == "plan" or msg == "prep" then hook("ShowTab", "now")
  elseif msg == "raids" or msg == "raid" then hook("ShowTab", "raids")
  elseif msg == "loot" or msg == "gear" then hook("ShowTab", "loot")
  elseif msg == "herbs" or msg == "herb" then hook("ShowTab", "herbs")
  elseif msg == "crafting" or msg == "craft" or msg == "alchemy" or msg == "alch" or msg == "recipes" then hook("ShowTab", "alch")
  elseif msg == "gold" or msg == "econ" then hook("ShowTab", "econ")
  elseif msg == "set main" or msg == "set off" then hook("SetWearing", msg:sub(5))
  elseif msg == "cue" then hook("OpenCue")
  elseif msg == "signal" then hook("ToggleSignal")
  elseif msg == "rares" or msg == "rare" then hook("ToggleRares")
  elseif msg:sub(1, 5) == "lotus" then hook("Lotus", msg:sub(6))
  elseif msg:sub(1, 9) == "bind rare" then hook("BindRare", msg:sub(10))
  elseif msg == "bind" or msg:sub(1, 5) == "bind " then hook("BindTarget", msg:sub(6))
  elseif msg:sub(1, 5) == "paid " then hook("SetPaid", msg:sub(6))
  elseif msg == "next" or msg == "prev" or msg == "follow" or msg == "later" or msg == "reset" then
    print("|cffd97757Claude Companion|r: there are no routes. The Now tab shows what to do next.")
  elseif msg == "brief" then hook("Briefing", true)
  elseif msg == "auto on" or msg == "auto off" then
    db.settings.autoReloadOnTaxi = (msg == "auto on")
    print("|cffd97757Claude Companion|r: reload on flight start is " .. (db.settings.autoReloadOnTaxi and "ON (experimental)" or "off") .. ".")
  elseif msg == "help" then
    print("|cffd97757Claude Companion|r commands:")
    print("  /fc            status summary")
    print("  /fc show       show or hide the panel")
    print("  /fc save       save now (reloads the UI)")
    print("  /fc snap       instant snapshot, no reload      /fc snap auto on|off")
    print("  /fc q <words>  what does this quest lead to")
    print("  /fc auto on|off  EXPERIMENTAL: save by itself when a flight starts")
    print("  /fc now | raids | loot | gold | herbs | crafting   open that view   /fc brief   briefing for the dungeon or raid you are in")
    print("  /fc set main | off   say which of your two gear sets you are wearing now\n  /cue   combat cues (shaman so far): size, sound, place, test")
    print("  /fc signal   show or hide the small line that says what to do while the panel is closed")
    print("  /fc paid <item> <price each, like 30s or 3g50s>   set what you paid")
    print("  /fc lotus   nearest Black Lotus spawn point and an arrow to it      /fc lotus on|off   the pings")
    print("  /fc rares   show or hide the Important Rares window      /fc bind rare <key>   key that targets the rares of this zone")
  else summary() end
end
SLASH_CLAUDECOMPANIONSAVE1 = "/fcs"
SlashCmdList.CLAUDECOMPANIONSAVE = function() if char then saveNow("slash") end end

(function(...)
-- Generated by assets.py: cells of skin\atlas.tga as { left, right, top, bottom, width, height } (width and height in units).
local _, ns = ...
ns.SkinAtlas = {
  btn_n = { 0.003906, 0.128906, 0.003906, 0.058594, 64, 28 },
  btn_p = { 0.136719, 0.261719, 0.003906, 0.058594, 64, 28 },
  btn_r = { 0.269531, 0.394531, 0.003906, 0.058594, 64, 28 },
  btn_hl = { 0.402344, 0.527344, 0.003906, 0.058594, 64, 28 },
  tab_on = { 0.535156, 0.660156, 0.003906, 0.058594, 64, 28 },
  tab_off = { 0.667969, 0.792969, 0.003906, 0.058594, 64, 28 },
  chip = { 0.800781, 0.847656, 0.003906, 0.035156, 24, 16 },
  chip_o = { 0.855469, 0.902344, 0.003906, 0.035156, 24, 16 },
  card = { 0.910156, 0.972656, 0.003906, 0.066406, 32, 32 },
  card_line = { 0.003906, 0.066406, 0.074219, 0.136719, 32, 32 },
  glow = { 0.074219, 0.167969, 0.074219, 0.167969, 48, 48 },
  row_sel = { 0.175781, 0.425781, 0.074219, 0.117188, 128, 22 },
  row_hl = { 0.433594, 0.683594, 0.074219, 0.117188, 128, 22 },
  fill = { 0.691406, 0.753906, 0.074219, 0.105469, 32, 16 },
  fade_v = { 0.761719, 0.777344, 0.074219, 0.136719, 8, 32 },
  fade_h = { 0.785156, 0.847656, 0.074219, 0.089844, 32, 8 },
  disc = { 0.855469, 0.917969, 0.074219, 0.136719, 32, 32 },
  shadow = { 0.003906, 0.128906, 0.175781, 0.300781, 64, 64 },
  pip = { 0.136719, 0.167969, 0.175781, 0.207031, 16, 16 },
  cap = { 0.175781, 0.199219, 0.175781, 0.222656, 12, 24 },
  corner = { 0.207031, 0.332031, 0.175781, 0.300781, 64, 64 },
  bolt = { 0.339844, 0.371094, 0.175781, 0.207031, 16, 16 },
  check = { 0.378906, 0.410156, 0.175781, 0.207031, 16, 16 },
  hourglass = { 0.417969, 0.449219, 0.175781, 0.207031, 16, 16 },
  alert = { 0.457031, 0.488281, 0.175781, 0.207031, 16, 16 },
  lock = { 0.496094, 0.527344, 0.175781, 0.207031, 16, 16 },
  skull = { 0.535156, 0.566406, 0.175781, 0.207031, 16, 16 },
  plus = { 0.574219, 0.605469, 0.175781, 0.207031, 16, 16 },
  minus = { 0.613281, 0.644531, 0.175781, 0.207031, 16, 16 },
  caret = { 0.652344, 0.683594, 0.175781, 0.207031, 16, 16 },
  white = { 0.691406, 0.707031, 0.175781, 0.191406, 8, 8 },
}
end)(ADDON, ns);
(function(...)
-- The look shared by every window ("The Farseer's War Table",
-- painted by Grok Imagine). Art lives in skin\, its cell table in SkinAtlas.lua, fonts in fonts\.
--   S.c / S.h     the palette as { r, g, b, a } and as |cff codes
--   S.Window      the frame of a window: slate, bronze edge, painted title band, medallion, title, close button
--   S.Kit         a drawing surface on a frame with pooled textures, texts and buttons: reset, draw, done
-- Storm blue means "do this now" and nothing else. At most one thing per screen wears it.

local ADDON, ns = ...
local S = {}
ns.Skin = S

local floor, max, min = math.floor, math.max, math.min
local ROOT = "Interface\\AddOns\\" .. ADDON .. "\\"
local ART = ROOT .. "skin\\"
local W8 = "Interface\\Buttons\\WHITE8X8"
local ATLAS = ART .. "atlas"
local CELL = ns.SkinAtlas or {}
S.ART, S.W8 = ART, W8

------------------------------------------------------------------------
-- Palette
------------------------------------------------------------------------
S.c, S.h = {}, {}
for name, hex in pairs({
  night = "14110E", pane = "1C1814", card = "26201A", cardHi = "30271E", trough = "0D0B09", hair = "5C4526", bronze = "B8893A",
  gold = "F2C14E", leatherText = "F6D98F", cream = "F3E9D6", sand = "C9BBA0", ash = "988E7C", storm = "4CC9FF", stormDeep = "1B6FA8",
  ready = "6FD36B", ember = "FF9A3C", urgent = "FF5A4D", done = "7FA37A", steel = "9DB0C4", snipe = "C58BFF", white = "FFFFFF", black = "000000", amber = "E0A52E",
}) do
  S.c[name] = { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255, 1 }
  S.h[name] = "|cff" .. hex:lower()
end
local C, H = S.c, S.h
function S.a(c, a) return { c[1], c[2], c[3], a } end

------------------------------------------------------------------------
-- Fonts. A font file the client cannot open falls back to the game's own.
------------------------------------------------------------------------
local FD = ROOT .. "fonts\\"
local CINZEL, MARC, BODY, BOLD, NUM, NUMB = FD .. "Cinzel-Bold.ttf", FD .. "Marcellus-Regular.ttf", FD .. "AlegreyaSans-Medium.ttf",
  FD .. "AlegreyaSans-Bold.ttf", FD .. "BarlowSemiCondensed-Medium.ttf", FD .. "BarlowSemiCondensed-SemiBold.ttf"
local STYLE = {
  titleL = { CINZEL, 22, C.gold }, title = { CINZEL, 20, C.gold }, titleS = { CINZEL, 15, C.gold },
  heroL = { MARC, 18, C.cream }, hero = { MARC, 16, C.cream }, heroS = { MARC, 14, C.cream },
  bar = { MARC, 14, C.leatherText }, barS = { MARC, 13, C.leatherText }, btn = { MARC, 13, C.leatherText }, btnS = { MARC, 12, C.leatherText },
  name = { BOLD, 13, C.cream }, nameS = { BOLD, 12, C.cream }, body = { BODY, 12, C.sand }, bodyL = { BODY, 13, C.sand }, foot = { BODY, 11, C.ash },
  chipD = { NUMB, 10, C.cream, true }, cap = { NUMB, 10, C.ash }, over = { NUMB, 10, C.sand }, chip = { NUMB, 10, C.cream },
  num = { NUM, 12, C.cream }, numS = { NUM, 11, C.cream }, numB = { NUMB, 13, C.cream }, numL = { NUMB, 16, C.cream }, bigS = { NUMB, 18, C.gold }, big = { NUMB, 26, C.gold },
}
S.STYLE = STYLE
local fonts = {}
function S.Font(name)
  local f = fonts[name]
  if f then return f end
  local st = STYLE[name] or STYLE.body
  f = CreateFont("ClaudeSkinFont_" .. name)
  local ok, res = pcall(f.SetFont, f, st[1], st[2], "")
  if not ok or res == false or not f:GetFont() then
    S.fontFail = true
    pcall(f.SetFont, f, "Fonts\\FRIZQT__.TTF", max(9, st[2] - 1), "")
  end
  f:SetTextColor(st[3][1], st[3][2], st[3][3])
  if f.SetShadowColor then f:SetShadowColor(0, 0, 0, st[4] and 0 or 0.9); f:SetShadowOffset(1, -1) end
  fonts[name] = f
  return f
end

------------------------------------------------------------------------
-- Texture pieces
------------------------------------------------------------------------
-- point one texture at an atlas cell; fx / fy mirror it; a, b, c, d crop inside the cell (0 to 1)
local toCell
toCell = function(t, name, fx, fy, a, b, c, d)
  local q = CELL[name] or CELL.white
  t:SetTexture(ATLAS)
  local l, r, tp, bt = q[1], q[2], q[3], q[4]
  if a then
    local w, h = r - l, bt - tp
    l, r, tp, bt = l + w * a, l + w * b, tp + h * c, tp + h * d
  end
  if fx then l, r = r, l end
  if fy then tp, bt = bt, tp end
  t:SetTexCoord(l, r, tp, bt)
  return t
end
S.Cell = toCell
local function tint(t, c, a) t:SetVertexColor(c[1], c[2], c[3], a or c[4] or 1) end

-- an item's icon and quality without ever failing: the client's cache, then MarketData
local QCOL = { [0] = "|cff9d9d9d", "|cffffffff", "|cff1eff00", "|cff4a9dff", "|cffb56bff", "|cffff8000", "|cffe6cc80", "|cffe6cc80" }
S.QRGB = { [0] = { 0.42, 0.40, 0.36 }, { 0.62, 0.58, 0.50 }, { 0.12, 0.85, 0.10 }, { 0.10, 0.50, 0.95 }, { 0.64, 0.25, 0.93 }, { 1, 0.50, 0 }, { 0.9, 0.8, 0.5 }, { 0.9, 0.8, 0.5 } }
function S.Item(id, fallbackName)
  local gi = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name, q, ic
  if (id or fallbackName) and gi then
    local ok, n, _, qual, _, _, _, _, _, _, tex = pcall(gi, id or fallbackName)
    if ok and n then name, q, ic = n, qual, tex end
  end
  local md = ClaudeCompanionMarketData
  local items = type(md) == "table" and type(md.items) == "table" and md.items
  if items and not id and fallbackName and not ic then      -- only a name: look the id up once
    if not S.idOf then S.idOf = {}; for k, v in pairs(items) do if type(v) == "table" and v.n then S.idOf[v.n] = tonumber(k) end end end
    id = S.idOf[fallbackName]
  end
  local m = id and items and items[tostring(id)]
  if m then
    name = name or m.n; q = q or m.q
    if not ic and m.ic then ic = tostring(m.ic):find("\\") and m.ic or ("Interface\\Icons\\" .. m.ic) end
  end
  if not ic and id then
    local f = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    if f then local ok, t = pcall(f, id); if ok then ic = t end end
  end
  return name or fallbackName or (id and ("item " .. id)) or "?", q, ic or "Interface\\Icons\\INV_Misc_QuestionMark"
end
function S.QName(name, q) return (QCOL[q or 1] or QCOL[1]) .. tostring(name) .. "|r" end
function S.ItemTip(id)
  if not id then return nil end
  return function(tt)
    if tt.SetHyperlink then tt:SetHyperlink("item:" .. id) end
  end
end

------------------------------------------------------------------------
-- A drawing surface. Coordinates are units from the frame's top left, y downwards.
------------------------------------------------------------------------
local KIT = {}
KIT.__index = KIT

function S.Kit(frame, opt)
  local K = setmetatable({ f = frame, tex_ = {}, txt_ = {}, btn_ = {}, nt = 0, nx = 0, nb = 0, opt = opt or {} }, KIT)
  return K
end

function KIT:reset()
  self.nt, self.nx, self.nb = 0, 0, 0
  self.pulse_, self.heroOn = nil, nil
end
-- hide what this redraw did not use. Call last.
function KIT:done()
  for i = self.nt + 1, #self.tex_ do local t = self.tex_[i]; if t._on then t._on = nil; t:Hide() end end
  for i = self.nx + 1, #self.txt_ do local t = self.txt_[i]; if t._on then t._on = nil; t:Hide() end end
  for i = self.nb + 1, #self.btn_ do local b = self.btn_[i]; if b._on then b._on = nil; b:SetScript("OnUpdate", nil); b:Hide() end end
  local g = self.glow
  if g then
    if self.heroOn then g:Show() else g:Hide() end
    if g.ag then
      if self.pulse_ then if not g.ag:IsPlaying() then g.ag:Play() end else g.ag:Stop(); g:SetAlpha(0.6) end
    end
  end
end

function KIT:raw(x, y, w, h, layer, sub)
  self.nt = self.nt + 1
  local t = self.tex_[self.nt]
  if not t then t = self.f:CreateTexture(nil, "ARTWORK"); self.tex_[self.nt] = t end
  t:SetDrawLayer(layer or "ARTWORK", sub or 0)
  t:ClearAllPoints()
  t:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, -y)
  t:SetSize(max(0.5, w), max(0.5, h))
  if t._blend then t:SetBlendMode("BLEND"); t._blend = nil end
  if t._desat then t:SetDesaturated(false); t._desat = nil end
  t:SetAlpha(1)
  if not t._on then t._on = true; t:Show() end
  return t
end
function KIT:rect(x, y, w, h, c, layer, sub, a)
  local t = self:raw(x, y, w, h, layer, sub)
  t:SetTexture(W8)
  t:SetTexCoord(0, 1, 0, 1)
  tint(t, c, a)
  return t
end
function KIT:cell(name, x, y, w, h, c, layer, sub, a, add)
  local t = self:raw(x, y, w, h, layer, sub)
  toCell(t, name)
  tint(t, c or C.white, a)
  if add then t:SetBlendMode("ADD"); t._blend = true end
  return t
end
function KIT:pic(path, x, y, w, h, c, layer, sub, a, add)
  local t = self:raw(x, y, w, h, layer, sub)
  t:SetTexture(path)
  t:SetTexCoord(0, 1, 0, 1)
  tint(t, c or C.white, a)
  if add then t:SetBlendMode("ADD"); t._blend = true end
  return t
end
-- left cap, middle, right cap; cap is the cap width in units (4 px of texture per 2 u is fine for these)
function KIT:slice3(name, x, y, w, h, cap, frac, c, layer, sub, a)
  cap = min(cap, w / 2)
  for i = 1, 3 do
    local xx = i == 1 and x or i == 2 and x + cap or x + w - cap
    local ww = i == 2 and (w - 2 * cap) or cap
    if ww > 0 then
      local t = self:raw(xx, y, ww, h, layer, sub)
      toCell(t, name, nil, nil, i == 1 and 0 or i == 2 and frac or 1 - frac, i == 1 and frac or i == 2 and 1 - frac or 1, 0, 1)
      tint(t, c or C.white, a)
    end
  end
end
function KIT:slice9(name, x, y, w, h, cap, frac, c, layer, sub, a, hollow, add)
  local cx, cy = min(cap, w / 2), min(cap, h / 2)
  for j = 1, 3 do
    for i = 1, 3 do
      if not (hollow and i == 2 and j == 2) then
        local xx = i == 1 and x or i == 2 and x + cx or x + w - cx
        local ww = i == 2 and (w - 2 * cx) or cx
        local yy = j == 1 and y or j == 2 and y + cy or y + h - cy
        local hh = j == 2 and (h - 2 * cy) or cy
        if ww > 0.2 and hh > 0.2 then
          local t = self:raw(xx, yy, ww, hh, layer, sub)
          toCell(t, name, nil, nil, i == 1 and 0 or i == 2 and frac or 1 - frac, i == 1 and frac or i == 2 and 1 - frac or 1,
            j == 1 and 0 or j == 2 and frac or 1 - frac, j == 1 and frac or j == 2 and 1 - frac or 1)
          tint(t, c or C.white, a)
          if add then t:SetBlendMode("ADD"); t._blend = true end
        end
      end
    end
  end
end

-- one line of text; ym is the MIDDLE of the line. o: align, w, c (color), a
function KIT:t(x, ym, s, style, o)
  self.nx = self.nx + 1
  local f = self.txt_[self.nx]
  if not f then f = self.f:CreateFontString(nil, "OVERLAY"); f:SetDrawLayer("OVERLAY", 7); self.txt_[self.nx] = f end
  style = style or "body"
  if f._st ~= style then f:SetFontObject(S.Font(style)); f._st = style end
  local al = o and o.align or "LEFT"
  f:ClearAllPoints()
  if f.SetWordWrap then f:SetWordWrap(false) end
  if f.SetMaxLines then f:SetMaxLines(1) end
  f:SetWidth(o and o.w or 0)
  f:SetJustifyH(al)
  f:SetPoint(al == "CENTER" and "CENTER" or al, self.f, "TOPLEFT", x, -ym)
  local c = o and o.c or STYLE[style][3]
  f:SetTextColor(c[1], c[2], c[3], o and o.a or 1)
  f:SetText(s or "")
  if not f._on then f._on = true; f:Show() end
  return f
end
-- a paragraph from its top; returns the string and its height
function KIT:para(x, y, w, s, style, o)
  local f = self:t(x, y, "", style, nil)
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, -y)
  f:SetWidth(w)
  if f.SetWordWrap then f:SetWordWrap(true) end
  if f.SetMaxLines then f:SetMaxLines(o and o.lines or 0) end
  f:SetJustifyH(o and o.align or "LEFT")
  if o and o.c then f:SetTextColor(o.c[1], o.c[2], o.c[3], 1) end
  f:SetText(s or "")
  local h = f:GetStringHeight() or 12
  if type(h) ~= "number" or h < 10 then h = 12 end
  return f, h
end
function S.Width(f) local ok, w = pcall(f.GetStringWidth, f); return ok and type(w) == "number" and w or 40 end

-- a click / hover area. hl: "row" (default), "btn", "card" or false
function KIT:hit(x, y, w, h, click, tip, hl, o)
  self.nb = self.nb + 1
  local b = self.btn_[self.nb]
  if not b then
    b = CreateFrame("Button", nil, self.f)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    b.hl:SetBlendMode("ADD")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(me, button)
      if me.itemID and ((IsShiftKeyDown and IsShiftKeyDown()) or (IsControlKeyDown and IsControlKeyDown())) then
        local gi = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        local _, link = gi("item:" .. me.itemID)
        if link and HandleModifiedItemClick then pcall(HandleModifiedItemClick, link) end
        return
      end
      if me.click then ns.safe("click", me.click)(button) end
    end)
    b:SetScript("OnEnter", function(me)
      if me.onEnter then me.onEnter(me) end
      if not me.tip then return end
      GameTooltip:SetOwner(me, me.anchor or "ANCHOR_RIGHT")
      local ok = pcall(me.tip, GameTooltip, me)
      if ok then
        GameTooltip:Show()
        if me.itemID and GameTooltip_ShowCompareItem then pcall(GameTooltip_ShowCompareItem, GameTooltip) end
      else GameTooltip:Hide() end
    end)
    b:SetScript("OnLeave", function(me) if me.onLeave then me.onLeave(me) end; if me.tip then GameTooltip:Hide() end end)
    self.btn_[self.nb] = b
  end
  b:ClearAllPoints()
  b:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, -y)
  b:SetSize(max(1, w), max(1, h))
  b:SetFrameLevel((self.f:GetFrameLevel() or 1) + 3 + (o and o.up or 0))
  b.click, b.tip, b.itemID, b.anchor = click, tip, o and o.item, self.opt.anchor
  b.onEnter, b.onLeave = nil, nil
  if hl == nil then hl = "row" end
  if b._hl ~= hl then
    b._hl = hl
    if hl == "btn" then toCell(b.hl, "btn_hl"); b.hl:SetAlpha(0.28)
    elseif hl then toCell(b.hl, "row_hl"); b.hl:SetAlpha(0.9)
    else b.hl:SetAlpha(0) end
  end
  if not b._on then b._on = true; b:Show() end
  return b
end

------------------------------------------------------------------------
-- Pieces
------------------------------------------------------------------------
function KIT:pane(x, y, w, h, a)
  self:rect(x, y, w, h, C.black, "BACKGROUND", 1, 0.9)
  self:rect(x + 1, y + 1, w - 2, h - 2, C.hair, "BACKGROUND", 2, 0.85)
  self:rect(x + 2, y + 2, w - 4, h - 4, C.pane, "BACKGROUND", 3, a or 1)
  self:cell("fade_v", x + 2, y + 2, w - 4, 14, C.white, "BACKGROUND", 4, 0.55)
end
function KIT:plate(x, y, w, h, a)
  self:rect(x, y, w, h, C.hair, "BORDER", 0, 0.7)
  self:rect(x + 1, y + 1, w - 2, h - 2, C.trough, "BORDER", 1, a or 0.92)
end
-- the leather title bar of a section. o: count, h, tint ("storm" | "red"), glyph, right (text), fold (true / false), click, tip
function KIT:bar(x, y, w, title, o)
  o = o or {}
  local h = o.h or 24
  local tc = o.tint == "storm" and { 0.50, 0.86, 1.15, 1 } or o.tint == "red" and { 1.25, 0.55, 0.48, 1 } or C.white
  local t = self:raw(x, y, w, h, "BORDER", 3)
  if S.noArt then t:SetTexCoord(0, 1, 0, 1); t:SetColorTexture(0.24, 0.16, 0.10, 1)
  else
    t:SetTexture(ART .. "bar", "REPEAT", "CLAMP")
    t:SetTexCoord(0, w / 256, 0, 1)
  end
  t:SetVertexColor(min(1, tc[1]), min(1, tc[2]), min(1, tc[3]), 1)
  self:rect(x, y, w, 1, C.black, "BORDER", 4, 0.9)
  self:rect(x, y + 1, w, 1, C.leatherText, "BORDER", 4, 0.30)
  self:rect(x, y + h - 1, w, 1, C.black, "BORDER", 4, 0.9)
  self:cell("cap", x, y, h * 0.42, h, C.white, "BORDER", 5)
  self:cell("cap", x + w - h * 0.42, y, h * 0.42, h, C.white, "BORDER", 5)
  local tx = x + h * 0.42 + 8
  if o.glyph then self:cell(o.glyph, tx - 2, y + h / 2 - 7, 14, 14, o.gc or C.leatherText, "ARTWORK", 3); tx = tx + 16 end
  local f = self:t(tx, y + h / 2, title, h >= 24 and "bar" or "barS")
  local ex = tx + S.Width(f) + 8
  if o.count then local g = self:t(ex, y + h / 2 + 0.5, tostring(o.count), "num", { c = C.sand }); ex = ex + S.Width(g) + 8 end
  local rx = x + w - h * 0.42 - 8
  if o.fold ~= nil then self:cell(o.fold and "plus" or "minus", rx - 10, y + h / 2 - 6, 12, 12, C.leatherText, "ARTWORK", 3); rx = rx - 18 end
  if o.right then local g = self:t(rx, y + h / 2, o.right, o.rstyle or "foot", { align = "RIGHT", c = o.rc or C.sand }); rx = rx - S.Width(g) - 8 end
  if o.click or o.tip then self:hit(x, y, w, h, o.click, o.tip) end
  return ex, rx
end
function KIT:caps(x, y, w, s, right)
  local f = self:t(x, y + 6, s:upper(), "cap", { c = C.gold })
  local fw = S.Width(f)
  local rw = 0
  if right then local g = self:t(x + w, y + 6, right, "foot", { align = "RIGHT" }); rw = S.Width(g) + 6 end
  if w - fw - 8 - rw > 4 then self:rect(x + fw + 8, y + 6, w - fw - 8 - rw, 1, C.hair, "ARTWORK", 0, 0.8) end
end
-- state: "ready" "wait" "urgent" "done" "blocked" "gold" or nil. o: a (alpha), sel
local STATE = { ready = C.ready, wait = C.ember, urgent = C.urgent, gold = C.gold, storm = C.storm, steel = C.steel, snipe = C.snipe }
S.STATE = STATE
function KIT:card(x, y, w, h, state, o)
  local a = o and o.a or 1
  local v = state == "done" and 0.66 or 1
  self:slice9("card", x, y, w, h, 6, 0.1875, { v, v, v, 1 }, "BORDER", 2, a)
  local sc = state and STATE[state]
  if sc then self:rect(x + 2, y + 3, 3, h - 6, sc, "ARTWORK", 1) end
end
-- the one "do this now" card. o: pulse, calm (a plain card, nothing to do), gold (a headline on a reading page)
function KIT:hero(x, y, w, h, o)
  o = o or {}
  if o.calm then self:card(x, y, w, h); return end
  if o.gold then
    self:card(x, y, w, h, nil, { sel = true })
    self:slice9("card_line", x, y, w, h, 6, 0.1875, C.gold, "ARTWORK", 1, 0.75, true)
    return
  end
  self:card(x, y, w, h, nil, { sel = true })
  self:rect(x + 3, y + 3, w - 6, h - 6, C.stormDeep, "BORDER", 3, 0.26)
  self:cell("row_sel", x + 3, y + 3, w - 6, h - 6, C.storm, "BORDER", 4, 0.10, true)
  self:pic(ART .. "bolt", x + 6, y - 7, w - 12, 18, C.white, "ARTWORK", 2, 0.62, true)
  self:slice9("card_line", x - 1, y - 1, w + 2, h + 2, 7, 0.1875, C.storm, "ARTWORK", 1, 1, true)
  -- the glow sits on its own frame so one animation can breathe it
  local g = self.glow
  if not g then
    g = CreateFrame("Frame", nil, self.f)
    g.t = {}
    g:SetSize(10, 10)
    g:SetPoint("TOPLEFT")
    if g.CreateAnimationGroup then
      local ok = pcall(function()
        g.ag = g:CreateAnimationGroup()
        local an = g.ag:CreateAnimation("Alpha")
        an:SetFromAlpha(0.35); an:SetToAlpha(1); an:SetDuration(1.3)
        if an.SetSmoothing then an:SetSmoothing("IN_OUT") end
        g.ag:SetLooping("BOUNCE")
      end)
      if not ok then g.ag = nil end
    end
    g:SetAlpha(0.6)
    self.glow = g
  end
  g:ClearAllPoints()
  g:SetPoint("TOPLEFT", self.f, "TOPLEFT", x - 10, -(y - 10))
  g:SetSize(w + 20, h + 20)
  local cap, n = 16, 0
  for j = 1, 3 do
    for i = 1, 3 do
      if not (i == 2 and j == 2) then
        n = n + 1
        local t = g.t[n]
        if not t then t = g:CreateTexture(nil, "BACKGROUND"); t:SetBlendMode("ADD"); g.t[n] = t end
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", g, "TOPLEFT", i == 1 and 0 or i == 2 and cap or w + 20 - cap, -(j == 1 and 0 or j == 2 and cap or h + 20 - cap))
        t:SetSize(i == 2 and (w + 20 - 2 * cap) or cap, j == 2 and max(1, h + 20 - 2 * cap) or cap)
        toCell(t, "glow", nil, nil, i == 1 and 0 or i == 2 and 0.3333 or 0.6667, i == 1 and 0.3333 or i == 2 and 0.6667 or 1, j == 1 and 0 or j == 2 and 0.3333 or 0.6667, j == 1 and 0.3333 or j == 2 and 0.6667 or 1)
        tint(t, C.storm, 0.9)
      end
    end
  end
  self.heroOn = true
  self.pulse_ = o.pulse
end
-- o: primary, red, small, icon, glyph, tip, disabled, w is required
function KIT:button(x, y, w, h, label, click, o)
  o = o or {}
  local cell = o.primary and "btn_p" or o.red and "btn_r" or "btn_n"
  self:slice3(cell, x, y, w, h, 7, 0.109, nil, "ARTWORK", 3, o.disabled and 0.45 or 1)
  local lab = self:t(0, 0, label, h >= 24 and "btn" or "btnS", { align = "LEFT", c = o.primary and C.white or o.lc, a = o.disabled and 0.5 or 1 })
  local lw = S.Width(lab)
  local iw = (o.icon or o.glyph) and 16 or 0
  if lw + iw > w - 8 then lw = w - 8 - iw; lab:SetWidth(lw) end
  local lx = x + (w - lw - iw) / 2
  lab:ClearAllPoints()
  lab:SetPoint("LEFT", self.f, "TOPLEFT", lx + iw, -(y + h / 2 - 0.5))
  if o.icon then
    local t = self:pic(o.icon, lx - 1, y + h / 2 - 7, 14, 14, nil, "OVERLAY", 1); t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  elseif o.glyph then self:cell(o.glyph, lx - 1, y + h / 2 - 7, 14, 14, o.primary and C.white or C.leatherText, "OVERLAY", 1) end
  return self:hit(x, y, w, h, not o.disabled and click or nil, o.tip, not o.disabled and "btn" or false, { up = 1 })
end
-- items = { { key, label, width or nil } }; o: right, h, tips = { key = fn }
function KIT:toggles(x, y, items, cur, pick, o)
  o = o or {}
  local h = o.h or 20
  local ws, total = {}, 0
  for i, it in ipairs(items) do
    local w = it[3]
    if not w then
      S.probe = S.probe or UIParent:CreateFontString(nil, "OVERLAY")
      S.probe:SetFontObject(S.Font("btnS")); S.probe:SetText(it[2]); S.probe:Hide()
      w = floor(S.Width(S.probe) + 21)
    end
    ws[i] = w; total = total + w
  end
  local bx = o.right and x - total or x
  self:rect(bx - 1, y - 1, total + 2, h + 2, C.hair, "BORDER", 5, 0.9)
  self:rect(bx, y, total, h, C.trough, "BORDER", 6, 1)
  local x0 = bx
  for i, it in ipairs(items) do
    local on = it[1] == cur
    if on then self:slice3("btn_n", bx, y, ws[i], h, 6, 0.109, C.white, "ARTWORK", 1)
    elseif i > 1 and items[i - 1][1] ~= cur then self:rect(bx, y + 3, 1, h - 6, C.hair, "ARTWORK", 0, 0.8) end
    self:t(bx + ws[i] / 2, y + h / 2 - 0.5, it[2], "btnS", { align = "CENTER", c = on and C.gold or C.sand })
    local key = it[1]
    self:hit(bx, y, ws[i], h, function() pick(key) end, o.tips and o.tips[key] or o.tip, on and false or "row", { up = 1 })
    bx = bx + ws[i]
  end
  return total, x0
end
local CHIPS = {
  buy = { C.ready, { 0.05, 0.10, 0.05 } }, sell = { C.gold, { 0.12, 0.08, 0.02 } }, snipe = { C.snipe, { 0.10, 0.04, 0.16 } }, storm = { C.storm, { 0.02, 0.10, 0.16 } },
  hold = { { 0.225, 0.262, 0.306 }, { 0.78, 0.86, 0.95 } }, wait = { { 0.33, 0.20, 0.08 }, { 1, 0.70, 0.38 } }, urgent = { { 0.36, 0.09, 0.07 }, { 1, 0.56, 0.50 } },
  done = { { 0.13, 0.20, 0.12 }, { 0.62, 0.80, 0.60 } }, ready = { { 0.12, 0.27, 0.12 }, { 0.62, 0.95, 0.58 } }, gold = { { 0.36, 0.26, 0.08 }, C.gold },
}
-- o: w (fixed width), right (x is the right edge). returns the width
function KIT:chip(x, y, label, kind, o)
  o = o or {}
  local h = o.h or 16
  local k = CHIPS[kind]
  local f = self:t(0, 0, label, (k and k[1][2] > 0.5) and "chipD" or "chip", { c = k and k[2] or C.sand })
  local w = o.w or floor(S.Width(f) + 13)
  if o.right then x = x - w end
  if k then self:slice3("chip", x, y, w, h, 6, 0.25, k[1], "ARTWORK", 4)
  else self:slice3("chip_o", x, y, w, h, 6, 0.25, C.hair, "ARTWORK", 4) end
  f:ClearAllPoints()
  f:SetPoint("CENTER", self.f, "TOPLEFT", x + w / 2, -(y + h / 2))
  return w
end
function KIT:glyph(name, x, y, s, c, a) return self:cell(name, x, y, s, s, c or C.sand, "ARTWORK", 5, a) end
function KIT:badge(x, y, n, storm, s)
  s = s or 18
  self:cell("disc", x - 1, y - 1, s + 2, s + 2, C.black, "ARTWORK", 4, 0.8)
  self:cell("disc", x, y, s, s, storm and C.storm or C.bronze, "ARTWORK", 5)
  if type(n) == "string" and CELL[n] then self:cell(n, x + 2, y + 2, s - 4, s - 4, storm and { 0.02, 0.10, 0.16 } or { 0.12, 0.08, 0.02 }, "OVERLAY", 1)
  else local f = self:t(x + s / 2, y + s / 2, tostring(n), "numB", { align = "CENTER", c = { 0.10, 0.07, 0.02 } }); return f end
end
-- a framed icon. what = texture path or fileID; o: q (quality), dim, item (adds the item tooltip and shift/ctrl click), click, tip, round
function KIT:icon(x, y, s, what, o)
  o = o or {}
  self:rect(x - 1, y - 1, s + 2, s + 2, C.black, "ARTWORK", 3, 0.95)
  local q = o.q and S.QRGB[o.q] or C.hair
  self:rect(x, y, s, s, q, "ARTWORK", 4, o.dim and 0.45 or 1)
  local e = s >= 26 and 1.5 or 1
  local t = self:raw(x + e, y + e, s - 2 * e, s - 2 * e, "ARTWORK", 5)
  t:SetTexture(what or "Interface\\Icons\\INV_Misc_QuestionMark")
  t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  if o.dim then t:SetVertexColor(0.55, 0.53, 0.50, 0.85); t:SetDesaturated(true); t._desat = true else t:SetVertexColor(1, 1, 1, 1) end
  if o.item or o.tip or o.click then return self:hit(x, y, s, s, o.click, o.tip or S.ItemTip(o.item), false, { up = 2, item = o.item }) end
  return t
end
-- frac 0 to 1
function KIT:progress(x, y, w, h, frac, c, label)
  frac = max(0, min(1, tonumber(frac) or 0))
  self:rect(x, y, w, h, C.black, "ARTWORK", 1, 0.95)
  self:rect(x + 1, y + 1, w - 2, h - 2, C.hair, "ARTWORK", 2, 0.55)
  self:rect(x + 1.5, y + 1.5, w - 3, h - 3, C.trough, "ARTWORK", 3, 1)
  if frac > 0 then self:cell("fill", x + 1.5, y + 1.5, max(1, (w - 3) * frac), h - 3, c or (frac >= 1 and C.ready or C.amber), "ARTWORK", 4) end
  if label then self:t(x + w / 2, y + h / 2, label, "chip", { align = "CENTER", c = C.white }) end
end
function KIT:pips(x, y, n, on, s, gap)
  s, gap = s or 10, gap or 2
  for i = 1, n do
    local xx = x + (i - 1) * (s + gap)
    self:cell("pip", xx, y, s, s, i <= on and C.ready or C.hair, "ARTWORK", 3, i <= on and 1 or 0.9)
    if i > on then self:cell("pip", xx + 1, y + 1, s - 2, s - 2, C.trough, "ARTWORK", 4) end
  end
  return n * (s + gap) - gap
end
function KIT:why(x, y, w, s, lines)
  local f, h = self:para(x + 10, y + 4, w - 18, H.gold .. "Why:|r " .. tostring(s), "body", { lines = lines or 2 })
  self:rect(x, y, w, h + 9, C.black, "BORDER", 5, 0.28)
  self:rect(x, y, 2, h + 9, C.gold, "ARTWORK", 1)
  return h + 9
end
function KIT:still(name, x, y, w, h, size, a)
  return self:pic(ART .. "still_" .. name, x + w - size - 6, y + h - size - 6, size, size, { 0.90, 0.78, 0.60, 1 }, "BACKGROUND", 6, a or 0.13)
end
function KIT:zebra(x, y, w, h, i) if i % 2 == 0 then self:rect(x, y, w, h, C.cream, "BACKGROUND", 7, 0.028) end end
function KIT:selrow(x, y, w, h)
  self:cell("row_sel", x, y, w, h, C.white, "BORDER", 1, 0.8)
  self:rect(x, y, 2, h, C.gold, "ARTWORK", 1)
  self:rect(x, y + h - 1, w, 1, C.gold, "BORDER", 2, 0.35)
end
-- label over value on a small card
function KIT:tile(x, y, w, h, label, value, o)
  o = o or {}
  if o.gold then self:hero(x, y, w, h, { gold = true }) else self:card(x, y, w, h, nil, { a = o.a }) end
  self:t(x + 10, y + 13, label:upper(), "cap", { w = w - 16 })
  self:t(x + 10, y + h - (h > 50 and h * 0.36 or 15), value, o.style or "numB", { w = w - 16, c = o.c })
end
function KIT:kv(x, y, w, label, value, o)
  self:t(x, y + 9, label, "body", { c = o and o.lc })
  self:t(x + w, y + 9, value, "num", { align = "RIGHT" })
end
-- a calm card for "nothing here": glyph, title, one line
function KIT:empty(x, y, w, title, line, glyph, h)
  h = h or 54
  self:card(x, y, w, h)
  self:glyph(glyph or "check", x + 14, y + h / 2 - 10, 20, glyph == "lock" and C.ash or C.ready)
  if line then
    self:t(x + 46, y + h / 2 - 9, title, "hero", { w = w - 56 })
    self:t(x + 46, y + h / 2 + 10, line, "body", { w = w - 56 })
  else self:t(x + 46, y + h / 2, title, "heroS", { w = w - 56 }) end
end
-- a thin track with a thumb: first (0 based), shown, total
function KIT:scroll(x, y, h, first, shown, total)
  if total <= shown then return end
  self:rect(x, y, 4, h, C.trough, "ARTWORK", 1, 0.9)
  local th = max(18, h * shown / total)
  self:rect(x, y + (h - th) * first / max(1, total - shown), 4, th, C.bronze, "ARTWORK", 2, 0.95)
end
-- the tabs of a window, standing on the line y. items = { { key, label, icon } }
function KIT:tabs(x, y, items, cur, pick, o)
  o = o or {}
  local h = o.h or 28
  for _, it in ipairs(items) do
    local on = it[1] == cur
    local w = it[4] or o.w or 90
    local yy = on and y - h - 2 or y - h
    self:slice3(on and "tab_on" or "tab_off", x, yy, w, on and h + 2 or h, 8, 0.125, C.white, "ARTWORK", 1)
    if on then self:rect(x + 3, y - 2, w - 6, 2, C.gold, "ARTWORK", 3) end
    local f = self:t(0, 0, it[2], h >= 28 and "btn" or "btnS", { c = on and C.gold or C.sand })
    local iw = it[3] and 20 or 0
    local lx = x + (w - S.Width(f) - iw) / 2
    f:ClearAllPoints()
    f:SetPoint("LEFT", self.f, "TOPLEFT", lx + iw, -(yy + h / 2 + 1))
    if it[3] then self:icon(lx, yy + h / 2 - 7, 16, it[3], { dim = false }) end
    local key = it[1]
    self:hit(x, yy, w, h, function() pick(key) end, it.tip, on and false or "row", { up = 1 })
    x = x + w + (o.gap or 2)
  end
  return x
end

------------------------------------------------------------------------
-- Window frame, built once per window. o: tb (title band height), med (medallion size), scene (width), over, title, titleStyle, close (function)
-- returns a table with :Page{ med, scene, title, over, sub }
------------------------------------------------------------------------
local WIN = {}
WIN.__index = WIN
function S.Window(F, o)
  o = o or {}
  local w = setmetatable({ f = F, o = o }, WIN)
  local tb, E = o.tb or 54, 8
  local function tx(layer, sub, parent) return (parent or F):CreateTexture(nil, layer, nil, sub) end
  local base = tx("BACKGROUND", -8)
  base:SetAllPoints()
  base:SetTexture(W8)
  tint(base, C.night, o.alpha or 1)
  local sl = tx("BACKGROUND", -7)
  sl:SetPoint("TOPLEFT", 2, -2); sl:SetPoint("BOTTOMRIGHT", -2, 2)
  sl:SetTexture(ART .. "slate", "REPEAT", "REPEAT")
  w.slate = sl
  local top = tx("BACKGROUND", -6)
  toCell(top, "fade_v"); top:SetPoint("TOPLEFT", 2, -tb); top:SetPoint("TOPRIGHT", -2, -tb); top:SetHeight(70); top:SetVertexColor(1, 1, 1, 0.5)
  local bot = tx("BACKGROUND", -6)
  toCell(bot, "fade_v", nil, true); bot:SetPoint("BOTTOMLEFT", 2, 2); bot:SetPoint("BOTTOMRIGHT", -2, 2); bot:SetHeight(60); bot:SetVertexColor(1, 1, 1, 0.5)
  -- title band
  local band = tx("BACKGROUND", -5)
  band:SetTexture(W8); tint(band, { 0.045, 0.037, 0.032 }, 0.88)
  band:SetPoint("TOPLEFT", E, -E); band:SetPoint("TOPRIGHT", -E, -E); band:SetHeight(tb - E)
  local sc = tx("BACKGROUND", -4)
  sc:SetPoint("TOPRIGHT", -E, -E); sc:SetSize(o.scene or (tb - E) * 8, tb - E)
  w.sceneT = sc
  local dark = tx("BACKGROUND", -3)
  toCell(dark, "fade_v", nil, true); dark:SetPoint("TOPLEFT", E, -(tb - 26)); dark:SetPoint("TOPRIGHT", -E, -(tb - 26)); dark:SetHeight(26); dark:SetVertexColor(1, 1, 1, 0.6)
  local line = tx("BACKGROUND", -1)
  line:SetTexture(W8); tint(line, C.bronze, 1); line:SetPoint("TOPLEFT", E, -tb + 1); line:SetPoint("TOPRIGHT", -E, -tb + 1); line:SetHeight(1.5)
  local line2 = tx("BACKGROUND", -1)
  line2:SetTexture(W8); tint(line2, C.black, 0.9); line2:SetPoint("TOPLEFT", E, -tb - 0.5); line2:SetPoint("TOPRIGHT", -E, -tb - 0.5); line2:SetHeight(1.5)
  -- bronze edge
  local edge = CreateFrame("Frame", nil, F)
  edge:SetAllPoints()
  w.edge = edge
  local function strip(file, a, b, horiz, fx, fy)
    local t = edge:CreateTexture(nil, "ARTWORK")
    t:SetPoint(a); t:SetPoint(b)
    t:SetTexture(ART .. file, horiz and "REPEAT" or "CLAMP", horiz and "CLAMP" or "REPEAT")
    if horiz then t:SetHeight(E) else t:SetWidth(E) end
    t._horiz, t._fx, t._fy = horiz, fx, fy
    return t
  end
  w.strips = { strip("edge_h", "TOPLEFT", "TOPRIGHT", true), strip("edge_h", "BOTTOMLEFT", "BOTTOMRIGHT", true, nil, true),
    strip("edge_v", "TOPLEFT", "BOTTOMLEFT", false), strip("edge_v", "TOPRIGHT", "BOTTOMRIGHT", false, true) }
  local cs = o.corner or 34
  for i, p in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
    if not (i == 1 and o.med ~= false) then
      local t = edge:CreateTexture(nil, "OVERLAY", nil, 2)
      toCell(t, "corner", i % 2 == 0, i > 2)
      t:SetSize(cs, cs)
      t:SetPoint(p, (i % 2 == 0) and 3 or -3, i > 2 and -3 or 3)
    end
  end
  -- medallion, overhanging the corner
  if o.med ~= false then
    local ms = o.med or 60
    local mf = CreateFrame("Frame", nil, F)
    mf:SetSize(ms, ms)
    mf:SetPoint("TOPLEFT", o.mx or -9, o.my or 9)
    local sh = mf:CreateTexture(nil, "BACKGROUND")
    toCell(sh, "shadow"); sh:SetPoint("TOPLEFT", -5, 3); sh:SetPoint("BOTTOMRIGHT", 7, -9); sh:SetVertexColor(1, 1, 1, 0.85)
    w.medT = mf:CreateTexture(nil, "ARTWORK")
    w.medT:SetAllPoints()
    w.medF = mf
  end
  local tl = o.tx or ((o.med ~= false and ((o.med or 60) + 1)) or 18)
  w.overT = F:CreateFontString(nil, "OVERLAY")
  w.overT:SetFontObject(S.Font("over"))
  w.overT:SetPoint("LEFT", F, "TOPLEFT", tl, -(o.oy or 18))
  w.titleT = F:CreateFontString(nil, "OVERLAY")
  w.titleT:SetFontObject(S.Font(o.titleStyle or "title"))
  w.titleT:SetPoint("LEFT", F, "TOPLEFT", tl - 1, -(o.ty or 36))
  if o.close ~= false then
    local c = CreateFrame("Button", nil, F, "UIPanelCloseButton")
    c:SetSize(24, 24)
    c:SetPoint("TOPRIGHT", o.cx or -5, o.cy or -6)
    if o.close then c:SetScript("OnClick", o.close) end
    w.close = c
  end
  w:Fit()
  w:Page(o)
  return w
end
-- tile the slate and the edges to the window's size (again after a resize)
function WIN:Fit()
  local F = self.f
  local fw, fh = F:GetWidth() or 400, F:GetHeight() or 400
  self.slate:SetTexCoord(0, fw / 256, 0, fh / 256)
  for _, t in ipairs(self.strips) do
    if t._horiz then t:SetTexCoord(0, fw / 128, t._fy and 1 or 0, t._fy and 0 or 1) else t:SetTexCoord(t._fx and 1 or 0, t._fx and 0 or 1, 0, fh / 128) end
  end
  -- levels: the edge over the content, the medallion over the edge
  local l = F:GetFrameLevel() or 1
  self.edge:SetFrameLevel(l + 1)
  if self.medF then self.medF:SetFrameLevel(l + 12) end
  if self.close then self.close:SetFrameLevel(l + 14) end
end
function WIN:Page(p)
  if p.medallion and self.medT and self._m ~= p.medallion then self._m = p.medallion; self.medT:SetTexture(ART .. p.medallion) end
  if p.painting ~= nil and self._s ~= p.painting then
    self._s = p.painting
    if p.painting then self.sceneT:SetTexture(ART .. "scene_" .. p.painting); self.sceneT:Show() else self.sceneT:Hide() end
  end
  if p.over then self.overT:SetText(p.over) end
  if p.title then self.titleT:SetText(p.title) end
end

------------------------------------------------------------------------
-- A small line chart without axes: high, low and time span in the corners
------------------------------------------------------------------------
function S.Spark(K, x, y, w, h, pts, c)
  local n = #pts
  if n < 2 then K:t(x + w / 2, y + h / 2, "no history yet", "foot", { align = "CENTER" }) return end
  local t0, t1 = pts[1][1], pts[n][1]
  local lo, hi = math.huge, -math.huge
  for _, p in ipairs(pts) do lo = min(lo, p[2]); hi = max(hi, p[2]) end
  if hi <= lo then hi = lo + 1 end
  local N = min(56, floor(w / 5))
  local cw, j, prev = w / N, 1, nil
  for k = 1, N do
    local t = t0 + (t1 - t0) * (k - 1) / (N - 1)
    while j < n - 1 and pts[j + 1][1] <= t do j = j + 1 end
    local a, b = pts[j], pts[j + 1]
    local span = b[1] - a[1]
    local v = span > 0 and (a[2] + (b[2] - a[2]) * max(0, min(1, (t - a[1]) / span))) or b[2]
    local yy = y + h - 3 - (v - lo) / (hi - lo) * (h - 8)
    K:rect(x + (k - 1) * cw, yy, cw, y + h - yy, c, "ARTWORK", 1, 0.16)
    K:rect(x + (k - 1) * cw, yy - 0.8, cw, 1.6, c, "ARTWORK", 2, 1)
    if prev and math.abs(prev - yy) > 1.6 then K:rect(x + (k - 1) * cw - 0.8, min(prev, yy) - 0.8, 1.6, math.abs(prev - yy) + 1.6, c, "ARTWORK", 2, 1) end
    prev = yy
  end
  K:t(x + 4, y + 7, ns.Coins(hi), "numS", { c = C.sand })
  K:t(x + 4, y + h - 7, ns.Coins(lo), "numS", { c = C.sand })
  local d = floor((t1 - t0) / 86400 + 0.5)
  K:t(x + w - 4, y + h - 7, d >= 2 and (d .. " days") or (max(1, floor((t1 - t0) / 3600 + 0.5)) .. " h"), "foot", { align = "RIGHT" })
end

------------------------------------------------------------------------
-- Words to signals
------------------------------------------------------------------------
function S.Plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
-- "resets in 2d 21h" -> chip text, chip kind, card state
function S.State(s)
  if not s then return nil end
  local p = S.Plain(s)
  local l = p:lower()
  if l == "" then return nil end
  if l:find("ready now", 1, true) or l:find("in your log", 1, true) or l:find("hand in", 1, true) then return p, "ready", "ready" end
  if l:find("missing", 1, true) or l:find("under your floor", 1, true) then return p, "urgent", "urgent" end
  if l:find("^resets in") or l:find("^ready in") or l:find("^ends in") then
    if not l:find("%dd") then return p, "urgent", "urgent" end
    return p, "wait", "wait"
  end
  if l:find("short", 1, true) or l:find("^needs") or l:find("^after") or l:find("^opens") or l:find("^behind") or l:find("^%d+ of %d+$") then return p, "wait", "wait" end
  return p, nil, nil
end

------------------------------------------------------------------------
-- When the game has not restarted since the new files arrived it cannot open them. Then everything is drawn from plain
-- colors, and S.noArt lets the panel say so.
------------------------------------------------------------------------
do
  local probe = CreateFont("ClaudeSkinProbe")
  local ok, res = pcall(probe.SetFont, probe, STYLE.num[1], 12, "")
  if not ok or res == false or not probe:GetFont() then S.noArt = true end
  if S.noArt then
    local FLAT = { btn_n = { 0.30, 0.20, 0.12, 1 }, btn_p = { 0.10, 0.44, 0.66, 1 }, btn_r = { 0.42, 0.10, 0.08, 1 }, tab_on = { 0.36, 0.25, 0.14, 1 }, tab_off = { 0.14, 0.11, 0.08, 1 },
      card = { 0.15, 0.125, 0.10, 1 }, chip = { 1, 1, 1, 1 }, chip_o = { 1, 1, 1, 0.25 }, fill = { 1, 1, 1, 1 }, row_sel = { 1, 0.75, 0.25, 0.18 }, row_hl = { 1, 1, 1, 0.10 }, btn_hl = { 1, 1, 1, 0.25 },
      disc = { 1, 1, 1, 1 }, pip = { 1, 1, 1, 1 }, white = { 1, 1, 1, 1 }, cap = { 0.45, 0.33, 0.16, 1 } }
    toCell = function(t, name)
      local c = FLAT[name] or { 0, 0, 0, 0 }
      t:SetTexCoord(0, 1, 0, 1)
      t:SetColorTexture(c[1], c[2], c[3], c[4])
      return t
    end
    S.Cell = toCell
    KIT.pic = function(self, path, x, y, w, h, c, layer, sub, a, add)
      local t = self:raw(x, y, w, h, layer, sub)
      t:SetTexCoord(0, 1, 0, 1)
      if tostring(path):find(ART, 1, true) then t:SetColorTexture(0, 0, 0, 0) else t:SetTexture(path); tint(t, c or C.white, a) end
      return t
    end
    local fit, page = WIN.Fit, WIN.Page
    WIN.Fit = function(w)
      fit(w)
      w.slate:SetColorTexture(0, 0, 0, 0)
      for _, t in ipairs(w.strips) do t:SetColorTexture(C.bronze[1] * 0.6, C.bronze[2] * 0.6, C.bronze[3] * 0.6, 1) end
    end
    WIN.Page = function(w, p)
      page(w, p)
      w.sceneT:Hide()
      if w.medT then w.medT:SetTexture("Interface\\Icons\\Spell_Nature_BloodLust") end
    end
  end
end
end)(ADDON, ns)
