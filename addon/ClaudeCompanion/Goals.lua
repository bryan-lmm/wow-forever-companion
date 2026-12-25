-- Claude Companion: Goals tab (endgame). Read-only.
-- drawn as a picture, not as text rows. A header with one column per goal, then one card per goal:
-- icon, a big bar, a track of step nodes (done, now, still to do) and a gold NOW box with the next concrete step.
-- Gear is a grid of item icons with coloured frames.
-- every step is tagged solo or group (solo steps for a short session, group steps when you can commit to a run). A switch at the top (All, Solo, Group) puts the goals you can work on that way first, folds the others, and
-- makes NEXT UP and the gear step ups follow it. The choice is the only thing this tab saves (ui.goalsMode).
-- Data: the `endgame` block of Notes.lua (built outside the game from endgame.json). State: what the game says right now.
-- It changes nothing: no route rows, no saved settings. Every game call runs under pcall, because this client can hand
-- back "secret" values that raise an error when compared.
local ADDON, ns = ...
local GO = {}
ns.Goals = GO

local GREEN, YELLOW, RED, GREY, GOLD, WHITE = "|cff6fd36b", "|cffff9a3c", "|cffff5a4d", "|cffa89d8a", "|cfff2c14e", "|cfff3e9d6"
local QMARK = "Interface\\Icons\\INV_Misc_QuestionMark"
local CHECK_TEX = "Interface\\RaidFrame\\ReadyCheck-Ready"
local BAR_TEX = "Interface\\TargetingFrame\\UI-StatusBar"
local GLOW_TEX = "Interface\\Buttons\\UI-ActionButton-Border"
local QUEST_NEW, QUEST_READY = "Interface\\GossipFrame\\AvailableQuestIcon", "Interface\\GossipFrame\\ActiveQuestIcon"
local COLOR = {
  ["ATT-ONY"] = { 0.72, 0.35, 0.95 }, ["KEY-SEAL"] = { 1.0, 0.5, 0.15 }, ["KEY-SCHOLO"] = { 0.45, 0.8, 0.35 },
  ["SET-T05"] = { 0.3, 0.62, 1.0 }, ["CUR-REALS"] = { 1.0, 0.82, 0.1 }, ["REP-FROSTWOLF"] = { 0.55, 0.85, 1.0 },
  ["REP-AD"] = { 0.92, 0.9, 0.7 }, GEAR = { 0.85, 0.47, 0.34 },
}
local BLUE = "|cff9db0c4"
local MODE_C = { s = { 0.25, 0.85, 0.35 }, g = { 0.35, 0.65, 1.0 }, b = { 0.6, 0.8, 0.7 } }
local MODE_CHIP = { s = GREEN .. "SOLO|r", g = BLUE .. "GROUP|r", b = GREEN .. "SOLO|r or " .. BLUE .. "GROUP|r" }
local MODE_TIP = { s = GREEN .. "Solo|r", g = BLUE .. "Needs a group|r", b = GREEN .. "Solo|r or " .. BLUE .. "group|r" }
local SHORT = { Shoulders = "Shldr", ["Trinket 1"] = "Trnk 1", ["Trinket 2"] = "Trnk 2" }

local function try(fn, ...)
  if not fn then return nil end
  local ok, a, b, c, d = pcall(fn, ...)
  if ok then return a, b, c, d end
  return nil
end

-- an error is saved once per place and session, so a repeating one cannot crowd out the error log
local reported = {}
local function report(where, err)
  if reported[where] then return end
  reported[where] = true
  if ns.safe then ns.safe(where, function() error(err, 0) end)() end
end

-- the switch: "all", "s" (solo) or "g" (group)
local function getMode()
  local u = ns.db and ns.db.ui
  local v = u and u.goalsMode
  if v == "s" or v == "g" then return v end
  return "all"
end
local function setMode(v)
  if not ns.db then return end
  ns.db.ui = ns.db.ui or {}
  ns.db.ui.goalsMode = v
  if ns.RedrawPanel then ns.RedrawPanel(true) end
end
local function fits(mode, filter) return filter == "all" or mode == nil or mode == "b" or mode == filter end

local function R() return ns.Route end
local function itemCount(id)
  local h = ns.UIH
  local v = h and h.itemCount and try(h.itemCount, id)
  if type(v) == "number" then return v end
  return nil
end
local function has(id) return (itemCount(id) or 0) > 0 end
local function done(q) local r = R() return r and try(r.Completed, q) and true or false end
local function inLog(q) local r = R() return r and try(r.InLog, q) and true or false end
local function ready(q) local r = R() return r and try(r.Ready, q) and true or false end
local function comma(n)
  local s = tostring(math.floor(n + 0.5))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (out:gsub("^,", ""))
end

-- item name as plain text: the client's own name once loaded, else the fallback from the plan
local function plainName(id, fallback)
  local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name = id and try(fn, id)
  if type(name) == "string" then return name end
  if id and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  -- raid items are often not in the client's cache yet; the plan carries their names (Notes `names`)
  local nm = id and GO._names and GO._names[id]
  if nm and (not fallback or fallback == "item " .. tostring(id)) then return nm end
  return fallback or (id and ("item " .. id)) or "?"
end
local function itemIcon(id)
  if not id then return QMARK end
  local fn = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
  local tex = try(fn, id)
  if tex ~= nil and tex ~= 0 and tex ~= "" and (type(tex) == "string" or type(tex) == "number") then return tex end
  return QMARK
end

------------------------------------------------------------------------
-- Model: what each goal looks like right now. Plain tables, no drawing.
-- goal = { id, t, icon, color, frac, right, done, nodes = { { state = "done"|"now"|"todo", ... } }, now = { title, state, hint }, urgency }
------------------------------------------------------------------------
local function questState(q)
  if ready(q) then return GREEN .. "ready to hand in|r", 3 end
  if inLog(q) then return YELLOW .. "in your log|r", 2 end
  return GREY .. "not picked up yet|r", 1
end

