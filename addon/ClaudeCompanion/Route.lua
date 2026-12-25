-- Claude Companion: the live route.
-- Your assistant can write an ordered list of steps into Notes.lua from outside the game. This file works out, from
-- the game's own quest state, which steps are already done and which one is next, with no reload and no
-- round trip. It re-checks whenever a quest changes, you change zone, or every few seconds.
--
-- The route is split into chapters. Chapters you "follow" are worked through in order; the others
-- (dungeon chapters, by default) wait until you follow them or walk into that dungeon.
--
-- the route is sized to the XP you need. Each step is one of:
--   m = 1     must: dungeon quests, keys, attunements and the quests that open them. Shown even at 60.
--   (plain)   the XP quests the plan needs to reach 60. Hidden once you are 60.
--   sp = N    spare: hidden. Comes back, best first, when the plan falls short of 60 (measured against your
--             XP bar), when you add a chapter's spare quests yourself, or when you pick the quest up anyway.

local ADDON, ns = ...
local R = {}
ns.Route = R

local function notes() return type(ClaudeCompanionNotes) == "table" and ClaudeCompanionNotes or nil end
ns.notes = notes

------------------------------------------------------------------------
-- Quest state, straight from the game (with our own snapshot as a fallback)
------------------------------------------------------------------------
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, ...)
  if ok then return v end
  return nil
end

function R.Completed(q)
  local v
  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then v = call(C_QuestLog.IsQuestFlaggedCompleted, q)
  elseif IsQuestFlaggedCompleted then v = call(IsQuestFlaggedCompleted, q) end
  if v then return true end
  return ns.turnedInNow and ns.turnedInNow[q] or false
end

function R.InLog(q)
  if ns.logById and ns.logById[q] then return true end
  if C_QuestLog and C_QuestLog.IsOnQuest then return call(C_QuestLog.IsOnQuest, q) and true or false end
  if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
    local i = call(C_QuestLog.GetLogIndexForQuestID, q)
    return i ~= nil and i ~= 0
  end
  if GetQuestLogIndexByID then return (call(GetQuestLogIndexByID, q) or 0) > 0 end
  return false
end

function R.Ready(q)
  if C_QuestLog and C_QuestLog.IsComplete then
    local v = call(C_QuestLog.IsComplete, q)
    if v ~= nil then return v and true or false end
  end
  local l = ns.logById and ns.logById[q]
  return l and l.isComplete and true or false
end

-- Is objective number `obj` of quest q finished? nil when the game does not say.
function R.ObjectiveDone(q, obj)
  if not (C_QuestLog and C_QuestLog.GetQuestObjectives) then return nil end
  local objs = call(C_QuestLog.GetQuestObjectives, q)
  local o = type(objs) == "table" and objs[obj]
  if not o then return nil end
  return o.finished and true or false
end