local function finish(m, nodes)
  local n, cur = 0, nil
  for _, nd in ipairs(nodes) do
    if nd.done then nd.state = "done"; n = n + 1
    elseif not cur then nd.state = "now"; cur = nd
    else nd.state = "todo" end
  end
  m.nodes, m.count, m.total = nodes, n, #nodes
  m.frac = (#nodes > 0) and (n / #nodes) or 0
  m.done = (#nodes > 0 and n == #nodes)
  return cur
end

-- quests handed in while the addon ran (saved). The game's own completed flag misses some: both Tier 1 hand-ins.
function GO._handedIn(q)
  local l = ns.char and type(ns.char.turnedIn) == "table" and ns.char.turnedIn or {}
  local c = GO._handed
  if not c or c.list ~= l or c.n ~= #l then
    c = { list = l, n = #l }
    for _, t in ipairs(l) do if type(t) == "table" and t.id then c[t.id] = true end end
    GO._handed = c
  end
  return c[q] or false
end
local function chainModel(g, m)
  local owned = g.item and has(g.item)
  local nodes = {}
  local lvl = try(UnitLevel, "player")
  for i, q in ipairs(g.q or {}) do
    local name = (g.names and g.names[q]) or ("quest " .. q)
    local hint = g.hint and g.hint[q]
    local got = g.gives and g.gives[q]
    local nd = { done = owned or done(q) or GO._handedIn(q) or (got and GO._own(got)) or false, q = q, num = i, item = got, icon = got, mode = (g.mode and g.mode[q]) or "s", title = (g.stage and ("Stage " .. i .. ": ") or "") .. name, hint = hint,
      label = g.stage and ("Stage " .. i) or nil }
    if g.pieces then
      nd.pieces = {}
      for _, p in ipairs(g.pieces) do
        if p[3] == i then nd.pieces[#nd.pieces + 1] = { id = p[1], name = p[2], src = p[4], own = nd.done or has(p[1]) } end
      end
    end
    nodes[#nodes + 1] = nd
  end
  local cur = finish(m, nodes)
  m.right = m.done and (GREEN .. (owned and "you have it" or "done") .. "|r") or (WHITE .. (g.stage and "stage " or "") .. m.count .. "/" .. m.total .. "|r")
  if cur then
    m.nowMode = cur.mode
    if g.minLevel and type(lvl) == "number" and lvl < g.minLevel then
      m.now = { title = "Opens at level " .. g.minLevel, hint = cur.hint }
      m.urgency = 0
    else
      local st, u = questState(cur.q)
      cur.ready = (u == 3)
      m.now = { title = cur.title, state = st, hint = cur.hint }
      m.urgency = u
      if cur.pieces then
        local miss = ""
        for _, p in ipairs(cur.pieces) do
          if not p.own then miss = miss .. (miss ~= "" and ", " or "") .. ((p.name or "?"):gsub(" of Elements$", "")) .. ((p.src and p.src ~= "") and (" (" .. p.src .. ")") or "") end
        end
        if miss ~= "" then m.now.extra = RED .. "Still missing:|r " .. miss end
      end
      if not m.now.extra and u == 2 then
        local r = R()
        local pr = r and r.Progress and try(r.Progress, cur.q)
        if type(pr) == "string" and pr ~= "" then m.now.extra = YELLOW .. "Still to do:|r " .. pr end
      end
    end
  end
  for _, nd in ipairs(nodes) do
    nd.tip = { title = nd.title, lines = { nd.hint, nd.state == "done" and (GREEN .. "Done|r") or (nd.state == "now" and m.now and m.now.state) or nil,
      nd.state ~= "done" and MODE_TIP[nd.mode] or nil } }
  end
end

-- Seal of Ascension: the plain seal, three gemstones, Vaelan, the forge
local function sealModel(g, m)
  local q1, q2 = g.q[1], g.q[2]
  local owned = g.item and has(g.item)
  local d1 = owned or done(q1)
  local nodes = {}
  if g.seal then
    nodes[#nodes + 1] = { done = d1 or has(g.seal), icon = g.seal, item = g.seal, label = "Seal", title = "Unadorned Seal of Ascension",
      hint = "Random drop from the trash in Lower Blackrock Spire" }
  end
  for _, p in ipairs(g.parts or {}) do
    nodes[#nodes + 1] = { done = d1 or has(p[1]), icon = p[1], item = p[1], label = p[3], title = p[2], hint = "Drops from " .. p[3] .. " in Lower Blackrock Spire" }
  end
  nodes[#nodes + 1] = { done = d1, q = q1, label = "Vaelan", title = "Bring the seal and the three gemstones to Vaelan", hint = "Vaelan stands inside Lower Blackrock Spire (5 player party, not a raid)" }
  nodes[#nodes + 1] = { done = owned or done(q2), q = q2, label = "Forge", title = "Forge the seal", hint = g.hint and g.hint[q2] }
  for _, nd in ipairs(nodes) do nd.mode = "g" end
  local cur = finish(m, nodes)
  m.right = m.done and (GREEN .. "you have it|r") or (WHITE .. m.count .. "/" .. m.total .. "|r")
  if cur then
    m.nowMode = "g"
    local st, u
    if cur.q then st, u = questState(cur.q) else st, u = nil, (inLog(q1) and 2 or 1) end
    cur.ready = (u == 3)
    m.now = { title = cur.title, state = st, hint = cur.hint }
    m.urgency = u
  end
  for _, nd in ipairs(nodes) do
    nd.tip = { title = nd.title, item = nd.item, lines = { nd.hint, nd.state == "done" and (GREEN .. "Done|r") or MODE_TIP.g } }
  end
end

-- How many Reals: the currency if this client answers, else the item count, else nil.
local function realsNow(g)
  if g.currency and C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then
    local info = try(C_CurrencyInfo.GetCurrencyInfo, g.currency)
    if type(info) == "table" then
      local v = try(function() return info.quantity + 0 end)
      if type(v) == "number" then return v end
    end
  end
  if g.currency and GetCurrencyInfo then
    local _, amount = try(GetCurrencyInfo, g.currency)
    local v = try(function() return amount + 0 end)
    if type(v) == "number" then return v end
  end
  if g.citem then
    local v = itemCount(g.citem)
    if v and v > 0 then return v end
  end
  return nil
end

local function wearing(id)
  for inv = 1, 18 do
    if try(GetInventoryItemID, "player", inv) == id then return true end
  end
  return false
end

GO._own = function(id) return has(id) or wearing(id) end

-- the recipes you know in one profession, or in all of them without a name
local function knownRecipes(skill)
  local known = {}
  for prof, rec in pairs(ns.char and type(ns.char.recipes) == "table" and ns.char.recipes or {}) do
    if (not skill or prof == skill) and type(rec) == "table" and type(rec.list) == "table" then
      for _, r in ipairs(rec.list) do if type(r) == "table" and type(r.name) == "string" then known[r.name:lower()] = true end end
    end
  end
  return known
end
local function realsModel(g, m)
  local v = realsNow(g)
  local cap = g.cap or 165
  local nodes = {}
  for _, b in ipairs(g.buy or {}) do
    local own = b[1] and (has(b[1]) or wearing(b[1])) or false
    local rn = type(b[2]) == "string" and b[2]:match("^Recipe: (.+)$")
    if not own and rn and knownRecipes()[rn:lower()] then own = true end
    nodes[#nodes + 1] = { done = own, icon = b[1], item = b[1], label = tostring(b[3] or "?"), title = plainName(b[1], b[2]), cost = tonumber(b[3]) or 0, noIcon = not b[1],
      mode = (v and tonumber(b[3]) and v >= tonumber(b[3])) and "s" or "g" }
  end
  -- the balance is spent once, in the plan's order: a later purchase only counts what the earlier ones leave
  local left = v or 0
  for _, nd in ipairs(nodes) do
    if not nd.done then
      nd.reach = math.min(left, nd.cost)
      left = left - nd.reach
      nd.mode = (v and nd.cost > 0 and nd.reach >= nd.cost) and "s" or "g"
    end
  end
  local cur = finish(m, nodes)
  -- progress: what is bought, plus how far the balance reaches toward the next purchase
  local part = (cur and v and (cur.cost or 0) > 0) and math.min(1, v / cur.cost) or 0
  m.frac = (#nodes > 0) and math.min(1, (m.count + part) / #nodes) or 0
  m.done = (cur == nil and #nodes > 0)
  if m.done then m.frac = 1 end
  m.right = v and (WHITE .. v .. " Reals|r" .. GREY .. ", " .. m.count .. "/" .. m.total .. " bought|r") or (GREY .. "balance not readable|r")
  m.cap = cap
  m.balance = v
  if cur then
    local short = v and (cur.cost - v) or nil
    cur.ready = short and short <= 0
    m.now = { title = "Buy " .. cur.title .. " for " .. cur.cost .. " Reals",
      state = short and (short > 0 and (YELLOW .. short .. " short|r") or (GREEN .. "you can buy it|r")) or nil, hint = g.vendor }
    m.urgency = (short and short <= 0) and 3 or 0.5
    -- buying is a solo trip to Booty Bay; earning Reals means dungeon bosses
    m.nowMode = (short and short <= 0) and "s" or "g"
    if m.nowMode == "g" then m.now.hint = "Reals come from dungeon bosses, once a day each." end
  end
  for _, nd in ipairs(nodes) do
    nd.tip = { title = nd.title, item = nd.item, lines = { nd.cost .. " Reals at " .. (g.vendor or "the vendor"), nd.state == "done" and (GREEN .. "You have it|r") or nil } }
  end
end

local RANKS = { "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
local RANK_SIZE = { 3000, 6000, 12000, 21000 }
local function repModel(g, m)
  local want = g.rep or {}
  local ti = 5
  for i, r in ipairs(RANKS) do if r == want.at then ti = i end end
  local ci, value, standing = 0, 0, nil
  for _, f in pairs(ns.char and ns.char.reputation or {}) do
    if type(f) == "table" and (f.id == want.id or f.name == want.name) then
      standing = tostring(f.standing)
      for i, r in ipairs(RANKS) do if r == standing then ci = i end end
      value = tonumber(f.value) or 0
    end
  end
  local total, earned = 0, 0
  for i = 1, ti - 1 do total = total + RANK_SIZE[i] end
  for i = 1, math.min(ci, ti) - 1 do earned = earned + RANK_SIZE[i] end
  if ci >= 1 and ci < ti then earned = earned + value end
  if ci >= ti then earned = total end
  local nodes = {}
  for i = 1, ti do
    nodes[#nodes + 1] = { done = ci >= i, label = RANKS[i], title = (want.name or g.t) .. ": " .. RANKS[i], rank = i }
  end
  local cur = finish(m, nodes)
  m.frac = (total > 0) and math.max(0, math.min(1, earned / total)) or 0
  m.done = ci >= ti
  m.right = m.done and (GREEN .. RANKS[ti] .. "|r") or (WHITE .. (standing or "not met yet") .. ((ci >= 1) and (" " .. comma(value) .. "/" .. comma(RANK_SIZE[ci] or 0)) or "") .. "|r")
  if cur then
    local toNext = (ci >= 1) and ((RANK_SIZE[ci] or 0) - value) or nil
    m.now = { title = toNext and (comma(toNext) .. " reputation to " .. cur.label) or (cur.label .. " is the next standing"),
      state = (total - earned > 0 and cur.rank < ti) and (GREY .. comma(total - earned) .. " to " .. RANKS[ti] .. "|r") or nil,
      hint = (g.how and (g.how .. ". ") or "") .. (g.why or "") }
    m.urgency = 0.4
    m.nowMode = g.nowMode or "s"
  end
  for _, nd in ipairs(nodes) do nd.mode = g.nowMode or "s" end
  for _, nd in ipairs(nodes) do
    nd.tip = { title = nd.title, lines = { g.why, nd.state == "done" and (GREEN .. "Reached|r") or nil } }
  end
end

-- Gear: per slot what is worn, the best listed step up (by the Gear tab's stat weights) and the best item.
local function wornID(inv)
  if ns.Kit and ns.SpecLink then         -- the set of the spec you chose, worn or remembered
    local l = try(ns.SpecLink, ns.Kit.Spec(), inv)
    return type(l) == "string" and tonumber(l:match("item:(%d+)")) or nil
  end
  if ns.GearID then local gid, sw = ns.GearID(inv); if sw then return gid end end
  local id = try(GetInventoryItemID, "player", inv)
  if type(id) == "number" then return id end
  local link = try(GetInventoryItemLink, "player", inv)
  if type(link) == "string" then return tonumber(link:match("item:(%d+)")) end
  return nil
end
local function score(link)
  local G = ns.Gear
  if not (G and G.Score and G.HasStats and try(G.HasStats)) then return nil end
  local s
  if ns.Kit and G.ScoreSpec then s = try(G.ScoreSpec, link, ns.Kit.Spec()) else s = try(G.Score, link) end
  if type(s) == "number" then return s end
  return nil
end
local function gain(base, id)
  if not base then return nil end
  local s = score("item:" .. id)
  if not s then return nil end
  return math.floor(s - base + 0.5)
end

local function gearModel(e)
  local cells = {}
  for _, sl in ipairs((ns.Kit and try(ns.Kit.Slots, e.slots)) or e.slots or {}) do
    local ok = pcall(function()
      local worn, wornSet = {}, {}
      for k, inv in ipairs(sl.inv or {}) do
        worn[k] = wornID(inv)
        if worn[k] then wornSet[worn[k]] = true end
      end
      local bisSet, altSet, info = {}, {}, {}
      for _, b in ipairs(sl.bis or {}) do bisSet[b[1]] = true; info[b[1]] = b end
      for _, b in ipairs(sl.over or {}) do bisSet[b[1]] = true; info[b[1]] = b end     -- budget: a raid piece you wear is done too
      -- an alternative that two of the three guides pick as their best counts as best too
      for _, a in ipairs(sl.alts or {}) do
        info[a[1]] = a
        if type(a[6]) == "string" and #a[6] >= 2 then bisSet[a[1]] = true else altSet[a[1]] = true end
      end
      local usedBis, usedAlt = {}, {}
      for k, inv in ipairs(sl.inv or {}) do
        local w = worn[k]
        local c = { label = sl.s .. (#sl.inv > 1 and (" " .. k) or ""), worn = w, note = sl.note, prio = sl.prio, options = {} }
        for _, b in ipairs(sl.bis or {}) do c.options[#c.options + 1] = b end
        for _, a in ipairs(sl.alts or {}) do c.options[#c.options + 1] = a end
        if w and info[w] then c.wornRank, c.wornPicks, c.wornName = info[w][5], info[w][6], info[w][2] end
        if w and bisSet[w] then
          c.state = "best"
        else
          c.state = (w and altSet[w]) and "alt" or "open"
          local base
          local link
          if ns.Kit and ns.SpecLink then link = try(ns.SpecLink, ns.Kit.Spec(), inv) else link = ns.GearLink and ns.GearLink(inv) or try(GetInventoryItemLink, "player", inv) end
          if type(link) == "string" then base = score(link) elseif not w then base = 0 end
          if sl.nogain then base = nil end         -- a staff against a one hander: no honest number
          local best, bestD
          for _, a in ipairs(sl.alts or {}) do
            if not wornSet[a[1]] and not usedAlt[a[1]] then
              local d = gain(base, a[1])
              if d and d > 0 and (not bestD or d > bestD) then best, bestD = a, d end
            end
          end
          if best then
            usedAlt[best[1]] = true
            c.next = { id = best[1], name = best[2], src = best[3], gain = bestD, mode = best[4], rank = best[5], picks = best[6] }
            -- and the best one you can get alone (bought, crafted, reputation), for the Solo view
            local sb, sd
            for _, a in ipairs(sl.alts or {}) do
              if a[4] == "s" and not wornSet[a[1]] then
                local d = gain(base, a[1])
                if d and d > 0 and (not sd or d > sd) then sb, sd = a, d end
              end
            end
            if sb then c.solo = { id = sb[1], name = sb[2], src = sb[3], gain = sd, mode = "s", rank = sb[5], picks = sb[6] } end
          end
          for _, b in ipairs(sl.bis or {}) do
            if not wornSet[b[1]] and not usedBis[b[1]] then
              usedBis[b[1]] = true
              c.best = { id = b[1], name = b[2], src = b[3], gain = gain(base, b[1]), mode = b[4], rank = b[5], picks = b[6] }
              break
            end
          end
        end
        cells[#cells + 1] = c
      end
    end)
    if not ok then cells[#cells + 1] = { label = tostring(sl.s), state = "open", unread = true } end
  end
  -- an item bought with Reals is a solo trip once you hold enough Reals for it; until then it means dungeon runs
  pcall(function()
    local bal
    local afford = {}
    for _, g in ipairs(e.goals or {}) do
      g = ns.Kit and try(ns.Kit.Goal, g) or g
      if g.buy and (g.currency or g.citem) then
        bal = realsNow(g)
        -- the same walk as the Reals goal: the balance is spent once, in the plan's order
        local left = bal or 0
        for _, b in ipairs(g.buy) do
          local cost = tonumber(b[3]) or 0
          if b[1] and not (has(b[1]) or wearing(b[1])) then
            if cost > 0 and left >= cost then afford[b[1]] = true end
            left = left - math.min(left, cost)
          end
        end
      end
    end
    for _, c in ipairs(cells) do
      for _, k in ipairs({ "next", "solo", "best" }) do
        local u = c[k]
        local cost = u and type(u.src) == "string" and tonumber(u.src:match("^Pix (%d+)") or u.src:match("(%d+) Reals"))
        if cost then u.mode = (bal and afford[u.id]) and "s" or "g" end
        -- already in the bags: nothing to farm, just put it on
        if u and u.id and has(u.id) then u.inBags = true; u.mode = "s" end
      end
    end
  end)
  local n = 0
  for _, c in ipairs(cells) do if c.state == "best" then n = n + 1 end end
  -- the biggest listed step ups, largest first; with the switch on Solo or Group only the ones you can get that way
  local wins = {}
  local filter = getMode()
  for _, c in ipairs(cells) do
    local bestUp = (c.best and c.best.gain and c.best.gain > 0) and c.best or nil
    local u
    if filter == "all" then u = c.next or bestUp
    else
      for _, cand in ipairs({ c.next or false, c.solo or false, bestUp or false }) do
        if cand and cand.mode == filter and (not u or cand.gain > u.gain) then u = cand end
      end
    end
    if u and u.gain then wins[#wins + 1] = { cell = c, up = u } end
  end
  table.sort(wins, function(a, b) return a.up.gain > b.up.gain end)
  -- the guide's item for each open slot, in the guides' slot priority; with the switch, what you can get that way
  local targets = {}
  for i, c in ipairs(cells) do
    if c.state ~= "best" and not c.unread then
      local u
      if filter == "all" then u = c.best or c.next
      else
        for _, cand in ipairs({ c.best or false, c.next or false, c.solo or false }) do
          if cand and cand.mode == filter and not u then u = cand end
        end
      end
      for _, cand in ipairs({ c.best or false, c.next or false, c.solo or false }) do
        if cand and cand.inBags and filter ~= "g" then u = cand; break end
      end
      if u then targets[#targets + 1] = { cell = c, up = u, k = (u.inBags and 0 or ((c.prio or 99) * 100)) + i } end
    end
  end
  table.sort(targets, function(a, b) return a.k < b.k end)
  return { id = "GEAR", t = "Gear", color = COLOR.GEAR, cells = cells, count = n, total = #cells, frac = (#cells > 0) and (n / #cells) or 0,
    done = (#cells > 0 and n == #cells), right = WHITE .. n .. "/" .. #cells .. " best in slot|r", wins = wins, targets = targets }
end

-- standing with a faction: index into RANKS (0 = below Neutral or never met) and the value inside that standing
local function standingOf(want)
  local ci, value, standing = 0, 0, nil
  for _, f in pairs(ns.char and ns.char.reputation or {}) do
    if type(f) == "table" and ((want.id and f.id == want.id) or f.name == want.name) then
      standing = tostring(f.standing)
      for i, r in ipairs(RANKS) do if r == standing then ci = i end end
      value = tonumber(f.value) or 0
    end
  end
  return ci, value, standing
end

-- recipes of a profession (the list is read whenever you open the profession window)
local function recipesModel(g, m)
  local char = ns.char or {}
  local rec = type(char.recipes) == "table" and char.recipes[g.skill]
  local known, scanned = {}, false
  if type(rec) == "table" and type(rec.list) == "table" then
    scanned = true
    for _, r in ipairs(rec.list) do if type(r) == "table" and type(r.name) == "string" then known[r.name:lower()] = true end end
  end
  local rank
  for _, sk in ipairs(type(char.skills) == "table" and char.skills or {}) do
    if type(sk) == "table" and sk.name == g.skill then rank = tonumber(sk.rank) end
  end
  local ti = 1
  for i, r in ipairs(RANKS) do if g.needRep and r == g.needRep.at then ti = i end end
  local ci = g.needRep and standingOf(g.needRep) or 5
  local repShort = g.needRep and ci < ti
  local nodes = {}
  if g.max then
    nodes[#nodes + 1] = { done = (rank or 0) >= g.max, title = g.skill .. " " .. g.max, mode = "s",
      hint = rank and ("You are at " .. rank .. ". " .. (g.levelHow or "")) or (g.levelHow or nil) }
  end
  for _, r in ipairs(g.list or {}) do
    local name = tostring(r[2] or "?")
    nodes[#nodes + 1] = { done = known[name:lower()] and true or false, title = name, icon = r[1], item = r[1], mode = "s", need = tonumber(r[3]), cost = nil,
      hint = r[6] or (r[5] and (r[5] .. ". ") or "") .. "Needs " .. g.skill .. " " .. tostring(r[3] or "?") .. ", costs " .. tostring(r[4] or "?") .. " " .. (g.money or "Favor") }
  end
  local cur = finish(m, nodes)
  m.right = m.done and (GREEN .. "all learned|r") or (WHITE .. m.count .. "/" .. m.total .. "|r" .. (scanned and "" or (GREY .. "  open " .. g.skill .. " once|r")))
  if cur then
    local st
    if not scanned then st = YELLOW .. "open your " .. g.skill .. " window once so the list can be read|r"
    elseif repShort then st = YELLOW .. "needs " .. g.needRep.at .. " with " .. g.needRep.name .. "|r"
    elseif cur.need and rank and rank < cur.need then st = YELLOW .. g.skill .. " " .. rank .. " of " .. cur.need .. "|r"
    else st = GREEN .. "you can learn it|r" end
    m.now = { title = (cur.item and "Learn " or "Reach ") .. cur.title, state = st, hint = cur.item and g.vendor or cur.hint }
    m.urgency = (scanned and not repShort and cur.item and not (cur.need and rank and rank < cur.need)) and 2.2 or 0.3
    m.nowMode = "s"
  end
  for _, nd in ipairs(nodes) do
    nd.tip = { title = nd.title, item = nd.item, lines = { nd.hint, nd.state == "done" and (GREEN .. "Learned|r") or nil } }
  end
end

-- something that is only there on certain days (the Darkmoon Faire)
local function hasBuff(name)
  local found = false
  pcall(function()
    for i = 1, 40 do
      local n = UnitBuff and UnitBuff("player", i)
      if not n then break end
      if n == name then found = true; break end
    end
  end)
  return found
end
local function day(t)
  local s = date and try(date, "%a %b %d", t)
  return type(s) == "string" and (s:gsub(" 0", " ")) or "?"
end
local function eventModel(g, m)
  local now = (time and try(time)) or 0
  local live, nxt
  for _, w in ipairs(g.windows or {}) do
    if type(w) == "table" and w.open and w.close then
      if now >= w.open and now <= w.close then live = w
      elseif now < w.open and (not nxt or w.open < nxt.open) then nxt = w end
    end
  end
  local nodes = {}
  for _, st in ipairs(g.steps or {}) do
    local d = false
    if st.q then d = done(st.q) end
    if not d and st.item then d = has(st.item) end
    if not d and st.buff then d = hasBuff(st.buff) end
    nodes[#nodes + 1] = { done = d, title = tostring(st.t or "?"), hint = st.hint, mode = st.mode or "s", icon = st.item, item = st.item, q = st.q }
  end
  local cur = finish(m, nodes)
  m.noOverall = true
  m.live = live and true or false
  if live then
    m.right = GREEN .. "open until " .. day(live.close - 43200) .. "|r"
    if cur then
      m.now = { title = cur.title, state = GREEN .. "open until " .. day(live.close - 43200) .. "|r", hint = cur.hint }
      m.urgency = 2.5
      m.nowMode = cur.mode
    end
  else
    m.frac = 0
    m.done = false
    m.right = nxt and (GREY .. "opens " .. day(nxt.open) .. "|r") or (GREY .. "no date known|r")
    if cur then cur.state = "todo" end
    m.now = nil
    m.closed = nxt and ("Closed now. Opens " .. day(nxt.open) .. ": " .. tostring(nxt.where or "")) or "Closed for now"
    m.urgency = 0
    m.nowMode = nil
  end
  m.where = (live or nxt or {}).where
  for _, nd in ipairs(nodes) do
    nd.tip = { title = nd.title, item = nd.item, lines = { nd.hint, nd.state == "done" and (GREEN .. "Done|r") or nil } }
  end
end

-- weekly quests. The level 60 gold weekly from
-- Pix Xizzix in Booty Bay rotates between four "In Demand" quests; Field of Honor is the PvP weekly chain in Gadgetzan.
-- Notes `weekly.goals` carries them (kind = "weekly"). Done this week = the game's own completion flag, which the
-- weekly reset clears; our turn-in record after the last reset counts too.
do
local W = {}
W.BASE = 1796742000      -- Tue Dec 08 2026 15:00 UTC, a US weekly reset
function W.left()
  local s = C_DateAndTime and try(C_DateAndTime.GetSecondsUntilWeeklyReset)
  local now = (time and try(time)) or 0
  if type(s) ~= "number" or s <= 0 or s > 604800 then s = 604800 - ((now - W.BASE) % 604800) end
  return s, now + s
end
function W.dur(s)
  local d, h, mi = math.floor(s / 86400), math.floor((s % 86400) / 3600), math.floor((s % 3600) / 60)
  if d > 0 then return d .. "d " .. h .. "h" end
  if h > 0 then return h .. "h " .. mi .. "m" end
  return mi .. "m"
end
function W.doneWeek(q, since)
  local f = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
  if f and try(f, q) then return true end
  for _, t in ipairs(ns.char and type(ns.char.turnedIn) == "table" and ns.char.turnedIn or {}) do
    if type(t) == "table" and t.id == q and (tonumber(t.t) or 0) >= since then return true end
  end
  return false
end
GO._weeklyModel = function(g, m)
  local left, at = W.left()
  local since = at - 604800
  m.noOverall = true
  m.resetAt, m.resetLeft = at, left
  local nodes = {}
  if g.chain then
    -- a chain with one new step a week (catch-up allowed): open steps up to this season week
    local wk = math.floor((((time and try(time)) or 0) - (tonumber(g.start) or 0)) / 604800) + 1
    local open = 0
    for i, st in ipairs(g.steps or {}) do
      local d = done(st.q) or W.doneWeek(st.q, 0)
      local unlocked = i <= wk
      if unlocked then open = open + 1 end
      nodes[#nodes + 1] = { done = d, title = tostring(st.t), q = st.q, mode = st.mode or "g",
        hint = (st.hint or "") .. (unlocked and "" or (" Opens " .. day((tonumber(g.start) or 0) + (i - 1) * 604800) .. ".")), locked = not unlocked }
    end
    local cur = finish(m, nodes)
    if cur and cur.locked then cur = nil end
    m.right = WHITE .. m.count .. "/" .. open .. " open steps done|r"
    if cur then
      m.now = { title = cur.title, state = cur.q and select(1, questState(cur.q)) or nil, hint = (g.giver and ("From " .. g.giver .. ". ") or "") .. tostring(cur.hint or "") }
      m.urgency = 0.4
      m.nowMode = cur.mode
    end
  else
    local act, wkDone
    for _, o in ipairs(g.opts or {}) do
      if W.doneWeek(o.q, since) then act, wkDone = o, true break end
      if inLog(o.q) then act = o end
    end
    if act then
      nodes[#nodes + 1] = { done = true, title = "Pick up " .. tostring(act.t), q = act.q, mode = "s", hint = g.giver }
      for _, it in ipairs(act.items or {}) do
        nodes[#nodes + 1] = { done = wkDone or has(it[1]), title = tostring(it[2]) .. " from " .. tostring(it[3]), item = it[1], icon = it[1], mode = "g", run = it[5],
          hint = tostring(it[3]) .. ", " .. tostring(it[4]) .. "." .. (it[6] and (" " .. it[6]) or "") }
      end
      nodes[#nodes + 1] = { done = wkDone, title = "Hand in to Pix Xizzix for the Undermine Satchel", q = act.q, mode = "s", item = g.icon, icon = g.icon, hint = g.giver }
    else
      local names = {}
      for _, o in ipairs(g.opts or {}) do names[#names + 1] = tostring(o.t):gsub("^In Demand %- ", "") .. " (" .. tostring(o.where) .. ")" end
      nodes[#nodes + 1] = { done = false, title = "Pick up this week's In Demand quest", mode = "s", item = g.icon, icon = g.icon,
        hint = tostring(g.giver) .. ". It rotates: " .. table.concat(names, ", ") .. "." }
    end
    local cur = finish(m, nodes)
    m.weekQuest = act
    if wkDone then
      m.right = GREEN .. "done this week|r" .. GREY .. "  ·  next one " .. day(at) .. "|r"
    else
      m.right = WHITE .. m.count .. "/" .. m.total .. "|r" .. ((left < 172800) and RED or GREY) .. "  ·  resets in " .. W.dur(left) .. "|r"
    end
    if cur then
      m.now = { title = cur.title, state = ((left < 172800) and RED or YELLOW) .. "resets in " .. W.dur(left) .. "|r", hint = cur.hint }
      m.urgency = (left < 172800) and 3.2 or (act and 2.4 or 1.5)
      m.nowMode = cur.mode
    end
  end
  for _, nd in ipairs(nodes) do
    nd.tip = { title = nd.title, item = nd.item, lines = { nd.hint, g.reward and (GOLD .. "Reward: " .. g.reward .. "|r") or nil, nd.state == "done" and (GREEN .. "Done|r") or nil,
      (not g.chain) and (GREY .. "Resets " .. day(at) .. " (" .. W.dur(left) .. ")|r") or nil } }
  end
end
GO._W = W
end
-- enchants, raid consumables, plain
-- step lists and a gold target as goals; a library that switches goals on and off; a shopping list across goals.
local function pset()
  if not ns.db then return {} end
  ns.db.ui = ns.db.ui or {}
  return ns.db.ui
end
-- a goal is on unless the plan ships it switched off (`off`) or you switched it yourself in the library
local function goalOn(g)
  local o = pset().goalsOn
  local v
  if type(o) == "table" then v = o[g.id] end
  if v ~= nil then return v and true or false end
  return not g.off
end

-- enchants: the item link carries the enchant's number. Any enchant ticks the slot; the plan's number (where one is
-- known for this client) tells whether it is the guide's enchant.
local function enchantOf(inv)
  local link = ns.GearLink and ns.GearLink(inv) or try(GetInventoryItemLink, "player", inv)
  if type(link) ~= "string" then return nil, false end
  local ok, n = pcall(function() return tonumber(link:match("item:%d+:(%d*)")) end)
  return (ok and n and n > 0) and n or nil, true
end
local function enchantsModel(g, m)
  local nodes = {}
  for _, e in ipairs(g.list or {}) do
    local ench, worn
    if g.spec and ns.Kit then ench, worn = ns.Kit.EnchantOn(g.spec, e[1]) else ench, worn = enchantOf(e[1]) end
    local exact = e[4] and ench == e[4]
    local nd = { done = ench and true or false, title = tostring(e[2]) .. ": " .. tostring(e[3]), mode = "s", inv = e[1],
      hint = (e[5] and (e[5] .. ". ") or "") .. ((not worn) and "Nothing in this slot yet." or (ench and (exact and "You have the guide's enchant." or "This slot has an enchant.") or "No enchant on this piece yet.")) }
    nodes[#nodes + 1] = nd
  end
  local cur = finish(m, nodes)
  m.right = m.done and (GREEN .. "all enchanted|r") or (WHITE .. m.count .. "/" .. m.total .. " enchanted|r")
  if cur then
    m.now = { title = cur.title, state = GREY .. "not enchanted|r", hint = cur.hint }
    m.urgency = 0.25
    m.nowMode = "s"
  end
  for _, nd in ipairs(nodes) do nd.tip = { title = nd.title, lines = { nd.hint, nd.state == "done" and (GREEN .. "Enchanted|r") or nil } } end
end

-- raid consumables: how many you hold (bags and bank) against how many the plan wants
local function stockModel(g, m)
  local known = knownRecipes(g.skill)
  local nodes, got, want = {}, 0, 0
  for _, e in ipairs(g.list or {}) do
    local n, counted = 0, false
    for _, key in ipairs(e.items or {}) do
      local c = itemCount(key)
      if c then n = n + c; counted = true end
    end
    local w = tonumber(e.want) or 1
    local can
    for _, nm in ipairs(e.names or {}) do if known[tostring(nm):lower()] then can = true end end
    local name = table.concat(e.names or { "?" }, " or ")
    local nd = { done = n >= w, title = w .. " x " .. name, mode = "s", have = n, want = w, mat = e.items and e.items[1], mats = e.items, matName = name, icon = (type(e.items and e.items[1]) == "number") and e.items[1] or QMARK,
      item = (type(e.items and e.items[1]) == "number") and e.items[1] or nil,
      hint = (e.effect and (e.effect .. ". ") or "") .. "You have " .. n .. " of " .. w .. "." .. (can and " You know the recipe." or "") .. (e.how and (" " .. e.how) or "") .. ((not counted) and " (count not readable right now)" or "") }
    got = got + math.min(n, w); want = want + w
    nodes[#nodes + 1] = nd
  end
  local cur = finish(m, nodes)
  m.frac = (want > 0) and (got / want) or 0
  m.right = m.done and (GREEN .. "stocked|r") or (WHITE .. m.count .. "/" .. m.total .. " stocked|r")
  if #nodes == 1 and not m.done then m.right = WHITE .. comma(nodes[1].have) .. " / " .. comma(nodes[1].want) .. "|r" end
  if cur then
    m.now = { title = "Stock " .. cur.title, state = YELLOW .. cur.have .. " of " .. cur.want .. "|r", hint = cur.hint }
    m.urgency = 0.2
    m.nowMode = "s"
  end
  for _, nd in ipairs(nodes) do nd.tip = { title = nd.title, item = nd.item, lines = { nd.hint, nd.state == "done" and (GREEN .. "Stocked|r") or nil } } end
end

-- a plain list of steps, each ticked by a quest, an item you own or wear, or a buff
local function stepsModel(g, m)
  local nodes = {}
  local allDone = (g.item and has(g.item)) and true or false
  local kn
  for _, st in ipairs(g.steps or {}) do
    local d = allDone
    if not d and st.q then d = done(st.q) end
    if not d and st.item then d = has(st.item) end
    if not d and type(st.orItem) == "table" then for _, id in ipairs(st.orItem) do if has(id) then d = true end end end
    if not d and type(st.orQ) == "table" then for _, q in ipairs(st.orQ) do if done(q) then d = true end end end
    if not d and type(st.recipeAny) == "table" then
      kn = kn or knownRecipes(g.skill)
      for _, nm in ipairs(st.recipeAny) do if kn[tostring(nm):lower()] then d = true end end
    end
    if not d and type(st.repName) == "string" and tonumber(st.repTotal) then
      local base = { Neutral = 0, Friendly = 3000, Honored = 9000, Revered = 21000, Exalted = 42000 }
      for _, f in pairs(ns.char and type(ns.char.reputation) == "table" and ns.char.reputation or {}) do
        if type(f) == "table" and type(f.name) == "string" and f.name:lower():find(st.repName, 1, true) and base[tostring(f.standing)]
          and base[tostring(f.standing)] + (tonumber(f.value) or 0) >= tonumber(st.repTotal) then d = true end
      end
    end
    nodes[#nodes + 1] = { done = d, title = tostring(st.t or "?"), hint = st.hint, mode = st.mode or "s", icon = st.item, item = st.item, q = st.q }
  end
  local cur = finish(m, nodes)
  m.right = m.done and (GREEN .. "done|r") or (WHITE .. m.count .. "/" .. m.total .. "|r")
  if cur then
    m.now = { title = cur.title, state = cur.q and select(1, questState(cur.q)) or nil, hint = cur.hint }
    m.urgency = cur.q and select(2, questState(cur.q)) or 0.3
    if m.urgency == 1 then m.urgency = 0.6 end
    if tonumber(g.urgency) and m.urgency < 2 then m.urgency = tonumber(g.urgency) end
    m.nowMode = cur.mode
  end
  for _, nd in ipairs(nodes) do nd.tip = { title = nd.title, item = nd.item, lines = { nd.hint, nd.state == "done" and (GREEN .. "Done|r") or nil } } end
end

-- a gold target
local function goldText(c) return comma(math.floor(c / 10000)) .. "g" end
local function goldModel(g, m)
  local cost = tonumber(g.cost) or 0
  local have = try(GetMoney)
  if type(have) ~= "number" then have = nil end
  local own = (g.item and has(g.item)) or g.told and true or false      -- told: you said so, the client does not show it
  if not own and type(g.doneSkill) == "table" then
    for _, sk in ipairs(ns.char and type(ns.char.skills) == "table" and ns.char.skills or {}) do
      if type(sk) == "table" and sk.name == g.doneSkill[1] and (tonumber(sk.rank) or 0) >= (tonumber(g.doneSkill[2]) or 1) then own = true end
    end
  end
  local nodes = { { done = own or ((have or 0) >= cost and cost > 0 and g.doneAtGold) and true or false, title = tostring(g.stepTitle or g.t), hint = g.how, mode = "s", item = g.item, icon = g.item } }
  local cur = finish(m, nodes)
  m.frac = own and 1 or ((cost > 0 and have) and math.max(0, math.min(1, have / cost)) or 0)
  m.right = own and (GREEN .. "you have it|r") or (have and (WHITE .. goldText(have) .. " of " .. goldText(cost) .. "|r") or (GREY .. "gold not readable|r"))
  if cur then
    local short = have and (cost - have) or nil
    m.now = { title = cur.title, state = short and ((short > 0) and (YELLOW .. goldText(short) .. " short|r") or (GREEN .. "you can afford it|r")) or nil, hint = g.how }
    m.urgency = (short and short <= 0) and 2.1 or 0.1
    m.nowMode = "s"
  end
  for _, nd in ipairs(nodes) do nd.tip = { title = nd.title, item = nd.item, lines = { nd.hint } } end
end


-- the shopping list: what the open steps of the goals that are switched on still need, against what you hold
local function matsModel(e, out)
  local byId = {}
  for _, m in ipairs(out.goals) do byId[m.id] = m end
  local secs, need, got, gold = {}, 0, 0, 0
  local function sec(m)
    for _, s in ipairs(secs) do if s.goal == m then return s end end
    secs[#secs + 1] = { goal = m, rows = {} }
    return secs[#secs]
  end
  local function add(m, key, name, n, forStep, haveNow)
    pcall(function()
      local have = haveNow or itemCount(key) or 0
      local s = sec(m)
      s.rows[#s.rows + 1] = { id = (type(key) == "number") and key or nil, name = name, need = n, have = have, forStep = forStep }
      need = need + 1; got = got + math.min(1, have / math.max(1, n))
    end)
  end
  local need1 = {}
  for _, l in ipairs({ e.mats or {}, ns.P.Pack() and ns.P.Pack().mats or {}, ns.P.Data().mats or {} }) do for _, x in ipairs(l) do need1[#need1 + 1] = x end end
  for _, x in ipairs(need1) do
    local m = byId[x.goal]
    if m and not m.done and not (x.q and done(x.q)) then
      for _, it in ipairs(x.items or {}) do add(m, it[1] or it[2], it[2], tonumber(it[3]) or 1, x.step) end
      if x.gold then gold = gold + x.gold; sec(m).gold = (sec(m).gold or 0) + x.gold end
    end
  end
  for _, m in ipairs(out.goals) do
    if m.kind == "stock" and m.id ~= "CONS" and not m.done then      -- raid consumables live on the Raid page
      for _, nd in ipairs(m.nodes or {}) do
        if not nd.done and nd.mat then add(m, nd.mat, nd.matName, nd.want, "make or buy", nd.have) end
      end
    elseif m.balance ~= nil or (m.plan and m.plan.currency) then
      -- one row per thing still to buy, so the numbers match the Reals goal (you can hold at most the cap at once)
      for _, nd in ipairs(m.nodes or {}) do
        if not nd.done and (nd.cost or 0) > 0 then
          local s = sec(m)
          s.rows[#s.rows + 1] = { id = m.plan and m.plan.citem, name = "Reals for " .. tostring(nd.title), need = nd.cost, have = nd.reach or 0, forStep = nil }
          need = need + 1; got = got + math.min(1, (nd.reach or 0) / nd.cost)
        end
      end
    end
  end
  local money = try(GetMoney)
  local n, d = 0, 0
  for _, s in ipairs(secs) do for _, r in ipairs(s.rows) do n = n + 1; if r.have >= r.need then d = d + 1 end end end
  return { id = "MATS", t = "Shopping list", special = true, icon = "Interface\\Icons\\INV_Misc_Bag_08", color = { 0.85, 0.7, 0.45 }, secs = secs, gold = gold,
    money = (type(money) == "number") and money or nil, frac = (need > 0) and (got / need) or 1, count = d, total = n, done = false, match = true,
    right = (n == 0) and (GREEN .. "nothing to gather|r") or (WHITE .. d .. "/" .. n .. " gathered|r"), cat = "ACROSS YOUR GOALS",
    why = "What the plan lists so far for the open steps of your goals, in one list. Raid consumables are on the Raid night page. Enchant materials are not listed yet. It follows the goals you have switched on." }
end

function GO.Model()
  local n = ns.notes and ns.notes()
  local e = n and n.endgame
  if type(e) ~= "table" then return nil end
  local out = { goals = {}, all = {}, sources = e.sources }
  local glist = {}
  local function take(list) for _, g in ipairs(list or {}) do if ns.P.GoalFits(g) then glist[#glist + 1] = ns.P.Hints(g) end end end
  take(e.goals)
  take(type(n.weekly) == "table" and n.weekly.goals)
  take(ns.P.Pack() and ns.P.Pack().goals)     -- your class's, Class_*.lua
  take(ns.P.Data().goals)          -- your own goals, Profile.lua
  for _, g in ipairs(glist) do
    g = ns.Kit and try(ns.Kit.Goal, g) or g            -- consumables, enchants and Reals follow the spec and tier
    local m = { id = g.id, t = g.t, icon = g.icon, color = (type(g.color) == "table" and g.color) or COLOR[g.id] or COLOR.GEAR, frac = 0, nodes = {}, right = "", why = g.why, cat = g.cat, short = g.short, group = g.group, tips = g.tips, vendor = g.vendor, how = g.how, item = g.item, chain = (g.q and not g.parts and not g.currency and not g.kind) and true or false,
      value = tonumber(g.value), valueWhy = g.valueWhy, kind = g.kind, plan = g, lt = g.lt, gates = g.gates }
    local fn = (g.kind == "raid" and GO._raidModel) or (g.kind == "weekly" and GO._weeklyModel) or (g.kind == "rep" and repModel) or (g.kind == "recipes" and recipesModel) or (g.kind == "event" and eventModel) or (g.kind == "enchants" and enchantsModel)
      or (g.kind == "stock" and stockModel) or (g.kind == "steps" and stepsModel) or (g.kind == "gold" and goldModel) or (g.currency and realsModel) or (g.parts and sealModel) or chainModel
    local ok, err = pcall(fn, g, m)
    if not ok then
      m.nodes, m.frac, m.done, m.now, m.unread = {}, 0, false, nil, true
      m.right = GREY .. "cannot be read right now|r"
      report("goals " .. tostring(g.id), err)
    end
    if g.extra then m.noOverall = true end
    m.on = goalOn(g)
    local hollow = (g.id == "GEAR-ENCH" or g.id == "CUR-REALS") and #(g.list or g.buy or {}) == 0      -- no list for this spec yet
    if not hollow then out.all[#out.all + 1] = m end
    if m.on and not hollow then out.goals[#out.goals + 1] = m end
  end
  local ok, gear = pcall(gearModel, e)
  if not ok then report("goals gear", gear) end
  out.gear = ok and gear or { id = "GEAR", t = "Gear", color = COLOR.GEAR, cells = {}, count = 0, total = 0, frac = 0, right = GREY .. "cannot be read right now|r", wins = {} }
  local sum, cnt = out.gear.frac, 1
  for _, m in ipairs(out.goals) do if not m.noOverall then sum = sum + (m.frac or 0); cnt = cnt + 1 end end
  out.overall = sum / cnt
  -- the one thing to do next: a hand-in first, then something already in the log, then the first open goal.
  -- With the switch on Solo or Group, only steps you can do that way count.
  out.mode = getMode()
  local pick, top = nil, 0
  for _, m in ipairs(out.goals) do
    m.match = m.done or fits(m.nowMode, out.mode)
    if m.now then m.now.mode = m.nowMode end
    if m.now and m.match and (m.urgency or 0) > top then pick, top = m, m.urgency end
  end
  out.nextUp = pick
  local okm, mats = pcall(matsModel, e, out)
  if not okm then report("goals mats", mats) end
  out.mats = okm and mats or nil
  local non, noff = 1, 0
  for _, m in ipairs(out.all) do if m.on then non = non + 1 else noff = noff + 1 end end
  out.lib = { id = "LIBRARY", t = "Goal library", special = true, noPct = true, icon = "Interface\\Icons\\INV_Misc_Book_09", color = { 0.7, 0.7, 0.75 }, frac = 0, done = false, match = true,
    right = WHITE .. non .. " on|r" .. GREY .. ", " .. noff .. " off|r", cat = "CHOOSE YOUR GOALS", count = 0, total = 0, nodes = {},
    why = "Switch a goal off and it leaves the list, DO NEXT and the shopping list. Main goals also leave the raid-ready number; side goals never count in it. Switch it back on any time. Nothing is lost." }
  return out
end

------------------------------------------------------------------------
-- Drawing. One canvas frame inside the panel's scroll area; textures, texts and hover buttons come from pools and are
-- laid out again on every redraw.
------------------------------------------------------------------------
local canvas
local pool = { tex = {}, fs = {}, btn = {} }
local used = { tex = 0, fs = 0, btn = 0 }
local info = setmetatable({}, { __mode = "k" }) -- button -> { tip =, click = }
local glows = {}

local function font(name)
  local st = canvas and GO._pageCanvas == canvas and GO._fonts[name]
  if st then return ns.Skin.Font(st) end
  return _G[name] or _G.GameFontHighlightSmall
end

local function T(layer, sub)
  used.tex = used.tex + 1
  local t = pool.tex[used.tex]
  if not t then
    t = canvas:CreateTexture(nil, "ARTWORK")
    pool.tex[used.tex] = t
  end
  t:ClearAllPoints()
  t:SetDrawLayer(layer or "ARTWORK", sub or 0)
  t:SetTexCoord(0, 1, 0, 1)
  t:SetVertexColor(1, 1, 1, 1)
  t:SetAlpha(1)
  if t.SetDesaturated then t:SetDesaturated(false) end
  if t.SetBlendMode then t:SetBlendMode("BLEND") end
  t:Show()
  return t
end

local function rect(x, y, w, h, r, g, b, a, layer, sub)
  local t = T(layer or "BACKGROUND", sub)
  if t.SetColorTexture then t:SetColorTexture(r, g, b, a or 1) else t:SetTexture(r, g, b, a or 1) end
  t:SetPoint("TOPLEFT", canvas, "TOPLEFT", x, -y)
  t:SetSize(math.max(w, 1), math.max(h, 1))
  return t
end

local function pic(x, y, size, texture, layer, sub, trim)
  local t = T(layer or "ARTWORK", sub)
  t:SetTexture(texture)
  if trim then t:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
  t:SetPoint("TOPLEFT", canvas, "TOPLEFT", x, -y)
  t:SetSize(size, size)
  return t
end

-- anchor: "TOPLEFT" (x is the left edge), "TOPRIGHT" (x is the right edge) or "TOP" (x is the centre)
local function text(x, y, str, fontName, width, anchor)
  used.fs = used.fs + 1
  local f = pool.fs[used.fs]
  if not f then
    f = canvas:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pool.fs[used.fs] = f
  end
  f:ClearAllPoints()
  f:SetFontObject(font(fontName or "GameFontHighlightSmall"))
  f:SetTextColor(1, 1, 1)
  f:SetWidth(width or 0)
  if f.SetWordWrap then f:SetWordWrap(width and true or false) end
  if f.SetMaxLines then pcall(f.SetMaxLines, f, 0) end
  f:SetJustifyH((anchor == "TOPRIGHT" and "RIGHT") or (anchor == "TOP" and "CENTER") or "LEFT")
  f:SetJustifyV("TOP")
  f:SetPoint(anchor or "TOPLEFT", canvas, "TOPLEFT", x, -y)
  f:SetText(str or "")
  f:Show()
  return f, (f:GetStringHeight() or 12)
end

local function showTip(self)
  local d = info[self]
  local tip = d and d.tip
  if tip and tip.hover then pcall(tip.hover) end
  if not tip or not GameTooltip then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  local shown = false
  if tip.item then
    if GameTooltip.SetItemByID then shown = pcall(GameTooltip.SetItemByID, GameTooltip, tip.item) end
    if not shown then shown = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. tip.item) end
  end
  if shown then
    if tip.lines and #tip.lines > 0 then GameTooltip:AddLine(" ") end
  elseif tip.title then
    GameTooltip:AddLine(tip.title, 1, 0.82, 0, true)
  end
  for i = 1, 16 do
    local l = tip.lines and tip.lines[i]
    if l then GameTooltip:AddLine(l, 0.9, 0.9, 0.9, true) end
  end
  GameTooltip:Show()
  -- Shift held over an item compares it with what you wear, as everywhere in the game
  if shown and IsModifiedClick and GameTooltip_ShowCompareItem and IsModifiedClick("COMPAREITEMS") then pcall(GameTooltip_ShowCompareItem, GameTooltip) end
end

-- lift: small hover areas that sit on top of a larger one get a higher frame level, so they take the mouse
local function hit(x, y, w, h, tip, click, lift)
  used.btn = used.btn + 1
  local b = pool.btn[used.btn]
  if not b then
    b = CreateFrame("Button", nil, canvas)
    local safe = ns.safe or function(_, f) return f end
    b:SetScript("OnEnter", safe("goal tooltip", showTip))
    b:SetScript("OnLeave", function(self)
      if GameTooltip then GameTooltip:Hide() end
      local d = info[self]
      if d and d.tip and d.tip.leave then pcall(d.tip.leave) end
    end)
    b:SetScript("OnClick", safe("goal click", function(self)
      local d = info[self]
      -- Shift-click links an item in chat, Ctrl-click tries it on (the game's own HandleModifiedItemClick)
      if d and d.tip and d.tip.item and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then
        local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        local ok, _, link = pcall(fn, d.tip.item)
        if ok and type(link) == "string" then pcall(HandleModifiedItemClick, link) end
        return
      end
      if d and d.click then d.click() end
    end))
    pool.btn[used.btn] = b
  end
  info[b] = { tip = tip, click = click }
  if b.hl then b.hl:Hide() end
  b:ClearAllPoints()
  b:SetPoint("TOPLEFT", canvas, "TOPLEFT", x, -y)
  b:SetSize(w, h)
  pcall(function() b:SetFrameLevel(canvas:GetFrameLevel() + 1 + (lift or 0)) end)
  b:Show()
  return b
end

-- a tip's lines may have holes (nil entries); close them up
local function tidy(tip)
  if not tip then return nil end
  local l = {}
  for i = 1, 16 do if tip.lines and tip.lines[i] then l[#l + 1] = tip.lines[i] end end
  return { title = tip.title, item = tip.item, lines = l }
end

local function bar(x, y, w, h, frac, c)
  rect(x, y, w, h, 0, 0, 0, 0.65, "BORDER")
  if frac and frac > 0 then
    local t = T("ARTWORK")
    t:SetTexture(BAR_TEX)
    t:SetPoint("TOPLEFT", canvas, "TOPLEFT", x, -y)
    t:SetSize(math.max(1, w * math.min(1, frac)), h)
    if frac >= 1 then t:SetVertexColor(0.25, 0.8, 0.25, 1) else t:SetVertexColor(c[1], c[2], c[3], 1) end
  end
end

local function scrollTo(y)
  return function()
    pcall(function()
      local sc = canvas:GetParent():GetParent()
      if sc and sc.SetVerticalScroll then sc:SetVerticalScroll(math.max(0, y - 4)) end
    end)
  end
end

-- one step node. Returns nothing; draws frame, content, glow and the hover button.
local function node(nd, x, y, s, c)
  local st = nd.state
  local br, bg, bb = 0.33, 0.33, 0.33
  if st == "done" then br, bg, bb = 0.2, 0.75, 0.2 elseif st == "now" then br, bg, bb = 1, 0.82, 0 end
  if st == "now" then
    local g = pic(x - s * 0.45, y - s * 0.45, s * 1.9, GLOW_TEX, "BORDER", 1)
    if g.SetBlendMode then g:SetBlendMode("ADD") end
    g:SetVertexColor(1, 0.82, 0, 1)
    glows[#glows + 1] = g
  end
  rect(x, y, s, s, br, bg, bb, 1, "BORDER", 2)
  rect(x + 1, y + 1, s - 2, s - 2, 0.07, 0.06, 0.05, 1, "BORDER", 3)
  if nd.icon then
    local t = pic(x + 2, y + 2, s - 4, itemIcon(nd.icon), "ARTWORK", 1, true)
    if st == "todo" then
      if t.SetDesaturated then t:SetDesaturated(true) end
      t:SetAlpha(0.55)
    end
    if st == "done" then pic(x + s - 11, y + s - 11, 12, CHECK_TEX, "OVERLAY", 2) end
  elseif st == "done" then
    pic(x + 2, y + 2, s - 4, CHECK_TEX, "ARTWORK", 1)
  elseif st == "now" then
    pic(x + 2, y + 2, s - 4, nd.ready and QUEST_READY or QUEST_NEW, "ARTWORK", 1)
  elseif nd.num then
    text(x + s / 2, y + (s - 10) / 2, GREY .. nd.num .. "|r", "GameFontHighlightSmall", nil, "TOP")
  end
  hit(x - 2, y - 2, s + 4, s + 4, tidy(nd.tip))
end

-- the track of nodes of one goal. Returns its height.
local function track(m, x, y, w)
  local nodes = m.nodes or {}
  local n = #nodes
  if n == 0 then return 0 end
  local s = (n > 8) and 16 or 24
  local step = (n > 1) and ((w - s) / (n - 1)) or 0
  if n > 1 and n <= 6 then
    -- few nodes: keep them inside so their labels do not run off the card
    local pad = 18
    step = (w - 2 * pad - s) / (n - 1)
    x = x + pad
  elseif n == 1 then
    x = x + (w - s) / 2
  end
  local labels, pieces = false, false
  for i, nd in ipairs(nodes) do
    local nx = x + (i - 1) * step
    if i < n then
      local nxt = nodes[i + 1]
      local r, g, b = 0.3, 0.3, 0.3
      if nxt.state == "done" then r, g, b = 0.2, 0.75, 0.2 elseif nxt.state == "now" then r, g, b = 0.8, 0.66, 0.1 end
      rect(nx + s, y + s / 2 - 1, step - s, 2, r, g, b, 1, "BORDER", 0)
    end
    node(nd, nx, y, s, m.color)
    -- a thin line under a step still to do: green = solo, blue = needs a group
    local mc = nd.state ~= "done" and MODE_C[nd.mode or ""]
    if mc then rect(nx + 1, y + s + 2, s - 2, 2, mc[1], mc[2], mc[3], 1, "BORDER", 2) end
    if nd.label and n <= 6 then
      labels = true
      local col = (nd.state == "done" and GREEN) or (nd.state == "now" and GOLD) or GREY
      text(nx + s / 2, y + s + 6, col .. nd.label .. "|r", "GameFontHighlightSmall", nil, "TOP")
    end
    if nd.pieces and #nd.pieces > 0 then
      pieces = true
      local ps = 16
      local px = nx + s / 2 - (#nd.pieces * (ps + 3) - 3) / 2
      for k, p in ipairs(nd.pieces) do
        local ix = px + (k - 1) * (ps + 3)
        local iy = y + s + 21
        if p.own then rect(ix - 1, iy - 1, ps + 2, ps + 2, 0.2, 0.75, 0.2, 1, "BORDER", 2) else rect(ix - 1, iy - 1, ps + 2, ps + 2, 0.6, 0.15, 0.15, 1, "BORDER", 2) end
        local t = pic(ix, iy, ps, itemIcon(p.id), "ARTWORK", 1, true)
        if not p.own then
          if t.SetDesaturated then t:SetDesaturated(true) end
          t:SetAlpha(0.6)
        end
        hit(ix - 1, iy - 1, ps + 2, ps + 2, { item = p.id, title = p.name,
          lines = { "Hand-in for " .. (nd.label or "this stage"), (p.src and p.src ~= "") and ("From: " .. p.src) or nil, p.own and (GREEN .. "You have it|r") or (RED .. "Still missing|r") } })
      end
    end
  end
  return s + 4 + (labels and 15 or 0) + (pieces and 22 or 0)
end

-- the gold box that says what to do now. Returns its height.
local function nowBox(now, x, y, w, tag)
  if not now then return 0 end
  local s = GOLD .. (tag or "NOW") .. "|r  " .. (MODE_CHIP[now.mode or ""] and (MODE_CHIP[now.mode] .. "  ") or "") .. WHITE .. (now.title or "") .. "|r" .. (now.state and ("  " .. now.state) or "")
  if now.hint and now.hint ~= "" then s = s .. "\n" .. GREY .. now.hint .. "|r" end
  if now.extra then s = s .. "\n" .. now.extra end
  local bg = rect(x, y, w, 10, 1, 0.78, 0.1, 0.13, "BORDER", 0)
  rect(x, y, 2, 10, 1, 0.82, 0, 1, "BORDER", 1)
  local stripe = pool.tex[used.tex]
  local _, h = text(x + 8, y + 5, s, "GameFontHighlightSmall", w - 14)
  h = h + 10
  bg:SetHeight(h)
  stripe:SetHeight(h)
  return h
end

local function cardFrame(y, W, c)
  local bg = rect(0, y, W, 10, 0.09, 0.08, 0.07, 0.88, "BACKGROUND", 0)
  rect(0, y, 3, 10, c[1], c[2], c[3], 1, "BACKGROUND", 1)
  local stripe = pool.tex[used.tex]
  rect(3, y, W - 3, 1, c[1], c[2], c[3], 0.35, "BACKGROUND", 1)
  return function(h) bg:SetHeight(h); stripe:SetHeight(h) end
end

local function cardHead(m, y, W, iconTex)
  pic(9, y + 7, 28, iconTex, "ARTWORK", 1, true)
  if m.done then pic(24, y + 22, 15, CHECK_TEX, "OVERLAY", 2) end
  text(44, y + 6, WHITE .. (m.t or "?") .. "|r", "GameFontNormal")
  text(W - 8, y + 7, m.right or "", "GameFontHighlightSmall", nil, "TOPRIGHT")
  bar(44, y + 24, W - 52, 8, m.frac, m.color)
end

local function card(m, y, W)
  m.cardY = y
  local close = cardFrame(y, W, m.color)
  cardHead(m, y, W, itemIcon(m.icon))
  local h = 42
  if not m.done and not m.unread and m.match == false then
    local _, th = text(44, y + 36, GREY .. "Folded: the next step " .. (m.nowMode == "g" and "needs a group" or "is solo") .. ". " .. ((m.now and m.now.title) or "") .. "|r", "GameFontHighlightSmall", W - 52)
    h = 36 + th + 6
  elseif not m.done and not m.unread then
    h = h + 4
    local th = track(m, 10, y + h, W - 20)
    h = h + th + (th > 0 and 8 or 0)
    local bh = nowBox(m.now, 8, y + h, W - 16)
    h = h + bh + (bh > 0 and 8 or 0)
  end
  close(h)
  return y + h
end

local CELL_COLOR = { best = { 0.2, 0.8, 0.2 }, alt = { 0.95, 0.7, 0.1 }, open = { 0.75, 0.2, 0.2 } }
local function gearCard(m, y, W)
  m.cardY = y
  local close = cardFrame(y, W, m.color)
  local weapon
  for _, c in ipairs(m.cells) do if c.label == "Weapon" then weapon = c.worn end end
  cardHead(m, y, W, itemIcon(weapon))
  local h = 42
  local cols = 8
  local cw = (W - 12) / cols
  for i, c in ipairs(m.cells) do
    local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
    local x = 6 + col * cw + (cw - 34) / 2
    local cy = y + h + row * 54
    local k = CELL_COLOR[c.state] or CELL_COLOR.open
    rect(x, cy, 34, 34, k[1], k[2], k[3], 1, "BORDER", 2)
    rect(x + 1, cy + 1, 32, 32, 0.07, 0.06, 0.05, 1, "BORDER", 3)
    local t = pic(x + 2, cy + 2, 30, itemIcon(c.worn), "ARTWORK", 1, true)
    if not c.worn then t:SetAlpha(0.35) end
    if c.state == "best" then pic(x + 21, cy + 21, 14, CHECK_TEX, "OVERLAY", 2) end
    local up = c.next or c.best
    if up and up.gain and up.gain > 0 then
      rect(x + 1, cy + 22, 32, 11, 0, 0, 0, 0.7, "ARTWORK", 2)
      text(x + 17, cy + 22, GREEN .. "+" .. up.gain .. "|r", "GameFontHighlightSmall", nil, "TOP")
    end
    text(x + 17, cy + 37, ((c.state == "best") and GREEN or GREY) .. (SHORT[c.label] or c.label) .. "|r", "GameFontHighlightSmall", nil, "TOP")
    local lines = {}
    if c.unread then lines[#lines + 1] = "Cannot be read right now."
    elseif c.state == "best" then lines[#lines + 1] = GREEN .. "Best in slot. Nothing to do here.|r"
    else
      if c.next then lines[#lines + 1] = "|cfff2c14eNext:|r " .. plainName(c.next.id, c.next.name) .. " " .. GREEN .. "+" .. c.next.gain .. "|r" .. ((c.next.src and c.next.src ~= "") and (GREY .. "  " .. c.next.src .. "|r") or "") end
      if c.best then lines[#lines + 1] = "|cfff2c14eBest:|r " .. plainName(c.best.id, c.best.name) .. ((c.best.gain and c.best.gain > 0) and (" " .. GREEN .. "+" .. c.best.gain .. "|r") or "")
        .. ((c.best.src and c.best.src ~= "") and (GREY .. "  " .. c.best.src .. "|r") or "") end
      if c.state == "alt" then lines[#lines + 1] = YELLOW .. "A listed alternative: good, not the best.|r" end
    end
    hit(x, cy, 34, 48, { item = c.worn, title = c.label .. (c.worn and "" or ": empty"), lines = lines })
  end
  h = h + math.ceil(#m.cells / cols) * 54 + 2
  -- the biggest step ups, as rows with the item to get
  local shown = 0
  for _, wn in ipairs(m.wins) do
    if shown >= 3 then break end
    shown = shown + 1
    if shown == 1 then
      local which = (getMode() == "s" and (GREEN .. "SOLO|r  ")) or (getMode() == "g" and (BLUE .. "GROUP|r  ")) or ""
      text(10, y + h, GOLD .. "BIGGEST STEP UPS|r  " .. which .. GREY .. "by stat weights, procs not counted|r", "GameFontHighlightSmall")
      h = h + 15
    end
    local u = wn.up
    rect(8, y + h, W - 16, 24, 1, 1, 1, 0.04, "BORDER", 0)
    pic(11, y + h + 2, 20, itemIcon(u.id), "ARTWORK", 1, true)
    text(36, y + h + 1, WHITE .. plainName(u.id, u.name) .. "|r  " .. GREEN .. "+" .. u.gain .. "|r", "GameFontHighlightSmall")
    text(36, y + h + 12, GREY .. (SHORT[wn.cell.label] or wn.cell.label) .. ((u.src and u.src ~= "") and (": " .. u.src) or "") .. "|r", "GameFontHighlightSmall")
    hit(8, y + h, W - 16, 24, { item = u.id, title = plainName(u.id, u.name), lines = { (u.src and u.src ~= "") and ("From: " .. u.src) or nil } })
    h = h + 26
  end
  if shown == 0 and getMode() ~= "all" then
    text(10, y + h, GREY .. "No listed " .. (getMode() == "s" and "solo" or "group") .. " step up beats what you wear.|r", "GameFontHighlightSmall")
    h = h + 15
  end
  h = h + 6
  close(h)
  return y + h
end

-- the switch: All, Solo, Group. Returns its height.
local function switch(W)
  local cur = getMode()
  local x = 2
  for _, o in ipairs({ { "all", "All", 40 }, { "s", "Solo", 46 }, { "g", "Group", 52 } }) do
    local on = (cur == o[1])
    local c = MODE_C[o[1]] or { 1, 0.82, 0 }
    rect(x, 1, o[3], 18, c[1], c[2], c[3], on and 1 or 0.35, "BORDER", 1)
    rect(x + 1, 2, o[3] - 2, 16, on and c[1] * 0.3 or 0.07, on and c[2] * 0.3 or 0.06, on and c[3] * 0.3 or 0.05, 1, "BORDER", 2)
    text(x + o[3] / 2, 5, (on and WHITE or GREY) .. o[2] .. "|r", "GameFontHighlightSmall", nil, "TOP")
    local v = o[1]
    hit(x, 0, o[3], 20, { title = (v == "all" and "Everything") or (v == "s" and "Solo: what you can do alone in a short session") or "Group: what needs a party",
      lines = { "Goals you can work on this way come first; the others fold." } }, function() setMode(v) end)
    x = x + o[3] + 4
  end
  -- legend
  rect(W - 118, 9, 12, 2, MODE_C.s[1], MODE_C.s[2], MODE_C.s[3], 1, "BORDER", 2)
  text(W - 103, 4, GREY .. "solo|r", "GameFontHighlightSmall")
  rect(W - 58, 9, 12, 2, MODE_C.g[1], MODE_C.g[2], MODE_C.g[3], 1, "BORDER", 2)
  text(W - 43, 4, GREY .. "group|r", "GameFontHighlightSmall")
  return 26
end

local function header(model, W, y0)
  local pct = math.floor((model.overall or 0) * 100 + 0.5)
  text(4, y0 + 2, GOLD .. "ROAD TO RAID-READY|r", "GameFontNormal")
  text(W - 4, y0, WHITE .. pct .. "%|r", "GameFontNormalLarge", nil, "TOPRIGHT")
  bar(2, y0 + 20, W - 4, 10, model.overall, COLOR.GEAR)
  -- one column per goal: icon, a small bar, the percent. Click to jump to its card.
  local list = {}
  for _, m in ipairs(model.goals) do list[#list + 1] = m end
  list[#list + 1] = model.gear
  local cw = W / #list
  local y = y0 + 38
  for i, m in ipairs(list) do
    local cx = (i - 1) * cw + cw / 2
    local tex = itemIcon(m.icon)
    if m.id == "GEAR" then
      for _, c in ipairs(m.cells or {}) do if c.label == "Weapon" then tex = itemIcon(c.worn) end end
    end
    local c = m.color
    local dim = (m.match == false)
    rect(cx - 14, y - 1, 28, 28, c[1], c[2], c[3], dim and 0.3 or 0.9, "BORDER", 1)
    local ic = pic(cx - 13, y, 26, tex, "ARTWORK", 1, true)
    if dim then
      ic:SetAlpha(0.35)
      if ic.SetDesaturated then ic:SetDesaturated(true) end
    end
    if m.done then pic(cx + 1, y + 14, 14, CHECK_TEX, "OVERLAY", 2) end
    bar(cx - cw / 2 + 4, y + 30, cw - 8, 5, m.frac, c)
    text(cx, y + 37, (m.done and GREEN or WHITE) .. math.floor((m.frac or 0) * 100 + 0.5) .. "%|r", "GameFontHighlightSmall", nil, "TOP")
    hit(cx - cw / 2 + 1, y - 2, cw - 2, 52, tidy({ title = m.t, lines = { m.right, m.now and (GOLD .. "Now:|r " .. (m.now.title or "")) or nil, GREY .. "Click to jump to it|r" } }),
      function() if m.cardY then scrollTo(m.cardY)() end end)
  end
  y = y + 54
  local up = model.nextUp
  if up and up.now then
    local h = nowBox({ title = (up.t or "") .. ": " .. (up.now.title or ""), state = up.now.state, hint = up.now.hint, mode = up.now.mode }, 0, y, W, "NEXT UP")
    y = y + h
  elseif model.mode ~= "all" then
    local h = nowBox({ title = "No " .. (model.mode == "s" and "solo" or "group") .. " step is open on these goals right now",
      hint = (model.mode == "s") and "Look at the solo step ups under Gear, or switch to Group." or "Switch to Solo." }, 0, y, W, "NEXT UP")
    y = y + h
  end
  return y + 8
end

local function render(W)
  local model = GO.Model()
  if not model then
    local _, h = text(4, 6, "No goals in the current plan yet. They live in Notes.lua and Profile.lua.", "GameFontHighlightSmall", W - 8)
    return h + 12
  end
  local y = switch(W)
  y = header(model, W, y)
  -- goals you can work on in the chosen way first, the folded ones after
  for _, m in ipairs(model.goals) do
    if m.match ~= false then y = card(m, y, W) + 6 end
  end
  for _, m in ipairs(model.goals) do
    if m.match == false then y = card(m, y, W) + 6 end
  end
  y = gearCard(model.gear, y, W)
  return y + 6
end

local function pulse()
  if #glows == 0 then return end
  local a = 0.55 + 0.45 * math.sin(GetTime() * 4)
  for i = 1, #glows do glows[i]:SetAlpha(a) end
end

-- Draws the Goals view into `parent` (the panel's scroll child), `width` wide. Returns the height it used.
function GO.Draw(parent, width)
  if not canvas then
    canvas = CreateFrame("Frame", nil, parent)
    canvas:SetScript("OnUpdate", function() pcall(pulse) end)
  end
  canvas:ClearAllPoints()
  canvas:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  canvas:SetSize(width, 10)
  canvas:Show()
  used.tex, used.fs, used.btn = 0, 0, 0
  for i = #glows, 1, -1 do glows[i] = nil end
  local ok, h = pcall(render, width)
  if not ok then
    local err = h
    used.tex, used.fs, used.btn = 0, 0, 0
    for i = #glows, 1, -1 do glows[i] = nil end
    local _, th = text(4, 6, "The Goals view could not be drawn just now. The error is in ClaudeCompanionDB.errorLog after the next save.", "GameFontHighlightSmall", width - 8)
    h = th + 12
    report("goals draw", err)
  end
  for i = used.tex + 1, #pool.tex do pool.tex[i]:Hide() end
  for i = used.fs + 1, #pool.fs do pool.fs[i]:Hide() end
  for i = used.btn + 1, #pool.btn do pool.btn[i]:Hide() end
  canvas:SetHeight(h)
  return h
end

function GO.HideCanvas()
  if canvas then canvas:Hide() end
end

------------------------------------------------------------------------
-- the Goals PAGE. A window of its own (980 x 680, drag the title, Esc closes), laid out like the
-- best checklist addons: one readiness number and a segmented bar on top, a DO NEXT list sorted by what is closest,
-- the goals as a list on the left, and on the right the chosen goal as a numbered checklist (done, now, later) with
-- where to go, what it needs, solo or group, and why it matters. Same Model() as before; nothing here changes the game.
------------------------------------------------------------------------
local PW, PH = 1160, 784
local page, pcanvas
local ppool = { tex = {}, fs = {}, btn = {}, rtex = {} }
local pused = { tex = 0, fs = 0, btn = 0, rtex = 0 }
local pglows = {}
local CAT = { ["ATT-ONY"] = "RAID ATTUNEMENT", ["KEY-SEAL"] = "DUNGEON KEY", ["KEY-SCHOLO"] = "DUNGEON KEY", ["SET-T05"] = "ARMOR SET",
  ["CUR-REALS"] = "CURRENCY", ["REP-FROSTWOLF"] = "REPUTATION", ["REP-AD"] = "REPUTATION", GEAR = "BEST IN SLOT" }
local GROUPS = { { "RAIDS", {} }, { "GOLD", {} }, { "KEYS AND ATTUNEMENTS", { ["ATT-ONY"] = true, ["KEY-SEAL"] = true, ["KEY-SCHOLO"] = true } },
  { "GEAR", { ["SET-T05"] = true, ["CUR-REALS"] = true, GEAR = true } }, { "REPUTATION", { ["REP-FROSTWOLF"] = true, ["REP-AD"] = true } }, { "CLASS", {} }, { "PROFESSIONS", {} }, { "EVENTS", {} }, { "OTHER", {} } }
local GROUPNAME = {}
for _, grp in ipairs(GROUPS) do GROUPNAME[grp[1]] = true end
-- which list group a goal belongs to: the plan may name it (`group`), else the built-in table, else OTHER
local function inGroup(grp, m)
  if m.group and GROUPNAME[m.group] then return m.group == grp[1] end
  if grp[2][m.id] then return true end
  return grp[1] == "OTHER" and not m.__known
end
local KNOWN = {}
for _, grp in ipairs(GROUPS) do for id in pairs(grp[2]) do KNOWN[id] = true end end
-- short source names from the plan, spelled out
local SRC = { { "LW", "Leatherworking" }, { "LBRS", "Lower Blackrock Spire" }, { "UBRS", "Upper Blackrock Spire" }, { "BRD", "Blackrock Depths" }, { "Scholo", "Scholomance" },
  { "Strat", "Stratholme" }, { "DM", "Dire Maul" }, { "BoE", "auction house (bind on equip)" }, { "UD", "undead side" }, { "Live", "live side" } }
local function source(s)
  if type(s) ~= "string" or s == "" then return "" end
  local reals = s:match("^Pix (%d+)")
  if reals then return reals .. " Reals from Pix Xizzix, Booty Bay" end
  s = s:gsub("^(%a[%a' ]-) (%u%a+)$", function(a, b)
    for _, p in ipairs(SRC) do if p[1] == b and b ~= "BoE" and b ~= "LW" then return a .. ", " .. b end end
  end)
  for _, p in ipairs(SRC) do s = s:gsub("%f[%a]" .. p[1] .. "%f[%A]", p[2]) end
  s = s:gsub("T0%.5", "Tier 0.5")
  s = s:gsub("^tailoring$", "Tailoring"):gsub("^crafted$", "crafted (auction house)")
  return s
end
local function firstClause(s)
  if type(s) ~= "string" then return nil end
  return (s:match("^(.-)[%.;]%s") or s)
end
-- dungeon short names in hints, spelled out (hints are free text, so only the unmistakable ones)
local SPELL = { { "LBRS", "Lower Blackrock Spire" }, { "UBRS", "Upper Blackrock Spire" }, { "BRD", "Blackrock Depths" }, { "Scholo", "Scholomance" }, { "Strat", "Stratholme" }, { "T0%.5", "Tier 0.5" } }
local function spell(s)
  if type(s) ~= "string" then return s end
  for _, p in ipairs(SPELL) do s = s:gsub("%f[%w]" .. p[1] .. "%f[%W]", p[2]) end
  return s
end
local function spellModel(model)
  local function one(m)
    if type(m.now) == "table" then m.now.hint = spell(m.now.hint); m.now.extra = spell(m.now.extra); m.now.title = spell(m.now.title) end
    for _, nd in ipairs(m.nodes or {}) do
      nd.hint = spell(nd.hint); nd.title = spell(nd.title)
      for _, pc in ipairs(nd.pieces or {}) do pc.src = spell(pc.src) end
    end
  end
  for _, m in ipairs(model.goals or {}) do pcall(one, m) end
end
-- what each goal is for, if the plan does not say (the plan's own `why` wins)
local WHY = {
  ["ATT-ONY"] = "The Drakefire Amulet lets you into Onyxia's Lair, the 40 player raid.",
  ["KEY-SEAL"] = "The Seal of Ascension opens Upper Blackrock Spire for your group.",
  ["KEY-SCHOLO"] = "The Skeleton Key opens Scholomance.",
  ["CUR-REALS"] = "Reals buy gear from Pix Xizzix in Booty Bay.",
  GEAR = "Every slot against the best in slot list of your class pack or profile (`slots`). Numbers marked est. come from your stat weights, not from a simulation.",
}

local function hexc(c) return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5)) end


local function pui()
  if not ns.db then return {} end
  ns.db.ui = ns.db.ui or {}
  return ns.db.ui
end

-- one line of text cut to a width (no wrap)
local function line(x, y, str, fontName, width, anchor)
  local f, h = text(x, y, str, fontName, width, anchor)
  if f.SetWordWrap then f:SetWordWrap(false) end
  if f.SetMaxLines then pcall(f.SetMaxLines, f, 1) end
  return f, 12
end

-- a chip: green for solo, slate for a group, the rest by the colour the caller asked for
local function chip(x, y, label, c, on)
  local kind = on == false and "outline" or (c == MODE_C.s and "ready") or (c == MODE_C.g and "hold") or c.kind or (c[2] > 0.8 and c[1] < 0.5 and "ready") or (c[1] > 0.9 and c[2] > 0.75 and "gold")
    or (c[1] > 0.9 and c[2] > 0.55 and "wait") or (c[1] > 0.85 and c[2] < 0.55 and "urgent") or "hold"
  return GO._chip(x, y, label, kind)
end
local function modeChip(x, y, mode)
  if mode == "s" then return chip(x, y, "SOLO", MODE_C.s) end
  if mode == "g" then return chip(x, y, "GROUP", MODE_C.g) end
  if mode == "b" then return chip(x, y, "SOLO / GROUP", MODE_C.b) end
  return 0
end

local function goalIcon(m)
  if m.id == "GEAR" then
    for _, c in ipairs(m.cells or {}) do if c.label == "Weapon" and c.worn then return itemIcon(c.worn) end end
    return QMARK
  end
  if type(m.icon) == "string" then return m.icon end
  return itemIcon(m.icon)
end

local function allGoals(model)
  local list = {}
  for _, m in ipairs(model.goals) do list[#list + 1] = m end
  list[#list + 1] = model.gear
  return list
end

-- what to do next, closest first: hand-ins, then steps already in the log, then the first open step of each goal,
-- then the biggest gear step up. Follows the Solo / Group switch.
local function todo(model)
  local out = {}
  for _, m in ipairs(model.goals) do
    if m.now and not m.done and m.match ~= false then
      out[#out + 1] = { goal = m, u = m.urgency or 0, title = m.now.title, state = m.now.state, mode = m.now.mode, hint = m.now.hint, k = #out + 1 }
    end
  end
  local w = model.gear and ((model.gear.targets and model.gear.targets[1]) or (model.gear.wins and model.gear.wins[1]))
  if w and w.up and w.cell then
    out[#out + 1] = { goal = model.gear, u = w.up.inBags and 2.6 or 0.3, title = (w.up.inBags and "Put on " or "") .. plainName(w.up.id, w.up.name) .. (w.up.inBags and "" or (" for " .. tostring(w.cell.label or "a slot"))),
      state = (w.up.rank and (GOLD .. "guide: " .. w.up.rank .. "|r") or "") .. ((w.up.gain and w.up.gain > 0) and (GREEN .. "  +" .. w.up.gain .. " est.|r") or ""), mode = w.up.mode, hint = w.up.inBags and ("It is in your bags. " .. tostring(w.cell.label or "") .. " slot.") or ((w.up.src and w.up.src ~= "") and ("From: " .. source(w.up.src)) or nil), item = w.up.id, k = #out + 1 }
  end
  table.sort(out, function(a, b) if a.u ~= b.u then return a.u > b.u end return a.k < b.k end)      -- ties keep the plan's own order
  return out
end

local redrawPage
local function pick(id)
  pui().goalsSel = id
  pui().goalsSelMode = getMode()
  if redrawPage then redrawPage() end
end
local function setPageMode(v)
  pui().goalsMode = v
  pui().goalsSel = nil      -- open the first thing you can do this way
  if redrawPage then redrawPage() end
end

------------------------------------------------------------------------
-- the look. Benchmark: Forever Journal (CurseForge, 2026). Warm dark panels with gold hairlines, a display serif
-- (the game's own Morpheus, as on quest titles) for headings, round icons in gold rings, gold bars with the count on them,
-- and one parchment card for DO NEXT. Every new call is guarded: an old client simply gets square icons and the stock fonts.
------------------------------------------------------------------------
-- the look of the page, on ns.Skin. The older drawing helpers keep their names and draw the new pieces.
------------------------------------------------------------------------
local SOFTGOLD = "|cffe0b860"
local TH = { green = { 0.44, 0.83, 0.42 }, bright = { 0.95, 0.76, 0.31 } }
local SK, K = ns.Skin, nil          -- K: the drawing surface over the page, made by createPage
GO._fonts = { GameFontHighlightSmall = "body", GameFontNormalSmall = "body", GameFontHighlight = "name", GameFontNormal = "bar", ClaudeGoalsTitle = "titleL", ClaudeGoalsBig = "big",
  ClaudeGoalsHead = "title", ClaudeGoalsSec = "bar", ClaudeGoalsName = "name" }
local function rfill(x, y, s, r, g, b, a, layer, sub) return K:cell("disc", x, y, s, s, { r, g, b, 1 }, layer or "BORDER", sub, a or 1) end
-- a gold bar, the count written on it when there is room
local function goldBar(x, y, w, h, frac, label, done)
  if h < 7 then y = y - math.floor((7 - h) / 2); h = 7 end
  K:progress(x, y, w, h, frac, done and SK.c.ready or nil, h >= 12 and label or nil)
end
local function strW(f, s, per)
  local w = f and f.GetStringWidth and try(f.GetStringWidth, f)
  if type(w) == "number" and w > 0 then return w end
  return #tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") * (per or 7)
end
-- a section title inside a pane: small gold capitals, a note after it, a hairline to the right edge
GO._chip = function(x, y, label, kind) return K:chip(x, y, label, kind, { h = 15 }) end
local function section(x, y, w, title, after)
  local f = K:t(x + 2, y + 9, title:upper(), "cap", { c = SK.c.gold })
  local ax = x + 2 + SK.Width(f) + 8
  if after and after ~= "" then ax = ax + SK.Width(K:t(ax, y + 9, after, "foot")) + 8 end
  if x + w - ax > 8 then K:rect(ax, y + 9, x + w - ax, 1, SK.c.hair, "ARTWORK", 0, 0.8) end
  return y + 22
end
local function titleCase(s)
  local first = true
  return (tostring(s):lower():gsub("(%a)(%a*)", function(a, b)
    local wd = a .. b
    if not first and (wd == "and" or wd == "or" or wd == "of" or wd == "to") then return wd end
    first = false
    return a:upper() .. b
  end))
end
local HEAD, MUTED, FAINT = "|cfff2c14e", "|cffa89d8a", "|cff857b6c"
local DOT = "  |cff857b6c\194\183|r  "
local BODY = 122             -- the panes start here
local FOOT = PH - 36         -- the hint bar
local GX = 14
local LISTW = 310
-- items: name, quality, type and level from the game; a missing item is asked for and the page redraws when it comes
local itemWait = {}
local function itemInfo(id)
  if type(id) ~= "number" then return nil end
  local ok, t = pcall(function() local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo; return { fn(id) } end)
  if ok and type(t) == "table" and type(t[1]) == "string" then return t end
  itemWait[id] = true
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  return nil
end
local qrgb, qname, itemSub, hex3
do
local QFALL = { [0] = { 0.62, 0.62, 0.62 }, [1] = { 1, 1, 1 }, [2] = { 0.12, 1, 0 }, [3] = { 0, 0.44, 0.87 }, [4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 } }
function qrgb(id)
  local t = itemInfo(id)
  local q = t and t[3]
  if type(q) ~= "number" then
    local v = try(C_Item and C_Item.GetItemQualityByID, id)
    q = (type(v) == "number") and v or nil
  end
  if type(q) ~= "number" then return nil end
  if q == 1 then return 1, 1, 1 elseif q == 3 then return 0.29, 0.62, 1 elseif q == 4 then return 0.71, 0.42, 1 end
  local r, g, b = try(C_Item and C_Item.GetItemQualityColor, q)
  if type(r) == "number" and type(g) == "number" and type(b) == "number" then return r, g, b end
  local c = QFALL[q] or QFALL[1]
  return c[1], c[2], c[3]
end
function hex3(r, g, b) return string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5)) end
-- an item's name in its quality colour; the plan's name in grey while the game has not sent the item yet
function qname(id, fallback, cut)
  local t = itemInfo(id)
  if t then
    local r, g, b = qrgb(id)
    local nm = t[1]
    if cut then nm = nm:gsub(cut, "") end
    return (r and hex3(r, g, b) or WHITE) .. nm .. "|r", true
  end
  local nm = tostring(fallback or "Loading...")
  if cut then nm = nm:gsub(cut, "") end
  return FAINT .. nm .. "|r", false
end
local GENERIC = { INVTYPE_NECK = true, INVTYPE_FINGER = true, INVTYPE_TRINKET = true, INVTYPE_RELIC = true, INVTYPE_HOLDABLE = true }
-- "Mail · Chest" and "Requires Level 60", either may be nil
function itemSub(id)
  local t = itemInfo(id)
  local _, _, sub, loc = try(C_Item and C_Item.GetItemInfoInstant, id)
  local lvl
  if t then
    if type(sub) ~= "string" then sub = t[7] end
    if type(loc) ~= "string" then loc = t[9] end
    lvl = t[5]
  end
  local slot
  if type(loc) == "string" and loc ~= "" then
    slot = (type(_G[loc]) == "string" and _G[loc] ~= "") and _G[loc] or titleCase((loc:gsub("^INVTYPE_", ""):gsub("_", " ")))
  end
  if type(sub) ~= "string" or sub == "" or sub == "Miscellaneous" or GENERIC[loc] then sub = nil end
  local a = (sub and slot) and (sub .. DOT .. MUTED .. slot) or slot or sub
  local b
  if type(lvl) == "number" and lvl > 1 then
    local ok, s = pcall(string.format, (type(ITEM_MIN_LEVEL) == "string") and ITEM_MIN_LEVEL or "Requires Level %d", lvl)
    b = ok and s or ("Requires Level " .. lvl)
  end
  return a, b
end
end

local qicon, selBar, rowHit
do
-- an icon in a frame of the item's quality colour (a quiet bronze for the rest)
function qicon(x, y, s, id, tex, dim, tint)
  local r, g, b
  if type(id) == "number" then r, g, b = qrgb(id) end
  K:icon(x, y, s, tex or itemIcon(id), { dim = dim })
  if r == 1 and g == 1 and b == 1 then r, g, b = 0.62, 0.58, 0.50 end
  if r then K:rect(x, y, s, s, { r, g, b }, "ARTWORK", 4, dim and 0.4 or 1) end
end
-- the chosen row
function selBar(x, y, w, h) K:selrow(x, y, w, h) end
-- a hover area that lights up
function rowHit(x, y, w, h, tip, click, lift)
  local b = hit(x, y, w, h, tip, click, lift)
  if not b.hl then
    local t = b:CreateTexture(nil, "HIGHLIGHT")
    t:SetAllPoints(b)
    SK.Cell(t, "row_hl")
    t:SetBlendMode("ADD")
    b.hl = t
  end
  b.hl:Show()
  return b
end
end

local function pane(x, y, w, h) K:pane(x, y, w, h) end
-- the leather bar across the top of a pane: its name, a note, something at the right end
local function strip(x, y, w, title, after, right)
  K:bar(x + 1, y + 1, w - 2, title, { count = (after and after ~= "") and after or nil, right = (right and right ~= "") and right or nil })
  return y + 28
end

GO._emblem = { ["KEYS AND ATTUNEMENTS"] = "emb_keys", GEAR = "emb_gear", REPUTATION = "emb_rep", CLASS = "emb_other", PROFESSIONS = "emb_alchemy", EVENTS = "emb_events", OTHER = "emb_other", RAIDS = "med_raid", GOLD = "med_gold" }
GO._stills = { RAIDS = "wartable", GOLD = "coins", ["KEYS AND ATTUNEMENTS"] = "wartable", GEAR = "axes", REPUTATION = "wolf", CLASS = "wolf", PROFESSIONS = "alchemy", EVENTS = "wolf", OTHER = "wolf" }
local GRPC = { ["KEYS AND ATTUNEMENTS"] = { 0.40, 0.62, 0.95 }, GEAR = { 0.90, 0.70, 0.25 }, REPUTATION = { 0.42, 0.78, 0.42 }, CLASS = { 0.45, 0.62, 0.95 },
  PROFESSIONS = { 0.30, 0.78, 0.72 }, EVENTS = { 0.75, 0.48, 0.92 }, OTHER = { 0.65, 0.62, 0.55 }, RAIDS = { 0.90, 0.42, 0.34 }, GOLD = { 0.95, 0.76, 0.31 } }
local function grpOf(m)
  for _, grp in ipairs(GROUPS) do if inGroup(grp, m) then return grp[1] end end
  return "OTHER"
end
local function iconId(m)
  if type(m.icon) == "number" then return m.icon end
  if m.id == "GEAR" then
    for _, c in ipairs(m.cells or {}) do if c.label == "Weapon" and c.worn then return c.worn end end
  end
  return nil
end

local tabOf, drawTabs
do
local TABS = { { key = "goals", label = "Goals", icon = "INV_Misc_Map_01" }, { key = "RUNS", label = "Runs", icon = "INV_Misc_Key_03" }, { key = "MATS", label = "Shopping list", icon = "INV_Misc_Bag_08" },
  { key = "LIBRARY", label = "Goal library", icon = "INV_Misc_Book_09" } }
function tabOf(sel) if sel == "MATS" or sel == "LIBRARY" or sel == "RUNS" then return sel end return "goals" end
local function tabClick(key)
  if PlaySound and SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB then pcall(PlaySound, SOUNDKIT.IG_CHARACTER_INFO_TAB) end
  if key == "goals" then pick(pui().goalsLastGoal) else pick(key) end
end
local function tabLabel(info, model)
  if info.key == "MATS" and model and model.mats and (model.mats.total or 0) > (model.mats.count or 0) then
    return info.label .. " (" .. ((model.mats.total or 0) - (model.mats.count or 0)) .. ")"
  end
  return info.label
end
function drawTabs(active, model)
  local items = {}
  for i, info in ipairs(TABS) do items[i] = { info.key, tabLabel(info, model), "Interface\\Icons\\" .. info.icon } end
  K:tabs(400, 83, items, active, tabClick, { w = 142, h = 28 })
  GO._win:Page({ painting = active == "RUNS" and "runs" or active == "MATS" and "trades" or "goals" })
end
end

-- top: the title and the character in the painted band; under it one bar for how far along you are, and the switches
local function pageTop(model, list, sel)
  local lvl = try(UnitLevel, "player")
  local who = try(UnitName, "player")
  local ndone, steps, stepsDone = 0, 0, 0
  for _, m in ipairs(list) do
    if m.done then ndone = ndone + 1 end
    steps = steps + (m.total or 0); stepsDone = stepsDone + (m.count or 0)
  end
  local sub = try(function() return ((type(who) == "string" and (who .. ", ")) or "") .. ((type(lvl) == "number" and ("level " .. lvl .. "   ")) or "") end)
  GO._win:Page({ over = ((type(sub) == "string") and sub or ""):upper(), title = "Road to Raid-Ready" })
  local pct = math.floor((model.overall or 0) * 100 + 0.5)
  local f = K:t(GX + 4, 104, pct .. "%", "bigS")
  local x = GX + 4 + SK.Width(f) + 8
  x = x + SK.Width(K:t(x, 104, "raid-ready", "body")) + 12
  goldBar(x, 98, 250, 12, model.overall or 0)
  K:t(x + 262, 104, stepsDone .. " of " .. steps .. " steps", "body")
  hit(GX, 94, x + 330 - GX, 22, { title = "How far along you are", lines = { "The plain average of your main goals: each main goal and your gear count the same.", "Side goals (professions, events, raids) and goals you switched off do not count.", "It is a rough guide, not a simulation." } })
  local function tip(t, l) return function(tt) tt:AddLine(t, 1, 0.82, 0, true); tt:AddLine(l, 0.9, 0.9, 0.9, true) end end
  local rx = PW - GX - 1
  -- main or off spec, BiS or Budget (the same choice as the Raid page)
  if ns.Kit then
    local KT = ns.Kit
    local specL, bisL = "Gear, enchants, consumables and Reals for this spec, judged on that set.", "The best the guides list, raid drops included."
    rx = rx - K:toggles(rx, 94, { { "bis", "BiS" }, { "budget", "Budget" } }, KT.Tier(), function(v) KT.Set(nil, v) end, { right = true, h = 21,
      tips = { bis = tip("BiS", bisL), budget = tip("Budget", "What you can get without raid drops, and the cheap enchants and consumables.") } }) - 14
    local two = ns.P.Toggles()
    if two then
      rx = rx - K:toggles(rx, 94, two, KT.Spec(), function(v) KT.Set(v) end, { right = true, h = 21,
        tips = { main = tip(ns.P.Name("main"), specL), off = tip(ns.P.Name("off"), specL) } }) - 14
    end
  end
  local follow = "Do next and the list follow this choice."
  rx = rx - K:toggles(rx, 94, { { "all", "Everything" }, { "s", "Solo" }, { "g", "Group" } }, getMode(), setPageMode, { right = true, h = 21,
    tips = { all = tip("Everything", follow), s = tip("Solo: what you can do alone in a short session", follow), g = tip("Group: what needs a party", follow) } })
  K:t(rx - 8, 104, "Show", "foot", { align = "RIGHT" })
  return BODY
end

-- DO NEXT: three cards side by side, the first one is the thing to do now
local function pageNext(model, y)
  local list = todo(model)
  local top = model.nextUp
  if top then for i, e in ipairs(list) do if e.goal == top and i > 1 then table.insert(list, 1, table.remove(list, i)) break end end end
  local x, w = GX, PW - 2 * GX
  K:bar(x, y, w, "Do next", { glyph = "bolt", right = "most urgent first" })
  y = y + 30
  if #list == 0 then
    local mode = model.mode
    K:empty(x, y, w, (mode == "all") and "Nothing is open right now" or ("No " .. (mode == "s" and "solo" or "group") .. " step is open right now"), (mode ~= "all") and "Try the other switch above." or nil, "check", 62)
    return y + 72
  end
  local gap = 8
  local w1 = 456
  local w2 = (w - w1 - 2 * gap) / 2
  local ex = x
  for i = 1, math.min(3, #list) do
    local e = list[i]
    local cw = (i == 1) and w1 or w2
    local stateT, stateK, cardS = SK.State(e.state)
    if i == 1 then K:hero(ex, y, cw, 62, { pulse = true }) else K:card(ex, y, cw, 62, cardS) end
    local id = (type(e.item) == "number" and e.item) or iconId(e.goal)
    qicon(ex + 16, y + 11, 40, id, (type(e.item) ~= "number") and goalIcon(e.goal) or nil)
    K:badge(ex + 7, y + 4, i, i == 1, 18)
    local tx = ex + 66
    local cx = tx
    if e.mode == "s" or e.mode == "g" or e.mode == "b" then cx = cx + K:chip(tx, y + 6, e.mode == "s" and "SOLO" or e.mode == "g" and "GROUP" or "SOLO / GROUP", e.mode == "s" and "ready" or "hold", { h = 14 }) + 7 end
    local rw = 0
    if stateT then rw = K:chip(ex + cw - 9, y + 6, stateT, stateK or "hold", { h = 14, right = true }) + 8 end
    K:t(cx, y + 13.5, tostring(e.goal.t or ""):upper(), "cap", { w = math.max(20, ex + cw - cx - 10 - rw), c = i == 1 and SK.c.storm or SK.c.gold })
    local ttl = e.title or ""
    if type(e.item) == "number" then
      local nm, ok = qname(e.item)
      if ok then ttl = ttl:gsub(plainName(e.item, ""):gsub("%p", "%%%0"), (nm:gsub("%%", "%%%%"))) end
    end
    K:t(tx, y + 32, ttl, i == 1 and "hero" or "heroS", { w = cw - 76 })
    if e.hint and e.hint ~= "" then K:t(tx, y + 50, firstClause(e.hint), "body", { w = cw - 76 }) end
    rowHit(ex + 2, y + 2, cw - 4, 58, tidy({ title = (e.goal.t or "") .. ": " .. (e.title or ""), item = e.item, lines = { e.state, e.hint, MODE_TIP[e.mode or ""], GREY .. "Click to open this goal|r" } }),
      function() pick(e.goal.id) end)
    ex = ex + cw + gap
  end
  return y + 70
end
-- the goals on the left: one pane, a header row per group (folds when there is no room), quest log rows under it
local function pageList(model, list, sel, x, y, w, h)
  pane(x, y, w, h)
  local ndone = 0
  for _, m in ipairs(list) do if m.done then ndone = ndone + 1 end end
  local top = strip(x, y, w, "Your goals", nil, ndone .. " of " .. #list .. " done")
  local groups = {}
  local selGrp
  for _, grp in ipairs(GROUPS) do
    local rows = {}
    for _, m in ipairs(list) do if inGroup(grp, m) then rows[#rows + 1] = m end end
    if #rows > 0 then
      groups[#groups + 1] = { name = grp[1], rows = rows }
      for _, m in ipairs(rows) do if m.id == sel then selGrp = #groups end end
    end
  end
  local bottom = y + h - 6
  x, w = x + 4, w - 8
  y = top + 4
  local GAP, HDR, PAD = 3, 26, 3
  local pitch = 36
  local open = {}
  local used = #groups * (HDR + GAP)
  local function cost(g) return #g.rows * pitch + PAD end
  local want = pui().goalsOpenGrp
  local order = {}
  if selGrp then order[#order + 1] = selGrp end
  for i, g in ipairs(groups) do if g.name == want and i ~= selGrp then order[#order + 1] = i end end
  for i = 1, #groups do if i ~= selGrp and groups[i].name ~= want then order[#order + 1] = i end end
  for _, i in ipairs(order) do
    if used + cost(groups[i]) <= bottom - y then open[i] = true; used = used + cost(groups[i]) end
  end
  -- even the open group alone does not fit (many goals switched on): tighter rows
  if selGrp and not open[selGrp] then
    pitch = math.max(18, math.floor((bottom - y - used - PAD) / #groups[selGrp].rows))
    open[selGrp] = true
  end
  for i, g in ipairs(groups) do
    local gc = GRPC[g.name] or GRPC.OTHER
    local sum = 0
    for _, m in ipairs(g.rows) do sum = sum + (m.frac or 0) end
    local gp = math.floor(sum / #g.rows * 100 + 0.5)
    -- header row
    K:card(x, y, w, HDR)
    K:rect(x + 2, y + 3, 2, HDR - 6, gc, "ARTWORK", 1)
    K:glyph(open[i] and "minus" or "plus", x + 9, y + 8, 10, SK.c.leatherText)
    K:pic(SK.ART .. (g.name == "CLASS" and ns.P.Class() == "SHAMAN" and "emb_shaman" or GO._emblem[g.name] or "emb_other"), x + 25, y + 1, 24, 24, nil, "ARTWORK", 3)
    local tf = K:t(x + 55, y + 13, titleCase(g.name), "barS")
    text(x + w - 8, y + 8, MUTED .. #g.rows .. "|r" .. DOT .. WHITE .. gp .. "%|r", "GameFontHighlightSmall", nil, "TOPRIGHT")
    local name = g.name
    if open[i] then
      hit(x, y, w, HDR, tidy({ title = titleCase(name), lines = { #g.rows .. (#g.rows == 1 and " goal" or " goals") .. ", " .. gp .. "% on average" } }))
      local ry = y + HDR + PAD
      local small = pitch < 30
      for _, m in ipairs(g.rows) do
        local on = (m.id == sel)
        local dim = (m.match == false)
        if on then selBar(x, ry, w, pitch - 2) end
        local isz = small and math.max(12, pitch - 8) or 28
        qicon(x + 10, ry + math.floor((pitch - 2 - isz) / 2), isz, iconId(m), goalIcon(m), dim, gc)
        local mc = (not m.done) and MODE_C[m.nowMode or ""]
        if mc and not small then rfill(x + 10 + isz - 7, ry + math.floor((pitch - 2 - isz) / 2) + isz - 7, 10, 0, 0, 0, 0.9, "OVERLAY", 2); rfill(x + 10 + isz - 6, ry + math.floor((pitch - 2 - isz) / 2) + isz - 6, 8, mc[1], mc[2], mc[3], 1, "OVERLAY", 3) end
        local nx = x + 10 + isz + 9
        local nm = m.lt or m.t or "?"
        local ty = small and (ry + math.floor((pitch - 2 - 12) / 2)) or (ry + 4)
        line(nx, ty, (dim and FAINT or WHITE) .. nm .. "|r", "GameFontHighlight", w - (nx - x) - 58)
        text(x + w - 8, ty, (m.done and GREEN or (dim and FAINT or HEAD)) .. (m.done and "done" or (math.floor((m.frac or 0) * 100 + 0.5) .. "%")) .. "|r", "GameFontHighlightSmall", nil, "TOPRIGHT")
        if not small then
          line(nx, ry + 19, MUTED .. (m.done and "Complete" or tostring(m.right or "")) .. "|r", "GameFontHighlightSmall", w - (nx - x) - 62)
          goldBar(x + w - 50, ry + 22, 42, 4, m.frac, nil, m.done)
        end
        rowHit(x, ry, w, pitch - 2, tidy({ title = m.t, lines = { m.right, m.now and (GOLD .. "Now:|r " .. (m.now.title or "")) or nil, (not m.done) and MODE_TIP[m.nowMode or ""] or nil } }),
          function() pick(m.id) end)
        ry = ry + pitch
      end
      y = ry + PAD + GAP
    else
      -- folded: the goals as small icons left of the count
      local ix = x + w - 66
      local room = math.floor((w - 66 - 54 - strW(tf, titleCase(g.name), 8) - 16) / 20)
      for k = math.min(#g.rows, 6, math.max(0, room)), 1, -1 do
        local m = g.rows[k]
        qicon(ix - k * 20 + 20, y + 5, 16, iconId(m), goalIcon(m), m.match == false, gc)
      end
      local names = {}
      for _, m in ipairs(g.rows) do names[#names + 1] = (m.lt or m.t or "?") .. "  " .. math.floor((m.frac or 0) * 100 + 0.5) .. "%" end
      rowHit(x, y, w, HDR, tidy({ title = titleCase(name), lines = { names[1], names[2], names[3], names[4], names[5], names[6], GREY .. "Click to open this group|r" } }), function()
        pui().goalsOpenGrp = name
        local first = g.rows[1]
        if first then pick(first.id) elseif redrawPage then redrawPage() end
      end)
      y = y + HDR + GAP
    end
  end
  return y
end

local LATER = "|cffd0c4ac"
local function stepMark(nd, x, y)
  local st = nd.state
  if st == "done" then K:badge(x - 1, y - 1, "check", false, 16)
  elseif st == "now" then
    local g = rfill(x - 6, y - 6, 28, 1, 0.78, 0.2, 0.30, "BORDER", 7)
    pglows[#pglows + 1] = g
    K:badge(x - 1, y - 1, "caret", false, 18)
  else
    rfill(x - 1, y - 1, 16, SK.c.bronze[1], SK.c.bronze[2], SK.c.bronze[3], 0.9, "BORDER", 6)
    rfill(x, y, 14, SK.c.trough[1], SK.c.trough[2], SK.c.trough[3], 1, "BORDER", 7)
  end
end

local function detailHead(m, x, y, w)
  local c = m.color or { 1, 1, 1 }
  qicon(x, y, 52, (type(m.item) == "number" and m.item) or iconId(m), (type(m.item) ~= "number") and goalIcon(m) or nil, false, c)
  if m.done then K:badge(x + 36, y + 36, "check", false, 18) end
  K:t(x + 66, y + 6, (m.cat or CAT[m.id] or "Goal"):upper(), "cap", { c = SK.c.sand })
  K:t(x + 65, y + 23, m.t or "?", "title", { w = w - 190 })
  local cx = x + 64
  if m.special then cx = cx
  elseif m.done then cx = cx + chip(cx, y + 38, "COMPLETE", { 0.25, 0.85, 0.35 }) + 5
  else
    cx = cx + modeChip(cx, y + 38, m.nowMode) + 5
    if m.match == false then cx = cx + chip(cx, y + 38, "NOT IN THIS VIEW", { 0.6, 0.6, 0.6 }) + 5 end
  end
  text(cx + 2, y + 40, m.right or "", "GameFontHighlightSmall")
  if not m.noPct then
    K:t(x + w, y + 24, math.floor((m.frac or 0) * 100 + 0.5) .. "%", "big", { align = "RIGHT", c = m.done and SK.c.ready or SK.c.gold })
    if m.value and m.valueWhy then hit(x + w - 100, y + 2, 100, 44, { title = "Value rank " .. m.value, lines = { tostring(m.valueWhy), GREY .. "Ranking from class guides|r" } }) end
  end
  y = y + 64
  -- one segment per step
  local n = #(m.nodes or {})
  if n > 0 then
    local sw = w / n
    for i, nd in ipairs(m.nodes) do
      K:progress(x + (i - 1) * sw, y - 1, sw - 2, 9, (nd.state == "done" or nd.state == "now") and 1 or 0, nd.state == "now" and SK.c.amber or SK.c.ready)
      hit(x + (i - 1) * sw, y - 3, sw, 12, tidy({ title = i .. ". " .. tostring(nd.title or nd.label or "?"), item = nd.item,
        lines = { nd.hint, (nd.state == "done") and (GREEN .. "Done|r") or ((nd.state == "now") and (GOLD .. "This is the step you are on|r") or (GREY .. "Still to do|r")) } }))
    end
    y = y + 14
  elseif not m.noPct then
    goldBar(x, y, w, 6, m.frac, nil, m.done)
    y = y + 14
  end
  local why = m.why or WHY[m.id]
  if m.id == "GEAR" and ns.Kit then
    why = (ns.Kit.Tier() == "budget") and "The best pieces you can get without a raid drop. A raid piece you already wear counts as done."
      or not ns.Kit.Of(ns.Kit.Spec(), "slots") and ("There is no best in slot list for " .. ns.Kit.SPEC_NAME[ns.Kit.Spec()] .. " yet. Your assistant can write one into Profile.lua (`slots`) or a class pack: see AGENTS.md.")
      or ("Every slot against the guides' best in slot lists for " .. ns.Kit.SPEC_NAME[ns.Kit.Spec()] .. ", raid drops included.")
  end
  if why then
    local full = why
    if #why > 150 then
      local first = why:match("^(.-%.)%s") or why:sub(1, 150)
      if #first < #why then why = first .. FAINT .. "  (hover for more)|r" end
    end
    local h = K:why(x, y, w, why)
    if full ~= why then hit(x, y, w, h, { title = "Why it matters", lines = { full } }) end
    y = y + h + 8
  end
  return y
end

-- one hand-in piece: the item as the bags show it, its name in quality colour (grey and "missing" until you hold it)
local function pieceChip(p, px, py, s)
  qicon(px, py, s, p.id, nil, not p.own)
  local nm = qname(p.id, p.name, " of Elements$")
  if not p.own then nm = FAINT .. ((p.name or "?"):gsub(" of Elements$", "")) .. "|r" end
  local f = text(px + s + 6, py + math.floor((s - 11) / 2), nm .. (p.own and "" or (RED .. "  missing|r")), "GameFontHighlightSmall")
  hit(px, py, s, s, { item = p.id, title = p.name, lines = { (p.src and p.src ~= "") and ("From: " .. p.src) or nil, p.own and (GREEN .. "You have it|r") or (RED .. "Still missing|r") } }, nil, 2)
  return s + 6 + math.floor(strW(f, ((p.name or "?"):gsub(" of Elements$", "")) .. (p.own and "" or "  missing"), 6)) + 16
end

-- the numbered checklist of one goal
local function detailSteps(m, x, y, w, model)
  local nodes = m.nodes or {}
  local wide = (#nodes <= 8)
  section(x, y, w, "Steps", (m.count or 0) .. " of " .. (m.total or #nodes) .. " done")
  y = y + 24
  if m.closed then
    text(x + 2, y, YELLOW .. tostring(m.closed) .. "|r", "GameFontHighlight", w - 6)
    y = y + 20
  end
  local limit = FOOT - 10 - 44
  -- a long chain: fold the finished steps at the front into one line, so the step you are on is always in view
  local fold = 0
  for i, nd in ipairs(nodes) do if nd.state == "done" then fold = i else break end end
  if fold < 2 then fold = 0 end
  if fold > 0 then
    K:glyph("check", x + 10, y + 3, 14, SK.c.ready)
    text(x + 32, y + 4, "|cff6fa86fSteps 1 to " .. fold .. " are done|r  " .. FAINT .. "(hover the bar above for each)|r", "GameFontHighlightSmall")
    y = y + 22
  end
  for i, nd in ipairs(nodes) do
    local est = 26
    if nd.state == "now" then est = 76
    elseif nd.state ~= "done" then
      if wide and nd.hint then est = 22 + math.ceil(#nd.hint / 100) * 12 end
      if nd.pieces and #nd.pieces > 0 then est = est + 26 end
    end
    if i > fold and y + est > limit + 22 then
      local left = #nodes - i + 1
      text(x + 54, y + 4, FAINT .. "and " .. left .. " more step" .. (left == 1 and "" or "s") .. " after these (hover the bar above for each)|r", "GameFontHighlightSmall")
      y = y + 20
      break
    end
    local st = nd.state
    local isNow = (st == "now")
    local title = nd.title or nd.label or "?"
    local hint = nd.hint or (nd.cost and (nd.cost .. " Reals at " .. (m.vendor or "the vendor"))) or nil
    local h
    if i <= fold then
      h = -1
    elseif isNow then
      local stateTxt = (m.now and m.now.state) or nil
      local body = hint or (m.now and m.now.hint) or ""
      local nh = m.now and m.now.hint
      if nh and hint and nh ~= hint and not hint:find(nh, 1, true) and not nh:find(hint, 1, true) then body = hint .. "\n" .. nh
      elseif nh and hint and nh:find(hint, 1, true) then body = nh end
      -- the "why" sentence already stands above the steps
      local why = m.why or WHY[m.id]
      if why and why ~= "" then
        local a, b = body:find(why, 1, true)
        if a then body = (body:sub(1, a - 1) .. body:sub(b + 1)):gsub("^%s+", ""):gsub("[%s%.]+$", "") end
      end
      local nowTitle = (m.now and m.now.title) or title
      stepMark(nd, x + 12, y + 7)
      text(x + 34, y + 7, HEAD .. i .. ".|r", "GameFontNormal")
      local tx = x + 56
      if nd.icon then qicon(tx, y + 3, 20, (type(nd.icon) == "number") and nd.icon or nil, (type(nd.icon) == "string") and nd.icon or nil); tx = tx + 26 end
      tx = tx + modeChip(tx, y + 6, nd.mode or m.nowMode) + 6
      line(tx, y + 7, WHITE .. nowTitle .. "|r", "GameFontNormal", w - (tx - x) - 150)
      if stateTxt then
        local st1, sk1 = SK.State(stateTxt)
        if st1 then K:chip(x + w - 8, y + 6, st1, sk1 or "hold", { right = true, h = 15 }) end
      end
      local bh = 0
      if body ~= "" then
        local _, th = text(x + 56, y + 27, HEAD .. "Where and how:|r " .. WHITE .. body .. "|r", "GameFontHighlightSmall", w - 68)
        bh = th + 4
      end
      if m.now and m.now.extra then
        local _, th = text(x + 56, y + 27 + bh, m.now.extra, "GameFontHighlightSmall", w - 68)
        bh = bh + th + 4
      end
      if nd.pieces and #nd.pieces > 0 then
        local py = y + 27 + bh + 2
        text(x + 56, py + 7, HEAD .. "Hand-ins:|r", "GameFontHighlightSmall")
        local px = x + 118
        for _, p in ipairs(nd.pieces) do
          if px > x + w - 120 then break end
          px = px + pieceChip(p, px, py, 24)
        end
        bh = bh + 30
      end
      h = 28 + bh + 4
      K:card(x, y, w, h, "gold")
      hit(x, y, w, h, tidy({ title = title, item = nd.item, lines = { stateTxt, body ~= "" and body or nil, MODE_TIP[nd.mode or m.nowMode or ""] } }))
      h = h + 8
    else
      local col = (st == "done") and "|cff6fa86f" or MUTED
      stepMark(nd, x + 12, y + 3)
      text(x + 34, y + 4, col .. i .. ".|r", "GameFontHighlightSmall")
      local rw = 0
      if st ~= "done" and nd.mode then
        local label = (nd.mode == "g") and "GROUP" or ((nd.mode == "s") and "SOLO" or ((nd.mode == "b") and "SOLO / GROUP" or nil))
        if label then rw = #label * 6 + 14; chip(x + w - 8 - rw, y + 2, label, MODE_C[nd.mode], false) end
      elseif st == "done" then
        text(x + w - 10, y + 4, GREEN .. "done|r", "GameFontHighlightSmall", nil, "TOPRIGHT"); rw = 30
      end
      local ix = x + 56
      if nd.icon then
        qicon(ix, y, 20, (type(nd.icon) == "number") and nd.icon or nil, (type(nd.icon) == "string") and nd.icon or nil, st == "done")
        ix = ix + 26
      end
      if wide then
        line(ix, y + 4, ((st == "done") and col or LATER) .. title .. "|r", "GameFontHighlight", w - (ix - x) - rw - 20)
        h = 21
        if hint and st ~= "done" then
          local _, th = text(x + 56, y + 20, MUTED .. hint .. "|r", "GameFontHighlightSmall", w - 56 - rw - 20)
          h = 20 + th + 5
        end
      else
        line(ix, y + 4, ((st == "done") and col or LATER) .. title .. "|r" .. ((hint and st ~= "done") and ("   " .. MUTED .. hint .. "|r") or ""), "GameFontHighlightSmall", w - (ix - x) - rw - 20)
        h = 21
      end
      -- hand-in pieces of a set stage
      if nd.pieces and #nd.pieces > 0 and st ~= "done" then
        local px = x + 56
        for _, p in ipairs(nd.pieces) do
          if px > x + w - 120 then break end
          px = px + pieceChip(p, px, y + h, 20)
        end
        h = h + 26
      end
      rowHit(x, y - 3, w, h + 2, tidy({ title = title, item = nd.item, lines = { hint, (st == "done") and (GREEN .. "Done|r") or (GREY .. (m.chain and "Later: opens when the step before it is done" or "Still to do") .. "|r"), (st ~= "done") and MODE_TIP[nd.mode or ""] or nil } }))
      rect(x, y + h, w, 1, 1, 0.82, 0, 0.10, "BORDER", 2)
      h = h + 5
    end
    y = y + h + 1
  end
  -- tips from the plan
  if type(m.tips) == "table" then
    for i, tip in ipairs(m.tips) do
      if y > FOOT - 10 - 26 then break end
      if i == 1 then y = y + 8; section(x, y, w, "Good to know"); y = y + 22 end
      local _, th = text(x + 12, y, MUTED .. "- " .. tostring(tip) .. "|r", "GameFontHighlightSmall", w - 24)
      y = y + th + 4
    end
  end
  -- the reward, shown as the item it is
  if m.item and y < FOOT - 10 - 76 then
    y = y + 10
    section(x, y, w, "Reward")
    y = y + 24
    qicon(x + 4, y, 40, m.item)
    local nm = qname(m.item, m.t)
    text(x + 54, y + 2, nm, "GameFontNormal")
    local a, b = itemSub(m.item)
    text(x + 54, y + 18, MUTED .. (a or "") .. ((a and b) and DOT or "") .. MUTED .. (b or "") .. "|r", "GameFontHighlightSmall")
    text(x + w - 8, y + 12, m.done and (GREEN .. "You have it|r") or (MUTED .. "Yours when the last step is done|r"), "GameFontHighlightSmall", nil, "TOPRIGHT")
    rowHit(x, y - 2, w, 44, { item = m.item, title = m.t, lines = {} })
    y = y + 48
  end
  if m.done then
    text(x + 2, y + 6, GREEN .. "Complete. Nothing left to do here.|r", "GameFontHighlight")
    y = y + 24
  elseif m.unread then
    text(x + 2, y + 6, GREY .. "This goal cannot be read right now. The error is in ClaudeCompanionDB.errorLog after the next save.|r", "GameFontHighlight")
    y = y + 24
  end
  -- REACHED: what you have already done across all goals, when there is room under the steps
  if model and not m.item and y < FOOT - 10 - 96 then
    local got = {}
    for _, g in ipairs(model.goals or {}) do
      local ns_ = g.nodes or {}
      for i = #ns_, 1, -1 do
        local nd = ns_[i]
        if nd.state == "done" then got[#got + 1] = { g = g, nd = nd } end
      end
    end
    if #got > 0 then
      local y0 = FOOT - 10 - 92
      section(x, y0, w, "Reached", tostring(#got) .. " steps across your goals")
      local slot = 92
      local n = math.min(#got, math.floor(w / slot))
      for i = 1, n do
        local e = got[i]
        local cx = x + (i - 1) * slot + slot / 2
        local nid = (type(e.nd.icon) == "number") and e.nd.icon or nil
        qicon(cx - 15, y0 + 26, 30, nid or iconId(e.g), (type(e.nd.icon) == "string") and e.nd.icon or ((not nid) and goalIcon(e.g) or nil), false, GRPC[grpOf(e.g)])
        local f = text(cx - slot / 2 + 4, y0 + 61, MUTED .. tostring(e.nd.title or e.nd.label or "?") .. "|r", "GameFontHighlightSmall", slot - 8)
        if f.SetJustifyH then f:SetJustifyH("CENTER") end
        if f.SetMaxLines then pcall(f.SetMaxLines, f, 2) end
        rowHit(cx - slot / 2 + 2, y0 + 22, slot - 4, 62, tidy({ title = tostring(e.nd.title or e.nd.label or "?"), item = e.nd.item, lines = { GREEN .. "Done|r", GREY .. "Part of " .. tostring(e.g.t) .. "|r" } }), function() pick(e.g.id) end)
      end
      y = FOOT - 10
    end
  end
  return y
end

-- gear: every slot as a row
local detailGear
do
local GUIDE = { W = "Wowhead", I = "Icy Veins", M = "Method" }
local RANKC = { BiS = "|cfff2c14e", Great = "|cff66d9ff", Good = "|cffb0e0a0", Option = "|cffb0b0b0" }
-- "BiS 3/3": the Wowhead rank and how many of the three guides pick the item as their best
local function guideTag(rank, picks)
  if type(rank) ~= "string" or rank == "" then return "" end
  local n = (type(picks) == "string") and #picks or 0
  return (RANKC[rank] or WHITE) .. rank .. "|r" .. ((n > 0) and (FAINT .. " " .. n .. "/3|r") or "") .. "  "
end
local function pickNames(picks)
  if type(picks) ~= "string" or picks == "" then return nil end
  local out = {}
  for ch in picks:gmatch(".") do out[#out + 1] = GUIDE[ch] or ch end
  return table.concat(out, ", ")
end
local PCELL = { best = { 0.44, 0.83, 0.42 }, alt = { 0.95, 0.76, 0.31 }, open = { 1, 0.60, 0.24 } }
function detailGear(m, x, y, w)
  local filter = getMode()
  local tg = m.targets or {}
  if #tg > 0 then
    section(x, y, w, "Get next", ((filter == "s" and "alone, ") or (filter == "g" and "in a group, ") or "") .. "in the guides' slot order")
    y = y + 24
    local n = math.min(3, #tg)
    local cw = math.floor(w / 3)
    for i = 1, n do
      local wn = tg[i]
      local ex = x + (i - 1) * cw
      K:card(ex, y - 4, cw - 6, 42, i == 1 and "gold" or nil)
      qicon(ex + 9, y + 1, 32, wn.up.id)
      line(ex + 50, y + 1, qname(wn.up.id, wn.up.name), "GameFontHighlight", cw - 64)
      line(ex + 50, y + 18, guideTag(wn.up.rank, wn.up.picks) .. (wn.up.inBags and (GREEN .. "in your bags, put it on|r") or (MUTED .. tostring(wn.cell.label or "") .. ", " .. source(wn.up.src) .. "|r")) ..
        ((wn.up.gain and wn.up.gain > 0) and (GREEN .. "  +" .. wn.up.gain .. " est.|r") or ""), "GameFontHighlightSmall", cw - 64)
      rowHit(ex + 1, y - 3, cw - 8, 40, tidy({ item = wn.up.id, title = wn.up.name, lines = { (wn.up.src and wn.up.src ~= "") and ("From: " .. source(wn.up.src)) or nil, wn.up.inBags and (GREEN .. "In your bags|r") or nil } }))
    end
    y = y + 46
  end
  section(x, y, w - 330, "Slots", (m.count or 0) .. " of " .. (m.total or 0) .. ((ns.Kit and ns.Kit.Tier() == "budget") and " best without a raid" or " best in slot") .. (ns.Kit and (", " .. ns.Kit.SPEC_NAME[ns.Kit.Spec()] .. " set") or ""))
  -- legend
  local lx = x + w - 316
  for _, l in ipairs({ { "best", "best in slot" }, { "alt", "on the guide's list" }, { "open", "upgrade open" } }) do
    local c = PCELL[l[1]]
    rfill(lx, y + 5, 8, c[1], c[2], c[3], 1, "BORDER", 7)
    lx = lx + 12 + SK.Width(K:t(lx + 12, y + 9, l[2], "foot")) + 14
  end
  y = y + 22
  local cells = m.cells or {}
  local colw = (w - 10) / 2
  local half = math.max(1, math.ceil(#cells / 2))
  -- rows share the room that is left, so the grid never runs into the footer
  local pitch = math.max(30, math.min(44, math.floor((FOOT - 10 - 4 - y) / half)))
  local rh = pitch - 3
  local isz = math.min(34, rh - 4)
  local bottom = y
  for i, c in ipairs(cells) do
    local cx = x + ((i > half) and (colw + 10) or 0)
    local cy = y + ((i - 1) % half) * pitch
    local cc = PCELL[c.state] or PCELL.open
    K:rect(cx, cy, colw, rh, SK.c.black, "BORDER", 0, 0.34)
    K:rect(cx, cy + rh, colw, 1, SK.c.hair, "BORDER", 1, 0.45)
    K:rect(cx, cy, 3, rh, cc, "ARTWORK", 1)
    qicon(cx + 8, cy + math.floor((rh - isz) / 2), isz, c.worn, (not c.worn) and QMARK or nil, not c.worn)
    if c.state == "best" then K:badge(cx + 8 + isz - 11, cy + math.floor((rh - isz) / 2) + isz - 11, "check", false, 13) end
    local up
    if c.state ~= "best" and not c.unread then
      if filter == "all" then up = c.best or c.next      -- the guide's best item for the slot is the target
      else
        for _, cand in ipairs({ c.best or false, c.next or false, c.solo or false }) do
          if cand and cand.mode == filter and not up then up = cand end
        end
      end
      for _, cand in ipairs({ c.best or false, c.next or false, c.solo or false }) do
        if cand and cand.inBags then up = cand; break end
      end
    end
    local tw = colw - (isz + 18) - (up and 38 or 8)
    local tx = cx + isz + 16
    local l1 = (rh - 28) / 2
    line(tx, cy + l1, (c.worn and qname(c.worn, c.wornName or ("item " .. c.worn)) or (FAINT .. "Empty|r")) ..
      ((c.wornRank and c.state ~= "best") and ("  " .. FAINT .. "(guide: " .. c.wornRank .. ")|r") or ""), "GameFontHighlight", tw)
    local l2 = cy + l1 + 15
    local lab = SOFTGOLD .. (c.label or "") .. "|r  "
    if c.state == "best" then
      local np = (type(c.wornPicks) == "string") and #c.wornPicks or 0
      line(tx, l2, lab .. GREEN .. ((ns.Kit and ns.Kit.Tier() == "budget") and "Best without a raid, or better|r" or "Best in slot") .. ((np > 0 and not (ns.Kit and ns.Kit.Tier() == "budget")) and (" in " .. np .. " of 3 guides") or "") .. "|r", "GameFontHighlightSmall", tw)
    elseif c.unread then
      line(tx, l2, lab .. GREY .. "cannot be read right now|r", "GameFontHighlightSmall", tw)
    elseif up and up.inBags then
      line(tx, l2, lab .. GREEN .. "In your bags, put on:|r " .. qname(up.id, up.name), "GameFontHighlightSmall", tw)
    elseif up then
      line(tx, l2, lab .. guideTag(up.rank, up.picks) .. ((up.gain and up.gain > 0) and (GREEN .. "+" .. up.gain .. " est.|r ") or "") .. qname(up.id, up.name) .. "  " .. MUTED .. source(up.src) .. "|r",
        "GameFontHighlightSmall", tw)
    else
      line(tx, l2, lab .. FAINT .. ((filter == "all") and "no listed upgrade" or ("no " .. (filter == "s" and "solo" or "group") .. " upgrade listed")) .. "|r", "GameFontHighlightSmall", tw)
    end
    local lines = { c.worn and ("Wearing: " .. plainName(c.worn, c.wornName or ("item " .. c.worn))) or "Nothing in this slot" }
    if c.next then lines[#lines + 1] = GOLD .. "Next step up:|r " .. plainName(c.next.id, c.next.name) .. " (" .. source(c.next.src) .. ")" .. (c.next.gain and (", +" .. c.next.gain) or "") end
    if c.solo and c.solo ~= c.next then lines[#lines + 1] = GREEN .. "Solo option:|r " .. plainName(c.solo.id, c.solo.name) .. " (" .. source(c.solo.src) .. ")" end
    if c.best then lines[#lines + 1] = GOLD .. "Best in slot:|r " .. plainName(c.best.id, c.best.name) .. " (" .. source(c.best.src) .. ")" end
    if c.note then lines[#lines + 1] = GOLD .. "The guides:|r " .. c.note end
    if c.prio then lines[#lines + 1] = GREY .. "Slot priority " .. c.prio .. " of 14 (from the guides' remarks)|r" end
    for _, o in ipairs(c.options or {}) do
      local pn = pickNames(o[6])
      lines[#lines + 1] = (RANKC[o[5] or ""] or GREY) .. tostring(o[5] or "listed") .. "|r " .. WHITE .. plainName(o[1], o[2]) .. "|r" .. GREY .. ", " .. source(o[3]) .. (pn and ("  [best in: " .. pn .. "]") or "") .. "|r"
    end
    rowHit(cx, cy, colw, rh, tidy({ title = c.label, item = c.worn, lines = lines }))
    -- the target item itself, at the right end of the row, with its own tooltip
    if up then
      local ts = math.min(28, rh - 8)
      qicon(cx + colw - ts - 6, cy + math.floor((rh - ts) / 2), ts, up.id)
      hit(cx + colw - ts - 6, cy + math.floor((rh - ts) / 2), ts, ts, tidy({ item = up.id, title = up.name, lines = { GOLD .. "The upgrade for this slot|r", (up.src and up.src ~= "") and ("From: " .. source(up.src)) or nil } }), nil, 2)
    end
    if cy + pitch > bottom then bottom = cy + pitch end
  end
  y = bottom + 4
  return y
end
end

-- the shopping list: one column while it fits, two when it does not, so every row can be seen
local function detailMats(m, x, y, w)
  section(x, y, ((m.gold or 0) > 0) and (w - 330) or w, "To gather or buy", (m.count or 0) .. " of " .. (m.total or 0) .. " ready")
  if (m.gold or 0) > 0 then
    local f = K:t(x + w - 2, y + 9, m.money and ("you have " .. goldText(m.money)) or "", "num", { align = "RIGHT", c = (m.money and m.money >= m.gold * 10000) and SK.c.ready or SK.c.urgent })
    local f2 = K:t(x + w - 12 - SK.Width(f), y + 9, m.gold .. "g", "bigS", { align = "RIGHT" })
    K:t(x + w - 20 - SK.Width(f) - SK.Width(f2), y + 9, "Gold these steps ask for", "body", { align = "RIGHT" })
  end
  y = y + 24
  local ok, k = pcall(function() return ns.Kit.Ready() end)
  if ok and k and k.total > 0 then
    K:card(x, y, w, 30, k.ready >= k.total and "ready" or nil)
    K:t(x + 14, y + 15, "Raid consumables: " .. k.ready .. " of " .. k.total .. " in bags" .. (k.buy > 0 and (", " .. GO._RD.coins(k.buy) .. " to buy now") or ""), "name")
    K:button(x + w - 158, y + 4, 150, 22, "Open Raid night", function() if ns.Ledger then ns.Ledger.OpenPage("raid") end end)
    y = y + 36
  end
  if #(m.secs or {}) == 0 then
    text(x + 2, y + 6, GREEN .. "Nothing to gather for the goals that are switched on.|r", "GameFontHighlight")
    return y + 30
  end
  local flat = {}
  for _, s in ipairs(m.secs) do
    flat[#flat + 1] = { sec = s }
    for _, r in ipairs(s.rows) do flat[#flat + 1] = { row = r, sec = s } end
  end
  local room = FOOT - 10 - 8 - y
  local cols = (#flat * 22 > room) and 2 or 1
  local per = math.ceil(#flat / cols)
  -- never leave a goal's header alone at the foot of the first column
  if cols == 2 and per > 1 and flat[per] and not flat[per].row then per = per - 1 end
  local tall = math.max(per, #flat - per * (cols - 1))
  local pitch = math.max(13, math.min(26, math.floor(room / tall)))
  local fit = math.max(1, math.floor(room / pitch))
  local cw = (w - (cols - 1) * 24) / cols
  local shown = 0
  for i, e in ipairs(flat) do
    local col = (cols == 2 and i > per) and 1 or 0
    local k = (col == 1) and (i - per - 1) or (i - 1)
    if k < fit then
      shown = shown + 1
      local cx, cy = x + col * (cw + 24), y + k * pitch
      local g = e.sec.goal
      local c = g.color or { 1, 1, 1 }
      if not e.row then
        K:card(cx, cy, cw, pitch - 1)
        K:rect(cx + 2, cy + 3, 3, pitch - 7, c, "ARTWORK", 1)
        K:t(cx + 14, cy + pitch / 2 - 0.5, g.t or "", "barS")
        if e.sec.gold then K:t(cx + cw - 8, cy + pitch / 2 - 0.5, "plus " .. e.sec.gold .. "g", "num", { align = "RIGHT", c = SK.c.gold }) end
        local gid = g.id
        rowHit(cx, cy, cw, pitch, { title = g.t, lines = { GREY .. "Click to open this goal|r" } }, function() pick(gid) end)
      else
        local r = e.row
        local ok = r.have >= r.need
        local isz = math.min(22, pitch - 2)
        local barw = (cols == 1) and 110 or 60
        qicon(cx + 14, cy + math.floor((pitch - isz) / 2), isz, r.id, (not r.id) and QMARK or nil)
        line(cx + 14 + isz + 8, cy + (pitch - 12) / 2, (r.id and qname(r.id, r.name) or (WHITE .. tostring(r.name) .. "|r")) .. ((r.forStep and cols == 1) and (MUTED .. "   " .. tostring(r.forStep) .. "|r") or ""), "GameFontHighlightSmall", cw - (isz + 22) - barw - 80)
        goldBar(cx + cw - barw - 70, cy + math.floor((pitch - 6) / 2), barw, 6, math.min(1, r.have / math.max(1, r.need)), nil, ok)
        text(cx + cw - 4, cy + (pitch - 12) / 2, "", "GameFontHighlightSmall")
        K:t(cx + cw - 8, cy + pitch / 2, comma(r.have) .. " / " .. comma(r.need), "num", { align = "RIGHT", c = ok and SK.c.ready or SK.c.cream })
        rowHit(cx + 8, cy, cw - 8, pitch, tidy({ title = r.name, item = r.id, lines = { "For: " .. tostring(g.t) .. (r.forStep and (", " .. tostring(r.forStep)) or ""),
          ok and (GREEN .. "You have enough|r") or (YELLOW .. (r.need - r.have) .. " more to get|r"), GREY .. "Counts bags and bank.|r" } }), nil, 2)
      end
    end
  end
  local bottom = y + math.min(tall, fit) * pitch
  if shown < #flat then
    text(x + w - 8, FOOT - 10 - 16, GREY .. (#flat - shown) .. ((#flat - shown == 1) and " more line does not fit." or " more lines do not fit.") .. " Switch a goal off in the library to see the rest.|r", "GameFontHighlightSmall", nil, "TOPRIGHT")
  end
  return bottom
end

-- the goal library: every goal the plan knows, with the game's own check box
local detailLibrary
do
function detailLibrary(m, model, x, y, w)
  local all = model.all or {}
  section(x, y, w, "All goals", "click a row to switch it on or off")
  y = y + 24
  local n = #all + 1
  local per = n > 16 and math.ceil(n / 2) or n
  local x0, y0, at = x, y, 0
  if per < n then w = (w - 24) / 2 end
  local pitch = math.max(12, math.min(36, math.floor((FOOT - 12 - y) / math.max(1, per))))
  local two = pitch >= 30
  local function row(g, fixed)
    if at == per then x, y = x0 + w + 24, y0 end
    at = at + 1
    local on = fixed or g.on
    local gc = GRPC[grpOf(g)] or GRPC.OTHER
    local ph = pitch - 2
    local cb = math.max(10, math.min(24, ph - 4))
    cb = math.min(16, cb)
    K:rect(x + 6, y + (ph - cb) / 2, cb, cb, on and SK.c.bronze or SK.c.hair, "ARTWORK", 1)
    K:rect(x + 7, y + (ph - cb) / 2 + 1, cb - 2, cb - 2, SK.c.trough, "ARTWORK", 2)
    if on then K:glyph("check", x + 7, y + (ph - cb) / 2 + 1, cb - 2, fixed and SK.c.ash or SK.c.ready) end
    local isz = math.max(6, math.min(26, ph - 6))
    local ix = x + 6 + cb + 8
    qicon(ix, y + math.floor((ph - isz) / 2), isz, iconId(g), goalIcon(g), not on, gc)
    local nx = ix + isz + 10
    local why = firstClause(g.why or WHY[g.id] or "")
    if not on and g.gates then why = RED .. "Off, but " .. tostring(g.gates) .. " needs it.|r " .. MUTED .. (why or "") end
    if two then
      line(nx, y + 3, (on and WHITE or FAINT) .. (g.t or "?") .. "|r  " .. MUTED .. (g.cat or CAT[g.id] or "") .. (g.value and ("   value rank " .. g.value) or "") .. (g.noOverall and "   side goal" or "") .. "|r", "GameFontHighlight", w - (nx - x) - 150)
      line(nx, y + 18, MUTED .. (why or "") .. "|r", "GameFontHighlightSmall", w - (nx - x) - 150)
    else
      line(nx, y + (pitch - 15) / 2, (on and WHITE or FAINT) .. (g.t or "?") .. "|r  " .. (g.noOverall and "|cff8fb0d0side|r  " or (g.id ~= "GEAR" and (GOLD .. "main|r  ") or "")) .. MUTED .. (why or "") .. "|r", "GameFontHighlightSmall", w - (nx - x) - 150)
    end
    text(x + w - 78, y + (pitch - 15) / 2, (g.done and GREEN or MUTED) .. math.floor((g.frac or 0) * 100 + 0.5) .. "%|r", "GameFontHighlightSmall", nil, "TOPRIGHT")
    text(x + w - 10, y + (pitch - 15) / 2, fixed and (FAINT .. "always on|r") or (on and (GREEN .. "ON|r") or (FAINT .. "OFF|r")), "GameFontHighlightSmall", nil, "TOPRIGHT")
    K:rect(x, y + ph, w, 1, SK.c.hair, "BORDER", 1, 0.45)
    if not fixed then
      local id, now = g.id, on
      rowHit(x, y, w, pitch - 3, tidy({ title = g.t, lines = { g.why or WHY[g.id], g.right, g.gates and (YELLOW .. "Needed by: " .. tostring(g.gates) .. "|r") or nil, on and (GREY .. "Click to switch it off|r") or (GREEN .. "Click to switch it on|r") } }), function()
        local u = pui()
        if type(u.goalsOn) ~= "table" then u.goalsOn = {} end
        u.goalsOn[id] = not now
        if GO._keepReset then GO._keepReset() end
        if PlaySound and SOUNDKIT then pcall(PlaySound, now and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
        if redrawPage then redrawPage() end
      end)
    end
    y = y + pitch
  end
  for _, g in ipairs(all) do row(g, false) end
  if model.gear then row(model.gear, true) end
  return y
end
end

-- the hint bar along the bottom (NeedRoll's footer)
local function hintBar(nGoals)
  K:rect(GX, FOOT + 1, PW - 2 * GX, 20, SK.c.black, "BORDER", 0, 0.35)
  K:rect(GX, FOOT + 1, PW - 2 * GX, 1, SK.c.hair, "BORDER", 1, 0.8)
  text(GX + 6, FOOT + 5, MUTED .. "Shift-click an item to link it|r" .. DOT .. MUTED .. "Ctrl-click to try it on|r" .. DOT .. MUTED .. "Hold Shift to compare|r" .. DOT ..
    GREEN .. "solo|r " .. MUTED .. "alone|r   " .. BLUE .. "group|r " .. MUTED .. "needs a party|r", "GameFontHighlightSmall")
  local n = ns.notes and ns.notes()
  local built = n and n.endgame and n.endgame.built
  local when = (type(built) == "number" and built > 0 and date) and try(date, "%d %b %H:%M", built) or nil
  text(PW - GX - 6, FOOT + 5, FAINT .. nGoals .. " goals" .. DOT .. FAINT .. "Claude Companion " .. tostring(ns.VERSION or "") .. (when and (DOT .. FAINT .. "list built " .. when) or "") .. "|r", "GameFontHighlightSmall", nil, "TOPRIGHT")
end

-- the Runs tab. Pick a dungeon or raid: the goals it moves forward, the quests to hold and loot, the drops that
-- beat your piece in either set, what to bring. Data: Notes `runs` (format in AGENTS.md). Lives in GO fields: the main chunk is at Lua's 200 local limit.
do
local BRING = {
  UBRS = { { 12344, "Seal of Ascension", "opens the Upper Spire door; one in the group is enough" } },
  SCHOLOMANCE = { { 13704, "Skeleton Key", "opens Scholomance; one in the group is enough" } },
  BRD = { { 11000, "Shadowforge Key", "opens the Shadowforge gate" } },
  DM_NORTH = { { 18249, "Crescent Key", "opens the North and West wings" } },
  DM_WEST = { { 18249, "Crescent Key", "opens the North and West wings" } },
  STRAT_UNDEAD = { { 12382, "Key to the City", "service entrance, optional" } },
  ONYXIA = { { 16309, "Drakefire Amulet", "Onyxia attunement: every player needs their own", true } },
}
local function wowhead(kind, id)
  local url = "https://www.wowhead.com/forever/" .. kind .. "=" .. tostring(id)
  if not (StaticPopupDialogs and StaticPopup_Show) then print("|cffd97757Claude Companion|r: " .. url) return end
  StaticPopupDialogs["CLAUDECOMPANION_URL"] = StaticPopupDialogs["CLAUDECOMPANION_URL"] or {
    text = "Wowhead link: press Ctrl+C to copy, then paste it in your browser.", button1 = OKAY or "OK",
    hasEditBox = true, editBoxWidth = 320, timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    OnShow = function(self, data)
      local eb = self.editBox or self.EditBox
      if eb then eb:SetText(data or ""); eb:HighlightText(); eb:SetFocus() end
    end,
    EditBoxOnEnterPressed = function(self) self:GetParent():Hide() end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
  }
  StaticPopup_Show("CLAUDECOMPANION_URL", nil, nil, url)
end
GO._wowhead = wowhead
-- the worn and remembered pieces are read once per frame, not once per item (1,500 drops x 57 lookups froze the game)
GO._wornSet = function()
  local now = try(GetTime)
  if GO._wornIds and type(now) == "number" and GO._wornAt == now then return GO._wornIds end
  local set = {}
  for inv = 1, 19 do
    local w = try(GetInventoryItemID, "player", inv)
    if type(w) == "number" then pcall(function() set[w] = true end) end
    for _, spec in ipairs(ns.P.Keys()) do
      local l = ns.SpecLink and try(ns.SpecLink, spec, inv)
      if type(l) == "string" then pcall(function() local v = tonumber(l:match("item:(%d+)")); if v then set[v] = true end end) end
    end
  end
  GO._wornIds, GO._wornAt = set, now
  return set
end
local function owned(id) return has(id) or GO._wornSet()[id] == true end
-- run history. Dungeon Journal (ForeverDungeonJournal) logs every run you do; we keep our own copy of it in
-- ns.char.runArchive (it keeps only its last 150) and show it on the Runs tab.
do
local H = {}
function H.norm(s) return (tostring(s or ""):lower():gsub("^the ", ""):gsub("[^%w]", "")) end
-- copy new or changed runs from Dungeon Journal into our archive (cheap: once per call, compact rows)
function H.sync()
  local c = ns.char
  if type(c) ~= "table" then return end
  c.runArchive = c.runArchive or {}
  local arc = c.runArchive
  local src = rawget(_G, "ForeverDungeonJournalCharacterDB")
  local log = type(src) == "table" and type(src.runLog) == "table" and src.runLog.runs
  if type(log) ~= "table" then return end
  for _, r in pairs(log) do
    if type(r) == "table" and type(r.created) == "number" then
      local key = tostring(r.created)
      local old = arc[key]
      -- a run counts as finished when its last boss died (Dungeon Journal's lastBoss), as LBRS and UBRS share one instance
      local FINAL = { ["Lower Blackrock Spire"] = "Overlord Wyrmthalak", ["Upper Blackrock Spire"] = "General Drakkisath", ["Blackrock Depths"] = "Emperor Dagran Thaurissan" }
      local fin = r.completed and true or false
      local want = FINAL[tostring(r.dungeon)]
      if want then
        fin = false
        for _, k in ipairs(type(r.kills) == "table" and r.kills or {}) do if type(k) == "table" and k.b == want then fin = true end end
      end
      if not old or old.last ~= r.lastSeen or old.done ~= fin then
        local row = { inst = r.instanceName, d = r.dungeon or r.instanceName, t0 = r.firstTrash or r.created, t1 = r.endedAt or r.lastSeen, last = r.lastSeen,
          done = fin, money = tonumber(r.money) or 0, value = tonumber(r.itemValue) or 0, deaths = tonumber(r.deaths) or 0, bosses = {}, lost = {}, won = {} }
        local n = 0
        for _ in pairs(type(r.party) == "table" and r.party or {}) do n = n + 1 end
        row.party = n
        for _, k in ipairs(type(r.kills) == "table" and r.kills or {}) do
          if type(k) == "table" and k.b then row.bosses[#row.bosses + 1] = { b = k.b, t = k.t } end
        end
        for _, x in ipairs(type(r.needs) == "table" and r.needs or {}) do
          if type(x) == "table" and type(x.id) == "number" then
            local t = (x.res == "lost") and row.lost or ((x.res == "won") and row.won or nil)
            if t then t[#t + 1] = x.id end
          end
        end
        arc[key] = row
      end
    end
  end
end
-- your past runs of one dungeon, newest first
function H.forRun(a)
  local now = try(GetTime) or 0
  if type(now) ~= "number" or not H.at or now - H.at > 30 then H.at = (type(now) == "number") and now or 0; pcall(H.sync) end
  local arc = ns.char and ns.char.runArchive
  if type(arc) ~= "table" then return nil end
  local want = H.norm(a.n)
  local out = {}
  for _, row in pairs(arc) do
    if H.norm(row.d) == want or H.norm(row.inst) == want then out[#out + 1] = row end
  end
  if #out == 0 then return nil end
  table.sort(out, function(x, y) return (x.t0 or 0) > (y.t0 or 0) end)
  local s = { runs = out, n = #out, mins = 0, full = 0, gold = 0, hours = 0, lost = {}, seenLost = {} }
  for _, row in ipairs(out) do
    local m = ((row.t1 or row.t0) - row.t0) / 60
    if row.done and m > 5 then s.mins, s.full = s.mins + m, s.full + 1 end
    if m > 5 then s.gold, s.hours = s.gold + row.money + row.value, s.hours + m / 60 end
    for _, id in ipairs(row.lost or {}) do
      -- only gear you could wear (a lost Blacksmithing plan is not worth chasing)
      local _, _, _, loc = try(C_Item and C_Item.GetItemInfoInstant, id)
      local gear = (loc == nil) or (type(loc) == "string" and loc ~= "")
      if gear and not s.seenLost[id] and not has(id) then s.seenLost[id] = true; s.lost[#s.lost + 1] = { id = id, t = row.t0 } end
    end
  end
  s.avg = s.full > 0 and math.floor(s.mins / s.full + 0.5) or nil
  s.perHour = s.hours > 0 and math.floor(s.gold / s.hours / 10000 + 0.5) or nil
  -- bosses killed in your best run but not the last one
  local last = out[1]
  if not last.done then
    local seen, best = {}, nil
    for _, b in ipairs(last.bosses) do seen[b.b] = true end
    for _, row in ipairs(out) do if row.done and (not best or #row.bosses > #best.bosses) then best = row end end
    if best then
      s.missed = {}
      for _, b in ipairs(best.bosses) do if not seen[b.b] then seen[b.b] = true; s.missed[#s.missed + 1] = b.b end end
    end
  end
  return s
end
GO._hist = H
end
-- your reputation with a faction as the game counts it (Neutral = 0), or nil when unknown
do
local BASE = { Hated = -42000, Hostile = -6000, Unfriendly = -3000, Neutral = 0, Friendly = 3000, Honored = 9000, Revered = 21000, Exalted = 42000 }
GO._repAt = function(fid)
  for _, f in pairs(ns.char and ns.char.reputation or {}) do
    if f.id == fid and BASE[f.standing] and type(f.value) == "number" then return BASE[f.standing] + f.value end
  end
  return nil
end
end
-- one run: everything it holds for you right now
local function runModel(key, a, hooksQ, hooksI)
  local r = { key = key, a = a, goals = {}, held = {}, pick = {}, drops = {}, bring = {}, score = 0 }
  local seen = {}
  local function addGoal(m, nd)
    local k = tostring(m.id) .. ":" .. tostring(nd.title)
    if seen[k] then return end
    seen[k] = true
    r.goals[#r.goals + 1] = { m = m, nd = nd }
  end
  for _, q in ipairs(a.q or {}) do
    for _, h in ipairs(hooksQ[q.q] or {}) do addGoal(h[1], h[2]) end
    for _, li in ipairs(q.loot or {}) do for _, h in ipairs(hooksI[li[1]] or {}) do addGoal(h[1], h[2]) end end
    if not done(q.q) then
      if inLog(q.q) then r.held[#r.held + 1] = q
      elseif q.why then
        local ok = true
        for _, p in ipairs(q.pre or {}) do if not done(p) then ok = false end end
        for _, x in ipairs(q.ex or {}) do if done(x) or inLog(x) then ok = false end end
        if ok and q.rep then
          local have = GO._repAt and GO._repAt(q.rep[1])
          if have and have < q.rep[2] then ok = false; q.gate = "needs more reputation first" end
        end
        local lvl = try(UnitLevel, "player") or 60
        if ok and (q.lvl or 0) <= lvl then r.pick[#r.pick + 1] = q end
      end
    end
  end
  local G = ns.Gear
  for _, b in ipairs(a.b or {}) do
    for _, it in ipairs(b.i or {}) do
      local id = it[1]
      for _, h in ipairs(hooksI[id] or {}) do addGoal(h[1], h[2]) end
      if not owned(id) then
        local up = G and G.Upgrade and try(G.Upgrade, id)
        local e, s = up and up.main, up and up.off
        local MIN = (G and G.MIN_UP) or 5
        local better = (e and e.d and not e.pair and e.d >= MIN) or (s and s.d and not s.pair and s.d >= MIN)
        if (it[3] or better) and r.seenDrop and r.seenDrop[id] then
          local o = r.seenDrop[id]
          if (it[2] or 0) > (o.rate or 0) then o.rate, o.boss = it[2], b.n end
        elseif it[3] or better then
          r.seenDrop = r.seenDrop or {}
          r.drops[#r.drops + 1] = { id = id, rate = it[2], why = it[3], boss = b.n, up = up,
            v = (it[3] and (it[3]:find("best in slot", 1, true) and 2000 or (it[3]:find("Tier 0.5", 1, true) or it[3]:find("Seal", 1, true)) and 1500 or 1000) or 0)
              + math.max(e and e.d or 0, (s and s.d or 0) / 2) + (it[2] or 0) * 10 }
          r.seenDrop[id] = r.drops[#r.drops]
        end
      end
    end
  end
  table.sort(r.drops, function(x, y) return x.v > y.v end)
  for _, br in ipairs(BRING[key] or {}) do
    r.bring[#r.bring + 1] = { id = br[1], n = br[2], why = br[3], have = has(br[1]) }
    if br[4] and not has(br[1]) then r.locked = br[2] end
  end
  -- held quests count only when they lead somewhere (XP is not a goal)
  local heldV = 0
  for _, q in ipairs(r.held) do if q.why then heldV = heldV + 1 end end
  r.score = #r.goals * 3 + heldV * 2 + #r.pick + math.min(#r.drops, 6) + ((a.reals and a.reals > 0) and 1 or 0)
  if r.locked then r.score = 0 end
  if GO._hist then local ok, h = pcall(GO._hist.forRun, a); if ok then r.hist = h end end
  return r
end
-- in three parts (hooks, one run, ranking), so the background rebuild can do one run per frame
GO._runsPrep = function(model)
  local n = ns.notes and ns.notes()
  local data = n and ns.P.Runs(n.runs)
  if type(data) ~= "table" or type(data.order) ~= "table" then return nil end
  local hooksQ, hooksI, hooksR = {}, {}, {}
  local function hook(t, k, m, nd) if k then t[k] = t[k] or {}; t[k][#t[k] + 1] = { m, nd } end end
  for _, m in ipairs(allGoals(model)) do
    for _, nd in ipairs(m.nodes or {}) do
      if nd.state ~= "done" and not nd.done then
        hook(hooksQ, nd.q, m, nd); hook(hooksI, nd.item, m, nd); hook(hooksR, nd.run, m, nd)
        for _, p in ipairs(nd.pieces or {}) do if not p.own then hook(hooksI, p.id, m, { title = p.name, mode = "g" }) end end
      end
    end
    for _, c in ipairs(m.cells or {}) do
      for _, u in ipairs({ c.next, c.best }) do
        if type(u) == "table" and u.id then hook(hooksI, u.id, m, { title = (c.label or "Gear") .. ": " .. tostring(u.name or "upgrade"), item = u.id }) end
      end
    end
  end
  return { data = data, Q = hooksQ, I = hooksI, R = hooksR, list = {} }
end
GO._runsStep = function(cx, key)
  local data, hooksQ, hooksI, hooksR, list = cx.data, cx.Q, cx.I, cx.R, cx.list
  do
    local a = data[key]
    -- endgame only (nothing below Maraudon, whose range tops out at 55)
    local top = type(a) == "table" and tonumber(tostring(a.lvl or ""):match("(%d+)%s*$"))
    if type(a) == "table" and (a.cat == "RAID" or not top or top >= 55) then
      local ok, r = pcall(runModel, key, a, hooksQ, hooksI)
      if ok and r then
        -- weekly quest items dropped by this run's bosses
        for _, h in ipairs(hooksR[key] or {}) do
          r.goals[#r.goals + 1] = { m = h[1], nd = h[2] }
          if not r.locked then r.score = r.score + 3 end
        end
        list[#list + 1] = r
      else report("runs " .. tostring(key), r) end
    end
  end
end
GO._runsRank = function(list)
  local ranked = {}
  for i, r in ipairs(list) do r.k = i; ranked[i] = r end
  table.sort(ranked, function(x, y) if x.score ~= y.score then return x.score > y.score end return x.k < y.k end)
  return { list = list, ranked = ranked }
end
GO._runsModel = function(model)
  local cx = GO._runsPrep(model)
  if not cx then return nil end
  for _, key in ipairs(cx.data.order) do GO._runsStep(cx, key) end
  return GO._runsRank(cx.list)
end

-- the list on the left: recommended runs first, then the rest in the plan's order
GO._runsList = function(rm, sel, x, y, w, h)
  pane(x, y, w, h)
  local cy = strip(x, y, w, "Runs", nil) + 6
  if GO._viewSwitch then GO._viewSwitch(x, y, w) end
  local rowH = 42
  local bottom = y + h - 8
  -- only runs worth doing show; the rest fold into one line (click to open)
  local showAll = pui().runsAll
  local worth, rest = {}, {}
  for _, r in ipairs(rm.ranked) do
    if (r.score > 0 and not r.locked) or r.key == sel then worth[#worth + 1] = r else rest[#rest + 1] = r end
  end
  local function row(r, i)
    local a = r.a
    local top = i and i <= 3 and r.score > 0 and not r.locked
    if i == 1 and top then K:hero(x + 8, cy, w - 16, rowH - 4, { gold = true }) else K:card(x + 8, cy, w - 16, rowH - 4, r.key == sel and "gold" or nil) end
    if r.key == sel then K:cell("row_sel", x + 10, cy + 2, w - 20, rowH - 8, SK.c.white, "BORDER", 5, 0.55) end
    local lx = x + 18
    if top then K:badge(lx - 2, cy + 9, i, false, 20); lx = lx + 26 end
    if i == 1 and top then K:t(x + w - 18, cy + 12, "BEST RUN", "cap", { align = "RIGHT", c = SK.c.gold }) end
    line(lx, cy + 4, tostring(a.n), "GameFontHighlight", w - (lx - x) - 20 - (i == 1 and 84 or 0))
    local bits = {}
    if #r.goals > 0 then bits[#bits + 1] = GREEN .. #r.goals .. " goal step" .. (#r.goals == 1 and "" or "s") .. "|r" end
    if #r.drops > 0 then bits[#bits + 1] = GOLD .. #r.drops .. " for you|r" end
    if r.hist and r.hist.avg then bits[#bits + 1] = MUTED .. "~" .. r.hist.avg .. " min|r" end
    if r.locked then bits = { RED .. "needs your own " .. r.locked .. "|r" } end
    line(lx, cy + 20, (#bits > 0 and table.concat(bits, MUTED .. "  ·  |r") or (FAINT .. "nothing for you now|r")), "GameFontHighlightSmall", w - (lx - x) - 20)
    local key = r.key
    local tl = { a.zone and ("Zone: " .. a.zone) or nil, a.lvl and ("Level " .. a.lvl) or nil, a.reals and (a.reals .. " Reals a clear") or nil,
      (#r.held > 0) and (#r.held .. " of your quests are here") or nil }
    rowHit(x + 9, cy + 1, w - 18, rowH - 6, { title = a.n, lines = tl }, function() pui().runSel = key; pick("RUNS") end)
    cy = cy + rowH
  end
  for i, r in ipairs(worth) do
    if cy + rowH > bottom - 24 then break end
    row(r, i)
  end
  if #rest > 0 and cy < bottom - 20 then
    cy = cy + 4
    local label = (showAll and "Hide" or "Show") .. " " .. #rest .. " run" .. (#rest == 1 and "" or "s") .. " with nothing for you now"
    line(x + 16, cy + 6, FAINT .. label .. "|r", "GameFontHighlightSmall", w - 30)
    rowHit(x + 4, cy + 2, w - 8, 20, { title = label, lines = { "Locked runs, and runs with no goal step, quest or upgrade for you right now." } }, function() local u = pui(); u.runsAll = not u.runsAll; if redrawPage then redrawPage() end end)
    cy = cy + 26
    if showAll then
      for _, r in ipairs(rest) do
        if cy + rowH > bottom then break end
        row(r, nil)
      end
    end
  end
end

-- drops look like NeedRoll's loot grid (big quality icon, name, type and slot, chance) and a preview
-- pane shows your own character wearing the drop (the game's dressing-room model) with your pieces beside it
local DR = {}
function DR.link(id)
  local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local ok, _, link = pcall(fn, id)
  if ok and type(link) == "string" then return link end
  return "item:" .. tostring(id)
end
function DR.model()
  -- the 3D model is gone (it made the game hitch). Kept as a stub so nothing else changes.
  do return false end
  if DR.m ~= nil then return DR.m end
  local ok, m = pcall(CreateFrame, "DressUpModel", nil, page)
  DR.m = (ok and m) or false
  if DR.m then
    pcall(function()
      m:EnableMouse(true)
      m:SetScript("OnMouseDown", function(self) self.dragX = GetCursorPosition() end)
      m:SetScript("OnMouseUp", function(self) self.dragX = nil end)
      m:SetScript("OnHide", function(self) self.dragX = nil end)
      m:SetScript("OnUpdate", function(self)
        if not self.dragX then return end
        local x = GetCursorPosition()
        self.facing = (self.facing or 0) + (x - self.dragX) * 0.015
        self.dragX = x
        pcall(self.SetFacing, self, self.facing)
      end)
    end)
    pcall(m.SetScript, m, "OnModelLoaded", function(self) if self.want then pcall(self.TryOn, self, self.want) end end)
  end
  return DR.m
end
-- put one item on the model: your character as you stand, plus this piece
function DR.tryOn(link)
  local m = DR.model()
  if not m or not link or link == m.want then return end
  m.want = link
  pcall(m.SetUnit, m, "player")
  pcall(m.TryOn, m, link)
end
GO._modelBegin = function() DR.used = false end
GO._modelEnd = function() if DR.m and not DR.used then pcall(DR.m.Hide, DR.m) end end
function DR.place(x, y, w, h)
  local m = DR.model()
  if not m then return false end
  local ok = pcall(function()
    m:ClearAllPoints()
    m:SetPoint("TOPLEFT", page, "TOPLEFT", x, -y)
    m:SetSize(w, h)
    m:SetFrameLevel((tonumber(page:GetFrameLevel()) or 1) + 3)
    if not m.facing then m.facing = 0.35; pcall(m.SetFacing, m, 0.35) end
    m:Show()
  end)
  DR.used = ok
  return ok
end
function DR.icon(id, s)
  if not id then return "" end
  local fn = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
  local tex = try(fn, id)
  if tex == nil or tex == "" or tex == 0 then return "" end
  return "|T" .. tostring(tex) .. ":" .. (s or 14) .. ":" .. (s or 14) .. ":0:0|t"
end
function DR.tag(why)
  if not why then return nil end
  if why:find("best in slot", 1, true) then return "BiS" end
  if why:find("Tier 0.5", 1, true) then return "Tier 0.5" end
  if why:find("Seal", 1, true) then return "Seal" end
  return "Goal"
end
function DR.rate(d)
  local pct = math.floor((d.rate or 0) * 100 + 0.5)
  return pct > 0 and (pct .. "%") or "rare"
end
-- "Fury +12 AP [your icon]", "Holy: no upgrade", nil when the spec cannot use it
function DR.spec(u, label, unit, short)
  if u == false then return nil end
  if not u then return FAINT .. label .. " ...|r" end
  if u.pair then return FAINT .. label .. ": needs a 1H|r" end
  if u.d > 0 then return MUTED .. label .. "|r " .. GREEN .. "+" .. u.d .. (short and "" or (" " .. unit)) .. "|r " .. DR.icon(u.id, 13) end
  return FAINT .. label .. " -|r"
end

-- one drop as a loot-grid cell
function DR.cell(d, x, y, w, h, selected, r)
  if selected then selBar(x, y, w, h) end
  if not selected then K:card(x, y, w, h) end
  qicon(x + 7, y + math.floor((h - 38) / 2), 38, d.id)
  local tag = DR.tag(d.why)
  text(x + w - 8, y + 6, MUTED .. DR.rate(d) .. "|r", "GameFontHighlightSmall", nil, "TOPRIGHT")
  if tag then K:chip(x + w - 7, y + h - 21, tag, tag == "BiS" and "buy" or "hold", { right = true, h = 15 }) end
  local tx, tw = x + 54, w - 54 - 54
  line(tx, y + 5, qname(d.id, "item " .. d.id), "GameFontHighlight", tw)
  local a = itemSub(d.id)
  line(tx, y + 20, (a and (MUTED .. a .. "|r" .. DOT) or "") .. MUTED .. tostring(d.boss) .. "|r", "GameFontHighlightSmall", tw)
  local up = d.up or {}
  local bits = {}
  for _, key in ipairs(ns.P.Keys()) do
    local sp = ns.P.Spec(key)
    bits[#bits + 1] = DR.spec(up[key], sp.short, sp.unit)
  end
  line(tx, y + 34, #bits > 0 and table.concat(bits, "   ") or (FAINT .. "Not for you|r"), "GameFontHighlightSmall", tw)
  local lines = { "Drops from " .. tostring(d.boss) .. ", about " .. DR.rate(d) .. " (Classic rates unless Forever was sampled)", d.why and (GOLD .. d.why .. "|r") or nil }
  for _, key in ipairs(ns.P.Keys()) do
    local u, sp = up[key], ns.P.Spec(key)
    if u and u.d then lines[#lines + 1] = sp.name .. ": " .. (u.d > 0 and "+" or "") .. u.d .. " " .. sp.long .. " worth vs your " .. tostring(u.vs) end
  end
  lines[#lines + 1] = GREY .. "Click: show it on the right. Ctrl-click: dressing room.|r"
  local iid, key = d.id, r.key
  local tip = tidy({ item = iid, lines = lines })
  rowHit(x, y, w, h, tip, function()
    local ui = pui()
    ui.runDrop = ui.runDrop or {}
    ui.runDrop[key] = iid
    if redrawPage then redrawPage() end
  end)
end

-- your piece for one spec, under the preview
function DR.yours(x, y, w, u, label, unit)
  if u == false then
    line(x, y, MUTED .. label .. ":|r " .. FAINT .. "cannot use this|r", "GameFontHighlightSmall", w)
    return y + 18
  end
  if not u then line(x, y, MUTED .. label .. ":|r " .. FAINT .. "loading|r", "GameFontHighlightSmall", w) return y + 18 end
  if u.pair then
    line(x, y, MUTED .. label .. ":|r " .. FAINT .. "only with a one-hander|r", "GameFontHighlightSmall", w)
    line(x, y + 13, FAINT .. "In this set you hold " .. tostring(u.pair) .. " (two-handed)|r", "GameFontHighlightSmall", w)
    return y + 32
  end
  if u.id then
    qicon(x, y, 26, u.id)
    rowHit(x, y, 26, 26, { item = u.id, lines = { GREY .. "Your " .. label .. " piece for this slot|r" } }, nil, 3)
  else
    qicon(x, y, 26, nil, QMARK, true)
  end
  local nm = u.id and qname(u.id, u.vs) or (FAINT .. tostring(u.vs) .. "|r")
  line(x + 32, y, MUTED .. label .. ":|r " .. nm, "GameFontHighlightSmall", w - 32)
  local dl = (u.d > 0) and (GREEN .. "+" .. u.d .. " " .. unit .. " better|r") or (FAINT .. "not better than yours|r")
  line(x + 32, y + 13, dl, "GameFontHighlightSmall", w - 32)
  return y + 32
end

-- the preview column: model, the drop, your pieces, links
function DR.preview(d, x, y, w, h)
  if not d then
    text(x + 4, y + 4, FAINT .. "No drop to show|r", "GameFontHighlightSmall")
    return
  end
  DR.cur = d.id
  local cy = y + 2
  qicon(x, cy, 34, d.id)
  rowHit(x, cy, 34, 34, { item = d.id }, nil, 3)
  line(x + 40, cy + 2, qname(d.id, "item " .. d.id), "GameFontHighlight", w - 40)
  local a, b = itemSub(d.id)
  line(x + 40, cy + 18, MUTED .. (a or "") .. ((a and b) and DOT or "") .. (b or "") .. "|r", "GameFontHighlightSmall", w - 40)
  cy = cy + 40
  local tag = DR.tag(d.why)
  if d.why then
    line(x, cy, ((tag == "BiS") and "|cffff8000" or GOLD) .. tostring(d.why) .. "|r", "GameFontHighlightSmall", w)
    cy = cy + 16
  end
  local up = d.up or {}
  cy = cy + 2
  for _, key in ipairs(ns.P.Keys()) do
    local sp = ns.P.Spec(key)
    cy = DR.yours(x, cy, w, up[key], sp.name, sp.unit)
  end
  local iid = d.id
  local bw = math.floor((w - 6) / 2)
  cy = cy + 4
  local function button(bx, label, fn, tipLine) K:button(bx, cy, bw, 24, label, fn, { tip = function(tt) tt:AddLine(tipLine, 0.9, 0.9, 0.9, true) end }) end
  button(x, "Wowhead", function() wowhead("item", iid) end, "A link to this item on Wowhead: drop sources, comments.")
  button(x + bw + 6, "Dressing room", function()
    if DressUpItemLink then pcall(DressUpItemLink, DR.link(iid)) end
  end, "Open the game's dressing room with this item on.")
end

-- the right side: one run in full
GO._runsDetail = function(r, x, y, w, h)
  pane(x, y, w, h)
  local a = r.a
  local cy = strip(x, y, w, tostring(a.n), (a.zone or "") .. (a.lvl and ("  ·  level " .. a.lvl) or ""), "") + 8
  -- the run at a glance, as chips
  do
    local cx = x + 16
    local function c(label, col) cx = cx + chip(cx, cy, label, col) + 6 end
    if r.locked then c("Locked: needs your own " .. r.locked, { 1, 0.4, 0.4 }) end
    for _, b in ipairs(r.bring) do if not b.have and not r.locked then c("No " .. b.n, { 1, 0.62, 0.2 }) end end
    if #r.goals > 0 then c(#r.goals .. " goal step" .. (#r.goals == 1 and "" or "s"), { 0.35, 0.9, 0.4 }) end
    if #r.drops > 0 then c(#r.drops .. " drop" .. (#r.drops == 1 and "" or "s") .. " for you", { 1, 0.82, 0.2 }) end
    if a.reals then c(a.reals .. " Reals", { 0.75, 0.7, 0.55 }) end
    if r.hist and r.hist.avg then c("~" .. r.hist.avg .. " min a clear", { 0.6, 0.7, 0.85 }) end
  end
  cy = cy + 24
  local pw = 200
  local colW = math.floor((w - 32 - 28 - pw) * 0.46)
  local dW = w - 32 - 28 - pw - colW
  local lx, rx, px = x + 16, x + 16 + colW + 14, x + w - 16 - pw
  local ly, ry = cy, cy
  local bottom = y + h - 10
  local LILAC = "|cffc59bff"
  -- left column: goals, quests, bring
  ly = section(lx, ly, colW, "Goals you move", #r.goals > 0 and tostring(#r.goals) or "none")
  for i, g in ipairs(r.goals) do
    if i > 5 or ly > bottom - 60 then line(lx + 10, ly, FAINT .. "+" .. (#r.goals - i + 1) .. " more|r", "GameFontHighlightSmall", colW); ly = ly + 14; break end
    local gc = (type(g.m.color) == "table" and g.m.color) or { 0.9, 0.7, 0.25 }
    K:card(lx, ly - 2, colW, 31)
    K:rect(lx + 2, ly + 1, 3, 25, gc, "ARTWORK", 1)
    K:t(lx + 11, ly + 6, tostring(g.m.short or g.m.t):upper(), "cap", { w = colW - 18 })
    line(lx + 11, ly + 12, WHITE .. tostring(g.nd.title) .. "|r", "GameFontHighlightSmall", colW - 12)
    rowHit(lx, ly - 2, colW, 31, tidy({ title = g.m.t, item = g.nd.item, lines = { g.nd.title, g.nd.hint, GREY .. "Click: open this goal|r" } }), function() pick(g.m.id) end)
    ly = ly + 34
  end
  ly = ly + 4
  local function firstSentence(s) s = tostring(s or ""); local f = s:match("^(.-[%.!?])%s") ; return f or s end
  local function questRow(q, picked)
    if ly > bottom - 30 then return false end
    line(lx + 10, ly, (picked and (GOLD .. "Pick up  |r") or (BLUE .. "Held  |r")) .. WHITE .. tostring(q.n) .. "|r", "GameFontHighlightSmall", colW - 12)
    local sub
    if picked then sub = LILAC .. firstSentence(q.why) .. "|r"
    else
      local bits = {}
      for i, l in ipairs(q.loot or {}) do if i <= 2 and not has(l[1]) then bits[#bits + 1] = tostring(l[2]) end end
      sub = (#bits > 0 and (BLUE .. "Loot " .. table.concat(bits, ", ") .. ".|r ") or "") .. LILAC .. firstSentence(q.why) .. "|r"
    end
    line(lx + 10, ly + 13, sub, "GameFontHighlightSmall", colW - 12)
    local lines = { q.why and (LILAC .. q.why .. "|r") or nil, q.giver and ("Quest giver: " .. q.giver) or nil, q.turn and ("Hand in: " .. q.turn) or nil }
    for _, l in ipairs(q.loot or {}) do lines[#lines + 1] = "Loot: " .. tostring(l[2]) .. ((l[3] and l[3] ~= "") and (" (" .. l[3] .. ")") or "") end
    lines[#lines + 1] = GREY .. "Click: Wowhead link for this quest (where things are, player comments)|r"
    local qid = q.q
    rowHit(lx, ly - 2, colW, 28, tidy({ title = q.n, lines = lines }), function() wowhead("quest", qid) end)
    ly = ly + 30
    return true
  end
  local useful, idle = {}, {}
  for _, q in ipairs(r.held) do if q.why then useful[#useful + 1] = q else idle[#idle + 1] = q end end
  if #useful + #r.pick > 0 or #idle > 0 then
    ly = section(lx, ly, colW, "Quests", (#useful + #r.pick) > 0 and tostring(#useful + #r.pick) or "none that count")
    for _, q in ipairs(useful) do if not questRow(q, false) then break end end
    for _, q in ipairs(r.pick) do if not questRow(q, true) then break end end
    if #idle > 0 and ly < bottom - 16 then
      local names = {}
      for _, q in ipairs(idle) do names[#names + 1] = tostring(q.n) end
      line(lx + 10, ly, FAINT .. #idle .. " more held here with no goal value|r", "GameFontHighlightSmall", colW - 12)
      rowHit(lx, ly - 2, colW, 15, { title = "Held, no goal value", lines = { table.concat(names, ", "), "Their rewards and follow-ups give nothing on your lists, so they do not count." } })
      ly = ly + 18
    end
  end
  local missing = {}
  for _, b in ipairs(r.bring) do if not b.have then missing[#missing + 1] = b end end
  if #missing > 0 and ly < bottom - 40 then
    ly = section(lx, ly + 4, colW, "Key", nil)
    for _, b in ipairs(missing) do
      qicon(lx + 8, ly, 24, b.id)
      line(lx + 38, ly + 1, YELLOW .. "You have no |r" .. qname(b.id, b.n), "GameFontHighlightSmall", colW - 38)
      line(lx + 38, ly + 13, MUTED .. b.why .. "|r", "GameFontHighlightSmall", colW - 38)
      rowHit(lx, ly, colW, 26, { item = b.id, title = b.n })
      ly = ly + 28
    end
  end
  -- your history here (Dungeon Journal's log, kept in our archive)
  local hs = r.hist
  if hs and ly < bottom - 50 then
    ly = section(lx, ly + 4, colW, "Your runs here", hs.n .. (hs.n == 1 and " run" or " runs"))
    local function hl(str, tip) line(lx + 8, ly, str, "GameFontHighlightSmall", colW - 8); if tip then rowHit(lx, ly - 2, colW, 15, tip) end; ly = ly + 15 end
    local l1 = hs.runs[1]
    local m1 = math.floor(((l1.t1 or l1.t0) - l1.t0) / 60 + 0.5)
    hl(WHITE .. "Last " .. tostring(date and date("%b %d", l1.t0) or "") .. "|r" .. MUTED .. "  ·  " .. m1 .. " min  ·  |r" .. (l1.done and (GREEN .. "full clear|r") or (YELLOW .. "not finished|r")) .. MUTED .. "  ·  " .. l1.deaths .. " death" .. (l1.deaths == 1 and "" or "s") .. "|r")
    if hs.perHour then hl(GOLD .. "~" .. hs.perHour .. "g an hour|r" .. MUTED .. " counting what your loot sells for|r") end
    if hs.missed and #hs.missed > 0 and ly < bottom - 16 then hl(YELLOW .. "Not killed last time: |r" .. MUTED .. table.concat(hs.missed, ", ", 1, math.min(4, #hs.missed)) .. (#hs.missed > 4 and (" and " .. (#hs.missed - 4) .. " more") or "") .. "|r", { title = "Not killed last time", lines = { table.concat(hs.missed, ", ") } }) end
    for i, x in ipairs(hs.lost) do
      if i > 3 or ly > bottom - 16 then break end
      hl(RED .. "Lost the roll: |r" .. qname(x.id, "item " .. x.id) .. MUTED .. " (" .. tostring(date and date("%b %d", x.t) or "") .. ")|r", { item = x.id, lines = { "You rolled need and lost. Not in your bags or bank." } })
    end
  end
  -- middle: drops for you, by value, as loot-grid cells
  ry = section(rx, ry, dW, "Drops for you", #r.drops > 0 and tostring(#r.drops) or nil)
  local chosen = pui().runDrop and pui().runDrop[r.key]
  local sel
  for _, d in ipairs(r.drops) do if d.id == chosen then sel = d end end
  sel = sel or r.drops[1]
  if #r.drops == 0 then line(rx + 8, ry, FAINT .. "Nothing here beats your gear or is on your lists.|r", "GameFontHighlightSmall", dW); ry = ry + 16 end
  local CH = 52
  for i, d in ipairs(r.drops) do
    if ry + CH > bottom - 14 then line(rx + 8, ry + 2, FAINT .. "+" .. (#r.drops - i + 1) .. " more, smaller upgrades|r", "GameFontHighlightSmall", dW); break end
    DR.cell(d, rx, ry, dW, CH, d == sel, r)
    ry = ry + CH + 2
  end
  -- right: the preview
  K:still("wartable", px, cy, pw + 8, bottom - cy, pw, 0.13)
  local py = section(px, cy, pw, "Selected", nil)
  DR.preview(sel, px, py, pw, bottom - py)
end
-- Runs > History. A summary of what each past run did for you (written offline from Dungeon Journal's
-- log and your saves, kept in Notes `history`), with the loot you kept, what it moved and the rolls you lost.
-- Runs that nobody has written up yet show the plain facts from our archive.
GO._viewSwitch = function(x, y, w)
  local function tip(l) return function(tt) tt:AddLine(l, 0.9, 0.9, 0.9, true) end end
  K:toggles(x + w - 20, y + 4, { { "plan", "Plan" }, { "hist", "History" } }, pui().runsView == "hist" and "hist" or "plan", function(k) pui().runsView = k; if redrawPage then redrawPage() end end,
    { right = true, h = 18, tips = { plan = tip("Which run to do next"), hist = tip("What your past runs did for your character") } })
end
DR.MON = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
function DR.day(t)
  local s = date and try(date, "%b %d", t)
  return s or tostring(t)
end
function DR.gold(c) local g = (tonumber(c) or 0) / 10000; return (g >= 10 and string.format("%d", math.floor(g + 0.5)) or string.format("%.1f", g)) .. "g" end
-- the history list model: write-ups plus newer archive runs of the dungeons on the Runs tab
GO._histModel = function(rm)
  local n = ns.notes and ns.notes()
  local hist = (n and type(n.history) == "table") and n.history or {}
  local list, seen = {}, {}
  for k, e in pairs(hist) do
    if type(e) == "table" and e.t0 then list[#list + 1] = { key = tostring(k), e = e, t0 = e.t0, inst = e.inst }; seen[tostring(k)] = true end
  end
  local want = {}
  for _, r in ipairs(rm and rm.list or {}) do want[GO._hist.norm(r.a.n)] = true end
  if GO._hist then pcall(GO._hist.sync) end
  local arc = ns.char and ns.char.runArchive
  for k, row in pairs(type(arc) == "table" and arc or {}) do
    if not seen[tostring(k)] and type(row) == "table" and row.t0 and ((row.t1 or row.t0) - row.t0) > 360
      and (want[GO._hist.norm(row.d)] or want[GO._hist.norm(row.inst)]) then
      list[#list + 1] = { key = tostring(k), row = row, t0 = row.t0, inst = row.d or row.inst }
    end
  end
  table.sort(list, function(a, b) return (a.t0 or 0) > (b.t0 or 0) end)
  return list
end
-- one run as plain facts (same shape for a write-up and an archive row)
function DR.histFacts(h)
  local e = h.e or h.row
  local f = { inst = (h.row and (e.d or e.inst)) or e.inst, t0 = e.t0, t1 = e.t1 or e.t0, done = e.done, deaths = tonumber(e.deaths) or 0, gold = (tonumber(e.money) or 0) + (tonumber(e.value) or 0),
    party = e.party, lvl = e.lvl, sum = h.e and e.sum, moved = h.e and e.moved or {}, kept = {}, lost = {} }
  f.mins = math.floor((f.t1 - f.t0) / 60 + 0.5)
  if h.e then
    f.bosses = e.bosses
    for _, x in ipairs(e.kept or {}) do f.kept[#f.kept + 1] = x end
    for _, x in ipairs(e.lost or {}) do f.lost[#f.lost + 1] = x end
  else
    f.bosses = type(e.bosses) == "table" and #e.bosses or nil
    for _, id in ipairs(e.won or {}) do f.kept[#f.kept + 1] = { id = id, r = "need", worn = (GO._isWorn and GO._isWorn(id)) or false } end
    for _, id in ipairs(e.lost or {}) do f.lost[#f.lost + 1] = { id = id } end
  end
  f.worn = 0
  for _, x in ipairs(f.kept) do if x.worn then f.worn = f.worn + 1 end end
  -- Reals: counted from our own balance record (char.realsLog) when it covers the run; else the plan's usual number
  local log = ns.char and ns.char.realsLog
  if type(log) == "table" and #log > 0 and log[1].t <= f.t0 then
    local a, b
    for _, x in ipairs(log) do
      if x.t <= f.t0 then a = x.q end
      if x.t <= f.t1 + 300 then b = x.q end
    end
    if a and b and log[#log].t >= f.t1 - 1800 then f.reals = math.max(0, b - a) end
  end
  if not f.reals and h.e and h.e.reals then f.reals, f.realsEst = h.e.reals, h.e.realsEst end
  return f
end
GO._isWorn = function(id)
  for slot = 1, 18 do
    local l = ns.GearLink and try(ns.GearLink, slot)
    if type(l) == "string" and tonumber(l:match("item:(%d+)")) == id then return true end
    for _, spec in ipairs(ns.P.Keys()) do
      local s = ns.SpecLink and try(ns.SpecLink, spec, slot)
      if type(s) == "string" and tonumber(s:match("item:(%d+)")) == id then return true end
    end
  end
  return false
end
GO._histList = function(list, sel, x, y, w, h)
  pane(x, y, w, h)
  local cy = strip(x, y, w, "Runs", nil) + 6
  GO._viewSwitch(x, y, w)
  local rowH = 38
  local bottom = y + h - 8
  if #list == 0 then line(x + 16, cy + 4, FAINT .. "No past endgame runs yet. Dungeon Journal logs them as you play.|r", "GameFontHighlightSmall", w - 30) return end
  for i, hh in ipairs(list) do
    if cy + rowH > bottom then line(x + 16, cy, FAINT .. "+" .. (#list - i + 1) .. " older|r", "GameFontHighlightSmall", w - 30) break end
    local f = DR.histFacts(hh)
    if hh.key == sel then selBar(x + 4, cy, w - 8, rowH - 2) end
    local c = (f.worn > 0 and { 1, 0.78, 0.2 }) or (f.done and { 0.35, 0.8, 0.4 }) or { 0.6, 0.55, 0.45 }
    K:rect(x + 6, cy + 4, 3, rowH - 10, c, "ARTWORK", 4)
    line(x + 16, cy + 4, MUTED .. DR.day(f.t0) .. "|r  " .. WHITE .. tostring(f.inst) .. "|r", "GameFontHighlight", w - 30)
    local bits = { MUTED .. f.mins .. " min|r", f.done and (GREEN .. "finished|r") or (YELLOW .. "not finished|r") }
    if #f.kept > 0 then bits[#bits + 1] = GOLD .. #f.kept .. " won|r" end
    if f.worn > 0 then bits[#bits + 1] = GOLD .. f.worn .. " still worn|r" end
    if f.reals and not f.realsEst then bits[#bits + 1] = "|cfff2c14e" .. f.reals .. " Reals|r" end
    line(x + 16, cy + 20, table.concat(bits, MUTED .. "  ·  |r"), "GameFontHighlightSmall", w - 30)
    local key = hh.key
    rowHit(x + 4, cy, w - 8, rowH - 2, { title = tostring(f.inst) .. ", " .. DR.day(f.t0), lines = { hh.e and "Written up" or "From your own run log" } }, function() pui().histSel = key; if redrawPage then redrawPage() end end)
    cy = cy + rowH
  end
end
GO._histDetail = function(hh, x, y, w, h)
  pane(x, y, w, h)
  local f = DR.histFacts(hh)
  local cy = strip(x, y, w, tostring(f.inst), DR.day(f.t0) .. (f.lvl and ("  ·  level " .. f.lvl) or ""), "") + 8
  do
    local cx = x + 16
    local function c(label, col) cx = cx + chip(cx, cy, label, col) + 6 end
    c(f.done and "Last boss down" or "Not finished", f.done and { 0.35, 0.9, 0.4 } or { 1, 0.62, 0.2 })
    c(f.mins .. " min", { 0.6, 0.7, 0.85 })
    c(f.deaths .. " death" .. (f.deaths == 1 and "" or "s"), f.deaths > 0 and { 0.9, 0.5, 0.45 } or { 0.6, 0.6, 0.6 })
    c(DR.gold(f.gold) .. " with loot", { 1, 0.82, 0.2 })
    if f.bosses then c(f.bosses .. " bosses", { 0.75, 0.7, 0.55 }) end
    if f.reals then c((f.realsEst and "~" or "") .. f.reals .. " Reals", { 0.95, 0.75, 0.3 }) end
  end
  cy = cy + 26
  local LILAC = "|cffc59bff"
  local bottom = y + h - 10
  local iw = w - 32
  -- the notes' take, on a card
  local sum = f.sum
  if not sum then
    local won = #f.kept > 0 and (" You won " .. #f.kept .. " item" .. (#f.kept == 1 and "" or "s") .. " on need.") or ""
    sum = (f.done and "Full clear" or "Not finished") .. " in " .. f.mins .. " minutes with " .. f.deaths .. " death" .. (f.deaths == 1 and "" or "s") .. "." .. won
  end
  text(x + 30, cy + 8, GOLD .. "What it did for you|r", "GameFontNormal")
  local t = text(x + 30, cy + 26, WHITE .. sum .. "|r", "GameFontHighlight", iw - 28)
  local per = math.max(40, math.floor((iw - 40) / 6.6))
  local est = math.max(1, math.ceil(#sum / per)) * 14
  local th = t and t.GetStringHeight and try(function() return t:GetStringHeight() + 0 end)
  if type(th) == "number" and th > 14 then est = th end
  local ch = math.floor(est + 36 + (f.sum and 0 or 14))
  K:hero(x + 16, cy, iw, ch, { gold = true })
  if not f.sum then text(x + 30, cy + ch - 16, FAINT .. "An assistant can write the full story into Notes.lua (history).|r", "GameFontHighlightSmall", iw - 28) end
  cy = cy + ch + 14
  -- two columns: what it moved and missed rolls | loot you kept
  local colW = math.floor((iw - 20) * 0.5)
  local lx, rx = x + 16, x + 16 + colW + 20
  local ly, ry = cy, cy
  if #f.moved > 0 then
    ly = section(lx, ly, colW, "What it moved", nil)
    for i, m in ipairs(f.moved) do
      if ly > bottom - 30 then break end
      K:glyph("check", lx, ly + 1, 11, SK.c.ready)
      local fs = text(lx + 12, ly, WHITE .. tostring(m) .. "|r", "GameFontHighlightSmall", colW - 14)
      local hgt = fs and fs.GetStringHeight and try(function() return fs:GetStringHeight() + 0 end)
      ly = ly + math.max(18, (type(hgt) == "number" and hgt or 12) + 6)
    end
    ly = ly + 8
  end
  if #f.lost > 0 and ly < bottom - 40 then
    ly = section(lx, ly, colW, "Rolls you lost", nil)
    for _, x2 in ipairs(f.lost) do
      if ly > bottom - 30 then break end
      qicon(lx + 6, ly, 24, x2.id)
      line(lx + 36, ly + 1, qname(x2.id, "item " .. x2.id), "GameFontHighlightSmall", colW - 36)
      local sub = x2.top and (MUTED .. "You rolled " .. tostring(x2.mine) .. ", " .. tostring(x2.who) .. " " .. tostring(x2.top) .. "|r") or (MUTED .. "Lost on need|r")
      line(lx + 36, ly + 13, sub, "GameFontHighlightSmall", colW - 36)
      rowHit(lx, ly, colW, 26, { item = x2.id })
      ly = ly + 30
    end
  end
  if #f.moved == 0 and #f.lost == 0 then
    ly = section(lx, ly, colW, "What it moved", nil)
    line(lx + 10, ly, FAINT .. "Gear only on this one.|r", "GameFontHighlightSmall", colW - 10)
  end
  ry = section(rx, ry, colW, "Loot you kept", #f.kept > 0 and tostring(#f.kept) or nil)
  if #f.kept == 0 then line(rx + 10, ry, FAINT .. "Nothing you rolled on.|r", "GameFontHighlightSmall", colW - 10) end
  local CH = 46
  for i, k in ipairs(f.kept) do
    if ry + CH > bottom then line(rx + 10, ry, FAINT .. "+" .. (#f.kept - i + 1) .. " more|r", "GameFontHighlightSmall", colW - 10) break end
    K:card(rx, ry, colW, CH - 2)
    qicon(rx + 7, ry + 5, 34, k.id)
    line(rx + 46, ry + 4, qname(k.id, "item " .. k.id), "GameFontHighlight", colW - 100)
    local how = (k.r == "greed" and "Greed" or "Need") .. (k.boss and (DOT .. tostring(k.boss)) or "")
    line(rx + 46, ry + 18, MUTED .. how .. "|r", "GameFontHighlightSmall", colW - 50)
    if k.note then line(rx + 46, ry + 31, (k.worn and GREEN or LILAC) .. tostring(k.note) .. "|r", "GameFontHighlightSmall", colW - 50) end
    if k.worn then local cw = 40; chip(rx + colW - cw - 4, ry + 5, "WORN", { 0.35, 0.9, 0.4 }) end
    rowHit(rx, ry, colW, CH - 2, { item = k.id, lines = { k.note } })
    ry = ry + CH
  end
end
end


-- "Work on this": the route panel follows one goal's open steps (ui.pinGoal), worked out from your progress
do
local function findGoal(model, id)
  for _, m in ipairs(allGoals(model)) do if m.id == id then return m end end
  return nil
end
GO.Pin = function(id)
  pui().pinGoal = id
  if ns.RedrawPanel then pcall(ns.RedrawPanel, true) end
  if redrawPage then redrawPage() end
end
GO.Pinned = function() return pui().pinGoal end
-- for UI.lua: (title of the NEXT line, rows for the Route tab) or nil when nothing is pinned or the goal is gone
GO.PinLines = function()
  local id = pui().pinGoal
  if not id then
    if GO._instLines then
      local ok, t, rows = pcall(GO._instLines)
      if ok and t then return t, rows end
    end
    return nil
  end
  local model = GO._RD.model()      -- the shared, cached model
  local m = model and findGoal(model, id)
  if not m then pui().pinGoal = nil return nil end
  local rows = {}
  rows[#rows + 1] = { k = "head", t = tostring(m.t), count = tostring(m.count or 0) .. "/" .. tostring(m.total or 0) }
  rows[#rows + 1] = { k = "link", t = "Back to the overview", click = function() GO.Pin(nil) end }
  local nxt
  local nDone = 0
  for _, nd in ipairs(m.nodes or {}) do
    if nd.state == "done" or nd.done then nDone = nDone + 1
    else
      local now = (nd.state == "now") or not nxt
      if not nxt then nxt = nd end
      rows[#rows + 1] = { k = "card", badge = now and "caret" or nil, state = now and "gold" or nil, t = tostring(nd.title), chip = (nd.mode == "g" and "group") or (nd.mode == "s" and "solo") or nil, sub = nd.hint and tostring(nd.hint) or nil,
        tip = { title = tostring(nd.title), lines = { nd.hint } } }
      for _, p in ipairs(nd.pieces or {}) do
        if not p.own then rows[#rows + 1] = { k = "item", item = p.id, tag = "Piece", t = tostring(p.name), src = tostring(p.src or "") } end
      end
    end
  end
  if nDone > 0 then table.insert(rows, 3, { k = "note", t = nDone .. " step" .. (nDone == 1 and "" or "s") .. " already done" }) end
  -- the runs that move this goal forward, best first
  local rm = GO._RD.runs()
  if rm then
    local names = {}
    for _, r in ipairs(rm.ranked) do
      for _, g in ipairs(r.goals) do if g.m == m then names[#names + 1] = r.a.s or r.a.n break end end
    end
    if #names > 0 then rows[#rows + 1] = { k = "head", t = "Runs for this goal" }; rows[#rows + 1] = { text = table.concat(names, ", ") } end
  end
  local title = nxt and (tostring(m.short or m.t) .. ": " .. tostring(nxt.title)) or (tostring(m.t) .. ": done")
  return title, rows
end
end

local function renderPage()
  local model = GO.Model()
  if not model then
    GO._win:Page({ over = "CLAUDE COMPANION", title = "Road to Raid-Ready", painting = "goals" })
    K:empty(PW / 2 - 260, 300, 520, "No goals in the current plan yet", "They live in Notes.lua (endgame.goals) and Profile.lua (goals).", "lock", 64)
    return
  end
  pcall(spellModel, model)
  if type(model.gear) ~= "table" then model.gear = { id = "GEAR", t = "Gear", color = COLOR.GEAR, cells = {}, wins = {}, frac = 0, count = 0, total = 0, right = "" } end
  model.gear.match = true
  model.gear.nowMode = nil
  local list = allGoals(model)
  for _, m in ipairs(list) do m.__known = KNOWN[m.id] and true or false end
  local pickable = {}
  for _, m in ipairs(list) do pickable[#pickable + 1] = m end
  if model.mats then pickable[#pickable + 1] = model.mats end
  if model.lib then pickable[#pickable + 1] = model.lib end
  -- which goal is open: the saved choice, else the goal of the first DO NEXT entry, else the first goal
  local sel = pui().goalsSel
  if sel == "RUNS" then
    local rm = GO._runsModel(model)
    local ok0 = rm and #rm.list > 0
    if ok0 then
      local function part2(name, fn, ...) local ok, err = pcall(fn, ...); if not ok then report("goals page " .. name, err) end end
      part2("top", pageTop, model, list, "RUNS")
      part2("tabs", drawTabs, "RUNS", model)
      if pui().runsView == "hist" and GO._histList then
        local hl = (GO._histModel and GO._histModel(rm)) or {}
        local hsel = pui().histSel
        local hcur
        for _, hh in ipairs(hl) do if hh.key == hsel then hcur = hh end end
        hcur = hcur or hl[1]
        part2("history list", GO._histList, hl, hcur and hcur.key, GX, BODY, LISTW, FOOT - 6 - BODY)
        if hcur then part2("history detail", GO._histDetail, hcur, GX + LISTW + 8, BODY, PW - GX - (GX + LISTW + 8), FOOT - 6 - BODY) end
        hintBar(#list)
        return
      end
      local rsel = pui().runSel
      local cur
      for _, r in ipairs(rm.list) do if r.key == rsel then cur = r end end
      cur = cur or rm.ranked[1]
      pui().runSel = cur.key
      part2("runs list", GO._runsList, rm, cur.key, GX, BODY, LISTW, FOOT - 6 - BODY)
      local dx = GX + LISTW + 8
      part2("runs detail", GO._runsDetail, cur, dx, BODY, PW - GX - dx, FOOT - 6 - BODY)
      hintBar(#list)
      return
    end
    sel = nil
  end
  local found
  for _, m in ipairs(pickable) do if m.id == sel then found = m end end
  -- a goal picked in another view (or before this rule) that the Solo / Group switch now hides: open what this view can do
  if found and found.match == false and pui().goalsSelMode ~= getMode() then found = nil end
  if not found then
    local td = todo(model)
    found = (td[1] and td[1].goal) or list[1]
    sel = found.id
    pui().goalsSel = sel
  end
  local tab = tabOf(sel)
  if tab == "goals" then pui().goalsLastGoal = sel end
  local function part(name, x, y, fn, ...)
    local ok, r = pcall(fn, ...)
    if ok then return r end
    report("goals page " .. name, r)
    pcall(text, x, y, GREY .. "This part could not be drawn just now. The error is in ClaudeCompanionDB.errorLog after the next save.|r", "GameFontHighlightSmall")
    return nil
  end
  part("top", 74, 40, pageTop, model, list, sel)
  part("tabs", 400, 60, drawTabs, tab, model)
  local top, dx, dw = BODY, GX, PW - 2 * GX
  if tab == "goals" then
    top = part("next", 28, BODY + 40, pageNext, model, BODY) or (BODY + 108)
    part("list", 22, top + 40, pageList, model, list, sel, GX, top, LISTW, FOOT - 6 - top)
    dx = GX + LISTW + 8
    dw = PW - GX - dx
  end
  local dh = FOOT - 6 - top
  pane(dx, top, dw, dh)
  local crumb = (found.id == "MATS" and "Shopping list") or (found.id == "LIBRARY" and "Goal library") or titleCase(grpOf(found))
  K:still(found.id == "MATS" and "scales" or found.id == "LIBRARY" and "tomes" or GO._stills[grpOf(found)] or "wolf", dx, top, dw, dh, 280, 0.10)
  local sy = strip(dx, top, dw, crumb, (tab == "goals" and (found.lt or found.t) ~= crumb) and (found.lt or found.t) or nil, (found.value and ("value rank " .. found.value)) or nil)
  if tab == "goals" and found.id ~= "GEAR" then
    local on = pui().pinGoal == found.id
    local fid = found.id
    local tip = on and "The panel shows only this goal's open steps. Click to go back to the overview." or "The panel will show only this goal's open steps, from where you are now."
    K:button(dx + dw - (found.value and 226 or 140), top + 4, 120, 20, on and "Working on this" or "Work on this", function() GO.Pin((pui().pinGoal ~= fid) and fid or nil) end,
      { glyph = on and "check" or nil, tip = function(tt) tt:AddLine(tip, 0.9, 0.9, 0.9, true) end })
  end
  part("detail", dx + 20, sy + 40, function()
    local dy = detailHead(found, dx + 16, sy + 12, dw - 32)
    local ix, iw = dx + 16, dw - 32
    if found.id == "GEAR" then detailGear(found, ix, dy, iw)
    elseif found.id == "MATS" then detailMats(found, ix, dy, iw)
    elseif found.id == "LIBRARY" then detailLibrary(found, model, ix, dy, iw)
    else detailSteps(found, ix, dy, iw, model) end
  end)
  hintBar(#list)
end

redrawPage = function()
  if not page or not page:IsShown() then return end
  local keepC, keepP, keepU = canvas, pool, used
  canvas, pool, used = pcanvas, ppool, pused
  used.tex, used.fs, used.btn = 0, 0, 0
  K:reset()
  for i = #pglows, 1, -1 do pglows[i] = nil end
  if GO._modelBegin then pcall(GO._modelBegin) end
  local ok, err = pcall(renderPage)
  if GO._modelEnd then pcall(GO._modelEnd) end
  if not ok then
    used.tex, used.fs, used.btn, used.rtex = 0, 0, 0, 0
    K:reset()
    for i = #pglows, 1, -1 do pglows[i] = nil end
    pcall(function()
      text(20, 130, "The Goals page could not be drawn just now. The error is in ClaudeCompanionDB.errorLog after the next save. Esc closes it.", "GameFontHighlight", PW - 32)
    end)
    report("goals page", err)
  end
  for i = used.tex + 1, #pool.tex do pool.tex[i]:Hide() end
  for i = used.fs + 1, #pool.fs do pool.fs[i]:Hide() end
  for i = used.btn + 1, #pool.btn do pool.btn[i]:Hide() end
  K:done()
  canvas, pool, used = keepC, keepP, keepU
end
GO.RedrawPage = function() redrawPage() end

local function createPage()
  if page then return page end
  local f = CreateFrame("Frame", "ClaudeCompanionGoalsPage", UIParent)
  f:SetSize(PW, PH)
  f:SetFrameStrata("HIGH")
  pcall(f.SetToplevel, f, true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  local pos = pui().goalsPos
  if type(pos) == "table" and pos.point then f:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
  else f:SetPoint("CENTER", UIParent, "CENTER", 0, 20) end
  -- fit a small screen
  local sh = try(function() return UIParent:GetHeight() end)
  local sw = try(function() return UIParent:GetWidth() end)
  if type(sh) == "number" and type(sw) == "number" and sh > 0 and sw > 0 then
    local sc = math.min(1, (sh - 40) / PH, (sw - 40) / PW)
    if sc > 0.5 then f:SetScale(sc) end
  end
  GO._win = SK.Window(f, { tb = 84, med = 86, mx = -14, my = 14, titleStyle = "titleL", oy = 27, ty = 50, tx = 80, scene = 608, medallion = "med_storm", painting = "goals", over = "CLAUDE COMPANION", title = "Road to Raid-Ready",
    close = function() f:Hide() end })
  -- the title bar drags the window
  local grip = CreateFrame("Frame", nil, f)
  grip:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  grip:SetSize(PW - 40, 54)
  grip:EnableMouse(true)
  grip:RegisterForDrag("LeftButton")
  grip:SetScript("OnDragStart", function() pcall(f.StartMoving, f) end)
  grip:SetScript("OnDragStop", function()
    pcall(function()
      f:StopMovingOrSizing()
      local point, _, relPoint, x, y = f:GetPoint(1)
      if type(point) == "string" then pui().goalsPos = { point = point, relPoint = relPoint, x = x, y = y } end
    end)
  end)
  pcanvas = CreateFrame("Frame", "ClaudeCompanionGoalsCanvas", f)
  pcanvas:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  pcanvas:SetSize(PW, PH)
  pcall(function() pcanvas:SetFrameLevel(f:GetFrameLevel() + 5) end)
  GO._pageCanvas = pcanvas
  K = SK.Kit(pcanvas)
  GO._win:Fit()
  local acc = 0
  pcanvas:SetScript("OnUpdate", function(_, dt)
    pcall(function()
      if #pglows > 0 then
        local a = 0.55 + 0.45 * math.sin(GetTime() * 4)
        for i = 1, #pglows do pglows[i]:SetAlpha(a) end
      end
      acc = acc + (tonumber(dt) or 0)
      if acc < 15 then return end
      acc = 0
      if ns.Busy and ns.Busy() then return end      -- no redraw in combat
      redrawPage()
      -- the redraw closed the tooltip of whatever the mouse rests on: bring it back
      for i = 1, pused.btn do
        local b = ppool.btn[i]
        if b and b:IsShown() and b.IsMouseOver and b:IsMouseOver() then showTip(b) break end
      end
    end)
  end)
  f:SetScript("OnShow", function()
    if PlaySound and SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_OPEN then pcall(PlaySound, SOUNDKIT.IG_CHARACTER_INFO_OPEN) end
    redrawPage()
  end)
  f:SetScript("OnHide", function()
    if PlaySound and SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_CLOSE then pcall(PlaySound, SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end
  end)
  if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "ClaudeCompanionGoalsPage") end
  -- items the game had not sent yet: redraw once they arrive; Shift pressed or let go: show the hovered tooltip again
  pcall(function()
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    ev:RegisterEvent("ITEM_DATA_LOAD_RESULT")
    ev:RegisterEvent("MODIFIER_STATE_CHANGED")
    local queued = false
    ev:SetScript("OnEvent", function(_, e, id)
      if not page or not page:IsShown() then return end
      if e == "MODIFIER_STATE_CHANGED" then
        for i = 1, pused.btn do
          local b = ppool.btn[i]
          if b and b:IsShown() and b.IsMouseOver and b:IsMouseOver() then pcall(showTip, b) break end
        end
        return
      end
      if type(id) ~= "number" or not itemWait[id] then return end
      itemWait[id] = nil
      if queued then return end
      queued = true
      local function go() queued = false; pcall(redrawPage) end
      if C_Timer and C_Timer.After then C_Timer.After(0.25, go) else go() end
    end)
  end)
  f:Hide()
  page = f
  return f
end

-- Opens the page (or closes it if it is open). Returns true when the page handled the click.
function GO.OpenPage()
  local ok, err = pcall(function()
    createPage()
    if page:IsShown() then page:Hide() else page:Show() end
  end)
  if not ok then report("goals page open", err) return false end
  return true
end
function GO.PageShown() return page and page:IsShown() and true or false end

------------------------------------------------------------------------
-- a line on item tooltips for things an open goal still needs, so they are not sold by accident.
-- Built from the shopping list and the set pieces a goal hands in. Never runs in combat; every call under pcall.
local keep, keepAt = nil, 0
local function keepSet(hot)
  local now = (GetTime and try(GetTime)) or 0
  if keep and (hot or (type(now) == "number" and now - keepAt < 600)) then return keep end
  if hot then return keep or {} end      -- a tooltip never builds the model; the background tick does
  local set = {}
  pcall(function()
    local model = GO.Model()
    if not model then return end
    for _, s in ipairs((model.mats and model.mats.secs) or {}) do
      for _, r in ipairs(s.rows) do if r.id then set[r.id] = s.goal.t end end
    end
    for _, m in ipairs(model.goals) do
      if m.kind == "stock" then
        for _, nd in ipairs(m.nodes or {}) do
          for _, k in ipairs(nd.mats or {}) do if type(k) == "number" then set[k] = m.t end end
        end
      end
    end
    for _, m in ipairs(model.goals) do
      if not m.done then
        for _, nd in ipairs(m.nodes or {}) do
          if nd.state ~= "done" then for _, pc in ipairs(nd.pieces or {}) do if pc.id then set[pc.id] = m.t end end end
        end
        for _, pt in ipairs((m.plan and m.plan.parts) or {}) do if type(pt) == "table" and pt[1] then set[pt[1]] = m.t end end
      end
    end
  end)
  keep, keepAt = set, (type(now) == "number") and now or 0
  return set
end
GO._keepReset = function() keep = nil end
GO._keepBuild = function() keep = nil; keepSet(false) end
local function keepLine(tip, id)
  if type(id) ~= "number" or not tip or not tip.AddLine then return end
  if InCombatLockdown and InCombatLockdown() then return end
  local goal = keepSet(true)[id]
  if goal then
    tip:AddLine("Companion: keep this, needed for " .. tostring(goal), 1, 0.82, 0)
  end
  if GO._tipRun then pcall(GO._tipRun, tip, id) end
end
function GO.TooltipHook()
  if GO._tipHooked then return end
  GO._tipHooked = true
  pcall(function()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
      TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data)
        pcall(function() if tip == GameTooltip and type(data) == "table" then keepLine(tip, data.id) end end)
      end)
    elseif GameTooltip and GameTooltip.HookScript and GameTooltip.HasScript and GameTooltip:HasScript("OnTooltipSetItem") then
      GameTooltip:HookScript("OnTooltipSetItem", function(tip)
        pcall(function()
          local _, link = tip:GetItem()
          if type(link) == "string" then keepLine(tip, tonumber(link:match("item:(%d+)"))) end
        end)
      end)
    end
  end)
end
-- what the best loot addons do (Forever Loot Planner's "Favorite dropped!", item tooltips that say where
-- an item comes from, an in-dungeon checklist): every item the Runs tab wants, known everywhere in the game.
do
local S = { cacheAt = -100, told = {}, instAt = -100 }
-- id -> { run = name, boss, rate, why, up, kind = "drop" | "loot", quest }
-- building this map runs the whole goals and runs model (every drop scored), which froze the game for a moment
-- when it ran on every loot window and tooltip. Now loot and tooltips only read the cached map; it is rebuilt in the
-- background, out of combat, at most once a minute and only after quests, gear or bags changed.
GO._forYou = function(hot, rmReady)
  local now = try(GetTime) or 0
  if S.cache and (hot or (not S.dirty and type(now) == "number" and now - S.cacheAt < 600)) then return S.cache end
  if hot then return S.cache or {} end
  local map = {}
  local ok = pcall(function()
    local rm = rmReady or GO._RD.runs()
    for _, r in ipairs(rm and rm.list or {}) do
      for _, d in ipairs(r.drops) do
        local o = map[d.id]
        -- the best place to get it: a run you can enter first, then the higher chance
        local better = not o or (o.locked and not r.locked) or ((o.locked and true or false) == (r.locked and true or false) and (d.rate or 0) > (o.rate or 0))
        if better then map[d.id] = { run = r.a.s or r.a.n, runName = r.a.n, boss = d.boss, rate = d.rate, why = d.why, up = d.up, kind = "drop", locked = r.locked } end
      end
      for _, q in ipairs(r.held) do
        for _, l in ipairs(q.loot or {}) do
          if type(l[1]) == "number" and not has(l[1]) and not map[l[1]] then
            map[l[1]] = { run = r.a.s or r.a.n, runName = r.a.n, boss = (l[3] and l[3] ~= "") and l[3] or nil, kind = "loot", quest = q.n, why = q.why }
          end
        end
      end
    end
  end)
  if ok then S.cache, S.cacheAt, S.dirty = map, (type(now) == "number" and now or 0), false end
  return S.cache or map
end
-- at most every 5 minutes, and spread out: one run per frame instead of all of them at once
-- the background rebuild: looked at every 60 s, only when something changed, never in combat or with a loot window open
GO._forYouTick = function()
  if not S.dirty and S.cache then return end
  if InCombatLockdown and try(InCombatLockdown) then return end
  if LootFrame and LootFrame.IsShown and try(LootFrame.IsShown, LootFrame) then return end
  local now = try(GetTime) or 0
  if S.job and now - S.job < 60 then return end
  if S.cache and now - S.cacheAt < 300 then return end
  if not (C_Timer and C_Timer.After) then return end
  local model = GO._RD.model()
  local ok, cx = pcall(GO._runsPrep, model)
  if not (model and ok and cx) then return end
  S.job = now
  local i = 0
  local function step()
    if S.job ~= now then return end
    if InCombatLockdown and try(InCombatLockdown) then S.job = nil return end      -- try again on a later tick
    i = i + 1
    local key = cx.data.order[i]
    if key then
      pcall(GO._runsStep, cx, key)
      C_Timer.After(0.05, step)
      return
    end
    local okr, rm = pcall(GO._runsRank, cx.list)
    if okr then GO._RD.setRuns(rm); S.dirty = true; pcall(GO._forYou, false, rm) end
    S.job, S.instRows = nil, nil
    if GO._keepBuild then C_Timer.After(0.1, function() pcall(GO._keepBuild) end) end
  end
  C_Timer.After(0.05, step)
end
GO._dirty = function() S.dirty = true end
function S.gainText(up) return ns.Gear and ns.Gear.GainText and ns.Gear.GainText(up) or "" end
GO._gainText = S.gainText
-- the tooltip line: where you get it and what it is worth to you
GO._tipRun = function(tip, id)
  local f = GO._forYou(true)[id]
  if not f then return end
  if f.kind == "loot" then
    tip:AddLine("Companion: loot this in " .. tostring(f.runName) .. " for " .. tostring(f.quest), 1, 0.82, 0, true)
    return
  end
  local pct = math.floor((f.rate or 0) * 100 + 0.5)
  tip:AddLine("Companion: for you from " .. tostring(f.runName) .. ", " .. tostring(f.boss) .. (pct > 0 and (" " .. pct .. "%") or ""), 1, 0.82, 0, true)
  local g = S.gainText(f.up)
  if g ~= "" or f.why then tip:AddLine("   " .. (g ~= "" and g or "") .. ((g ~= "" and f.why) and ". " or "") .. (f.why or ""), 0.25, 1, 0.25, true) end
end
-- "it dropped!": a loot roll or a loot window holds something the Runs tab wants
function S.alert(link)
  if type(link) ~= "string" then return end
  local id = tonumber(link:match("item:(%d+)"))
  local f = id and GO._forYou(true)[id]   -- hot: cached map only
  if not f then return end
  local now = try(GetTime) or 0
  if S.told[id] and type(now) == "number" and now - S.told[id] < 60 then return end
  S.told[id] = now
  local g = S.gainText(f.up)
  local msg = (f.kind == "loot") and ("Loot it: " .. link .. " for " .. tostring(f.quest))
    or (link .. " dropped: " .. (g ~= "" and g or (f.why or "on your goals")))
  if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then pcall(RaidNotice_AddMessage, RaidWarningFrame, msg, ChatTypeInfo.RAID_WARNING) end
  if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then pcall(PlaySound, SOUNDKIT.RAID_WARNING) end
  print("|cffd97757Claude Companion|r: " .. msg .. ((f.kind ~= "loot" and f.why and g ~= "") and ("  |cfff2c14e" .. f.why .. "|r") or ""))
end
GO._alert = S.alert
GO._onLoot = function(e, a1)
  if e == "START_LOOT_ROLL" then
    if GetLootRollItemLink then S.alert(try(GetLootRollItemLink, a1)) end
  elseif e == "LOOT_OPENED" or e == "LOOT_READY" then
    local n = try(GetNumLootItems) or 0
    for i = 1, (type(n) == "number" and n or 0) do if GetLootSlotLink then S.alert(try(GetLootSlotLink, i)) end end
  end
end
-- in a dungeon: the route panel shows that dungeon's checklist (click the top line to hide it for this dungeon)
GO._instLines = function()
  local inInst = try(IsInInstance)
  if not inInst then return nil end
  local name = try(GetInstanceInfo)
  if type(name) ~= "string" or name == "" then return nil end
  local ok0, plain = pcall(function() return name .. "" end)
  if not ok0 then return nil end
  name = plain
  local u = pui()
  if u.instHide and u.instHide[name] then return nil end
  local now = try(GetTime) or 0
  if S.instRows and type(now) == "number" and now - S.instAt < 60 and S.instTitle and S.instTitle:find(name, 1, true) then return S.instTitle, S.instRows end
  local rm = GO._RD.runs()
  if not rm then return nil end
  local runs = {}
  for _, r in ipairs(rm.list) do
    local n = tostring(r.a.n)
    if n == name or n:find(name, 1, true) or name:find(n, 1, true) then runs[#runs + 1] = r end
  end
  if #runs == 0 then return nil end
  local rows = {}
  local count = 0
  rows[#rows + 1] = { k = "head", t = name, right = "your checklist" }
  rows[#rows + 1] = { k = "link", t = "Show the overview instead",
    click = function() local uu = pui(); uu.instHide = uu.instHide or {}; uu.instHide[name] = true; if ns.RedrawPanel then pcall(ns.RedrawPanel, true) end end }
  for _, r in ipairs(runs) do
    if #runs > 1 then rows[#rows + 1] = { k = "head", t = tostring(r.a.n) } end
    for _, b in ipairs(r.bring) do
      if not b.have then rows[#rows + 1] = { k = "item", item = b.id, tag = "Missing", tagk = "urgent", t = b.n, src = tostring(b.why) } end
    end
    for _, q in ipairs(r.held) do
      for _, l in ipairs(q.loot or {}) do
        if not has(l[1]) then
          count = count + 1
          rows[#rows + 1] = { k = "item", item = l[1], tag = "Loot", tagk = "ready", t = tostring(l[2]), src = "for " .. tostring(q.n) .. ((l[3] and l[3] ~= "") and (", from " .. l[3]) or "") }
        end
      end
    end
    for _, q in ipairs(r.pick) do
      if q.giver and q.giver:find("inside", 1, true) then
        count = count + 1
        rows[#rows + 1] = { k = "card", over = "Pick up", t = tostring(q.n), sub = "from " .. q.giver }
      end
    end
    for i, d in ipairs(r.drops) do
      if i > 8 then break end
      count = count + 1
      local pct = math.floor((d.rate or 0) * 100 + 0.5)
      local g = S.gainText(d.up)
      rows[#rows + 1] = { k = "item", item = d.id, tag = "Drop", tagk = "gold", t = plainName(d.id), src = tostring(d.boss) .. (g ~= "" and ("  |cff6fd36b" .. g .. "|r") or (d.why and ("  |cfff2c14e" .. d.why .. "|r") or "")), pct = pct > 0 and (pct .. "%") or nil }
    end
  end
  S.instTitle = name .. ": " .. count .. " thing" .. (count == 1 and "" or "s") .. " for you here"
  S.instRows, S.instAt = rows, (type(now) == "number" and now or 0)
  return S.instTitle, rows
end
end
------------------------------------------------------------------------
-- raid lockout goals (kind = "raid") and the panel's
-- Now, Raids and Loot lists. One table local: the main chunk is at Lua's limit of 200 locals.
-- Nothing here runs in combat: the panel defers its redraw (ns.Busy) and these are only called from it.
------------------------------------------------------------------------
do
local RD = { at = -100 }
GO._RD = RD
GO._names = setmetatable({}, { __index = function(_, id)
  local n = ns.notes and ns.notes()
  local t = n and type(n.names) == "table" and n.names or nil
  return t and t[id] or nil
end })
function RD.norm(s)
  if type(s) ~= "string" then return "" end
  local ok, v = pcall(function() return (s:lower():gsub("[^%a%d]", "")) end)
  return (ok and type(v) == "string") and v or ""
end
function RD.ui()
  local u = pui()
  if type(u.raidMark) ~= "table" then u.raidMark = {} end
  return u
end
-- Bosses dead this lockout, by normalised name. Three sources: the game's own lockout list, the kills Core.lua
-- records (BOSS_KILL and ENCOUNTER_END), and the ticks you set by hand in the Raids list.
function RD.week(raid, since)
  local dead, prog = {}, 0
  local want = RD.norm(raid)
  local cnt = GetNumSavedInstances and try(GetNumSavedInstances)
  for i = 1, (type(cnt) == "number" and cnt or 0) do
    pcall(function()
      local name, _, _, _, locked, _, _, _, _, _, numEnc, encProg = GetSavedInstanceInfo(i)
      if locked and RD.norm(name) == want and want ~= "" then
        for e = 1, (type(numEnc) == "number" and numEnc or 0) do
          local ok, boss, _, killed = pcall(GetSavedInstanceEncounterInfo, i, e)
          if ok and killed then dead[RD.norm(boss)] = true end
        end
        if type(encProg) == "number" and encProg > prog then prog = encProg end
      end
    end)
  end
  for _, k in ipairs(ns.char and type(ns.char.raidKills) == "table" and ns.char.raidKills or {}) do
    if type(k) == "table" and (tonumber(k.t) or 0) >= since then dead[RD.norm(k.n)] = true end
  end
  for nm, t in pairs(RD.ui().raidMark) do if type(t) == "number" and t >= since then dead[nm] = true end end
  dead[""] = nil
  return dead, prog
end
function RD.isDead(dead, st)
  local names = { st.t }
  for _, a in ipairs(type(st.also) == "table" and st.also or {}) do names[#names + 1] = a end
  for _, nm in ipairs(names) do
    local k = RD.norm(nm)
    if k ~= "" then
      if dead[k] then return true end
      for d in pairs(dead) do
        if #d >= 5 and #k >= 5 and (d:find(k, 1, true) or k:find(d, 1, true)) then return true end
      end
    end
  end
  return false
end
GO._raidModel = function(g, m)
  local W = GO._W
  local left, at = W.left()
  local since = at - 604800
  local dead, prog = RD.week(g.raid or g.t, since)
  local nodes, n = {}, 0
  for _, st in ipairs(g.steps or {}) do
    local d = RD.isDead(dead, st)
    if d then n = n + 1 end
    nodes[#nodes + 1] = { done = d, title = tostring(st.t or "?"), hint = st.hint, mode = "g", boss = st.t, run = g.run, gate = st.gate, opt = st.opt }
  end
  local cur = finish(m, nodes)
  if prog > n then n = math.min(prog, #nodes) end
  m.count = n
  m.frac = (#nodes > 0) and (n / #nodes) or 0
  m.done = (#nodes > 0 and n >= #nodes)
  m.right = (m.done and GREEN or WHITE) .. n .. "/" .. #nodes .. " this week|r"
  m.resetIn = left
  if cur and not m.done then
    m.now = { title = "Next boss: " .. cur.title, state = GREY .. "resets in " .. W.dur(left) .. "|r", hint = cur.hint }
    m.urgency = 0.7
    m.nowMode = "g"
  end
  for _, nd in ipairs(nodes) do
    nd.tip = { title = nd.title, lines = { nd.hint, nd.gate and (YELLOW .. nd.gate .. "|r") or nil,
      nd.state == "done" and (GREEN .. "Dead this week|r") or (GREY .. "Resets in " .. W.dur(left) .. "|r") } }
  end
end

function RD.model()
  local now = (GetTime and try(GetTime)) or 0
  if type(now) ~= "number" then now = 0 end
  if RD.m and now - RD.at < 25 and now >= RD.at then return RD.m end
  local ok, model = pcall(GO.Model)
  RD.m, RD.at = (ok and model or nil), now
  return RD.m
end
-- the runs (1,500 scored drops) apart from the goals: only the Raids list, a pinned goal and the dungeon
-- checklist need them, and they are kept for 10 minutes or until the background rebuild brings new ones
function RD.runs()
  local now = (GetTime and try(GetTime)) or 0
  if type(now) ~= "number" then now = 0 end
  if RD.rm and now - (RD.rmAt or -1000) < 600 then return RD.rm end
  local model = RD.model()
  if not model then return nil end
  local ok, rm = pcall(GO._runsModel, model)
  if ok and rm then RD.setRuns(rm) end
  return ok and rm or nil
end
function RD.setRuns(rm) RD.rm, RD.rmAt = rm, (GetTime and try(GetTime)) or 0 end
function RD.reset() RD.m, RD.at = nil, -100 end
function RD.price(id)
  local p = ns.AHPrice and try(ns.AHPrice, id)
  if type(p) == "number" and p > 0 then return p end
  local md = ClaudeCompanionMarketData
  local it = type(md) == "table" and type(md.items) == "table" and md.items[tostring(id)]
  local v = type(it) == "table" and tonumber(it.mkt) or nil
  return (v and v > 0) and v or nil
end
function RD.g(c) return comma(math.floor(c / 10000 + 0.5)) .. "g" end
function RD.coins(c) return (ns.Coins and try(ns.Coins, c)) or RD.g(c) end
function RD.clip(s, n)
  if type(s) ~= "string" then return nil end
  if #s <= n then return s end
  local cut = s:sub(1, n)
  local sp = cut:match("^(.*)%s%S*$")
  return (sp and #sp > n * 0.6 and sp or cut) .. "..."
end
function RD.owned(id)
  if not id then return false end
  return has(id) or GO._wornSet()[id] == true
end
-- "ready" or "ready in 1d 3h" for a spell with a long cooldown (the transmute). Nil when it cannot be read.
function RD.cooldown(spell)
  local ok, text = pcall(function()
    local start, dur
    if C_Spell and C_Spell.GetSpellCooldown then
      local cd = C_Spell.GetSpellCooldown(spell)
      if type(cd) == "table" then start, dur = cd.startTime, cd.duration end
    elseif GetSpellCooldown then
      start, dur = GetSpellCooldown(spell)
    end
    if type(start) ~= "number" or type(dur) ~= "number" then return nil end
    if dur <= 2 or start <= 0 then return GREEN .. "ready now|r" end
    local left = start + dur - GetTime()
    if left <= 0 then return GREEN .. "ready now|r" end
    return YELLOW .. "ready in " .. GO._W.dur(left) .. "|r"
  end)
  return ok and text or nil
end
-- your gold over the last two weeks (Ledger.lua's snapshots) against the target line
function RD.fundChart(cost, have)
  local l = ns.char and type(ns.char.ledger) == "table" and ns.char.ledger or nil
  local w = l and type(l.worth) == "table" and l.worth or {}
  local now = (time and try(time)) or 0
  local pts = {}
  for _, s in ipairs(w) do
    if type(s) == "table" and type(s.t) == "number" and type(s.gold) == "number" and s.t >= now - 14 * 86400 and s.gold > 0 then pts[#pts + 1] = { s.t, s.gold } end
  end
  if have and (#pts == 0 or pts[#pts][1] < now) then pts[#pts + 1] = { now, have } end
  if #pts < 2 then return nil end
  return { pts = pts, base = cost, up = true }
end
function RD.tab(name) return function() if ns.ShowTab then pcall(ns.ShowTab, name) end end end

-- the panel's Now list: mount fund, what to do next across your goals, this week's raids, how to make gold
-- rows are typed (k = "head", "card", "item", "boss", "raid", "stat", "toggles", "note"); UI.lua draws each kind.
-- the finished quests in your log
GO.HandIns = function()
  local out = {}
  for q, l in pairs(type(ns.logById) == "table" and ns.logById or {}) do
    if ready(q) then out[#out + 1] = (type(l) == "table" and (l.title or l.name)) or ("quest " .. tostring(q)) end
  end
  table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
  return out
end
GO.NowLines = function()
  local rows = {}
  local function add(o) rows[#rows + 1] = o; return o end
  local n = ns.notes and ns.notes()
  local model = RD.model()
  if not (n and model) then add({ k = "empty", t = "No plan loaded yet", sub = "Notes.lua did not load. Reinstall the addon or ask your assistant.", glyph = "lock" }) return rows end
  local gp = type(n.gold) == "table" and n.gold or {}
  local fundId = gp.goal or "GOLD-MOUNT"
  local fund
  for _, m in ipairs(model.all or {}) do if m.id == fundId then fund = m end end
  local have = try(GetMoney)
  if type(have) ~= "number" then have = nil end
  local cost = tonumber(gp.target) or 9000000
  -- finished quests in the log
  local handIn = GO.HandIns()
  local sig = ns.Signal and try(ns.Signal)
  local sk = type(sig) == "table" and sig.key or nil
  local list = {}
  for _, m in ipairs(model.goals or {}) do
    if m.now and not m.done and m.id ~= fundId and m.match ~= false then list[#list + 1] = m end
  end
  for i, m in ipairs(list) do m.__i = i end
  table.sort(list, function(a, b)
    local ua, ub = a.urgency or 0, b.urgency or 0
    if ua ~= ub then return ua > ub end
    return a.__i < b.__i
  end)
  -- what the Desk said at your last visit (not while the auction house is open: the Desk itself is there then)
  if ns.Desk and ns.Desk.LastVisit and not ns.Desk.open then
    local vis, age, old = nil, nil, nil
    local ok = pcall(function() vis, age, old = ns.Desk.LastVisit() end)
    if ok and vis then
      add({ k = "head", key = "visit", t = "From your last auction visit", count = #vis, right = (old and "from an old plan, " or "") .. (age < 5400 and (math.max(1, math.floor(age / 60 + 0.5)) .. " min ago") or (math.floor(age / 3600 + 0.5) .. " h ago")) })
      for _, v in ipairs(vis) do add({ k = "call", item = v.id, t = v.n, tag = v.k, x = v.x }) end
    end
  end
  local open = #list + (#handIn > 0 and 1 or 0)
  add({ k = "head", key = "next", t = "Do next", count = open > 7 and (math.min(#list, 7) .. " of " .. open) or open, right = "click a card to work on it" })
  if #handIn > 0 and sk ~= "handin" then
    add({ k = "card", badge = "check", state = "ready", over = "Hand in", t = #handIn .. " finished quest" .. (#handIn == 1 and "" or "s"), chip = "ready now", sub = table.concat(handIn, ", ") })
  end
  local top = model.nextUp
  for i = 1, math.min(#list, 7) do
    local m = list[i]
    local id = m.id
    -- the first one already stands in the big card above the tabs
    if not (top and m == top and sk == "goal") then
      add({ k = "card", n = i, over = tostring(m.short or m.t), t = tostring(m.now.title), chip = m.now.state, sub = m.now.hint, extra = m.now.extra,
        tip = { title = m.now.title, lines = { m.now.hint, m.now.extra, GREY .. "Click: show only this goal's steps in this panel.|r" } },
        click = function() if GO.Pin then GO.Pin(id) end end })
    end
  end
  if #list == 0 and #handIn == 0 then add({ k = "empty", t = "All clear", sub = "Nothing open. Add goals on the Goals page.", click = function() if GO.OpenPage then GO.OpenPage() end end }) end
  if #list > 7 then add({ k = "link", t = (#list - 7) .. " more on the Goals page", click = function() if GO.OpenPage then GO.OpenPage() end end }) end
  -- raids
  local left = GO._W.left()
  local any
  for _, m in ipairs(model.all or {}) do
    if m.kind == "raid" and m.on then
      if not any then add({ k = "head", key = "raids", t = "Raids this week", right = "reset in " .. GO._W.dur(left), click = RD.tab("raids") }); any = true end
      add({ k = "raid", t = tostring(m.t), n = m.count or 0, total = #(m.nodes or {}), nxt = (m.now and m.now.title) and (tostring(m.now.title):gsub("^Next boss: ", "")) or nil, done = m.done, click = RD.tab("raids") })
    end
  end
  -- gold
  local short = have and (cost - have)
  if (have and fund and not fund.done) or gp.plan or gp.sell then
    add({ k = "head", key = "gold", t = "Make gold", right = gp.asof and ("plan of " .. tostring(gp.asof)) or nil, click = RD.tab("econ") })
    if fund and fund.done and ns.Kit and ns.Kit.Rows then
      -- the mount is bought: the gold goes to raid nights now
      local ok, k = pcall(ns.Kit.Ready)
      if ok and k and k.total > 0 then
        add({ k = "stat", over = "Raid night kit", val = k.ready .. "", of = "of " .. k.total .. " stocked", rest = k.buy > 0 and (RD.g(k.buy) .. " to buy now") or (k.wait > 0 and "the rest is cheaper later") or nil,
          good = k.ready >= k.total and "ready for raid night" or nil, click = function() if ns.Ledger and ns.Ledger.OpenPage then ns.Ledger.OpenPage("raid") end end })
      end
    end
    if have and fund and not fund.done then
      add({ k = "stat", over = "Mount fund", val = RD.g(have), of = "of " .. RD.g(cost), rest = short > 0 and (RD.g(short) .. " to go") or nil, good = short <= 0 and "you can buy it now" or nil,
        chart = RD.fundChart(cost, have), click = RD.tab("econ") })
    end
    for _, s in ipairs(type(gp.sell) == "table" and gp.sell or {}) do
      local c = itemCount(s[1]) or 0
      local p = RD.price(s[1])
      if c >= (tonumber(s[3]) or 1) and p then
        add({ k = "item", item = s[1], tag = "Sell", tagk = "sell", t = c .. " " .. tostring(s[2]), src = GREEN .. "about " .. RD.coins(math.floor(c * p * 0.95)) .. " after the cut|r" })
      end
    end
    for i, e in ipairs(type(gp.plan) == "table" and gp.plan or {}) do
      local cd = e.spell and RD.cooldown(e.spell) or nil
      local p = e.id and RD.price(e.id) or nil
      add({ k = "card", n = i, t = tostring(e.t), chip = cd, est = e.est and tostring(e.est) or nil, sub = e.sub, extra = p and (GREY .. "Sells at about|r " .. RD.coins(p) .. GREY .. " each|r") or nil,
        tip = e.tip and { title = e.t, lines = e.tip } or nil })
    end
    add({ k = "note", t = "Gold per hour figures are players' claims. Prices: Data by Umbral Market, umbralmarket.com/forever" })
  end
  return rows
end
-- one line for the panel's NEXT text, and its parts for the big card
GO.NextLine = function()
  local model = RD.model()
  local m = model and model.nextUp
  if not (m and m.now) then return nil end
  return tostring(m.short or m.t) .. ": " .. tostring(m.now.title) .. (m.now.state and ("  " .. m.now.state) or ""),
    { over = tostring(m.short or m.t), t = tostring(m.now.title), chip = m.now.state, sub = m.now.hint, extra = m.now.extra, id = m.id }
end

-- what a boss drops that is worth something to you: the plan's tags first, then scored upgrades
function RD.forYou(rm, runKey, boss)
  local out = {}
  for _, r in ipairs(rm and rm.list or {}) do
    if r.key == runKey then
      for _, d in ipairs(r.drops or {}) do
        if d.boss == boss then out[#out + 1] = d end
      end
    end
  end
  return out
end
function RD.dropText(d)
  local nm = plainName(d.id)
  local up = d.up
  local e, s = up and up.main, up and up.off
  local g = ""
  if e and e.d and not e.pair and e.d >= 1 then g = " " .. GREEN .. "+" .. math.floor(e.d + 0.5) .. "|r"
  elseif s and s.d and not s.pair and s.d >= 1 then g = " " .. BLUE .. "+" .. math.floor(s.d + 0.5) .. " " .. (ns.P.Spec("off") or {}).unit .. "|r" end
  return (d.why and GOLD or WHITE) .. nm .. "|r" .. g
end
GO.RaidLines = function()
  local rows = {}
  local function add(o) rows[#rows + 1] = o; return o end
  local model = RD.model()
  local rm = model and RD.runs()
  if not model then add({ k = "empty", t = "No plan loaded yet", sub = "Notes.lua did not load. Reinstall the addon or ask your assistant.", glyph = "lock" }) return rows end
  local W = GO._W
  local left, at = W.left()
  local marks = RD.ui().raidMark
  local shown
  for _, m in ipairs(model.all or {}) do
    if m.kind == "raid" and m.on then
      shown = true
      local g = m.plan or {}
      add({ k = "head", key = "r" .. tostring(m.id), t = tostring(m.t), count = (m.count or 0) .. "/" .. #(m.nodes or {}), right = "resets in " .. W.dur(left) })
      add({ k = "pips", n = m.count or 0, total = #(m.nodes or {}) })
      if g.note then add({ k = "note", t = tostring(g.note) }) end
      local first = true
      for _, nd in ipairs(m.nodes or {}) do
        local key = RD.norm(nd.boss)
        local drops = RD.forYou(rm, g.run, nd.boss)
        local tip = { title = nd.title, lines = { nd.hint } }
        local want = {}
        for i, d in ipairs(drops) do
          local t = RD.dropText(d)
          if i <= 4 then want[#want + 1] = { id = d.id, tag = d.why and true or false } end
          tip.lines[#tip.lines + 1] = t .. (d.why and ("  " .. GREY .. tostring(d.why) .. "|r") or "")
        end
        tip.lines[#tip.lines + 1] = GREY .. "Click to tick or untick this boss for the week.|r"
        local open = not nd.done and not nd.gate
        add({ k = "boss", t = tostring(nd.title), dead = nd.done, gate = not nd.done and nd.gate or nil, want = want, nxt = open and first, tip = tip, click = function()
          local since = at - 604800
          if type(marks[key]) == "number" and marks[key] >= since then marks[key] = nil else marks[key] = (time and time()) or since end
          RD.reset()
          if ns.RedrawPanel then pcall(ns.RedrawPanel, true) end
        end })
        if open then first = false end
      end
    end
  end
  if not shown then add({ k = "empty", t = "No raid goals switched on", sub = "The Goal library on the Goals page has them.", glyph = "lock", click = function() if GO.OpenPage then GO.OpenPage() end end }) end
  add({ k = "head", key = "rq", t = "Raid quests and reputation" })
  local any
  for _, m in ipairs(model.all or {}) do
    if m.on and m.kind ~= "raid" and m.group == "RAIDS" then
      any = true
      local id = m.id
      local now = not m.done and m.now or nil
      add({ k = "card", over = tostring(m.t), right = m.right, t = m.done and "Done" or (now and tostring(now.title)) or "", state = m.done and "done" or nil, done = m.done, chip = now and now.state, sub = now and now.hint, extra = now and now.extra,
        tip = { title = m.t, lines = { now and now.title, now and now.hint, GREY .. "Click: show only this goal's steps in this panel.|r" } },
        click = function() if GO.Pin then GO.Pin(id) end end })
    end
  end
  if not any then add({ k = "note", t = "None switched on." }) end
  add({ k = "note", t = "A boss ticks itself when the game reports the kill or your lockout shows it. If one is missed, click it. Click a quest card to work on it." })
  return rows
end
-- the chase list: what the guides say is worth going after, per spec
GO.LootLines = function()
  local rows = {}
  local function add(o) rows[#rows + 1] = o; return o end
  local n = ns.notes and ns.notes()
  local c = n and type(n.chase) == "table" and n.chase or nil
  local K = ns.Kit
  if not c and not (K and (K.Of("main", "chase") or K.Of("off", "chase"))) then
    add({ k = "empty", t = "No loot list for " .. ns.P.Name("main") .. " yet", glyph = "lock" })
    add({ k = "note", t = "Ask your assistant for one: a class pack (Class_*.lua) or `chase` and `slots` in Profile.lua. AGENTS.md has the format. Hover any item meanwhile: its tooltip says what it is worth to you." })
    return rows
  end
  if K then
    add({ k = "toggles", a = ns.P.Toggles(), acur = K.Spec(), apick = function(v) K.Set(v) end,
      b = { { "bis", "BiS" }, { "budget", "Budget" } }, bcur = K.Tier(), bpick = function(v) K.Set(nil, v) end })
  end
  for _, sec in ipairs(K and try(K.Chase, c) or c) do
    local got, total, first = 0, 0, true
    local body = {}
    for _, it in ipairs(type(sec.items) == "table" and sec.items or {}) do
      local own = RD.owned(it[1])
      total = total + 1
      if own then got = got + 1 end
      local src, pct = tostring(it[4] or ""), nil
      local a, b = src:match("^(.-)%s*%(about (%d+%%)%)$")
      if a then src, pct = a, b end
      body[#body + 1] = { k = "item", item = it[1], tag = tostring(it[3]), t = tostring(it[2]), src = src, pct = pct, own = own, top = not own and first, sub = not own and it[5] or nil }
      if not own then first = false end
    end
    add({ k = "head", key = "loot" .. tostring(sec.t), t = titleCase(tostring(sec.t)), count = got .. "/" .. total, frac = total > 0 and got / total or 0 })
    if sec.note then add({ k = "note", t = tostring(sec.note) }) end
    for _, b in ipairs(body) do rows[#rows + 1] = b end
  end
  if c and c.src then add({ k = "note", t = tostring(c.src) }) end
  return rows
end
end
pcall(function()
  local f = CreateFrame("Frame")
  f:RegisterEvent("PLAYER_LOGIN")
  for _, e in ipairs({ "START_LOOT_ROLL", "LOOT_OPENED", "QUEST_LOG_UPDATE", "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "QUEST_TURNED_IN" }) do pcall(f.RegisterEvent, f, e) end
  f:SetScript("OnEvent", function(_, e, a1)
    if e == "PLAYER_LOGIN" then
      pcall(GO.TooltipHook)
      if C_Timer and C_Timer.NewTicker then
        C_Timer.After(15, function() pcall(GO._forYouTick) end)
        C_Timer.NewTicker(60, function() pcall(GO._forYouTick) end)
      end
    elseif e == "START_LOOT_ROLL" or e == "LOOT_OPENED" then
      if GO._onLoot then pcall(GO._onLoot, e, a1) end
    elseif GO._dirty then GO._dirty()
    end
  end)
end)