-- "3/10 Thick Yeti Fur; 0/2 Pristine Yeti Horn" for a quest in the log, or nil.
function R.Progress(q)
  if not (C_QuestLog and C_QuestLog.GetQuestObjectives) then return nil end
  local objs = call(C_QuestLog.GetQuestObjectives, q)
  if type(objs) ~= "table" then return nil end
  local parts = {}
  for _, o in ipairs(objs) do
    if o and not o.finished and o.text and o.text ~= "" then parts[#parts + 1] = o.text end
  end
  if #parts == 0 then return nil end
  return table.concat(parts, "; ")
end

function R.PlayerPos()
  if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
  local map = call(C_Map.GetBestMapForUnit, "player")
  if not map then return nil end
  local pos = call(C_Map.GetPlayerMapPosition, map, "player")
  if not pos then return map end
  local x, y = pos:GetXY()
  if not x then return map end
  return map, x * 100, y * 100
end

-- How far the step is from where you stand: distance in percent of the zone map and a compass word, or the zone
-- name when it is on another map. Returns nil when it is close or unknown.
local DIRS = { "east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east" }
function R.Trip(step)
  if not step or not step.x or not step.map then return nil end
  local map, px, py = R.PlayerPos()
  if not map then return nil end
  if map ~= step.map then
    if not step.zone then return nil end
    local zone = GetRealZoneText and GetRealZoneText() or ""
    if zone == step.zone then return nil end       -- a sub-map of the same zone (a cave, a city district)
    return { other = true, zone = step.zone, via = step.via }
  end
  if not px then return nil end
  local dx, dy = step.x - px, step.y - py
  local d = math.sqrt(dx * dx + dy * dy)
  if d < 25 then return nil end
  local a = (math.atan2 or math.atan)(dy, dx)      -- map y grows to the south
  return { d = math.floor(d + 0.5), dir = DIRS[math.floor(a / (math.pi / 4) + 0.5) % 8 + 1], zone = step.zone, via = step.via }
end
function R.TripText(step, short)
  local t = R.Trip(step)
  if not t then return nil end
  if short then return t.other and ("in " .. t.zone) or ("far " .. t.dir) end
  local s = t.other and ("Long trip: this is in " .. t.zone .. ".")
    or ("Long trip: far to the " .. t.dir .. ", about " .. t.d .. "% of the map across" .. (t.zone and (" " .. t.zone) or "") .. ".")
  if t.via then s = s .. " " .. t.via end
  return s
end

------------------------------------------------------------------------
-- Step state
------------------------------------------------------------------------
-- A step: { kind=, quest=, title=, ch=, who=, zone=, to=, bind=, map=, x=, y=, note=, obj=, after=, xp=, src= }
-- kind: "turnin" (done when the quest is completed), "accept" (done when in the log or completed),
--       "do" (done when the quest's objectives, or objective `obj`, are finished),
--       "travel" (done on arriving in `to`), "hearth" (done when your hearthstone is bound to `bind`),
--       "note" (done when you click it).
-- travel, hearth and note steps also count as passed once a later step near them is done.
-- src: "x" = an extra that RestedXP does not have; "c" = an own routing step.
local SOFT = { travel = true, hearth = true, note = true }
local PASS_WINDOW = 45 -- a soft step is passed when a quest step at most this many rows later is done

local function routeTable()
  local n = notes()
  if not ns.db or not n then return { done = {}, defer = {}, spare = {}, skip = {}, fill = 0 } end
  local r = ns.db.route
  if type(r) ~= "table" or r.generated ~= n.generated then
    r = { generated = n.generated, done = {}, defer = {} }
    ns.db.route = r
  end
  r.done = r.done or {}
  r.defer = r.defer or {}
  r.spare = r.spare or {} -- chapters whose spare quests you added
  r.skip = r.skip or {}   -- dungeon chapters you are not running
  r.fill = r.fill or 0    -- spare quests up to this rank are switched on to cover an XP shortfall
  return r
end
R.Table = routeTable

local function lower(s) return type(s) == "string" and s:lower() or "" end

-- A quest giver that will not offer the quest below a reputation standing. rep = { id, name, at }.
-- Returns true / false, and your standing as text; nil when the faction is not in your reputation pane (unknown: do not block).
local RANK = { Hated = 1, Hostile = 2, Unfriendly = 3, Neutral = 4, Friendly = 5, Honored = 6, Revered = 7, Exalted = 8 }
function R.RepOK(rep)
  local need = RANK[rep.at]
  local list = ns.char and ns.char.reputation
  if not need or type(list) ~= "table" then return nil end
  for _, f in pairs(list) do
    if type(f) == "table" and (f.id == rep.id or f.name == rep.name) then
      local have = RANK[f.standing]
      if not have then return nil end
      return have >= need, tostring(f.standing) .. ((f.value and f.max) and (" " .. f.value .. "/" .. f.max) or "")
    end
  end
  return nil
end

-- Returns state, detail. state: "done", "blocked" (cannot be done as things stand), "wait" (not yet), "open".
function R.State(i, step, zone, sub, bind)
  local st = routeTable()
  if st.done[i] then return "done" end
  local kind, q = step.kind, step.quest
  if kind == "turnin" and q then
    if R.Completed(q) then return "done" end
    if not R.InLog(q) then return "blocked", "not in your log" end
    -- ev: the last objective only completes at the hand-in itself (an escort or "bring it back" quest), so go there anyway
    if not R.Ready(q) and not step.ev then return "wait", "objectives not finished" end
    return "open"
  elseif kind == "accept" and q then
    if R.Completed(q) or R.InLog(q) then return "done" end
    if step.after and not R.Completed(step.after) then return "wait", "opens after the quest before it is turned in" end
    if step.rep then
      local ok, have = R.RepOK(step.rep)
      if ok == false then return "wait", "needs " .. step.rep.name .. " " .. step.rep.at .. (have and (", you are " .. have) or "") end
    end
    return "open"
  elseif kind == "do" and q then
    if R.Completed(q) or R.Ready(q) then return "done" end
    if not R.InLog(q) then return "blocked", "not in your log" end
    if step.obj and R.ObjectiveDone(q, step.obj) then return "done" end
    return "open"
  elseif kind == "travel" then
    local to = lower(step.to)
    if to ~= "" and (to == zone or to == sub) then return "arrived" end
    return "open"
  elseif kind == "hearth" then
    local b = lower(step.bind)
    if b ~= "" and bind ~= "" and (b == bind or b:find(bind, 1, true) or bind:find(b, 1, true)) then return "done" end
    return "open"
  end
  return "open"
end

function R.SetDone(i, done)
  local st = routeTable()
  st.done[i] = done and true or nil
  R.Refresh()
end

function R.Reset()
  if ns.db then ns.db.route = nil end
  R.viewCh = nil
  R.Refresh()
end
ns.ResetRoute = function()
  R.Reset()
  print("|cffd97757Claude Companion|r: route unticked.")
end

------------------------------------------------------------------------
-- Chapters
------------------------------------------------------------------------
function R.Chapters()
  local n = notes()
  return n and n.chapters or {}
end

-- Is chapter c being followed? Dungeon ("side") chapters wait until you say so.
function R.Followed(c)
  local ch = R.Chapters()[c]
  local st = routeTable()
  if st.skip[c] then return false end
  local v = st.defer[c]
  if v == nil then
    if not (ch and ch.side) then return true end
    -- Dungeon focus: dungeon chapters you are high enough for are followed unless you pause them.
    local n = notes()
    if n and n.focus == "dungeons" then
      local lvl = (UnitLevel and UnitLevel("player")) or 0
      return lvl >= (ch.enter or 0) - 1
    end
    return false
  end
  return not v
end

function R.Follow(c, follow)
  local st = routeTable()
  st.defer[c] = not follow
  if follow then st.skip[c] = nil end
  R.Refresh()
end

-- Add or remove a chapter's spare quests.
function R.SpareOn(c) return routeTable().spare[c] and true or false end
function R.SetSpare(c, on)
  routeTable().spare[c] = on and true or nil
  R.Refresh()
end

-- "I am not running this dungeon": its XP leaves the plan, and spare quests fill the gap.
function R.Skipped(c) return routeTable().skip[c] and true or false end
function R.SetSkipped(c, on)
  routeTable().skip[c] = on and true or nil
  R.Refresh()
end

------------------------------------------------------------------------
-- The XP budget
------------------------------------------------------------------------
-- XP still needed to reach 60, from the live XP bar. 0 at 60. nil while the client has no answer yet.
function R.NeedTo60()
  local n = notes()
  local lvl = UnitLevel and UnitLevel("player") or 60
  if lvl >= 60 then return 0 end
  local max = UnitXPMax and UnitXPMax("player") or 0
  if max == 0 then return nil end
  local need = max - (UnitXP and UnitXP("player") or 0)
  for l = lvl + 1, 59 do need = need + ((n and n.xptab and n.xptab[l]) or 200000) end
  return need
end

local spareFor, spareList
local function spareQuests()
  local n = notes()
  if spareFor ~= (n and n.generated) then
    spareFor, spareList = n and n.generated, {}
    local seen = {}
    for _, s in ipairs(n and n.route or {}) do
      if s.sp and s.quest and s.kind == "turnin" and not seen[s.quest] then
        seen[s.quest] = true
        spareList[#spareList + 1] = { rank = s.sp, q = s.quest, v = s.v or s.xp or 0, ch = s.ch or 1 }
      end
    end
    table.sort(spareList, function(a, b) return a.rank < b.rank end)
  end
  return spareList
end

local function inDungeon()
  if IsInInstance then
    local inside, kind = IsInInstance()
    if inside and (kind == "party" or kind == "raid") then return true end
  end
  return false
end
R.InDungeon = inDungeon

------------------------------------------------------------------------
-- Evaluate: every step's state, each chapter's progress, and which step is next.
------------------------------------------------------------------------
function R.Evaluate()
  local n = notes()
  local steps = n and n.route or {}
  local chapters = R.Chapters()
  local states, details = {}, {}
  local zone = lower(GetRealZoneText and GetRealZoneText() or "")
  local sub = lower(GetSubZoneText and GetSubZoneText() or "")
  local bind = lower(GetBindLocation and GetBindLocation() or "")
  for i, step in ipairs(steps) do
    local ok, s, d = pcall(R.State, i, step, zone, sub, bind)
    if not ok then s, d = "open", nil end
    states[i], details[i] = s, d
  end
  -- "Not in your log" is only a problem when nothing on the route will give you the quest. If its pickup is
  -- still ahead, the step is simply waiting.
  local pickup = {}
  for i, step in ipairs(steps) do
    if step.kind == "accept" and step.quest and states[i] ~= "done" then pickup[step.quest] = true end
  end
  for i, step in ipairs(steps) do
    if states[i] == "blocked" and step.quest and pickup[step.quest] then states[i], details[i] = "wait", nil end
  end
  local st = routeTable()
  -- The budget: what the visible plan still pays against what you still need. Short? Switch on spare quests.
  local lvl = UnitLevel and UnitLevel("player") or 60
  local need = R.NeedTo60()
  local held = n and n.held or {}
  local function spareActive(step)
    if st.spare[step.ch or 1] or (lvl < 60 and st.fill >= step.sp) then return true end
    -- you picked it up after this plan was made: you want it
    return step.quest and not held[step.quest] and R.InLog(step.quest) or false
  end
  local function planned()
    local total, live = 0, {}
    for i, step in ipairs(steps) do
      local c = step.ch or 1
      local ch = chapters[c]
      if step.kind == "turnin" and states[i] ~= "done" and ch and ch.counts and not st.skip[c]
         and (not step.sp or spareActive(step)) then
        total = total + (step.v or step.xp or 0)
        live[c] = true
      end
    end
    for c, ch in ipairs(chapters) do
      if live[c] and ch.kx and ch.counts then total = total + ch.kx end
    end
    return total
  end
  local plannedXP = planned()
  -- Only after the shortfall has held for ten seconds: the client can report odd XP values while it loads.
  local nowT = GetTime and GetTime() or 0
  local short = need and need > 0 and plannedXP < need
  if not short then R.shortSince = nil elseif not R.shortSince then R.shortSince = nowT end
  if short and nowT - R.shortSince >= 10 then
    for _, sq in ipairs(spareQuests()) do
      if plannedXP >= need then break end
      if sq.rank > st.fill then
        st.fill = sq.rank
        local ch = chapters[sq.ch]
        if ch and ch.counts and not st.spare[sq.ch] and not R.Completed(sq.q) then plannedXP = plannedXP + sq.v end
      end
    end
  end
  R.pace = { need = need, planned = plannedXP, fill = st.fill }
  -- Hide what is not part of the plan right now.
  local hidden = 0
  -- quests listed to drop (force = true in notes.abandon): once out of your log their rows go too
  local drop = {}
  for _, a in ipairs(n and n.abandon or {}) do if a.force and a.q then drop[a.q] = true end end
  for i, step in ipairs(steps) do
    local c = step.ch or 1
    local show
    if st.skip[c] then show = false
    elseif step.quest and drop[step.quest] and not R.InLog(step.quest) then show = false
    elseif step.m then show = true
    elseif step.sp then show = spareActive(step)
    elseif lvl < 60 or st.spare[c] then show = true
    else show = step.quest and R.InLog(step.quest) or false end -- at 60, XP-only quests drop out unless you hold them
    if show and step.br then
      -- a bridge ("Go to Felwood") stands in for hidden travel rows: drop it while any of them shows
      for k = i - step.br, i - 1 do
        if steps[k] and states[k] ~= "spare" then show = false break end
      end
    end
    if not show and states[i] ~= "done" then states[i], details[i] = "spare", nil; hidden = hidden + 1 end
  end
  -- A travel step ticks on arrival only while it is at the front of its chapter. "Go to Azshara" forty rows
  -- further down must not tick just because you are standing in Azshara now.
  local front, frontCh = true, nil
  for i, step in ipairs(steps) do
    local ch = step.ch or 1
    if ch ~= frontCh then front, frontCh = true, ch end
    local s = states[i]
    if s == "arrived" then
      if front then st.done[i] = true; states[i] = "done" else states[i] = "open" end
    elseif (s == "open" or s == "wait") and step.kind ~= "note" and step.kind ~= "hearth" then
      front = false
    end
  end
  -- Soft steps (travel, hearth, notes) are passed once a quest step shortly after them is done.
  local evid, evidCh
  for i = #steps, 1, -1 do
    local step = steps[i]
    local ch = step.ch or 1
    if ch ~= evidCh then evid, evidCh = nil, ch end
    if SOFT[step.kind] then
      if states[i] == "open" and evid and evid - i <= PASS_WINDOW then states[i], details[i] = "done", "passed" end
    elseif states[i] == "done" then
      evid = i
    end
  end
  -- Per chapter: first row, last row, how many done, first open, first waiting.
  local info = {}
  local doneCount = 0
  for i, step in ipairs(steps) do
    local c = step.ch or 1
    local ci = info[c]
    if not ci then ci = { first = i, last = i, done = 0, total = 0, spare = 0 }; info[c] = ci end
    ci.last = i
    local s = states[i]
    if s == "spare" then ci.spare = ci.spare + 1 else ci.total = ci.total + 1 end
    if s == "done" then ci.done = ci.done + 1; doneCount = doneCount + 1
    elseif s == "blocked" then ci.blocked = (ci.blocked or 0) + 1
    elseif s == "open" then if not ci.open then ci.open = i end
    elseif s == "wait" then if not ci.wait then ci.wait = i end end
  end
  -- Next step. Inside a dungeon that has a chapter, that chapter wins. Otherwise the followed chapters in order.
  local current, currentCh
  local nCh = math.max(#chapters, 1)
  if inDungeon() then
    for c = 1, nCh do
      local ch, ci = chapters[c], info[c]
      if ch and ci and lower(ch.dungeon) == zone and (ci.open or ci.wait) then
        -- prefer a wing you are following; otherwise the first wing with work left
        if not current or (R.Followed(c) and not R.Followed(currentCh)) then
          local pick = ci.open or ci.wait
          -- inside the instance, the first open row that happens inside it comes before errands outside
          for i = ci.first, ci.last do
            if states[i] == "open" and lower(steps[i].zone) == zone then pick = i break end
          end
          current, currentCh = pick, c
        end
      end
    end
  end
  -- Outside a dungeon, work you can do right now comes first: a step inside an instance (and the trip to it)
  -- only becomes NEXT when nothing outside is open. Dungeons whose errands are all done are listed as ready.
  local ready = {}
  if not current then
    local outOpen, inOpen = {}, {}
    local nextInside, curCh = false, nil
    for i = #steps, 1, -1 do
      local step = steps[i]
      local c = step.ch or 1
      if c ~= curCh then nextInside, curCh = false, c end
      local ch = chapters[c]
      local ins
      if SOFT[step.kind] then
        ins = nextInside
      else
        ins = (ch and ch.dungeon and lower(step.zone) == lower(ch.dungeon)) and true or false
        if states[i] ~= "spare" then nextInside = ins end
      end
      if states[i] == "open" then
        if ins then inOpen[c] = i else outOpen[c] = i end
      end
    end
    for c = 1, nCh do
      if outOpen[c] and R.Followed(c) then current, currentCh = outOpen[c], c break end
    end
    for c = 1, nCh do
      local ch = chapters[c]
      if ch and ch.dungeon and inOpen[c] and not outOpen[c] and R.Followed(c) then ready[#ready + 1] = ch.wing or ch.dungeon end
    end
  end
  R.ready = ready
  if not current then
    for c = 1, nCh do
      local ci = info[c]
      if ci and ci.open and R.Followed(c) then current, currentCh = ci.open, c break end
    end
  end
  if not current then
    for c = 1, nCh do
      local ci = info[c]
      if ci and ci.wait and R.Followed(c) then current, currentCh = ci.wait, c break end
    end
  end
  -- A simple signature so the panel only redraws when something changed.
  local sig = { tostring(current), ":", doneCount, ":", zone, ":", hidden, ":", st.fill, ":", table.concat(ready, ","), ":" }
  for c = 1, nCh do sig[#sig + 1] = R.Followed(c) and "f" or "l" end
  R.states, R.details, R.current, R.currentCh = states, details, current, currentCh
  R.doneCount, R.total, R.info, R.sig = doneCount, #steps - hidden, info, table.concat(sig)
  return current
end

-- Quests accepted since the notes were written that the route does not mention.
local plannedFor, planned
function R.Unplanned()
  local n = notes()
  local char = ns.char
  if not (n and char and char.events and n.saveSeen) then return 0, {} end
  if plannedFor ~= n.generated then
    planned, plannedFor = {}, n.generated
    for _, s in ipairs(n.route or {}) do if s.quest then planned[s.quest] = true end end
  end
  local seen, list = {}, {}
  for _, ev in ipairs(char.events) do
    if ev.e == "accept" and ev.a and ev.t and ev.t > n.saveSeen and not planned[ev.a] and not seen[ev.a]
       and R.InLog(ev.a) then
      seen[ev.a] = true
      list[#list + 1] = ev.a
    end
  end
  return #list, list
end

------------------------------------------------------------------------
-- TomTom arrow follows the current step
------------------------------------------------------------------------
local arrowUid, arrowStep

local function clearArrow()
  if arrowUid and TomTom and TomTom.RemoveWaypoint then pcall(TomTom.RemoveWaypoint, TomTom, arrowUid) end
  arrowUid, arrowStep = nil, nil
end

function R.PointAt(i, announce)
  local n = notes()
  local step = n and n.route and n.route[i]
  if not step then return end
  if not (TomTom and TomTom.AddWaypoint) then
    if announce then print("|cffd97757Claude Companion|r: TomTom is not loaded, so there is no arrow.") end
    return
  end
  if not (step.map and step.x and step.y) then
    if announce then print("|cffd97757Claude Companion|r: this step has no map point (" .. (step.title or "?") .. ").") end
    clearArrow()
    return
  end
  if arrowStep == i and arrowUid then return end
  clearArrow()
  local ok, uid = pcall(TomTom.AddWaypoint, TomTom, step.map, step.x / 100, step.y / 100, {
    title = step.title or "Claude Companion", from = "ClaudeCompanion", persistent = false,
    minimap = true, world = true, crazy = true, silent = true,
  })
  if ok and uid then arrowUid, arrowStep = uid, i end
end

function ns.PointArrow(announce)
  R.Evaluate()
  if not R.current then
    clearArrow()
    if announce then print("|cffd97757Claude Companion|r: no open step to point at.") end
    return
  end
  if announce or (ns.db and ns.db.settings and ns.db.settings.autoArrow) then
    R.PointAt(R.current, announce)
  else
    clearArrow()
  end
end

------------------------------------------------------------------------
-- Refresh: re-evaluate, announce progress, move the arrow, redraw the panel
------------------------------------------------------------------------
local lastCurrent, lastDone, primed

local function label(step)
  if not step then return "?" end
  local t = step.title or "?"
  if step.who and step.zone then return t .. " (" .. step.who .. ", " .. step.zone .. ")" end
  if step.zone then return t .. " (" .. step.zone .. ")" end
  return t
end
R.Label = label

local VERB = { turnin = "Turn in: ", accept = "Pick up: ", ["do"] = "Complete: ", travel = "", hearth = "", note = "" }
function R.Line(step)
  if not step then return "?" end
  return (VERB[step.kind] or "") .. label(step)
end

function R.Refresh()
  local n = notes()
  if not n or not n.route then
    if ns.RedrawPanel then ns.RedrawPanel() end
    return
  end
  local current = R.Evaluate()
  if primed and R.doneCount > (lastDone or 0) and current ~= lastCurrent then
    if current then
      local step = n.route[current]
      print("|cffd97757Claude Companion|r: next: |cffffffff" .. R.Line(step) .. "|r")
    else
      print("|cffd97757Claude Companion|r: no solo step left. Open the Plan tab to start a dungeon or add optional quests.")
    end
  end
  primed, lastCurrent, lastDone = true, current, R.doneCount
  if ns.db and ns.db.settings and ns.db.settings.autoArrow then
    if current then R.PointAt(current) else clearArrow() end
  end
  if ns.RedrawPanel then ns.RedrawPanel() end
end

-- Hooks called by the core.
ns.turnedInNow = {}
function ns.OnQuestTurnedIn(q)
  if q then ns.turnedInNow[q] = true end -- the completed flag can lag the event by a moment
  R.Refresh()
  if ns.db and ns.db.settings and ns.db.settings.autoSnap and ns.Snap then ns.Snap("turnin") end
end
function ns.OnQuestsChanged() R.Refresh() end
function ns.OnSubZoneChanged() R.Refresh() end

-- /fc q <words>: where a quest is on the route.
function ns.Find(words)
  local n = notes()
  words = (words or ""):lower()
  if not n or words == "" then return end
  local hits = 0
  for i, s in ipairs(n.route or {}) do
    if hits < 8 and type(s.title) == "string" and s.title:lower():find(words, 1, true) then
      hits = hits + 1
      local ch = R.Chapters()[s.ch or 1]
      print("|cffd97757Claude Companion|r: " .. R.Line(s) .. " |cff999999[" .. (R.states and R.states[i] == "spare" and "optional, left out" or (R.states and R.states[i]) or "?") .. ", chapter " .. (s.ch or 1)
        .. (ch and (": " .. ch.t) or "") .. "]|r" .. (s.note and (" " .. s.note) or ""))
    end
  end
  if hits == 0 then print("|cffd97757Claude Companion|r: nothing on the route matches \"" .. words .. "\". ") end
end
