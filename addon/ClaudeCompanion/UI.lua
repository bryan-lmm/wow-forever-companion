-- Claude Companion: the panel, the minimap button, alerts, the gear and prep tabs and the instant snapshot.
-- The game reads Notes.lua only when the UI loads, so a new plan from your assistant appears after /reload
-- (right-click the star). Everything shown here then updates live from the game's own state.

local ADDON, ns = ...
local R = ns.Route
local notes = ns.notes

local PREFIX = "|cffd97757Companion|r: "
local ICON = "Interface\\AddOns\\" .. ADDON .. "\\icon"
local WIDTH, HEIGHT = 440, 568
local S = ns.Skin
local max, min, floor = math.max, math.min, math.floor
local panel, scroll, child
local fundStatus
local mode = "now" -- "now", "raids", "loot", "goals"; "econ" only as the fallback when the Gold page cannot open
local LEDGER_PAGE = { econ = "stats", market = "market", herbs = "herbs", alch = "alch", kit = "raid" }
local expandSpare, expandLog = false, false
local lastDrawn

-- Some names and tooltip lines come back as "secret" values that an addon may hold but not read.
-- Returns the string only when it is an ordinary one.
local function plainStr(v)
  if v == nil then return nil end
  if issecretvalue and issecretvalue(v) then return nil end
  if type(v) ~= "string" then return nil end
  return v
end

local function solid(tex, r, g, b, a)
  if tex.SetColorTexture then tex:SetColorTexture(r, g, b, a) else tex:SetTexture(r, g, b, a) end
end

local function age(t)
  if not t or t == 0 then return "never" end
  local d = time() - t
  if d < 90 then return "just now" end
  if d < 5400 then return math.floor(d / 60 + 0.5) .. " min ago" end
  if d < 172800 then return math.floor(d / 3600 + 0.5) .. " h ago" end
  return math.floor(d / 86400 + 0.5) .. " days ago"
end

local function ui()
  if not ns.db then return {} end
  ns.db.ui = ns.db.ui or {}
  return ns.db.ui
end

local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

------------------------------------------------------------------------
-- Gear: scores the dungeon loot on this route against what you wear, with the game's own item stats.
------------------------------------------------------------------------
local G = { cache = {}, unloaded = 0, passes = 0 }
ns.Gear = G

local SLOT_OF = {
  INVTYPE_HEAD = "Head", INVTYPE_NECK = "Neck", INVTYPE_SHOULDER = "Shoulder", INVTYPE_CLOAK = "Back",
  INVTYPE_CHEST = "Chest", INVTYPE_ROBE = "Chest", INVTYPE_WRIST = "Wrist", INVTYPE_HAND = "Hands",
  INVTYPE_WAIST = "Waist", INVTYPE_LEGS = "Legs", INVTYPE_FEET = "Feet", INVTYPE_FINGER = "Finger",
  INVTYPE_TRINKET = "Trinket", INVTYPE_2HWEAPON = "Weapon", INVTYPE_WEAPON = "Weapon",
  INVTYPE_WEAPONMAINHAND = "Weapon", INVTYPE_WEAPONOFFHAND = "OffHand", INVTYPE_SHIELD = "OffHand",
  INVTYPE_HOLDABLE = "OffHand", INVTYPE_RELIC = "Relic",
  INVTYPE_RANGED = "Relic", INVTYPE_RANGEDRIGHT = "Relic", INVTYPE_THROWN = "Relic", -- one slot for all of them (18)
}
local INV = {
  Head = { 1 }, Neck = { 2 }, Shoulder = { 3 }, Back = { 15 }, Chest = { 5 }, Wrist = { 9 }, Hands = { 10 },
  Waist = { 6 }, Legs = { 7 }, Feet = { 8 }, Finger = { 11, 12 }, Trinket = { 13, 14 }, Weapon = { 16 },
  OffHand = { 17 }, Relic = { 18 },
}
local SLOT_ORDER = { "Weapon", "OffHand", "Head", "Neck", "Shoulder", "Back", "Chest", "Wrist", "Hands", "Waist",
  "Legs", "Feet", "Finger", "Trinket", "Relic" }
local SLOT_LABEL = { OffHand = "Off hand", Finger = "Rings", Trinket = "Trinkets" }
setmetatable(SLOT_LABEL, { __index = function(_, k) if k == "Relic" then return ns.P.RangedLabel() end end })

local function getItemInfo(x)
  local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not fn then return nil end
  return fn(x)
end
local function getItemStats(link)
  local fn = (C_Item and C_Item.GetItemStats) or GetItemStats
  if not fn then return nil end
  local ok, t = pcall(fn, link)
  if ok and type(t) == "table" then return t end
  return nil
end
G.HasStats = function() return ((C_Item and C_Item.GetItemStats) or GetItemStats) ~= nil end

local function ratingFactor(g)
  local lvl = UnitLevel and UnitLevel("player") or 60
  local curve = g.curve or {}
  local prev
  for _, p in ipairs(curve) do
    if lvl <= p[1] then
      if not prev then return p[2] end
      return prev[2] + (p[2] - prev[2]) * (lvl - prev[1]) / (p[1] - prev[1])
    end
    prev = p
  end
  return prev and prev[2] or 1
end

-- score, info for an item link or "item:ID". nil while the client has not loaded the item.
-- a score never changes for the same link and level, so it is worked out once and kept
G.memo = {}
function G.Memo(kind, link, fn)
  local lvl = UnitLevel and UnitLevel("player") or 60
  if G.memoLvl ~= lvl then G.memo, G.memoLvl = {}, lvl end
  local k = kind .. tostring(link)
  local c = G.memo[k]
  if c then return c[1], c[2] end
  local s, info, loaded = fn(link)
  if s and loaded then G.memo[k] = { s, info } end
  return s, info
end
function G.Score(link) return G.Memo("e", link, G.ScoreRaw) end
function G.ScoreRaw(link) return G.SpecRaw(link, "main") end
-- the score for one of your two sets ("main" or "off"), with that spec's weights (Profile.lua, or the preset in Classes.lua)
function G.ScoreSpec(link, spec)
  if spec ~= "off" then return G.Score(link) end
  return G.Memo("r", link, function(l) return G.SpecRaw(l, "off") end)
end
function G.SpecRaw(link, key)
  local sp = ns.P.Spec(key)
  if not sp then return nil end
  local name, ilink, quality, _, reqLevel, _, _, _, equipLoc, _, _, classID, subClassID = getItemInfo(link)
  if not name then return nil end
  local read = getItemStats(ilink or link)
  local stats = read or {}
  local f = ratingFactor(notes() and notes().gear or {})
  local total = 0
  for k, v in pairs(stats) do
    local w = sp.weights[k]
    if type(w) == "number" and type(v) == "number" then
      if k:find("_RATING_", 1, true) then w = w * f end
      total = total + v * w
    end
  end
  local dps = stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT
  if dps and classID == 2 then
    local ranged = equipLoc == "INVTYPE_RANGED" or equipLoc == "INVTYPE_RANGEDRIGHT" or equipLoc == "INVTYPE_THROWN"
    total = total + dps * ((ranged and sp.rdps or not ranged and sp.dps) or 0)
  end
  return total, { name = name, link = ilink, req = reqLevel, loc = equipLoc, classID = classID, sub = subClassID, quality = quality }, read ~= nil
end
local function usable(info)
  if not SLOT_OF[info.loc or ""] then return false end
  return ns.P.CanUse(info.classID, info.sub, info.loc)
end

-- How much better an item is than your current piece, for each of your two sets. nil while the item loads.
-- returns { main = { d = delta, vs = name, best = score of yours } or false (cannot use), off = same, false without an off set }
G.MIN_UP = 5 -- smaller gains (points of the spec's own unit) are not worth a run
function G.Upgrade(id)
  local link = "item:" .. id
  local _, info = G.ScoreSpec(link, "main")
  if not info then return nil end
  local no = { main = false, off = false, info = info }
  if not usable(info) then return no end
  local loc = info.loc
  if loc == "INVTYPE_WEAPONOFFHAND" then -- an off-hand weapon needs Dual Wield (spell 674)
    local ok, dw = pcall(IsPlayerSpell or IsSpellKnown or function() return false end, 674)
    if not (ok and dw) then return no end
  end
  local out = { main = false, off = false, info = info }
  for _, key in ipairs(ns.P.Keys()) do
    local sp = ns.P.Spec(key)
    local mine = G.ScoreSpec(link, key)
    local fights = sp.role == "melee" or sp.role == "ranged"
    -- the slots it competes for; both = it replaces what you hold in both hands together
    local invs, both = INV[SLOT_OF[loc] or ""], false
    local worn2H = false
    do
      local mh = ns.SpecLink(key, 16)
      local mi = mh and select(2, G.ScoreSpec(mh, key))
      worn2H = mi and mi.loc == "INVTYPE_2HWEAPON" and (mi.name or "two-hander") or false
    end
    if loc == "INVTYPE_2HWEAPON" then invs, both = { 16, 17 }, true
    elseif loc == "INVTYPE_SHIELD" or loc == "INVTYPE_HOLDABLE" then if fights and sp.set ~= "shield" then invs = nil end
    elseif loc == "INVTYPE_WEAPON" and sp.dual and not worn2H then invs = { 16, 17 }
    elseif (loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONMAINHAND") and fights and not sp.dual then invs, both = { 16, 17 }, true
    end
    if invs and mine then
      local base, vs, vl
      if both then base = 0 end
      for _, inv in ipairs(invs) do
        local l = ns.SpecLink(key, inv)
        local sc, inf = 0, nil
        if l then
          sc, inf = G.ScoreSpec(l, key)
          if not sc then return nil end -- your own piece is still loading
        end
        if both then
          base = base + sc
          if inv == 16 and l then vs, vl = inf and inf.name, l end
        elseif not base or sc < base then base, vs, vl = sc, inf and inf.name or "empty slot", l end
      end
      out[key] = { d = math.floor(mine - (base or 0) + 0.5), vs = vs or "empty slot", best = base or 0, link = vl, id = vl and tonumber(tostring(vl):match("item:(%d+)")) or nil }
      -- a shield or off-hand next to a two-hander: it only works with a one-hander as well, so no honest number
      if SLOT_OF[loc] == "OffHand" and not vl and worn2H then out[key].pair = worn2H end
    end
  end
  return out
end
-- the gain an item is to you, best set first: "+12 AP Fury, +30 heal Holy"; "" when it is no upgrade
function G.GainText(up)
  local b = {}
  for _, key in ipairs(ns.P.Keys()) do
    local u, sp = up and up[key], ns.P.Spec(key)
    if u and u.d and not u.pair and u.d > 0 then b[#b + 1] = "+" .. u.d .. " " .. sp.unit .. (ns.P.HasOff() and (" " .. sp.short) or "") end
  end
  return table.concat(b, ", ")
end

local function equipped(slot)
  local link
  if ns.GearLink then link = ns.GearLink(slot) else link = GetInventoryItemLink and GetInventoryItemLink("player", slot) end
  if not link then return 0, nil end
  local s, info = G.Score(link)
  if not s then return 0, { name = link:match("%[(.-)%]") or "?", link = link, loading = true } end
  return s, info
end

-- Works out, per slot, what you wear and the best upgrades among the route's dungeon loot.
function G.Compute()
  local n = notes()
  local g = n and n.gear
  local out = { slots = {}, unloaded = 0, total = 0, delta = {} }
  if not g or not g.items then return out end
  -- what is worn
  local base, worn = {}, {}
  for _, slot in ipairs(SLOT_ORDER) do
    local ids = INV[slot]
    local low, names
    for _, inv in ipairs(ids) do
      local s, info = equipped(inv)
      names = (names and (names .. ", ") or "") .. (info and info.name or "empty")
      if not low or s < low then low = s end
    end
    base[slot], worn[slot] = low or 0, names or "empty"
  end
  local mhScore, mhInfo = equipped(16)
  local ohScore = equipped(17)
  local twoHand = mhInfo and mhInfo.loc == "INVTYPE_2HWEAPON"
  base.Weapon = mhScore + ohScore
  if twoHand then worn.OffHand = nil end
  -- candidates
  local requested = 0
  local cand = {}
  for _, it in ipairs(g.items) do
    out.total = out.total + 1
    local c = G.cache[it.id]
    if not c then
      local s, info = G.Score("item:" .. it.id)
      if s then
        c = { s = s, info = info }
        G.cache[it.id] = c
      else
        out.unloaded = out.unloaded + 1
        if requested < 40 and C_Item and C_Item.RequestLoadItemDataByID then
          requested = requested + 1
          pcall(C_Item.RequestLoadItemDataByID, it.id)
        end
      end
    end
    if c and usable(c.info) then
      local slot = SLOT_OF[c.info.loc]
      local s = c.s
      if slot == "Weapon" and c.info.loc ~= "INVTYPE_2HWEAPON" and not twoHand then s = s + ohScore end
      local delta = s - (base[slot] or 0)
      if not (slot == "OffHand" and twoHand) then out.delta[it.id] = delta end
      if delta > 0.5 and not (slot == "OffHand" and twoHand) then
        cand[slot] = cand[slot] or {}
        table.insert(cand[slot], { id = it.id, delta = delta, name = c.info.name, req = c.info.req, src = it.src, boss = it.boss, loc = c.info.loc, q = it.q })
      end
    end
  end
  for _, slot in ipairs(SLOT_ORDER) do
    local list = cand[slot] or {}
    table.sort(list, function(a, b) return a.delta > b.delta end)
    out.slots[slot] = { worn = worn[slot], base = base[slot], ups = list }
  end
  out.twoHand = twoHand
  G.last, G.unloaded = out, out.unloaded
  return out
end

-- How much better than what you wear is this item? nil while unknown (not loaded, or not wearable).
function G.Delta(id)
  if not G.HasStats() then return nil end
  local res = G.last or G.Compute()
  return res.delta[id]
end

-- The reward choices of a quest, best for you first: { { id=, delta= }, ... }
function G.Rewards(q)
  local n = notes()
  local qi = n and n.qi and n.qi[q]
  local out = {}
  for _, id in ipairs(qi and qi.rw or {}) do out[#out + 1] = { id = id, delta = G.Delta(id) } end
  table.sort(out, function(a, b) return (a.delta or -1e9) > (b.delta or -1e9) end)
  return out
end

-- An item as the game shows it: icon and quality-coloured link. Plain name until the client has loaded it.
local function itemName(id)
  local name, link, _, _, _, _, _, _, _, icon = getItemInfo("item:" .. id)
  if name then
    return (icon and ("|T" .. icon .. ":14:14:0:0|t ") or "") .. (link or name)
  end
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  local n = notes()
  for _, it in ipairs(n and n.gear and n.gear.items or {}) do if it.id == id then return "|cffcccccc" .. it.n .. "|r" end end
  return "item " .. id
end

local function rewardText(r)
  if r.delta and r.delta > 0.5 then return itemName(r.id) .. (" |cff66dd66+%d|r"):format(math.floor(r.delta + 0.5)) end
  if r.delta then return itemName(r.id) .. " |cffa89d8ano upgrade|r" end
  return itemName(r.id)
end

------------------------------------------------------------------------
-- Rows
------------------------------------------------------------------------
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t "
local CROSS = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:12:12|t "
local KIND = { turnin = "Turn in", accept = "Accept", ["do"] = "Complete", travel = "", hearth = "", note = "" }
-- The game's own markers: yellow ! to accept, yellow ? to turn in, swords for an objective, wing for travel.
local function tex(path) return "|TInterface\\GossipFrame\\" .. path .. ":14:14:0:0|t " end
local KIND_ICON = { accept = tex("AvailableQuestIcon"), turnin = tex("ActiveQuestIcon"), ["do"] = tex("BattleMasterGossipIcon"),
  travel = tex("TaxiGossipIcon"), hearth = tex("BinderGossipIcon"), note = "" }
local function tagColor(tag) return (tag:find("key", 1, true) or tag:find("attune", 1, true)) and "|cffff9040" or "|cffc59bff" end
local function qinfo(q)
  local n = notes()
  return q and n and n.qi and n.qi[q] or nil
end
local function kxp(v)
  if not v then return "?" end
  if v >= 1000 then return math.floor(v / 1000 + 0.5) .. "k" end
  return tostring(v)
end

-- the panel's list, drawn as cards on a Skin surface. line.k picks the shape (Goals.lua lists them); a line
-- with only `text` still draws as a plain paragraph.
local BODYW = WIDTH - 32
local bodyKit, topKit, panelWin
local function tipFn(tip)
  if not tip then return nil end
  return function(tt)
    tt:AddLine(tostring(tip.title or ""), S.c.gold[1], S.c.gold[2], S.c.gold[3], true)
    for i = 1, 14 do local l = type(tip.lines) == "table" and tip.lines[i]; if l then tt:AddLine(tostring(l), 0.92, 0.88, 0.80, true) end end
  end
end
local DRAW = {}
function DRAW.head(K, o, y, W)
  local fold = o.key and (ui().fold or {})[o.key] and true or false
  local click = o.key and function(button)
    if button == "RightButton" and o.click then o.click() return end
    local u = ui(); u.fold = u.fold or {}; u.fold[o.key] = not u.fold[o.key] or nil
    lastDrawn = nil; ns.RedrawPanel(true)
  end or o.click
  y = y + (y > 4 and 6 or 0)
  local isFold = nil
  if o.key then isFold = fold end
  local ex, rx = K:bar(0, y, W, o.t, { h = 24, count = o.count, right = o.right, fold = isFold, click = click })
  if o.frac then K:progress(rx - 84, y + 8, 80, 8, o.frac) end
  return 30, fold
end
function DRAW.card(K, o, y, W)
  local c = S.c
  local label, kind, st = S.State(o.chip)
  st = o.state or st
  if st == "done" then kind = "done" end
  local tx = (o.n or o.badge) and 36 or 14
  local long = label and #label > 26
  local h = 8
  local chipW = 0
  if label and not long then chipW = K:chip(W - 8, y + 7, label, kind, { right = true }) end
  local l1 = 0
  if o.over then
    local f = K:t(tx, y + 15, tostring(o.over):upper(), "cap", { c = o.done and c.ash or c.gold })
    if o.right then K:t(tx + S.Width(f) + 8, y + 15, o.right, "numS", { c = c.sand }) end
    h = h + 15; l1 = 15
  end
  local wT = W - tx - 10 - ((l1 == 0) and chipW + 6 or 0)
  K:t(tx, y + h + 8, o.t, "name", { w = wT, c = o.done and c.ash or nil })
  h = h + 17
  if o.est then K:t(tx, y + h + 7, o.est, "numB", { c = c.ready, w = W - tx - 12 }); h = h + 16 end
  if long then K:t(tx, y + h + 7, label, "nameS", { c = kind == "wait" and c.ember or c.sand, w = W - tx - 12 }); h = h + 15 end
  if o.sub then local _, sh = K:para(tx, y + h, W - tx - 12, o.sub, "body", { lines = 2 }); h = h + min(sh, 28) + 2 end
  if o.extra then local _, sh = K:para(tx, y + h, W - tx - 12, o.extra, "body", { lines = 2, c = c.cream }); h = h + min(sh, 28) + 2 end
  h = h + 6
  K:card(0, y, W, h, st)
  if o.badge or o.n then K:badge(11, y + 8, o.badge or o.n, false, 18) end
  if o.click or o.tip or o.sub then K:hit(0, y, W, h, o.click, tipFn(o.tip) or (o.sub and tipFn({ title = o.t, lines = { o.sub, o.extra } }))) end
  return h + 5
end
function DRAW.item(K, o, y, W)
  local c = S.c
  local name, q, ic = S.Item(o.item, o.t)
  local h = 44
  local tx = 52
  local right = W - 10
  local cw = 0
  if o.pct then K:t(right, y + 14, o.pct, "numB", { align = "RIGHT", c = c.cream }); cw = 42 end
  if o.top then cw = cw + 6 + K:chip(right - cw, y + 6, "TOP PICK", "gold", { right = true }) end
  if o.own then cw = cw + 6 + K:chip(right - cw, y + 6, "HAVE", "done", { right = true }) end
  local tw = K:chip(tx, y + 6, tostring(o.tag or ""):upper(), o.tagk) + 6
  K:t(tx + tw, y + 14, o.own and (S.h.ash .. (o.t or name) .. "|r") or S.QName(o.t or name, q or 4), "name", { w = right - cw - tx - tw })
  K:t(tx, y + 31, o.src, "body", { w = right - tx, c = o.own and c.ash or c.sand })
  if o.sub then local _, sh = K:para(tx, y + 39, right - tx, o.sub, "foot", { lines = 2 }); h = 41 + min(sh, 26) + 5 end
  K:card(0, y, W, h, o.top and "gold" or nil)
  K:icon(11, y + 7, 32, ic, { q = q or 4, dim = o.own })
  K:hit(0, y, W, h, nil, S.ItemTip(o.item), nil, { item = o.item })
  return h + 4
end
function DRAW.boss(K, o, y, W, i)
  local c = S.c
  K:zebra(0, y, W, 26, i)
  K:glyph(o.dead and "check" or o.gate and "lock" or "skull", 9, y + 6, 14, o.dead and c.done or o.gate and c.ash or c.cream)
  local f = K:t(32, y + 13, o.t, "name", { c = o.dead and c.ash or c.cream })
  local x = W - 8
  for j = #(o.want or {}), 1, -1 do
    local d = o.want[j]
    local _, q, ic = S.Item(d.id)
    x = x - 21
    K:icon(x, y + 3, 20, ic, { q = q or 4, dim = o.dead, item = d.id })
    x = x - 3
  end
  if o.nxt then K:chip(x - 4, y + 5, "NEXT", "gold", { right = true })
  elseif o.gate then K:t(x - 4, y + 13, o.gate, "foot", { align = "RIGHT", c = c.ember })
  elseif o.dead then K:chip(x - 4, y + 5, "DEAD", "done", { right = true }) end
  K:hit(0, y, W, 26, o.click, tipFn(o.tip))
  return 26
end
function DRAW.raid(K, o, y, W)
  local c = S.c
  K:card(0, y, W, 40, o.done and "done" or nil)
  K:t(14, y + 13, o.t, "name")
  K:t(W - 12, y + 13, o.n .. "/" .. o.total, "numB", { align = "RIGHT" })
  if o.nxt then K:t(W - 46, y + 13, S.h.ash .. "next|r  " .. o.nxt, "body", { align = "RIGHT", c = c.cream }) end
  local s = min(22, floor((W - 28) / max(1, o.total)) - 2)
  for i = 1, o.total do K:progress(14 + (i - 1) * ((W - 26) / o.total), y + 24, (W - 26) / o.total - 3, 8, i <= o.n and 1 or 0) end
  K:hit(0, y, W, 40, o.click, function(tt) tt:AddLine(o.t, 1, 0.82, 0.3); tt:AddLine("Click: the boss list on the Raids tab.", 0.9, 0.9, 0.85) end)
  return 45
end
function DRAW.pips(K, o, y, W)
  local w = W / o.total
  for i = 1, o.total do K:progress((i - 1) * w, y, w - 3, 8, i <= o.n and 1 or 0) end
  return 13
end
-- one call from the last auction visit: chip, icon, name, and what it said
function DRAW.call(K, o, y, W, i)
  local c = S.c
  local kind = ({ BUY = "buy", SELL = "sell", HOLD = "hold", SNIPE = "snipe", RELIST = "wait", LISTED = "hold", KIT = "done", ["LIST NOW"] = "sell" })[o.tag] or "hold"
  local name, q, ic = S.Item(o.item, o.t)
  local x = o.x:gsub("^%u+[,:]?%s*", "", 1)
  if o.tag == "LIST NOW" then x = o.x end
  K:zebra(0, y, W, 26, i)
  local cw = K:chip(8, y + 5, o.tag, kind, { w = 58 })
  K:icon(74, y + 3, 20, ic, { q = q })
  local f = K:t(101, y + 13, S.QName(o.t or name, q), "name", { w = 150 })
  K:t(260, y + 13, x, "body", { w = W - 268 })
  K:hit(0, y, W, 26, nil, function(tt) tt:AddLine(o.t, 1, 0.82, 0.3); tt:AddLine(o.x, 0.9, 0.9, 0.85, true); tt:AddLine("From the Desk when the auction house closed. Prices move: open it again before you act.", 0.6, 0.6, 0.6, true) end, "row", { item = o.item })
  return 26
end
function DRAW.stat(K, o, y, W)
  local c = S.c
  local h = o.chart and 104 or 40
  K:card(0, y, W, h)
  K:t(14, y + 15, o.over:upper(), "cap", { c = c.gold })
  local f = K:t(14, y + 33, o.val, "bigS")
  local x = 14 + S.Width(f) + 7
  local g = K:t(x, y + 34, o.of, "body")
  K:t(W - 14, y + 33, o.rest or o.good, "numB", { align = "RIGHT", c = o.good and c.ready or c.ember })
  if o.chart then
    K:plate(12, y + 47, W - 24, 48)
    S.Spark(K, 14, y + 49, W - 28, 44, o.chart.pts, o.chart.up and c.ready or c.urgent)
  end
  K:hit(0, y, W, h, o.click, function(tt) tt:AddLine(o.over, 1, 0.82, 0.3); tt:AddLine("Your gold over the last two weeks. Click: the Gold window.", 0.9, 0.9, 0.85, true) end)
  return h + 5
end
function DRAW.toggles(K, o, y, W)
  K:toggles(1, y + 2, o.a, o.acur, o.apick, { h = 22 })
  K:toggles(W - 1, y + 2, o.b, o.bcur, o.bpick, { h = 22, right = true })
  return 30
end
function DRAW.note(K, o, y, W)
  local _, h = K:para(6, y + 1, W - 12, S.Plain(o.t), "foot")
  return h + 7
end
function DRAW.link(K, o, y, W)
  K:button(W / 2 - 100, y, 200, 24, o.t, o.click)
  return 30
end
function DRAW.empty(K, o, y, W)
  K:empty(0, y, W, o.t, o.sub, o.glyph, 58)
  if o.click then K:hit(0, y, W, 58, o.click) end
  return 64
end
-- old style text rows (the route lists, a pinned goal's fallback)
function DRAW.text(K, o, y, W)
  if (o.text or ""):gsub("%s", "") == "" then return 6 end
  local x = 6
  if o.icon then local _, q, ic = S.Item(o.item); K:icon(6, y + 1, 20, ic, { q = q }); x = 32 end
  local _, h = K:para(x, y + 2, W - x - 6, o.text, "body", { c = S.c.cream })
  h = max(h + 4, 16)
  if o.click or o.tip or o.item then K:hit(0, y, W, h, o.click, o.item and S.ItemTip(o.item) or tipFn(o.tip), nil, { item = o.item }) end
  if o.chart then K:plate(6, y + h, W - 12, 48); S.Spark(K, 8, y + h + 2, W - 16, 44, o.chart.pts or {}, o.chart.up and S.c.ready or S.c.urgent); h = h + 54 end
  return h
end

local function layout(lines)
  local K = bodyKit
  K:reset()
  local y, hidden, zi = 1, false, 0
  for _, o in ipairs(lines) do
    local k = o.k or "text"
    if k == "head" or not hidden then
      zi = zi + 1
      if y > 9000 then break end
      local h, fold = (DRAW[k] or DRAW.text)(K, o, y, BODYW, zi)
      if k == "head" then hidden = fold end
      y = y + h
    end
  end
  K:done()
  child:SetHeight(max(y + 4, 10))
  return nil, y + 4
end
-- the thin bar beside the list
local function syncThumb()
  if not (panel and panel.thumb) then return end
  local view, total = scroll:GetHeight() or 0, child:GetHeight() or 0
  if total <= view + 2 then panel.thumb:Hide(); panel.track:Hide() return end
  local h = max(24, view * view / total)
  panel.track:Show(); panel.thumb:Show()
  panel.thumb:SetHeight(h)
  panel.thumb:ClearAllPoints()
  panel.thumb:SetPoint("TOP", panel.track, "TOP", 0, -(view - h) * min(1, (scroll:GetVerticalScroll() or 0) / max(1, total - view)))
end
local STILL = { now = "wolf", raids = "wartable", loot = "axes" }
local MODE_TITLE = { now = "What to do now", raids = "Raids", loot = "Loot to chase" }
local LAUNCH = { { "econ", "Gold", "Interface\\Icons\\INV_Misc_Coin_01", "Gold window: profits, stock, market and your professions" }, { "kit", "Raid night", "Interface\\Icons\\INV_Helmet_08", "Raid night: buffs, shopping list, buy now or wait" },
  { "goals", "Goals", "Interface\\Icons\\Spell_Nature_BloodLust", "The Goals page: every goal, run and shopping list" }, { "plan", "Plan", "Interface\\Icons\\INV_Scroll_03", "The market plan and last night's scorecard" } }
-- the part above and below the list: the NEXT card, the tabs, the mount fund
local function drawTop(nxt)
  local K, c = topKit, S.c
  K:reset()
  local x, y, w, h = 13, 73, WIDTH - 26, 68
  if nxt then
    K:hero(x, y, w, h, { pulse = true })
    K:badge(x + 10, y + 9, "bolt", true, 20)
    local f = K:t(x + 38, y + 14, nxt.label or "DO THIS NOW", "cap", { c = c.storm })
    local ox = x + 38 + S.Width(f) + 8
    local label, kind = S.State(nxt.chip)
    local cw = 0
    if label and #label <= 30 then cw = K:chip(x + w - 9, y + 7, label, kind, { right = true }) end
    if nxt.over then K:t(ox, y + 14, nxt.over:upper(), "cap", { c = c.gold, w = x + w - 14 - cw - ox }) end
    K:t(x + 38, y + 33, nxt.t, "hero", { w = w - 50 })
    if nxt.sub then K:t(x + 38, y + 53, S.Plain(nxt.sub), "body", { w = w - 50 }) end
    K:hit(x, y, w, h, nxt.click, tipFn({ title = nxt.t, lines = { nxt.sub, nxt.extra, S.h.ash .. (nxt.hint or "Click: back to the overview.") .. "|r" } }))
  else
    K:hero(x, y, w, h, { calm = true })
    K:glyph("check", x + 16, y + 22, 24, c.ready)
    K:t(x + 54, y + 25, "All clear", "hero")
    K:t(x + 54, y + 45, "Nothing on your goals needs you right now.", "body")
  end
  -- tabs for this panel, buttons for the other windows
  local ty = 174
  K:tabs(x, ty, { { "now", "Now" }, { "raids", "Raids" }, { "loot", "Loot" } }, mode, function(k) panel.go(k) end, { w = 50, h = 25 })
  local bx = x + 158
  local bw = { 54, 84, 58, 54 }
  for i, l in ipairs(LAUNCH) do if l[1] ~= "plan" or ns.HasPlan then
    K:button(bx, ty - 25, bw[i], 23, l[2], function() panel.go(l[1]) end, { icon = l[3], tip = function(tt) tt:AddLine(l[4], 1, 0.82, 0.3, true) end })
    bx = bx + bw[i] + 2
  end end
  K:rect(x, ty, w, 1.5, c.bronze, "ARTWORK", 0)
  K:rect(x, ty + 1.5, w, 1, c.black, "ARTWORK", 0, 0.8)
  -- raid night: your kit, the switch, this week's bosses
  do
    local fy = HEIGHT - 52
    local ok, k = pcall(function() return ns.Kit.Ready() end)
    local gold = floor(((GetMoney and tonumber(GetMoney())) or 0) / 10000) .. "g"
    if not (ok and k and k.total > 0) then
      K:card(x, fy, w, 42)
      K:t(x + 12, fy + 21, "YOU HAVE", "cap", { c = c.gold }); K:t(x + w - 12, fy + 21, gold, "numB", { align = "RIGHT" })
    else
      local tonight, full = ns.Kit.Tonight(), k.ready >= k.total
      K:card(x, fy, w, 42, tonight and "wait" or full and "ready" or nil)
      K:hit(x, fy, w, 42, function() panel.go("kit") end, function(tt)
        tt:AddLine("Raid night", 1, 0.82, 0.3)
        tt:AddLine("Kit in bags: what one raid night of your chosen list needs, counted in your bags and bank.", 0.92, 0.88, 0.8, true)
        tt:AddLine("Click: the shopping list with prices.", 0.6, 0.6, 0.6, true)
      end)
      local f = K:t(x + 12, fy + 13, "RAID NIGHT", "cap", { c = c.gold })
      local s = full and "|cff6fd36bKit complete|r" or ("Kit in bags |cffffffff" .. k.ready .. "|r of " .. k.total .. (k.buy >= 10000 and ("|cff8e8574,|r |cffff9a3c" .. floor(k.buy / 10000 + 0.5) .. "g to buy|r") or k.nScan > 0 and "|cff8e8574, scan first|r" or ""))
      K:t(x + 20 + S.Width(f), fy + 13, s, "num")
      K:button(x + w - 134, fy + 3, 128, 20, "Raiding tonight: " .. (tonight and "yes" or "no"), function() ns.Kit.SetTonight(not ns.Kit.Tonight()) end,
        { lc = tonight and c.ember or c.sand, tip = function(tt) tt:AddLine("Raiding tonight?", 1, 0.82, 0.3); tt:AddLine("On: everything your kit still needs becomes a BUY, because there is no time to wait for a better price. It switches itself off at 6 AM.", 0.92, 0.88, 0.8, true) end })
      local inside, kind
      if IsInInstance then inside, kind = IsInInstance() end
      local left = "You have " .. gold
      if tonight or (inside and kind == "raid") then
        local okR, rows, miss = pcall(function() return ns.Coach.Ready() end)
        if okR and type(miss) == "table" then
          local blind
          for _, r in ipairs(rows) do if r.need and r.have == nil then blind = true end end
          left = "Buffs on you: " .. (#miss > 0 and ("|cffff5a4d" .. #miss .. " missing|r") or blind and "unknown" or "|cff6fd36ball on|r")
        end
      end
      K:t(x + 12, fy + 32, left, "num")
      local RD = ns.Goals and ns.Goals._RD
      local model = RD and RD.model and RD.model()
      local t = {}
      for _, m in ipairs(model and model.all or {}) do
        if m.kind == "raid" and m.on then t[#t + 1] = (tostring(m.t):gsub("^Barrow ", ""):match("^%S+")) .. " |cffffffff" .. (m.count or 0) .. "/" .. #(m.nodes or {}) .. "|r" end
      end
      if #t > 0 and ns.Goals._W then K:t(x + w - 8, fy + 32, table.concat(t, "  ") .. "  |cff8e8574reset in " .. ns.Goals._W.dur((ns.Goals._W.left())) .. "|r", "num", { align = "RIGHT" }) end
    end
  end
  if S.noArt then K:t(x + w / 2, HEIGHT - 62, S.h.ember .. "Restart the game once to load the new artwork.|r", "nameS", { align = "CENTER" }) end
  K:still(STILL[mode] or "wolf", 12, 178, WIDTH - 24, HEIGHT - 234, 230, 0.13)
  K:done()
  panelWin:Page({ title = MODE_TITLE[mode] or "Claude Companion", over = "CLAUDE COMPANION" })
end

------------------------------------------------------------------------
-- Route tab: one chapter at a time
------------------------------------------------------------------------
local SHOW_DONE, SHOW_AHEAD = 3, 70

local function viewChapter()
  local chapters = R.Chapters()
  local c = R.viewCh or R.currentCh or 1
  if c < 1 then c = 1 end
  if #chapters > 0 and c > #chapters then c = #chapters end
  return c
end

local function stepText(i, step, isCurrent)
  local state, detail = R.states and R.states[i] or "open", R.details and R.details[i]
  local kind = KIND[step.kind] or ""
  if state == "done" then
    return CHECK .. "|cff777777" .. (kind ~= "" and (kind .. ": ") or "") .. (step.title or "?") .. "|r"
  elseif state == "blocked" then
    return CROSS .. "|cffaa6666" .. (kind ~= "" and (kind .. ": ") or "") .. (step.title or "?") .. " (" .. (detail or "blocked") .. ")|r"
  end
  local body = (KIND_ICON[step.kind] or "") .. (step.title or "?")
  if step.who and step.who ~= step.title then body = body .. " |cff88bbdd" .. step.who .. "|r" end
  if step.kind == "do" and step.obj then
    -- one row per objective: say which one (the game's own wording when the quest is in your log)
    local objs = step.quest and C_QuestLog and C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(step.quest)
    local o = type(objs) == "table" and objs[step.obj]
    body = body .. " |cffaaaaaa(" .. ((o and o.text and o.text ~= "" and o.text) or ("part " .. step.obj)) .. ")|r"
  end
  local qi = qinfo(step.quest)
  local tag = ""
  if qi and qi.tag then tag = " " .. tagColor(qi.tag) .. "[" .. qi.tag .. "]|r" end
  if step.sp then tag = tag .. " |cff888888[optional]|r" end
  if isCurrent then
    if step.x and step.y then body = body .. (" |cffa89d8a%d,%d|r"):format(math.floor(step.x + 0.5), math.floor(step.y + 0.5)) end
    local text = "|cffffffff" .. body .. "|r" .. tag
    if detail then text = text .. " |cffff9a3c(" .. detail .. ")|r" end
    local prog = step.quest and step.kind ~= "accept" and R.Progress(step.quest)
    if prog then text = text .. "\n      |cffcccccc" .. prog .. "|r" end
    local trip = R.TripText(step)
    if trip then text = text .. "\n      |cffff9040" .. trip .. "|r" end
    if step.kind == "accept" then text = text .. "\n      |cffaaaaaaNew quest: not in your log yet.|r" end
    if step.note then text = text .. "\n      |cfff2c14e" .. step.note .. "|r" end
    if qi and qi.y then text = text .. "\n      |cffc59bff" .. qi.y .. "|r" end
    return text
  end
  if step.rep and state == "wait" and detail and detail:find("needs", 1, true) then tag = tag .. " |cffff6060(" .. detail .. ")|r" end
  return body .. tag
end

-- The best reward of each quest in a chapter that beats what you wear.
local function chapterRewards(c, max)
  local n = notes()
  local seen, list = {}, {}
  local ci = R.info and R.info[c]
  if not (ci and n and n.qi) then return list end
  for i = ci.first, ci.last do
    local s = n.route[i]
    local q = s.quest
    if q and not seen[q] and s.kind == "turnin" and R.states[i] ~= "done" and R.states[i] ~= "spare" then
      seen[q] = true
      local best = G.Rewards(q)[1]
      if best and best.delta and best.delta > 0.5 then list[#list + 1] = { id = best.id, delta = best.delta, title = s.title } end
    end
  end
  table.sort(list, function(a, b) return a.delta > b.delta end)
  for k = #list, (max or 3) + 1, -1 do list[k] = nil end
  return list
end

local function buildRoute()
  if ns.Goals and ns.Goals.PinLines then
    local ok, t1, rows = pcall(ns.Goals.PinLines)
    if ok and t1 and rows then return rows end
  end
  local n = notes()
  local lines = {}
  local steps = n and n.route or {}
  if #steps == 0 then
    lines[1] = { text = "No route in this copy. Routes are an old feature; the Now tab says what to do next." }
    return lines
  end
  local c = viewChapter()
  local ch = R.Chapters()[c]
  local ci = R.info and R.info[c]
  if not ci then
    lines[1] = { text = "This chapter has no steps." }
    return lines
  end
  if ch then
    for _, l in ipairs(ch.why or {}) do lines[#lines + 1] = { text = "|cffaaaaaa" .. l .. "|r" } end
    for _, r in ipairs(chapterRewards(c, 3)) do
      lines[#lines + 1] = { item = r.id, text = ("%s |cff66dd66+%d|r |cffa89d8a%s|r"):format(itemName(r.id), math.floor(r.delta + 0.5), r.title or "?") }
    end
    if ch.dungeon and ch.counts then
      local off = R.Skipped(c)
      lines[#lines + 1] = { text = (off and "|cffff9a3c[x] Skipping this dungeon.|r |cffa89d8aOptional quests make up its XP. Click to undo.|r"
          or "|cff888888[ ] Skip this dungeon (optional quests make up its XP)|r"),
        click = function() R.SetSkipped(c, not off); lastDrawn = nil; ns.RedrawPanel(true) end }
    end
    local skip = ch.skip or {}
    if #skip > 0 or (ch.left and #ch.left > 0) then
      local on = R.SpareOn(c)
      local xp = 0
      for _, q in ipairs(skip) do xp = xp + (q.v or 0) end
      lines[#lines + 1] = { text = "|cffff9a3c" .. (expandSpare and "[-] " or "[+] ") .. #skip .. " optional quests left out here, " .. kxp(xp) .. " XP" .. (on and " (added)" or "") .. "|r",
        click = function() expandSpare = not expandSpare; lastDrawn = nil; ns.RedrawPanel() end }
      if expandSpare then
        if #skip > 0 then
          lines[#lines + 1] = { text = on and "   |cff6fd36b[Take them off the route again]|r" or "   |cff6fd36b[Add them all to the route]|r",
            click = function() R.SetSpare(c, not on); lastDrawn = nil; ns.RedrawPanel(true) end }
        end
        for _, q in ipairs(skip) do
          local best = G.Rewards(q.q)[1]
          local extra = (q.rep and (" |cffc59bff" .. q.rep .. "|r") or "") .. (q.held and " |cff88bbddin your log|r" or "")
          if best then extra = extra .. " " .. rewardText(best) end
          lines[#lines + 1] = { text = "   |cffbbbbbb" .. q.n .. "|r |cff66aa66" .. kxp(q.v) .. "|r" .. extra, item = best and best.id or nil }
        end
        for _, l in ipairs(ch.left or {}) do lines[#lines + 1] = { text = "   |cff996666Not possible: " .. l .. "|r" } end
      end
    end
  end
  -- The row this chapter is at: the route's current step if it is here, else this chapter's own first open step.
  local here = (R.currentCh == c and R.current) or ci.open or ci.wait
  local from = ci.first
  if here and here - SHOW_DONE > ci.first then
    from = here - SHOW_DONE
    lines[#lines + 1] = { text = CHECK .. "|cff777777show earlier steps|r",
      click = function() SHOW_DONE = SHOW_DONE + 40; lastDrawn = nil; ns.RedrawPanel() end }
  end
  if not here then
    from = ci.first
    lines[#lines + 1] = { text = "|cff6fd36bNothing open in this chapter.|r" }
    if ci.total > 60 then from = math.max(ci.first, ci.last - 30) end
  end
  local zone
  local shown = 0
  for i = from, ci.last do
    local step = steps[i]
    if R.states[i] ~= "spare" then
      if shown >= SHOW_AHEAD + SHOW_DONE then
        lines[#lines + 1] = { text = "|cff777777... more rows follow|r" }
        break
      end
      shown = shown + 1
      if step.zone and step.zone ~= zone then
        zone = step.zone
        lines[#lines + 1] = { text = "|cfff2c14e" .. zone .. "|r" }
      end
      local isCurrent = (i == here)
      lines[#lines + 1] = { text = stepText(i, step, isCurrent), step = i, highlight = isCurrent, here = isCurrent }
      if isCurrent and step.quest then
        for _, r in ipairs(G.Rewards(step.quest)) do
          lines[#lines + 1] = { item = r.id, text = "      |cffa89d8aReward:|r " .. rewardText(r) }
        end
      end
    end
  end
  return lines
end

------------------------------------------------------------------------
-- Gear tab
------------------------------------------------------------------------
local function buildGear()
  local n = notes()
  local lines = {}
  if not (n and n.gear and n.gear.items) then
    lines[1] = { text = "No gear list in the current plan." }
    return lines
  end
  if not G.HasStats() then
    lines[1] = { text = "|cffff9a3cThis client gives addons no item stats, so gear cannot be scored here.|r" }
    return lines
  end
  local res = G.Compute()
  if ns.OffSetOn() then
    lines[#lines + 1] = { text = "|cff66ccffYou are in your " .. ns.P.Name("off") .. " set. This tab judges your " .. ns.P.Name("main") .. " set (the last one you wore) instead.|r" }
  end
  lines[#lines + 1] = { text = "|cffa89d8aDungeon drops and quest rewards on your route that beat what you wear. +N is the gain in " .. ns.P.Spec("main").long .. " (" .. ns.P.Name("main") .. " stat weights); procs are not counted. Hover to compare, shift-click to link, ctrl-click to try on.|r" }
  if res.unloaded > 0 then
    lines[#lines + 1] = { text = "|cffff9a3cLoading items: " .. (res.total - res.unloaded) .. " of " .. res.total .. ".|r" }
  end
  local lvl = UnitLevel and UnitLevel("player") or 60
  for _, slot in ipairs(SLOT_ORDER) do
    local s = res.slots[slot]
    if s and s.worn then
      lines[#lines + 1] = { text = "|cfff2c14e" .. (SLOT_LABEL[slot] or slot) .. "|r  |cffcccccc" .. s.worn .. "|r" }
      if #s.ups == 0 then
        lines[#lines + 1] = { text = "     |cff777777nothing better" .. (res.unloaded > 0 and " so far" or "") .. "|r" }
      else
        for k = 1, math.min(4, #s.ups) do
          local u = s.ups[k]
          local need = (u.req and u.req > lvl) and (" |cffff8888needs " .. u.req .. "|r") or ""
          lines[#lines + 1] = { item = u.id, text = ("   %s |cff66dd66+%d|r%s\n        |cffa89d8a%s, %s|r"):format(itemName(u.id), math.floor(u.delta + 0.5),
            need, u.boss or "?", u.q and "quest reward" or (u.src or "?")) }
        end
      end
    end
  end
  return lines
end

-- The best few drops for you in one dungeon wing (for the briefing). nil until items are loaded.
function G.BestIn(wing, max)
  local res = G.last or G.Compute()
  local list = {}
  for _, slot in ipairs(SLOT_ORDER) do
    local s = res.slots[slot]
    for _, u in ipairs(s and s.ups or {}) do
      if u.src == wing then list[#list + 1] = u end
    end
  end
  table.sort(list, function(a, b) return a.delta > b.delta end)
  local out = {}
  for k = 1, math.min(max or 5, #list) do out[#out + 1] = list[k] end
  return out, res.unloaded
end

------------------------------------------------------------------------
-- Prep tab: consumables in your bags and bank, keys and attunements
------------------------------------------------------------------------
local function itemCount(id)
  local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
  if not fn then return nil end
  local ok, v = pcall(fn, id, true)
  if ok and type(v) == "number" then return v end
  return nil
end

ns.UIH = { itemName = itemName, itemCount = itemCount } -- for Goals.lua

local function keyStatus(k)
  if k.item and (itemCount(k.item) or 0) > 0 then return "|cff6fd36byou have it|r" end
  local q = k.q or {}
  if #q == 0 then return "|cffff9a3cnot yet|r" end
  local done, active = 0, nil
  for _, id in ipairs(q) do
    if R.Completed(id) then done = done + 1 elseif not active and R.InLog(id) then active = id end
  end
  if done == #q then return "|cff6fd36bdone|r" end
  local s = "|cffff9a3c" .. done .. " of " .. #q .. " quests done|r"
  if active then s = s .. ", one in your log" end
  return s
end

-- What to do next for a key: the first quest of its chain you have not finished, and where the route has it.
local function keyNext(k)
  if k.item and (itemCount(k.item) or 0) > 0 then return nil end
  local n = notes()
  for _, id in ipairs(k.q or {}) do
    if not R.Completed(id) then
      local name = (k.names and k.names[id]) or ("quest " .. id)
      local have = R.InLog(id)
      for i, step in ipairs(n and n.route or {}) do
        if step.quest == id and not (R.states and R.states[i] == "done") and (have or step.kind == "accept") and (not have or step.kind ~= "accept") then
          local where = (step.who and (step.who .. ", ") or "") .. (step.zone or "")
          return (have and "In your log: " or "Next: pick up ") .. name .. (where ~= "" and (" (" .. where .. ")") or "") .. ". Chapter " .. (step.ch or 1) .. ".", i
        end
      end
      return (have and "In your log: " or "Next: ") .. name .. (have and "." or ". Not on the route.")
    end
  end
end

local function buildPrep()
  local n = notes()
  local lines = {}
  local p = n and n.prep
  if not p then
    lines[1] = { text = "No prep list in the current plan." }
    return lines
  end
  lines[#lines + 1] = { text = "|cfff2c14eKeys and attunements|r" }
  for _, k in ipairs(p.keys or {}) do
    lines[#lines + 1] = { text = "|cffffffff" .. k.t .. "|r: " .. keyStatus(k) .. (k.note and (" |cffa89d8a" .. k.note .. "|r") or ""), item = k.item }
    local nx, at = keyNext(k)
    if nx then lines[#lines + 1] = { text = "   |cffc59bff" .. nx .. "|r", step = at } end
  end
  lines[#lines + 1] = { text = " " }
  lines[#lines + 1] = { text = "|cfff2c14eCarry (bags and bank)|r" }
  for _, it in ipairs(p.items or {}) do
    local have = itemCount(it.id)
    local col = (have == nil and "|cffa89d8a") or (have >= (it.want or 1) and "|cff6fd36b") or (have > 0 and "|cffff9a3c") or "|cffff5a4d"
    lines[#lines + 1] = { item = it.id, text = col .. (have or "?") .. "/" .. (it.want or 1) .. "|r  |cffffffff" .. (it.n or it.id) .. "|r"
      .. (it.why and ("  |cffa89d8a" .. it.why .. "|r") or "") }
  end
  lines[#lines + 1] = { text = " " }
  local rec = ns.char and ns.char.recipes
  local any
  for prof, r in pairs(rec or {}) do
    any = true
    lines[#lines + 1] = { text = "|cff6fd36b" .. prof .. ": " .. (r.count or 0) .. " recipes saved.|r" }
  end
  if not any then
    lines[#lines + 1] = { text = "|cffa89d8aOpen a profession window once and its recipes are saved here.|r" }
  end
  for _, l in ipairs(p.todo or {}) do lines[#lines + 1] = { text = "|cffaaaaaa" .. l .. "|r" } end
  return lines
end

------------------------------------------------------------------------
-- Notes tab
------------------------------------------------------------------------
------------------------------------------------------------------------
-- Gold tab: what you are holding to sell, what you paid, what it is worth now (Auctionator's last scan)
------------------------------------------------------------------------
local AH_CUT = 0.05
local function coins(c)
  if not c then return "?" end
  local neg = c < 0
  c = math.floor(math.abs(c) + 0.5)
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local t
  if g >= 100 then t = g .. "g"
  elseif g > 0 then t = g .. "g" .. (s > 0 and (" " .. s .. "s") or "")
  elseif s > 0 then t = s .. "s" .. (k > 0 and (" " .. k .. "c") or "")
  else t = k .. "c" end
  return (neg and "-" or "") .. t
end
ns.Coins = coins

-- price each in copper and its age in days, from Auctionator's own database; third value: is Auctionator there at all
local function ahPrice(id)
  local A = Auctionator and Auctionator.API and Auctionator.API.v1
  if not A or not A.GetAuctionPriceByItemID then return nil, nil, false end
  local ok, p = pcall(A.GetAuctionPriceByItemID, "ClaudeCompanion", id)
  local age
  if A.GetAuctionAgeByItemID then
    local ok2, a = pcall(A.GetAuctionAgeByItemID, "ClaudeCompanion", id)
    if ok2 then age = a end
  end
  return (ok and type(p) == "number" and p > 0) and p or nil, age, true
end
ns.AHPrice = ahPrice

local function econDB()
  if not ns.db then return {} end
  ns.db.econ = ns.db.econ or {}
  ns.db.econ.paid = ns.db.econ.paid or {}
  return ns.db.econ
end

local function held(t)
  if not t then return nil end
  local d = time() - t
  if d < 0 then return nil end
  if d < 5400 then return "under 2 h" end
  if d < 86400 * 2 then return math.floor(d / 3600 + 0.5) .. " h" end
  return math.floor(d / 86400 + 0.5) .. " days"
end

local function gainText(gain, base)
  local col = gain >= 0 and "|cff6fd36b" or "|cffff5050"
  local pct = (base and base > 0) and ("  " .. (gain >= 0 and "+" or "") .. math.floor(gain / base * 100 + 0.5) .. "%") or ""
  return col .. (gain >= 0 and "+" or "") .. coins(gain) .. pct .. "|r"
end

-- Every price we know for an item over time, oldest first: the daily history in the notes,
-- then Auctionator's own daily lows for later days, then what this addon saw, then the price right now.
local function priceSeries(id)
  local n = notes()
  local pts = {}
  for _, p in ipairs(n and n.econ and n.econ.hist and n.econ.hist[id] or {}) do pts[#pts + 1] = { p[1] + 43200, p[2] } end
  local last = #pts > 0 and pts[#pts][1] or 0
  local more = {}
  local A = Auctionator
  if A and A.Database and A.Database.GetPriceHistory and A.Constants and A.Constants.SCAN_DAY_0 then
    local ok, hist = pcall(A.Database.GetPriceHistory, A.Database, tostring(id))
    if ok and type(hist) == "table" then
      for _, hrow in ipairs(hist) do
        local day, v = tonumber(hrow.rawDay), tonumber(hrow.minSeen)
        if day and v and v > 0 then
          local t = day * 86400 + A.Constants.SCAN_DAY_0 + 43200
          if t > last + 43200 then more[#more + 1] = { t, v } end
        end
      end
    end
  end
  for _, s in ipairs(econDB().seen and econDB().seen[id] or {}) do
    if s[1] > last + 43200 then more[#more + 1] = { s[1], s[2] } end
  end
  table.sort(more, function(x, y) return x[1] < y[1] end)
  for _, p in ipairs(more) do pts[#pts + 1] = p end
  local now = ahPrice(id)
  if now then
    local t = time()
    while #pts > 0 and pts[#pts][1] >= t do pts[#pts] = nil end
    pts[#pts + 1] = { t, now }
  end
  return pts, now
end
ns.PriceSeries = priceSeries

-- Remember today's prices so the charts keep growing between updates of the notes. One point per hour at most.
function ns.EconRecord()
  local n = notes()
  local e = n and n.econ
  if not e or not ns.db then return end
  local db = econDB()
  db.seen = db.seen or {}
  local t = time()
  local function note(id)
    local p = ahPrice(id)
    if not p then return end
    local list = db.seen[id] or {}
    db.seen[id] = list
    local lastPt = list[#list]
    if lastPt and (lastPt[2] == p or t - lastPt[1] < 3600) then return end
    list[#list + 1] = { t, p }
    while #list > 300 do table.remove(list, 1) end
  end
  for _, it in ipairs(e.items or {}) do note(it.id) end
  for _, it in ipairs(e.track or {}) do note(it.id) end
end

-- Change against the price a week ago (or the oldest we have): text and whether it is up.
local function weekChange(pts, now)
  if not now or #pts < 2 then return nil, true end
  local cut = time() - 7 * 86400
  local ref = pts[1]
  for _, p in ipairs(pts) do if p[1] <= cut then ref = p end end
  if not ref or ref[2] <= 0 then return nil, true end
  local pct = (now - ref[2]) / ref[2] * 100
  local days = math.max(1, math.floor((time() - ref[1]) / 86400 + 0.5))
  local col = pct >= 0 and "|cff6fd36b" or "|cffff5050"
  return ("%s%s%d%%|r |cffa89d8ain %d day%s|r"):format(col, pct >= 0 and "+" or "", math.floor(pct + (pct >= 0 and 0.5 or -0.5)), days, days == 1 and "" or "s"), pct >= 0
end

local function buildEcon()
  local n = notes()
  local e = n and n.econ
  local lines = {}
  if not e or ((not e.items or #e.items == 0) and (not e.track or #e.track == 0)) then
    lines[1] = { text = "Nothing tracked yet. Add items to econ.track in Notes.lua." }
    return lines
  end
  ns.EconRecord()
  local _, _, hasA = ahPrice(0)
  local paidDB = econDB().paid
  local tPaid, tNow, missing, oldest = 0, 0, false, nil

  -- HOLDINGS: what you bought, what it cost, what it is worth
  if e.items and #e.items > 0 then
    lines[#lines + 1] = { text = "|cfff2c14eHOLDINGS|r |cffa89d8ayellow line = what you paid|r" }
    for _, it in ipairs(e.items) do
      local paid, est = paidDB[it.id] or it.paid, (not paidDB[it.id]) and it.est
      local pts, now = priceSeries(it.id)
      local _, age = ahPrice(it.id)
      if age and (not oldest or age > oldest) then oldest = age end
      local right
      if paid and now then
        local cost, worth = paid * it.qty, now * it.qty * (1 - AH_CUT)
        tPaid, tNow = tPaid + cost, tNow + worth
        right = gainText(worth - cost, cost)
      else
        missing = true
        right = "|cffa89d8a" .. (paid and "no price yet" or "paid?") .. "|r"
      end
      lines[#lines + 1] = { text = itemName(it.id) .. " |cffffffffx" .. it.qty .. "|r   " .. right, item = it.id }
      local have = itemCount(it.id)
      -- the last saved bags + reagent bag + bank, for when the client has not loaded the bank this session
      local saved = 0
      for _, k in ipairs({ "bags", "reagent", "bank" }) do
        local t = ns.char and type(ns.char[k]) == "table" and ns.char[k][it.id]
        if type(t) == "table" then saved = saved + (tonumber(t.count) or 0) end
      end
      if saved > (have or 0) then have = saved end
      local wk = weekChange(pts, now)
      local d = "   |cffbbbbbbPaid " .. (paid and ((est and "about " or "") .. coins(paid)) or "?") .. ", now " .. (now and coins(now) or "?") .. " each"
        .. (held(it.t) and (". Held " .. held(it.t)) or "") .. "."
        .. ((have and have > 0 and have ~= it.qty) and (" You hold " .. have .. " now.") or "") .. "|r"
        .. (wk and ("  " .. wk) or "")
      lines[#lines + 1] = { text = d, chart = { pts = pts, base = paid, up = (paid and now) and (now * (1 - AH_CUT) >= paid) or false } }
      if it.note then lines[#lines + 1] = { text = "   |cfff2c14e" .. it.note .. "|r" } end
    end
    if tPaid > 0 then
      lines[#lines + 1] = { text = "|cffffffffAll holdings: paid " .. coins(tPaid) .. ", sell for " .. coins(tNow) .. "|r   " .. gainText(tNow - tPaid, tPaid) }
    end
    lines[#lines + 1] = { text = "|cffa89d8aGain is after the 5% auction cut." .. (missing and " Rows without a price are left out of the total." or "") .. "|r" }
  end

  -- WATCHLIST: price and trend only
  if (e.track and #e.track > 0) or (e.watch and #e.watch > 0) then
    lines[#lines + 1] = { text = " " }
    lines[#lines + 1] = { text = "|cfff2c14eWATCHLIST|r |cffa89d8aprice and trend|r" }
    for _, it in ipairs(e.track or {}) do
      local pts, now = priceSeries(it.id)
      local _, age = ahPrice(it.id)
      if age and (not oldest or age > oldest) then oldest = age end
      local wk, up = weekChange(pts, now)
      lines[#lines + 1] = { item = it.id, chart = { pts = pts, up = up },
        text = itemName(it.id) .. "   |cffffffff" .. (now and coins(now) or "no price yet") .. "|r" .. (wk and ("   " .. wk) or "") }
    end
    for _, w in ipairs(e.watch or {}) do
      local out = ahPrice(w.out)
      local cost, ok = 0, out ~= nil
      local parts = {}
      for _, id in ipairs(w.ins or {}) do
        local p = ahPrice(id)
        if p then cost = cost + p; parts[#parts + 1] = coins(p) else ok = false end
      end
      if ok then
        lines[#lines + 1] = { text = "|cffffffff" .. w.n .. "|r   " .. gainText(out * (1 - AH_CUT) - cost, cost), item = w.out }
        lines[#lines + 1] = { text = "   |cffbbbbbbSells " .. coins(out) .. ", costs " .. table.concat(parts, " + ") .. ".|r" }
      else
        lines[#lines + 1] = { text = "|cffffffff" .. w.n .. "|r   |cffa89d8ano price yet|r", item = w.out }
      end
    end
  end

  lines[#lines + 1] = { text = " " }
  for _, l in ipairs(e.plan or {}) do lines[#lines + 1] = { text = "|cfff2c14e" .. l .. "|r" } end
  if not hasA then
    lines[#lines + 1] = { text = "|cffff5050Auctionator is not loaded, so there are no live prices.|r" }
  else
    local when = oldest == nil and "" or (oldest == 0 and " Last seen today." or (" Oldest price is " .. oldest .. (oldest == 1 and " day" or " days") .. " old."))
    lines[#lines + 1] = { text = "|cffa89d8aThe last point of each chart is your latest Auctionator scan." .. when .. " To refresh: open the auction house and press Scan on the Auctionator tab.|r" }
  end
  if e.hist then
    lines[#lines + 1] = { text = "|cffa89d8aOlder days are daily averages. Data by Umbral Market, umbralmarket.com/forever" .. (e.histAt and e.histAt > 0 and date and (", fetched " .. date("%b %d", e.histAt)) or "") .. ".|r" }
  end
  return lines
end

-- "/fc paid dreamfoil 30s" or "/fc paid 13463 3g50s": what you paid each
function ns.SetPaid(msg)
  local n = notes()
  local what, price = tostring(msg or ""):match("^(.-)%s+([%dgsc ]+)$")
  if not what or not n or not n.econ then print("|cffd97757Claude Companion|r: use /fc paid <item> <price each>, like /fc paid dreamfoil 30s") return end
  local c = 0
  for num, unit in price:gmatch("(%d+)%s*([gsc]?)") do
    c = c + tonumber(num) * (unit == "g" and 10000 or unit == "s" and 100 or 1)
  end
  for _, it in ipairs(n.econ.items or {}) do
    if tostring(it.id) == what or (it.n or ""):lower():find(what, 1, true) then
      econDB().paid[it.id] = c
      print("|cffd97757Claude Companion|r: " .. it.n .. " paid " .. coins(c) .. " each.")
      lastDrawn = nil
      ns.RedrawPanel(true)
      return
    end
  end
  print("|cffd97757Claude Companion|r: I am not tracking an item called '" .. what .. "'.")
end

------------------------------------------------------------------------
-- Abandon: the quests in your log the road to 60 never uses and that lead to nothing you need
------------------------------------------------------------------------
local function keepQ()
  local u = ui()
  u.keepq = u.keepq or {}
  return u.keepq
end

-- every row: { q, n, xp, keep }. Only quests your assistant vetted (notes.abandon), still in the log, not finished, not on a row that shows
-- (force = true: abandon even if a route row uses it). Second result: finished ones, to hand in instead. Never the keep list.
local NEVER_DROP = { [4903] = true, [92500] = true, [92317] = true, [92335] = true, [97009] = true, [97327] = true,
  [84160] = true, [7667] = true, [6029] = true, [6030] = true, [4003] = true, [4082] = true, [4734] = true }
function ns.Abandonable()
  local n = notes()
  local out, used, ready = {}, {}, {}
  for i, s in ipairs(n and n.route or {}) do
    if s.quest and (s.m or (R.states and R.states[i] ~= "spare")) then used[s.quest] = true end
  end
  local keep = keepQ()
  for _, a in ipairs(n and n.abandon or {}) do
    local l = ns.logById and ns.logById[a.q]
    if l and not NEVER_DROP[a.q] then
      local name = (type(l) == "table" and l.title) or a.n
      if type(l) == "table" and l.isComplete then
        ready[#ready + 1] = { q = a.q, n = name }
      elseif a.force or not used[a.q] then
        out[#out + 1] = { q = a.q, n = name, xp = a.xp, why = a.why, keep = keep[a.q] and true or false }
      end
    end
  end
  return out, ready
end

local function abandonOne(q)
  if NEVER_DROP[q] then return false, "on the keep list" end
  local l = ns.logById and ns.logById[q]
  if type(l) == "table" and l.isComplete then return false, "it is finished, hand it in" end
  if C_QuestLog and C_QuestLog.SetSelectedQuest and C_QuestLog.SetAbandonQuest and C_QuestLog.AbandonQuest then
    C_QuestLog.SetSelectedQuest(q)
    if C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest() ~= q then return false, "could not select it" end
    C_QuestLog.SetAbandonQuest()
    C_QuestLog.AbandonQuest()
    return true
  end
  if GetQuestLogIndexByID and SelectQuestLogEntry and SetAbandonQuest and AbandonQuest then
    local i = GetQuestLogIndexByID(q)
    if not i or i <= 0 then return false, "not in the log" end
    SelectQuestLogEntry(i)
    SetAbandonQuest()
    AbandonQuest()
    return true
  end
  return false, "this client has no abandon function I know"
end

local function abandonAll()
  local done, failed = 0, 0
  local log = ns.char and (function() ns.char.abandoned = ns.char.abandoned or {}; return ns.char.abandoned end)() or {}
  for _, a in ipairs(ns.Abandonable()) do
    if not a.keep then
      local ok, res, why = pcall(abandonOne, a.q)
      if ok and res then
        done = done + 1
        log[#log + 1] = { q = a.q, n = a.n, t = time() }
        print("|cffd97757Claude Companion|r: abandoned " .. a.n .. ".")
      else
        failed = failed + 1
        print("|cffd97757Claude Companion|r: could not abandon " .. a.n .. " (" .. tostring(ok and why or res) .. "). Drop it from the quest log by hand.")
      end
    end
  end
  print("|cffd97757Claude Companion|r: " .. done .. " abandoned" .. (failed > 0 and (", " .. failed .. " failed") or "") .. ".")
  lastDrawn = nil
  if C_Timer and C_Timer.After then C_Timer.After(1, function() ns.RedrawPanel(true) end) end
end

function ns.AbandonPrompt()
  local names = {}
  for _, a in ipairs(ns.Abandonable()) do if not a.keep then names[#names + 1] = a.n end end
  if #names == 0 then print("|cffd97757Claude Companion|r: nothing to abandon.") return end
  if not StaticPopupDialogs or not StaticPopup_Show then
    print("|cffd97757Claude Companion|r: no confirm window on this client, so nothing was abandoned.")
    return
  end
  StaticPopupDialogs["CLAUDECOMPANION_ABANDON"] = StaticPopupDialogs["CLAUDECOMPANION_ABANDON"] or {
    text = "Abandon these %s quests? This cannot be undone.\n\n%s",
    button1 = YES or "Yes", button2 = NO or "No",
    OnAccept = ns.safe("abandon", abandonAll),
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3, showAlert = true,
  }
  StaticPopup_Show("CLAUDECOMPANION_ABANDON", #names, table.concat(names, "\n"))
end

local function dungeonHere()
  local n = notes()
  local zone = GetRealZoneText and GetRealZoneText() or ""
  return n and n.dungeons and n.dungeons[zone], zone
end

-- "To 60: 871k XP. Plan pays 933k." The one number that says whether the route is the right size.
local function paceLine()
  local p = R.pace
  if not p or not p.need then return "" end
  if p.need == 0 then return "|cff6fd36bLevel 60.|r Only gear, key and dungeon steps remain." end
  local s = "XP to 60: |cffffffff" .. kxp(p.need) .. "|r. This route gives |cffffffff" .. kxp(p.planned) .. "|r"
  if p.planned < p.need then return s .. " |cffff5a4d(short: add optional quests)|r" end
  if (p.fill or 0) > 0 then return s .. " |cffff9a3c(optional quests added to cover it)|r" end
  return s .. "."
end

-- Quests in your log that the plan does not use.
local function unusedInLog()
  local n = notes()
  local used, out = {}, {}
  for i, s in ipairs(n and n.route or {}) do
    if s.quest and R.states and R.states[i] ~= "spare" then used[s.quest] = true end
  end
  for q, l in pairs(ns.logById or {}) do
    if not used[q] then out[#out + 1] = (type(l) == "table" and (l.title or l.name)) or ("quest " .. q) end
  end
  table.sort(out)
  return out
end

local function buildNotes()
  local n = notes()
  local lines = {}
  if not n then
    lines[1] = { text = "No plan yet." }
    return lines
  end
  local d, zone = dungeonHere()
  if d then
    lines[#lines + 1] = { text = "|cfff2c14e" .. zone .. "|r" }
    for _, l in ipairs(d.tips or {}) do lines[#lines + 1] = { text = l } end
    lines[#lines + 1] = { text = " " }
  end
  local ab, ready = ns.Abandonable()
  if ready and #ready > 0 then
    lines[#lines + 1] = { text = "|cff6fd36b  HAND IN " .. #ready .. " FINISHED QUESTS|r  |cffbbbbbb(do not abandon these)|r" }
    for _, a in ipairs(ready) do lines[#lines + 1] = { text = "   |cff6fd36bhand in|r  |cffffffff" .. a.n .. "|r" } end
    lines[#lines + 1] = { text = " " }
  end
  if #ab > 0 then
    local go = 0
    for _, a in ipairs(ab) do if not a.keep then go = go + 1 end end
    if go > 0 then
      lines[#lines + 1] = { text = "|cfff2c14e  ABANDON " .. go .. " CHECKED QUESTS|r  |cffbbbbbb(click here, it asks first)|r", highlight = true, click = function() ns.AbandonPrompt() end }
    else
      lines[#lines + 1] = { text = "|cffff9a3c" .. #ab .. " unused quests, all marked keep|r" }
    end
    for _, a in ipairs(ab) do
      local q = a.q
      lines[#lines + 1] = { text = (a.keep and "   |cff6fd36bkeep|r  |cffffffff" or "   |cffff5050drop|r  |cffbbbbbb") .. a.n .. "|r"
        .. ((a.xp and a.xp > 0) and ("  |cffa89d8a" .. kxp(a.xp) .. " XP|r") or ""),
        click = function() local k = keepQ(); k[q] = (not k[q]) or nil; lastDrawn = nil; ns.RedrawPanel(true) end }
      if a.why then lines[#lines + 1] = { text = "          |cffa89d8a" .. a.why .. "|r" } end
    end
    lines[#lines + 1] = { text = "|cffa89d8aChecked one by one: no rep, key, attunement or unlock, and no follow-up that pays. Click a quest to keep it. The Royal Rescue, KILL ON SIGHT, Egg Freezing, Warlord's Command and your other keep quests can never be abandoned here.|r" }
    lines[#lines + 1] = { text = " " }
  end
  lines[#lines + 1] = { text = paceLine() }
  lines[#lines + 1] = { text = "|cffa89d8aCounts quests, the kills they need and one run of each dungeon below 60. If your XP bar falls behind, optional quests are added by themselves.|r" }
  lines[#lines + 1] = { text = " " }
  for c, ch in ipairs(R.Chapters()) do
    local ci = R.info and R.info[c]
    local left = ci and (ci.total - ci.done) or 0
    local state
    if R.Skipped(c) then state = "|cffaa6666not running|r"
    elseif left == 0 then state = "|cff6fd36bdone|r"
    elseif ch.side and not R.Followed(c) then
      local lvl = UnitLevel and UnitLevel("player") or 60
      state = (lvl >= (ch.enter or 0) and "|cff6fd36bdungeon, you are high enough|r" or ("|cffc59bffdungeon, at " .. (ch.enter or "?") .. "|r")) .. " |cffcccccc" .. left .. " steps|r"
    elseif not R.Followed(c) then state = "|cff888888paused|r"
    else state = "|cffcccccc" .. left .. " steps|r" end
    local spare = ch.skip and #ch.skip or 0
    lines[#lines + 1] = { text = ("%s%d. %s|r  %s%s"):format(c == R.currentCh and "|cfff2c14e" or "|cffffffff", c, ch.t or "?", state,
        (spare > 0 and not R.SpareOn(c)) and (" |cff777777" .. spare .. " optional left out|r") or ""),
      click = function() R.viewCh = c; mode = "route"; expandSpare = false; lastDrawn = nil; ns.RedrawPanel(true) end }
    if ch.why and ch.why[1] and left > 0 then lines[#lines + 1] = { text = "     |cffa89d8a" .. ch.why[1] .. "|r" } end
  end
  return lines
end

-- the Now, Raids and Loot lists are built in Goals.lua from the goals model
local function goalLines(which)
  local g = ns.Goals
  if which == "NowLines" and g and g.PinLines then
    local ok, title, pinned = pcall(g.PinLines)
    if ok and title and type(pinned) == "table" then return pinned end
  end
  if g and g[which] then
    local ok, list = pcall(g[which])
    if ok and type(list) == "table" then return list end
    if not ok and ns.recordError then ns.recordError("panel " .. which, list) end
    return { { text = "|cffff5a4dThis list could not be drawn. The error is in ClaudeCompanionDB.errorLog after your next save.|r" } }
  end
  return { { text = "This view needs one full restart of the game (not only /reload)." } }
end
-- the bar at the bottom: how much of your raid kit is in your bags
fundStatus = function()
  local have = GetMoney and GetMoney() or 0
  if type(have) ~= "number" then have = 0 end
  local gold = floor(have / 10000)
  local ok, k = pcall(function() return ns.Kit.Ready() end)
  if not (ok and k and k.total > 0) then return S.h.gold .. gold .. "g|r", 1, true end
  if k.ready >= k.total then return "|cff6fd36bRaid night kit complete|r  " .. gold .. "g", 1, true end
  return "Kit in bags: |cffffffff" .. k.ready .. "|r of " .. k.total .. (k.buy >= 10000 and ("  |cffff9a3c" .. floor(k.buy / 10000 + 0.5) .. "g to buy now|r") or "") .. "  |cffa89d8ayou have|r " .. gold .. "g", k.ready / k.total, false
end


------------------------------------------------------------------------
-- THE SIGNAL: the one thing to do now, from where you are. The panel's blue card, the minimap tooltip and the
-- small line that shows while the panel is closed all read it. The first rule that fits wins. Rules 1 to 5 never touch
-- the goals model; 6 and 7 use its 25 second cache. Nothing is worked out in combat.
------------------------------------------------------------------------
do
  local last, at, line, kit = nil, -1000, nil, nil
  local function call(fn, ...) if not fn then return nil end; local ok, a, b, c = pcall(fn, ...); if ok then return a, b, c end end
  local function openPage(p) return function() if ns.Ledger then ns.Ledger.OpenPage(p) end end end
  local function names(list, n)
    local t = {}
    for i = 1, min(n, #list) do t[i] = type(list[i]) == "table" and (list[i].q .. " " .. list[i].n) or tostring(list[i]) end
    return table.concat(t, ", ") .. (#list > n and (" and " .. (#list - n) .. " more") or "")
  end
  local RULES = {
    function() -- 1: in a raid with buffs missing
      if not IsInInstance then return end
      local inside, kind = IsInInstance()
      if not (inside and kind == "raid") then return end
      local _, miss = call(ns.Coach and ns.Coach.Ready)
      if type(miss) == "table" and #miss > 0 then
        return { key = "buffs", over = "In the raid", t = "Missing: " .. table.concat(miss, ", "), sub = "Put them on before the next pull.", click = openPage("raid"), hint = "Click: the Raid page." }
      end
    end,
    function() -- 2: at the auction house, the Desk's first call
      local D = ns.Desk
      if not (D and D.open and D.DisplayList) then return end
      local list, nAct = call(D.DisplayList)
      local a = type(list) == "table" and (nAct or 0) > 0 and list[2]
      if not (a and a.call) then return end
      local word, q, rest = a.call.text:match("^(%u+) (%d[%d,]*)(.*)$")
      local t = word and (word .. " " .. q .. " " .. a.name .. rest) or (a.name .. ": " .. a.call.text)
      return { key = "desk", over = "At the auction house", t = t, sub = a.call.detail, click = function() D.Show() end, hint = "Click: the Desk." }
    end,
    function() -- 3: the evening sell window
      local D = ns.Desk
      if not (D and D.InPeak and D.InPeak()) or D.open then return end
      local l = call(D.ToList)
      if type(l) == "table" and #l > 0 then
        return { key = "sell", over = "Sell window open", t = #l .. (#l == 1 and " item to list" or " items to list"), sub = names(l, 3), click = openPage("trades"), hint = "Click: your stock." }
      end
    end,
    function() -- 4: raiding tonight and the kit is not complete
      local K = ns.Kit
      if not (K and K.Tonight and K.Tonight()) then return end
      local m = call(K.Rows)
      if type(m) ~= "table" then return end
      local old
      for _, r in ipairs(m.rows) do if r.call == "BUY" and r.age and (not old or r.age > old) then old = r.age end end
      if m.nBuy > 0 then
        return { key = "kit", over = "Raid tonight", t = "Buy your kit: " .. m.nBuy .. (m.nBuy == 1 and " item, " or " items, ") .. ns.Coins(m.buy),
          sub = old and old > 12 * 3600 and ("Scan first: these prices are up to " .. K.Ago(old) .. " old.") or "The list is on the Raid night page.", click = openPage("raid"), hint = "Click: the shopping list." }
      elseif m.nScan > 0 then
        return { key = "kit", over = "Raid tonight", t = "Scan first: " .. m.nScan .. " kit items have no price", sub = "Open the auction house and let the Desk finish.", click = openPage("raid"), hint = "Click: the shopping list." }
      end
    end,
    function() -- 5: a transmute that pays, off cooldown, with the materials in hand
      local e = call(ns.Ledger and ns.Ledger._P and ns.Ledger._P.TransmuteNow)
      if e then return { key = "transmute", over = "Alchemy", t = "Transmute " .. tostring(e.rc.n):gsub("^Transmute: ", "") .. ", +" .. ns.Coins(e.profit), chip = "ready now", sub = "You have the materials.", click = openPage("alch"), hint = "Click: the Alchemy page." } end
    end,
    function() -- 6: finished quests
      local l = call(ns.Goals and ns.Goals.HandIns)
      if type(l) == "table" and #l > 0 then
        return { key = "handin", over = "Hand in", t = #l .. (#l == 1 and " finished quest" or " finished quests"), chip = "ready now", sub = names(l, 4), hint = "They are in your quest log.", what = table.concat(l, "|") }
      end
    end,
    function() -- 7: the first open step of your goals
      local t, d = call(ns.Goals and ns.Goals.NextLine)
      if not (t and type(d) == "table") then return end
      local id = d.id
      return { key = "goal", over = d.over, t = d.t, chip = d.chip, sub = d.sub, extra = d.extra, hint = "Click: every step of this goal, in order.",
        click = function() if id and ns.Goals.Pin then ns.Goals.Pin(id) end; ns.ShowTab("now") end }
    end,
  }
  local function snoozed(r)
    local z = ui().sigSnooze
    if type(z) ~= "table" then return false end
    if r.what then return z[r.key] == r.what end
    local v = z[r.key .. (r.key == "goal" and tostring(r.t) or "")]
    return type(v) == "number" and v > time()
  end
  function ns.Signal(force)
    local g = GetTime and GetTime() or 0
    if ns.Busy and ns.Busy() then return last end
    if not force and g - at < 5 and g >= at then return last end
    at, last = g, nil
    for i = 1, #RULES do
      local ok, r = pcall(RULES[i])
      if not ok and ns.recordError then ns.recordError("signal rule " .. i, r) end
      if ok and r and not snoozed(r) then last = r; break end
    end
    return last
  end
  -- "not now": the card steps aside for the next one until 6 AM; finished quests until another one is finished
  function ns.SnoozeSignal()
    if not last then return end
    local z = ui().sigSnooze or {}
    ui().sigSnooze = z
    if last.what then z[last.key] = last.what
    else
      local d = date("*t")
      local wait = ((6 - d.hour) % 24) * 3600 - d.min * 60
      z[last.key .. (last.key == "goal" and tostring(last.t) or "")] = time() + (wait > 0 and wait or wait + 86400)
    end
    ns.SignalUpdate()
    if panel and panel:IsShown() then ns.RedrawPanel(true) end
  end

  local W, H = 320, 26
  local function drawLine(dim)
    local want = ui().signal ~= false and not (panel and panel:IsShown())
    local s = last
    if not (want and s) then if line then line:Hide() end return end
    if not line then
      if ns.Busy and ns.Busy() then return end
      line = CreateFrame("Button", "ClaudeCompanionSignal", UIParent)
      line:SetSize(W, H)
      line:SetFrameStrata("MEDIUM")
      line:SetClampedToScreen(true)
      line:SetMovable(true)
      line:RegisterForDrag("LeftButton")
      line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      local p = ui().sigPos
      if type(p) == "table" and p.point then line:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
      else line:SetPoint("TOP", UIParent, "TOP", 0, -118) end
      line:SetScript("OnDragStart", line.StartMoving)
      line:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        ui().sigPos = { point = point, relPoint = relPoint, x = x, y = y }
      end)
      line:SetScript("OnClick", ns.safe("signal click", function(_, button)
        if button == "RightButton" then ns.ToggleNotes() return end
        if IsShiftKeyDown and IsShiftKeyDown() then ns.SnoozeSignal() return end
        if last and last.click then last.click() else ns.ShowTab("now") end
      end))
      line:SetScript("OnEnter", function(self)
        if not (GameTooltip and last) then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(last.t, 1, 0.82, 0.3, true)
        if last.sub then GameTooltip:AddLine(S.Plain(last.sub), 0.92, 0.88, 0.80, true) end
        GameTooltip:AddLine((last.hint or "Click: open it.") .. " Right-click: the panel. Shift-click: not now. Drag to move. /fc signal hides this line.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
      end)
      line:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
      kit = S.Kit(line)
    end
    line:SetAlpha(dim and 0.45 or 1)
    kit:reset()
    kit:card(0, 0, W, H)
    kit:rect(0, 3, 3, H - 6, S.c.storm, "ARTWORK", 2)
    kit:badge(9, 5, "bolt", true, 16)
    local f = kit:t(32, H / 2, tostring(s.over or "Do next"):upper(), "cap", { c = S.c.storm })
    local x = 32 + min(110, S.Width(f)) + 8
    if S.Width(f) > 110 then f:SetWidth(110) end
    kit:t(x, H / 2, S.Plain(s.t), "name", { w = W - x - 8 })
    kit:done()
    line:Show()
  end
  -- works the signal out again and shows it wherever it stands
  function ns.SignalUpdate()
    if ns.Busy and ns.Busy() then drawLine(true) return end
    local before = last and (tostring(last.key) .. tostring(last.t)) or ""
    ns.Signal(true)
    local after = last and (tostring(last.key) .. tostring(last.t)) or ""
    if panel and panel:IsShown() then
      if line then line:Hide() end
      if before ~= after then ns.RedrawPanel(true) end
    else drawLine(false) end
  end
  ns.SignalLine = drawLine
  function ns.SignalTick()
    local g = GetTime and GetTime() or 0
    local every = (ns.Desk and ns.Desk.open) and 5 or (panel and panel:IsShown()) and 30 or 60
    if g - at >= every then ns.SignalUpdate() end
  end
  function ns.ToggleSignal()
    ui().signal = (ui().signal == false)
    print(PREFIX .. (ui().signal and "the signal line shows while the panel is closed. Drag it where you like." or "the signal line is off. /fc signal brings it back."))
    ns.SignalUpdate()
  end
  local ev, waiting = CreateFrame("Frame"), false
  for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "QUEST_TURNED_IN" }) do pcall(ev.RegisterEvent, ev, e) end
  ev:SetScript("OnEvent", ns.safe("signal event", function(_, e)
    if e == "PLAYER_REGEN_DISABLED" then if line and line:IsShown() then line:SetAlpha(0.45) end return end
    if waiting or not (C_Timer and C_Timer.After) then return end
    waiting = true
    C_Timer.After(2, ns.safe("signal", function() waiting = false; ns.SignalUpdate() end))
  end))
end

------------------------------------------------------------------------
-- Drawing
------------------------------------------------------------------------
local lastScrollKey
function ns.RedrawPanel(force)
  if not panel or not panel:IsShown() then return end
  if ns.Busy and ns.Busy() then ns.Defer("redraw panel", function() ns.RedrawPanel(true) end) return end
  local n = notes()
  if not R.states then R.Evaluate() end
  local c = viewChapter()
  local p = R.pace
  local key = mode .. "|" .. tostring(R.sig) .. "|" .. c .. "|" .. tostring(n and n.generated) .. "|" .. (mode == "gear" and (G.unloaded .. ":" .. G.passes) or "")
    .. "|" .. (p and p.need and (math.floor(p.need / 1000) .. ":" .. math.floor(p.planned / 1000)) or "") .. "|" .. tostring(G.unloaded)
    .. ((mode == "prep" or mode == "econ" or mode == "goals" or mode == "now" or mode == "raids" or mode == "loot") and tostring(math.floor(GetTime() / 30)) or "")
    .. "|" .. tostring(math.floor(((GetMoney and GetMoney()) or 0) / 10000))
  if not force and key == lastDrawn then return end
  lastDrawn = key
  ns.SyncTarget()

  local cur = R.current and n and n.route and n.route[R.current]
  local pinTitle
  if ns.Goals and ns.Goals.PinLines then
    local ok, t1 = pcall(ns.Goals.PinLines)
    if ok then pinTitle = t1 end
  end
  local function back() mode = "now"; lastDrawn, lastScrollKey = nil, nil; ns.RedrawPanel(true) end
  local nxt
  if pinTitle then
    local a, b = tostring(pinTitle):match("^(.-): (.+)$")
    nxt = { label = "WORKING ON", over = a, t = b or tostring(pinTitle), hint = "Click: its open steps.", click = back }
  else
    local s = ns.Signal()
    if s then nxt = { label = tostring(s.over or "Do next"):upper(), t = s.t, chip = s.chip, sub = s.sub, extra = s.extra, hint = (s.hint or "Click: open it.") .. " Right-click: not now.",
      click = function(button) if button == "RightButton" then ns.SnoozeSignal() elseif s.click then s.click() else back() end end } end
  end
  if not nxt and cur then
    local far = R.TripText(cur, true)
    nxt = { t = plain(R.Line(cur)), sub = far, click = back }
  end
  drawTop(nxt)
  local lines
  if mode == "now" or mode == "route" or mode == "notes" or mode == "prep" then lines = goalLines("NowLines")
  elseif mode == "raids" then lines = goalLines("RaidLines")
  elseif mode == "loot" or mode == "gear" then lines = goalLines("LootLines")
  elseif mode == "econ" or mode == "herbs" or mode == "alch" or mode == "market" then lines = buildEcon()
  elseif mode == "goals" then lines = (ns.Goals and ns.Goals.Draw) and {} or { { text = "Goals needs one full restart of the game (not only /reload): this version added a new file." } }
  else lines = goalLines("NowLines") end
  local currentY, total = layout(lines)
  -- the Goals tab draws itself as a picture on its own canvas inside the scroll area (Goals.lua)
  if ns.Goals and ns.Goals.Draw then
    if mode == "goals" then
      total = ns.Goals.Draw(child, BODYW)
      child:SetHeight(math.max(total, 10))
    else
      ns.Goals.HideCanvas()
    end
  end
  local scrollKey = mode .. c .. tostring(R.current)
  if scrollKey ~= lastScrollKey then
    lastScrollKey = scrollKey
    scroll:SetVerticalScroll(0)
  elseif (scroll:GetVerticalScroll() or 0) > max(0, (total or 0) - (scroll:GetHeight() or 0)) then
    scroll:SetVerticalScroll(max(0, (total or 0) - (scroll:GetHeight() or 0)))
  end
  syncThumb()
end

local function setMode(m)
  mode = m
  lastDrawn, lastScrollKey = nil, nil
  if m == "gear" then G.passes = 0 end
  ns.RedrawPanel(true)
end

------------------------------------------------------------------------
-- Panel
------------------------------------------------------------------------
------------------------------------------------------------------------
-- Target button: targets the person of the current step and stars them.
-- Only a secure button may target for you, and it can only be changed out of combat.
-- It hangs on the screen (not on the panel) so the panel stays free to move and hide in a fight.
------------------------------------------------------------------------
local TARGET_NAME = "ClaudeCompanionTargetButton"
-- Raid markers go through the secure macro text (/tm), never SetRaidTarget. Clear first, then set, so a second press
-- does not toggle the marker off. [help] and [harm] keep a missed /targetexact from marking the wrong kind of unit.
local STAR_TM = "\n/tm [help,nodead] 0\n/tm [help,nodead] 1"
local SKULL_TM = "\n/tm [harm,nodead] 0\n/tm [harm,nodead] 8"
local targetBtn, targetWho, targetPrimed
local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

local function starTarget(quiet)
  local who = targetWho
  if not who then return end
  if not (UnitExists and UnitExists("target")) or plainStr(UnitName("target")) ~= who then
    if not quiet then print(PREFIX .. "|cffffffff" .. who .. "|r is not close enough to target yet.") end
    return
  end
  -- no SetRaidTarget here. Marking from addon code is protected on Forever (taint popup); the button's own
  -- macro text does it with /tm, which is allowed.
  return true
end

local function createTarget()
  if targetBtn or inCombat() then return targetBtn end
  local ok, b = pcall(CreateFrame, "Button", TARGET_NAME, UIParent, "SecureActionButtonTemplate")
  if not ok or not b then ns.recordError("target button", tostring(b)); return end
  targetBtn = b
  b:SetSize(24, 24)
  b:SetFrameStrata("MEDIUM")
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetAttribute("type", "macro")
  b:SetAttribute("macrotext", "")
  b:SetNormalTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
  b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  b:SetScript("PostClick", ns.safe("target click", function(self, _, down)
    if down then return end
    if not targetWho then print(PREFIX .. "this step has nobody to target.") return end
    if starTarget(true) then return end
    if C_Timer and C_Timer.After then C_Timer.After(0.3, ns.safe("target star", function() starTarget() end)) else starTarget() end
  end))
  b:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    if targetWho then GameTooltip:AddLine("Target " .. targetWho .. " and put a star on them.", 1, 1, 1, true)
    else GameTooltip:AddLine("This step has nobody to target.", 1, 1, 1, true) end
    local key = ui().targetKey
    GameTooltip:AddLine(key and ("Key: " .. key .. "   (change: /fc bind KEY)") or "Give it a key: /fc bind F", 0.7, 0.7, 0.7, true)
    GameTooltip:AddLine("Works once they are close enough to see.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  local ev = CreateFrame("Frame")
  pcall(ev.RegisterEvent, ev, "PLAYER_REGEN_ENABLED")
  ev:SetScript("OnEvent", ns.safe("target regen", function() ns.SyncTarget() end))
  local key = ui().targetKey
  if key and SetOverrideBindingClick then pcall(SetOverrideBindingClick, b, false, key, TARGET_NAME, "LeftButton") end
  return b
end

-- Keep the button's person, place and visibility in step with the panel. Does nothing in combat.
function ns.SyncTarget()
  if inCombat() then return end
  if ns.SyncRare then ns.SyncRare() end
  local b = createTarget()
  if not b then return end
  local n = notes()
  local cur = R.current and n and n.route and n.route[R.current]
  local who = cur and cur.who or nil
  if who ~= targetWho or not targetPrimed then
    targetWho, targetPrimed = who, true
    b:SetAttribute("macrotext", who and ("/targetexact " .. who .. STAR_TM) or "")
    b:SetAlpha(who and 1 or 0.3)
  end
  if not who or not panel or not panel:IsShown() then b:Hide() return end      -- no route step, no target button
  local right, top = panel:GetRight(), panel:GetTop()
  if type(right) == "number" and type(top) == "number" then
    b:SetScale(panel:GetScale() or 1)
    b:SetFrameLevel((panel:GetFrameLevel() or 1) + 10)
    b:ClearAllPoints()
    b:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", right - 8, top - 30)
  end
  b:Show()
end

function ns.BindTarget(key)
  key = (key or ""):upper():gsub("%s+", "")
  if inCombat() then print(PREFIX .. "in combat, set the key after the fight.") return end
  local b = createTarget()
  if not b or not SetOverrideBindingClick then print(PREFIX .. "this client will not let me bind a key. Use Key Bindings, Claude Companion.") return end
  if ClearOverrideBindings then ClearOverrideBindings(b) end
  if key == "" or key == "NONE" or key == "OFF" then
    ui().targetKey = nil
    print(PREFIX .. "target key cleared. Set one with /fc bind F (or any key, like SHIFT-T).")
    return
  end
  SetOverrideBindingClick(b, false, key, TARGET_NAME, "LeftButton")
  ui().targetKey = key
  print(PREFIX .. "|cffffffff" .. key .. "|r now targets and stars the person of your current step.")
end

local function createPanel()
  if panel then return end
  panel = CreateFrame("Frame", "ClaudeCompanionFrame", UIParent)
  panel:SetSize(WIDTH, HEIGHT)
  panel:SetFrameStrata("MEDIUM")
  panel:SetClampedToScreen(true)
  local pos = ui().pos
  if pos then panel:SetPoint(pos.point or "CENTER", UIParent, pos.relPoint or "CENTER", pos.x or 0, pos.y or 0)
  else panel:SetPoint("RIGHT", UIParent, "RIGHT", -240, 40) end
  panel:EnableMouse(true)
  panel:SetMovable(true)
  panel:RegisterForDrag("LeftButton")
  panel:SetScript("OnDragStart", function(self)
    self:StartMoving()
    self:SetScript("OnUpdate", function() ns.SyncTarget() end)
  end)
  panel:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    self:SetScript("OnUpdate", nil)
    ns.SyncTarget()
    local point, _, relPoint, x, y = self:GetPoint()
    ui().pos = { point = point, relPoint = relPoint, x = x, y = y }
  end)
  if ui().scale then panel:SetScale(ui().scale) end
  panelWin = S.Window(panel, { tb = 62, med = 64, titleStyle = "titleS", oy = 23, ty = 41, medallion = "med_storm", painting = "panel", over = "CLAUDE COMPANION", title = "What to do now",
    close = function() panel:Hide(); ui().hidden = true; ns.SyncTarget(); ns.SignalUpdate() end })
  local top = CreateFrame("Frame", nil, panel)
  top:SetAllPoints()
  topKit = S.Kit(top, { anchor = "ANCHOR_LEFT" })
  -- Now, Raids and Loot are lists in this panel; Gold and the profession pages open
  -- the Gold window (Ledger.lua); Goals opens its own page.
  panel.go = ns.safe("panel tab", function(k)
    if k == "plan" then if ns.OpenPlan then ns.OpenPlan() end return end
    if k == "goals" and ns.Goals and ns.Goals.OpenPage and ns.Goals.OpenPage() then return end
    local page = LEDGER_PAGE[k]
    if page and ns.Ledger and ns.Ledger.OpenPage and ns.Ledger.OpenPage(page) then return end
    setMode(k)
  end)

  scroll = CreateFrame("ScrollFrame", "ClaudeCompanionScroll", panel)
  scroll:SetPoint("TOPLEFT", 13, -182)
  scroll:SetPoint("BOTTOMRIGHT", -19, 57)
  child = CreateFrame("Frame", nil, scroll)
  child:SetSize(BODYW, 10)
  scroll:SetScrollChild(child)
  bodyKit = S.Kit(child, { anchor = "ANCHOR_LEFT" })
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(self, d)
    local most = max(0, (child:GetHeight() or 0) - (self:GetHeight() or 0))
    self:SetVerticalScroll(max(0, min(most, (self:GetVerticalScroll() or 0) - d * 52)))
    syncThumb()
  end)
  panel.track = panel:CreateTexture(nil, "ARTWORK")
  panel.track:SetTexture(S.W8); panel.track:SetVertexColor(0.05, 0.04, 0.03, 0.9)
  panel.track:SetPoint("TOPRIGHT", -12, -182); panel.track:SetPoint("BOTTOMRIGHT", -12, 57); panel.track:SetWidth(4)
  panel.thumb = panel:CreateTexture(nil, "OVERLAY")
  panel.thumb:SetTexture(S.W8); panel.thumb:SetVertexColor(S.c.bronze[1], S.c.bronze[2], S.c.bronze[3], 1); panel.thumb:SetWidth(4)

  panel:SetScript("OnShow", ns.safe("panel show", function() lastDrawn, lastScrollKey = nil, nil; R.Refresh() end))
  panel:Hide() -- frames are created shown
end

function ns.ToggleNotes()
  createPanel()
  if panel:IsShown() then
    panel:Hide()
    ui().hidden = true
  else
    ui().hidden = false
    panel:Show()
  end
  ns.SyncTarget()
  ns.SignalUpdate()
end
function ClaudeCompanion_ToggleNotes() ns.safe("toggle", ns.ToggleNotes)() end
function ClaudeCompanion_Snap() ns.safe("snap", function() ns.Snap("keybind") end)() end

function ns.ShowTab(m)
  if LEDGER_PAGE[m] and ns.Ledger and ns.Ledger.OpenPage and ns.Ledger.OpenPage(LEDGER_PAGE[m]) then return end
  if m == "route" or m == "notes" or m == "prep" then m = "now" elseif m == "gear" then m = "loot" end
  createPanel()
  ui().hidden = false
  if not panel:IsShown() then panel:Show() end
  setMode(m)
  ns.SignalLine(false)
end

function ns.StepChapter(d)
  local nCh = #R.Chapters()
  if nCh == 0 then return end
  local c = viewChapter() + (d or 1)
  if c < 1 then c = nCh elseif c > nCh then c = 1 end
  R.viewCh = c
  expandSpare = false
  SHOW_DONE = 3
  lastDrawn, lastScrollKey = nil, nil
  ns.RedrawPanel(true)
end

function ns.FollowChapter(follow)
  local c = viewChapter()
  if follow == nil then follow = not R.Followed(c) end
  R.Follow(c, follow)
  local ch = R.Chapters()[c]
  print(PREFIX .. (follow and "started " or "paused ") .. (ch and ch.t or ("chapter " .. c)) .. ".")
  lastDrawn = nil
  ns.RedrawPanel(true)
end

------------------------------------------------------------------------
-- Alerts
------------------------------------------------------------------------
local function alert(text)
  print(PREFIX .. text)
  local short = text:gsub("\n", "  "):sub(1, 200)
  if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo and ChatTypeInfo["RAID_WARNING"] then
    pcall(RaidNotice_AddMessage, RaidWarningFrame, short, ChatTypeInfo["RAID_WARNING"])
  elseif UIErrorsFrame and UIErrorsFrame.AddMessage then
    UIErrorsFrame:AddMessage(short, 0.85, 0.47, 0.34)
  end
end

------------------------------------------------------------------------
-- Important Rares: its own small window. Lists the rares of the zone you are in that drop
-- something blue or better. Click a name to target him and skull him.
-- The name rows are secure buttons, so the window is laid out only out of combat.
------------------------------------------------------------------------
local RARE_MAX, RARE_ITEMS, RARE_W = 10, 5, 250
local rareWin, rareTitle, rareRows, rareItemRows, rareKeyBtn = nil, nil, {}, {}, nil
local rareEvents, rareSeen, rareState, rareSpot, rareUid, rareSig, rareClosed = nil, {}, {}, {}, nil, nil, nil
local SKULL = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_8:14:14:0:0|t "

local function zoneNow() return GetRealZoneText and GetRealZoneText() or "" end

-- Blue or better drops of a rare, and how many of his items the client has not loaded yet.
local function blueDrops(r)
  local out, pending = {}, 0
  for _, id in ipairs(r.items or {}) do
    local name, _, quality = getItemInfo("item:" .. id)
    if not name then
      pending = pending + 1
      if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    elseif (quality or 0) >= 3 then out[#out + 1] = id end
  end
  return out, pending
end

-- The rares to show here: { r=, drops=, pending= }, most valuable level first.
function ns.RaresHere()
  local n = notes()
  local out = {}
  for _, r in ipairs(n and n.rares and n.rares[zoneNow()] or {}) do
    local drops, pending = blueDrops(r)
    if #drops > 0 or pending > 0 then out[#out + 1] = { r = r, drops = drops, pending = pending } end
  end
  table.sort(out, function(a, b) if #a.drops ~= #b.drops then return #a.drops > #b.drops end return (a.r.lvl or 0) > (b.r.lvl or 0) end)
  while #out > RARE_MAX do out[#out] = nil end
  return out
end

local function rareNamed(name)
  if not name then return end
  local n = notes()
  for _, r in ipairs(n and n.rares and n.rares[zoneNow()] or {}) do if r.n == name then return r end end
end

local function spotsText(r)
  local t = {}
  for _, s in ipairs(r.spots or {}) do t[#t + 1] = math.floor(s[1] + 0.5) .. "," .. math.floor(s[2] + 0.5) end
  return table.concat(t, "  ")
end

local function rowText(r)
  local st = rareState[r.n]
  local tail = ""
  if st then
    local ago = math.floor((GetTime() - st.t) / 60)
    local when = ago < 1 and "just now" or (ago .. "m ago")
    if st.s == "up" then tail = "  " .. S.h.storm .. "UP " .. when .. "|r"
    elseif st.s == "dead" then tail = "  |cffff5050dead " .. when .. "|r"
    else tail = "  |cffa89d8anot in range " .. when .. "|r" end
  end
  return SKULL .. "|cfff2c14e" .. r.n .. "|r |cffa89d8a" .. (r.lvl or "?") .. (r.elite and " elite" or "") .. "|r" .. tail
end

local function rareTexts()
  for _, row in ipairs(rareRows) do if row.rare then row.label:SetText(rowText(row.rare)); row.up:SetShown(rareState[row.rare.n] and rareState[row.rare.n].s == "up" or false) end end
end

-- The found-him noise: the raid warning horn on the Master channel, so it plays even with effects off.
local rareSoundAt = 0
local function rareSound()
  local now = GetTime()
  if now - rareSoundAt < 2 then return end
  rareSoundAt = now
  local ok, played = false, nil
  if PlaySound then ok, played = pcall(PlaySound, 8959, "Master") end
  if not (ok and played) and PlaySoundFile then pcall(PlaySoundFile, "Sound\\Interface\\RaidWarning.ogg", "Master") end
end

-- Looks at a unit. Returns the rare and "up" or "dead" when it is one from this zone.
local function rareCheck(unit, clicked)
  if not (UnitExists and UnitExists(unit)) then return end
  local r = rareNamed(plainStr(UnitName(unit)))
  if not r then return end
  local now = GetTime()
  if UnitIsDead and UnitIsDead(unit) then
    local was = rareState[r.n] and rareState[r.n].s
    rareState[r.n] = { s = "dead", t = now }
    if clicked and was ~= "dead" then print(PREFIX .. "|cffffffff" .. r.n .. "|r is dead here. Someone just killed him.") end
    rareTexts()
    return r, "dead"
  end
  rareState[r.n] = { s = "up", t = now }
  if not rareSeen[r.n] or now - rareSeen[r.n] > 120 then
    rareSeen[r.n] = now
    alert("|cffff5050" .. r.n .. " is UP!|r" .. (unit == "target" and " Targeted, skull on him." or " Click his name in the rares window to target him."))
    rareSound()
  elseif clicked then
    rareSound() -- every click that lands on him makes the noise; a miss stays silent
  end
  rareTexts()
  return r, "up"
end

function ns.RareArrow(r)
  if not (r and r.spots and #r.spots > 0) then print(PREFIX .. "no spawn point is known for " .. (r and r.n or "him") .. ".") return end
  if not (TomTom and TomTom.AddWaypoint) then print(PREFIX .. "TomTom is not loaded, so there is no arrow. " .. r.n .. ": " .. spotsText(r)) return end
  local map = r.map or (C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player"))
  if not map then return end
  rareSpot[r.n] = (rareSpot[r.n] or 0) % #r.spots + 1
  local s = r.spots[rareSpot[r.n]]
  if rareUid and TomTom.RemoveWaypoint then pcall(TomTom.RemoveWaypoint, TomTom, rareUid) end
  local ok, uid = pcall(TomTom.AddWaypoint, TomTom, map, s[1] / 100, s[2] / 100, {
    title = r.n .. " (rare)", from = "ClaudeCompanion", persistent = false, minimap = true, world = true, crazy = true, silent = true })
  rareUid = ok and uid or nil
  print(PREFIX .. "arrow to " .. r.n .. ", spawn " .. rareSpot[r.n] .. " of " .. #r.spots .. " (" .. math.floor(s[1] + 0.5) .. "," .. math.floor(s[2] + 0.5) .. "). Right-click again for the next one.")
end

-- After a click: is the rare we asked for now the target?
local function rareClicked(r)
  local function look(last)
    local got = rareCheck("target", true)
    if got then return true end
    if last then
      local list = r and { r } or {}
      if not r then for _, e in ipairs(ns.RaresHere()) do list[#list + 1] = e.r end end
      -- quiet on purpose: this key gets spammed, so "not in range" lives on the row only
      for _, x in ipairs(list) do rareState[x.n] = { s = "away", t = GetTime() } end
      rareTexts()
    end
  end
  if look(false) then return end
  if C_Timer and C_Timer.After then C_Timer.After(0.3, ns.safe("rare look", function() look(true) end)) else look(true) end
end

local function rareWatch()
  if rareEvents then return end
  rareEvents = CreateFrame("Frame")
  for _, e in ipairs({ "NAME_PLATE_UNIT_ADDED", "UPDATE_MOUSEOVER_UNIT", "PLAYER_TARGET_CHANGED", "VIGNETTE_MINIMAP_UPDATED" }) do pcall(rareEvents.RegisterEvent, rareEvents, e) end
  rareEvents:SetScript("OnEvent", ns.safe("rare watch", function(_, event, arg)
    if (event == "NAME_PLATE_UNIT_ADDED" or event == "UPDATE_MOUSEOVER_UNIT") and ns.Busy and ns.Busy() then return end   -- not in combat
    if event == "NAME_PLATE_UNIT_ADDED" then rareCheck(arg)
    elseif event == "UPDATE_MOUSEOVER_UNIT" then rareCheck("mouseover")
    elseif event == "PLAYER_TARGET_CHANGED" then rareCheck("target")
    elseif arg and C_VignetteInfo and C_VignetteInfo.GetVignetteInfo then
      local ok2, info = pcall(C_VignetteInfo.GetVignetteInfo, arg)
      local r = ok2 and type(info) == "table" and rareNamed(plainStr(info.name))
      if r and (not rareSeen[r.n] or GetTime() - rareSeen[r.n] > 120) then
        rareSeen[r.n] = GetTime()
        rareState[r.n] = { s = "up", t = GetTime() }
        alert("|cffff5050" .. r.n .. " is UP!|r He is on your minimap. Click his name in the rares window to target him.")
        rareSound()
        rareTexts()
      end
    end
  end))
end

local function createRareWin()
  if rareWin then return rareWin end
  if InCombatLockdown and InCombatLockdown() then return end
  local w = CreateFrame("Frame", "ClaudeCompanionRaresFrame", UIParent, nil)
  rareWin = w
  w:SetSize(RARE_W, 60)
  w:SetFrameStrata("MEDIUM")
  w:SetClampedToScreen(true)
  local pos = ui().rarePos
  if pos then w:SetPoint(pos.point or "CENTER", UIParent, pos.relPoint or "CENTER", pos.x or 0, pos.y or 0)
  else w:SetPoint("LEFT", UIParent, "LEFT", 30, 80) end
  do
    local function fill(x1, y1, x2, y2, c, a, sub)
      local t = w:CreateTexture(nil, "BACKGROUND", nil, sub)
      t:SetTexture(S.W8); t:SetVertexColor(c[1], c[2], c[3], a)
      t:SetPoint("TOPLEFT", x1, -y1); t:SetPoint("BOTTOMRIGHT", -x2, y2)
    end
    fill(0, 0, 0, 0, S.c.black, 1, -8); fill(1, 1, 1, 1, S.c.bronze, 1, -7); fill(3, 3, 3, 3, S.c.black, 1, -6); fill(4, 4, 4, 4, S.c.night, 0.97, -5)
    -- the red leather bar of a hunt
    local bar = w:CreateTexture(nil, "BORDER", nil, 1)
    if S.noArt then bar:SetColorTexture(0.30, 0.10, 0.07, 1)
    else bar:SetTexture(S.ART .. "bar", "REPEAT", "CLAMP"); bar:SetTexCoord(0, (RARE_W - 8) / 256, 0, 1); bar:SetVertexColor(1, 0.55, 0.48, 1) end
    bar:SetPoint("TOPLEFT", 4, -4); bar:SetPoint("TOPRIGHT", -4, -4); bar:SetHeight(24)
    local ln = w:CreateTexture(nil, "BORDER", nil, 2)
    ln:SetTexture(S.W8); ln:SetVertexColor(S.c.bronze[1], S.c.bronze[2], S.c.bronze[3], 1); ln:SetPoint("TOPLEFT", 4, -28); ln:SetPoint("TOPRIGHT", -4, -28); ln:SetHeight(1)
    local sk = w:CreateTexture(nil, "ARTWORK")
    S.Cell(sk, "skull"); sk:SetSize(15, 15); sk:SetPoint("TOPLEFT", 11, -9); sk:SetVertexColor(S.c.leatherText[1], S.c.leatherText[2], S.c.leatherText[3])
  end
  w:EnableMouse(true)
  w:SetMovable(true)
  w:RegisterForDrag("LeftButton")
  -- holds secure buttons, so the game will not let it move, show or hide during a fight
  w:SetScript("OnDragStart", function(self) if not (InCombatLockdown and InCombatLockdown()) then self:StartMoving() end end)
  w:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    ui().rarePos = { point = point, relPoint = relPoint, x = x, y = y }
  end)
  rareTitle = w:CreateFontString(nil, "OVERLAY")
  rareTitle:SetFontObject(S.Font("barS"))
  rareTitle:SetPoint("LEFT", w, "TOPLEFT", 31, -16)
  local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
  close:SetSize(22, 22)
  close:SetPoint("TOPRIGHT", -4, -5)
  close:SetScript("OnClick", ns.safe("rares close", function()
    if InCombatLockdown and InCombatLockdown() then print(PREFIX .. "the rares window can close after the fight.") return end
    rareClosed = zoneNow()
    w:Hide()
    print(PREFIX .. "rares window closed for this zone. /fc rares brings it back.")
  end))
  for i = 1, RARE_MAX do
    local b = CreateFrame("Button", "ClaudeCompanionRareRow" .. i, w, "SecureActionButtonTemplate")
    b:SetSize(RARE_W - 16, 18)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("type1", "macro")
    b:SetAttribute("macrotext", "")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); S.Cell(hl, "row_hl"); hl:SetBlendMode("ADD")
    -- lit while he is up: the one blue thing here
    b.up = b:CreateTexture(nil, "BACKGROUND")
    b.up:SetAllPoints(); S.Cell(b.up, "row_sel"); b.up:SetVertexColor(S.c.storm[1], S.c.storm[2], S.c.storm[3], 0.45); b.up:Hide()
    b.label = b:CreateFontString(nil, "OVERLAY")
    b.label:SetFontObject(S.Font("name"))
    b.label:SetPoint("LEFT", 2, 0)
    b.label:SetJustifyH("LEFT")
    b.rare = false
    b:SetScript("PostClick", ns.safe("rare row", function(self, button, down)
      if down or not self.rare then return end
      if button == "RightButton" then ns.RareArrow(self.rare) else rareClicked(self.rare) end
    end))
    b:SetScript("OnEnter", function(self)
      if not GameTooltip or not self.rare then return end
      local r = self.rare
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(r.n .. "  " .. (r.lvl or "?") .. (r.elite and " rare elite" or " rare"), 1, 0.35, 0.35)
      if r.spots and #r.spots > 0 then GameTooltip:AddLine("Spawns at " .. spotsText(r), 1, 1, 1, true) end
      GameTooltip:AddLine("Left-click: target him if he is in range, and skull him.", 0.7, 0.7, 0.7, true)
      GameTooltip:AddLine("Right-click: arrow to his next spawn point.", 0.7, 0.7, 0.7, true)
      GameTooltip:AddLine("Spawn points and drops are from the quest database. Drop chances are not known.", 0.5, 0.5, 0.5, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:Hide()
    rareRows[i] = b
  end
  for i = 1, RARE_MAX * RARE_ITEMS do
    local it = CreateFrame("Button", nil, w)
    it:SetSize(RARE_W - 36, 16)
    it.label = it:CreateFontString(nil, "OVERLAY")
    it.label:SetFontObject(S.Font("body"))
    it.label:SetPoint("LEFT", 0, 0)
    it.label:SetJustifyH("LEFT")
    it.itemID = false
    it:SetScript("OnEnter", function(self)
      if not GameTooltip or not self.itemID then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if GameTooltip.SetHyperlink then pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. self.itemID) end
      GameTooltip:Show()
    end)
    it:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    it:SetScript("OnClick", ns.safe("rare item", function(self)
      if not self.itemID then return end
      local _, link = getItemInfo("item:" .. self.itemID)
      if link and HandleModifiedItemClick then pcall(HandleModifiedItemClick, link) end
    end))
    it:Hide()
    rareItemRows[i] = it
  end
  -- one hidden button for the key binding: tries every rare of the zone
  rareKeyBtn = CreateFrame("Button", "ClaudeCompanionRareButton", UIParent, "SecureActionButtonTemplate")
  rareKeyBtn:RegisterForClicks("AnyUp", "AnyDown")
  rareKeyBtn:SetAttribute("type", "macro")
  rareKeyBtn:SetAttribute("macrotext", "")
  rareKeyBtn:SetScript("PostClick", ns.safe("rare key", function(_, _, down) if not down then rareClicked(nil) end end))
  local key = ui().rareKey
  if key and SetOverrideBindingClick then pcall(SetOverrideBindingClick, rareKeyBtn, false, key, "ClaudeCompanionRareButton", "LeftButton") end
  w:Hide()
  return w
end

-- Called by ns.SyncTarget every few seconds, never in combat.
function ns.SyncRare()
  local n = notes()
  if not (n and n.rares) then return end
  rareWatch()
  local zone = zoneNow()
  if rareClosed and rareClosed ~= zone then rareClosed = nil end
  local here = ns.RaresHere()
  if #here == 0 and not rareWin then return end
  local w = createRareWin()
  if not w then return end
  local parts = { zone, tostring(rareClosed) }
  for _, e in ipairs(here) do parts[#parts + 1] = e.r.id .. ":" .. table.concat(e.drops, ",") .. ":" .. e.pending end
  local sig = table.concat(parts, "|")
  if sig ~= rareSig then
    rareSig = sig
    local y, k, all = -34, 0, {}
    for i = 1, RARE_MAX do
      local b, e = rareRows[i], here[i]
      if e then
        all[#all + 1] = "/targetexact " .. e.r.n
        b.rare = e.r
        b:SetAttribute("macrotext", "/targetexact " .. e.r.n .. SKULL_TM)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", w, "TOPLEFT", 8, y)
        b:Show()
        y = y - 19
        for j = 1, math.min(#e.drops, RARE_ITEMS) do
          k = k + 1
          local it, id = rareItemRows[k], e.drops[j]
          local d = G.Delta(id)
          it.itemID = id
          it.label:SetText(itemName(id) .. (d and d > 0 and (" |cff66dd66+%d|r"):format(math.floor(d + 0.5)) or ""))
          it:ClearAllPoints()
          it:SetPoint("TOPLEFT", w, "TOPLEFT", 28, y)
          it:Show()
          y = y - 17
        end
        if #e.drops == 0 then
          k = k + 1
          local it = rareItemRows[k]
          it.itemID = false
          it.label:SetText("|cffa89d8achecking his drops...|r")
          it:ClearAllPoints()
          it:SetPoint("TOPLEFT", w, "TOPLEFT", 28, y)
          it:Show()
          y = y - 17
        end
        y = y - 3
      else
        b.rare = false
        b:Hide()
      end
    end
    for i = k + 1, #rareItemRows do rareItemRows[i].itemID = false; rareItemRows[i]:Hide() end
    rareKeyBtn:SetAttribute("macrotext", #all > 0 and (table.concat(all, "\n") .. SKULL_TM) or "")
    rareTitle:SetText("Important rares  |cffc9bba0" .. zone .. "|r")
    w:SetHeight(-y + 8)
    if #here > 0 and rareClosed ~= zone then w:Show() else w:Hide() end
  end
  rareTexts()
end

function ns.ToggleRares()
  if InCombatLockdown and InCombatLockdown() then print(PREFIX .. "in combat, try again after the fight.") return end
  local here = ns.RaresHere()
  if #here == 0 then print(PREFIX .. "no rare with a blue or better drop is known in " .. zoneNow() .. ".") return end
  if rareWin and rareWin:IsShown() then rareClosed = zoneNow() else rareClosed = nil end
  rareSig = nil
  ns.SyncRare()
end

function ns.BindRare(key)
  key = (key or ""):upper():gsub("%s+", "")
  if InCombatLockdown and InCombatLockdown() then print(PREFIX .. "in combat, set the key after the fight.") return end
  createRareWin()
  if not rareKeyBtn or not SetOverrideBindingClick then print(PREFIX .. "this client will not let me bind a key.") return end
  if ClearOverrideBindings then ClearOverrideBindings(rareKeyBtn) end
  if key == "" or key == "NONE" or key == "OFF" then ui().rareKey = nil; print(PREFIX .. "rare key cleared.") return end
  SetOverrideBindingClick(rareKeyBtn, false, key, "ClaudeCompanionRareButton", "LeftButton")
  ui().rareKey = key
  print(PREFIX .. "|cffffffff" .. key .. "|r now tries to target every important rare of the zone you are in.")
end

------------------------------------------------------------------------
-- Black Lotus. The game does not let an addon read the herb dots on the minimap, so this does
-- the two things that are possible: it pings when a known spawn point comes inside minimap range,
-- and it sounds the horn when the tooltip under your mouse (minimap dot or the plant) says Black Lotus.
------------------------------------------------------------------------
local LOTUS, LOTUS_RANGE = "Black Lotus", 220
local lotusSaid, lotusSize, lotusLast, lotusTip, lotusUid = {}, {}, 0, 0, nil
local COMPASS = { "east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east" }

local function sound(id, file)
  local ok, played = false, nil
  if PlaySound then ok, played = pcall(PlaySound, id, "Master") end
  if not (ok and played) and file and PlaySoundFile then pcall(PlaySoundFile, file, "Master") end
end

-- Width and height of a zone map in yards. Asked from the game; a typical zone when it will not say.
local function mapSize(map)
  local s = lotusSize[map]
  if s then return s[1], s[2] end
  local w, h = 4000, 2667
  if C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
    local ok1, _, a = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(0, 0))
    local ok2, _, b = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(1, 1))
    if ok1 and ok2 and type(a) == "table" and type(b) == "table" and a.GetXY and b.GetXY then
      local ax, ay = a:GetXY()
      local bx, by = b:GetXY()
      local d1, d2 = math.abs((ax or 0) - (bx or 0)), math.abs((ay or 0) - (by or 0))
      if d1 > 100 and d2 > 100 then w, h = math.max(d1, d2), math.min(d1, d2) end
    end
  end
  lotusSize[map] = { w, h }
  return w, h
end

-- Spawn points of this map with their distance in yards, nearest first.
local function lotusNear()
  local n = notes()
  local map, px, py = R.PlayerPos()
  local pts = map and px and n and n.lotus and n.lotus[map]
  if not pts then return nil end
  local w, h = mapSize(map)
  local out = {}
  for i, p in ipairs(pts) do
    local dx, dy = (p[1] - px) / 100 * w, (p[2] - py) / 100 * h
    local a = math.deg(math.atan2 and math.atan2(dy, dx) or math.atan(dy, dx))
    out[#out + 1] = { i = i, x = p[1], y = p[2], d = math.sqrt(dx * dx + dy * dy), dir = COMPASS[math.floor((a + 382.5) / 45) % 8 + 1] }
  end
  table.sort(out, function(a, b) return a.d < b.d end)
  return out, map
end

function ns.LotusCheck()
  if not ns.P.Show("lotus") then return end
  if ui().lotusOff then return end
  if IsInInstance and IsInInstance() then return end
  local near, map = lotusNear()
  if not near then return end
  local now = GetTime()
  local fresh, count = nil, 0
  for _, p in ipairs(near) do
    if p.d > LOTUS_RANGE then break end
    count = count + 1
    local key = map .. ":" .. p.i
    if not lotusSaid[key] or now - lotusSaid[key] > 600 then
      fresh = fresh or p
      lotusSaid[key] = now -- each point speaks once in ten minutes
    end
  end
  if not fresh or now - lotusLast < 20 then return end
  lotusLast = now
  alert(("|cffffffffBlack Lotus|r spawn point %d yd %s%s. Check your minimap."):format(math.floor(fresh.d / 10 + 0.5) * 10, fresh.dir,
    count > 1 and (" (" .. count .. " in range)") or ""))
  sound(3175, "Sound\\Interface\\MapPing.ogg")
end

-- The tooltip under the mouse names a Black Lotus that is not an item: a minimap dot or the plant itself.
local function lotusTooltip()
  if not ns.P.Show("lotus") then return end
  if ui().lotusOff or not GameTooltip then return end
  local line = _G.GameTooltipTextLeft1
  local got, text = pcall(function() return line and line.GetText and line:GetText() end)
  text = got and plainStr(text)
  if not text then return end
  local okFind, hit = pcall(string.find, text, LOTUS, 1, true)
  if not (okFind and hit) then return end
  if GameTooltip.GetItem then
    local ok, name, link = pcall(GameTooltip.GetItem, GameTooltip)
    if ok and (name or link) then return end
  end
  -- The plant can only be under the mouse in the game world or on the minimap. A window that prints
  -- the words Black Lotus (the Desk, the Herbs page, a map pin) is not a find. 
  local owner, known = nil, false
  if GameTooltip.GetOwner then
    local okO, o = pcall(GameTooltip.GetOwner, GameTooltip)
    if okO then owner, known = o, true end
  end
  local function worldly(f)
    return f ~= nil and (f == UIParent or f == WorldFrame or f == _G.Minimap or f == _G.MinimapCluster)
  end
  if known and owner ~= nil and not worldly(owner) then
    local onWorld, foci = false, nil
    if GetMouseFoci then
      local okF, t = pcall(GetMouseFoci)
      if okF and type(t) == "table" then foci = t end
    elseif GetMouseFocus then
      local okF, f = pcall(GetMouseFocus)
      if okF and f then foci = { f } end
    end
    if foci then
      for i = 1, #foci do
        if worldly(foci[i]) then onWorld = true break end
      end
    end
    if not onWorld then
      local names, f, n = {}, owner, 0
      while f and n < 5 do
        local okN, nm = pcall(function() return f.GetName and f:GetName() end)
        names[#names + 1] = (okN and plainStr(nm)) or "?"
        local okP, p = pcall(function() return f.GetParent and f:GetParent() end)
        f = okP and p or nil
        n = n + 1
      end
      local u = ui()
      u.lotusSkip = { n = ((u.lotusSkip and u.lotusSkip.n) or 0) + 1, t = time(), who = table.concat(names, " < ") }
      return
    end
  end
  local now = GetTime()
  if now - lotusTip < 30 then return end
  lotusTip = now
  alert("|cff6fd36bBLACK LOTUS is up!|r It is under your mouse right now.")
  sound(8959, "Sound\\Interface\\RaidWarning.ogg")
end
ns.LotusTooltip = lotusTooltip

function ns.LotusHook()
  if not (GameTooltip and GameTooltip.HookScript) then return end
  GameTooltip:HookScript("OnShow", ns.safe("lotus tip", function()
    lotusTooltip()
    if C_Timer and C_Timer.After then C_Timer.After(0.05, ns.safe("lotus tip late", lotusTooltip)) end
  end))
end

function ns.Lotus(arg)
  if not ns.P.Show("lotus") then print(PREFIX .. "Black Lotus pings are for herbalists. show = { lotus = true } in Profile.lua turns them on.") return end
  arg = (arg or ""):gsub("%s+", "")
  if arg == "off" or arg == "on" then
    ui().lotusOff = (arg == "off") or nil
    print(PREFIX .. "Black Lotus pings are " .. (arg == "off" and "off." or "on."))
    return
  end
  local near, map = lotusNear()
  if not near or #near == 0 then print(PREFIX .. "no Black Lotus spawn point is known on this map. They are in Winterspring, Silithus, Burning Steppes, Eastern Plaguelands and Mount Hyjal.") return end
  local p = near[1]
  print(PREFIX .. ("%d Black Lotus spawn points on this map. Nearest: %d,%d, about %d yd %s."):format(#near, math.floor(p.x + 0.5), math.floor(p.y + 0.5), math.floor(p.d / 10 + 0.5) * 10, p.dir))
  if TomTom and TomTom.AddWaypoint then
    if lotusUid and TomTom.RemoveWaypoint then pcall(TomTom.RemoveWaypoint, TomTom, lotusUid) end
    local ok, uid = pcall(TomTom.AddWaypoint, TomTom, map, p.x / 100, p.y / 100, {
      title = "Black Lotus spawn", from = "ClaudeCompanion", persistent = false, minimap = true, world = true, crazy = true, silent = true })
    lotusUid = ok and uid or nil
  end
end

function ns.OnQuestAccepted(questID)
  local n = notes()
  if n and questID and (n.generated or 0) > 0 then
    local note = (n.quests and n.quests[questID]) or (n.onAccept and n.onAccept[questID])
    if note then alert(note) end
  end
  if ns.Goals and ns.Goals._RD then pcall(ns.Goals._RD.reset) end
  if C_Timer and C_Timer.After then C_Timer.After(1.5, R.Refresh) end
  if ns.db and ns.db.settings and ns.db.settings.autoSnap then ns.Snap("accept") end
end

-- Dungeon briefing: what to do and what to roll on in the dungeon you are standing in.
local briefed = {}
function ns.Briefing(manual)
  local n = notes()
  local d, zone = dungeonHere()
  if not d then
    if manual then print(PREFIX .. "no briefing for " .. (zone ~= "" and zone or "this place") .. ".") end
    return
  end
  print(PREFIX .. "|cfff2c14e" .. zone .. " briefing|r")
  for _, l in ipairs(d.tips or {}) do print("  " .. l) end
  print("  |cffa89d8aThe Now tab shows your checklist for this place: quest loot, pick-ups and the drops worth a roll.|r")
  -- consumables
  local p = n.prep
  local missing = {}
  for _, it in ipairs(p and p.items or {}) do
    if it.id == 17030 or it.id == 13446 or it.id == 13444 then
      local have = itemCount(it.id)
      if have == 0 then missing[#missing + 1] = it.n end
    end
  end
  if #missing > 0 then alert("You carry no " .. table.concat(missing, ", no ") .. ".") end
end

local zoneSeen = {}
function ns.OnZoneChanged()
  local n = notes()
  local zone = GetRealZoneText and GetRealZoneText()
  if n and zone and not zoneSeen[zone] then
    if n.dungeons and n.dungeons[zone] and R.InDungeon() then
      zoneSeen[zone] = true
      R.Refresh()
      if C_Timer and C_Timer.After then C_Timer.After(2, ns.safe("briefing", function() ns.Briefing(false) end)) else ns.Briefing(false) end
    elseif n.zones and n.zones[zone] then
      zoneSeen[zone] = true
      print(PREFIX .. "|cfff2c14e" .. zone .. "|r: " .. n.zones[zone])
    end
  end
  lastDrawn = nil
  R.Refresh()
end

function ns.OnRecipes()
  if mode == "prep" then lastDrawn = nil; ns.RedrawPanel(true) end
  local rec = ns.char and ns.char.recipes
  if rec and not ns.recipesAnnounced then
    for prof, r in pairs(rec) do
      if r.t and time() - r.t < 10 then
        ns.recipesAnnounced = true
        print(PREFIX .. "saved your " .. prof .. " recipes (" .. (r.count or 0) .. ").")
      end
    end
  end
end

------------------------------------------------------------------------
-- Snapshot: an instant picture of your state for an assistant to read, with no reload.
-- It draws a block of text on screen for a moment and takes a normal screenshot of it.
------------------------------------------------------------------------
local snapFrame, snapText
local lastSnap = 0

local function snapLines()
  local char = ns.char or {}
  if ns.snapTravel then ns.snapTravel() end
  local t = char.travel or {}
  local n = notes()
  local L = {}
  L[#L + 1] = ("COMPANION SNAP v2  t=%d  %s lvl %s  xp %s/%s  gold %d"):format(time(), tostring(char.name), tostring(UnitLevel("player")),
    tostring(UnitXP and UnitXP("player")), tostring(UnitXPMax and UnitXPMax("player")), math.floor((GetMoney and GetMoney() or 0) / 10000))
  L[#L + 1] = ("zone %s / %s   map %s  %s , %s   world %s , %s"):format(tostring(t.zone), tostring(t.subZone), tostring(t.mapID), tostring(t.x), tostring(t.y), tostring(t.worldX), tostring(t.worldY))
  L[#L + 1] = ("hearth %s  cd %ss   astral recall cd %ss   taxi %s   rxp %s step %s"):format(tostring(t.hearth), tostring(t.hearthCD), tostring(t.astralRecallCD),
    tostring(t.onTaxi), tostring(char.rxp and char.rxp.guide), tostring(char.rxp and char.rxp.step))
  L[#L + 1] = ("route planned %s  step %s of %s  chapter %s  done %s"):format(tostring(n and n.generated), tostring(R.current), tostring(R.total), tostring(R.currentCh), tostring(R.doneCount))
  local since = char.lastSave and char.lastSave.t or (n and n.saveSeen) or 0
  local ev = {}
  for _, e in ipairs(char.events or {}) do
    if e.t and e.t > since and (e.e == "accept" or e.e == "turnin" or e.e == "removed" or e.e == "level") then
      ev[#ev + 1] = e.e:sub(1, 1):upper() .. tostring(e.a)
    end
  end
  L[#L + 1] = "since last save (A accept, T turn in, R removed, L level): " .. (#ev > 0 and table.concat(ev, "  ") or "nothing")
  L[#L + 1] = "QUEST LOG  id : state : progress"
  local cells = {}
  for _, q in ipairs(char.questLog or {}) do
    local prog = {}
    for _, o in ipairs(q.objectives or {}) do
      if o.have and o.need then prog[#prog + 1] = o.have .. "/" .. o.need end
    end
    cells[#cells + 1] = ("%s : %s : %s"):format(tostring(q.id), q.isComplete and "READY" or "open", #prog > 0 and table.concat(prog, " ") or "-")
  end
  for i = 1, #cells, 3 do
    L[#L + 1] = ("%-34s %-34s %s"):format(cells[i] or "", cells[i + 1] or "", cells[i + 2] or "")
  end
  return L
end

function ns.Snap(reason)
  if not Screenshot then print(PREFIX .. "this client has no screenshot call, so snapshots are not available. Use Save now.") return end
  if GetTime() - lastSnap < 3 then return end
  lastSnap = GetTime()
  if not snapFrame then
    snapFrame = CreateFrame("Frame", "ClaudeCompanionSnapFrame", UIParent)
    snapFrame:SetFrameStrata("TOOLTIP")
    snapFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
    snapFrame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", 0, 0)
    local bg = snapFrame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(snapFrame)
    solid(bg, 0, 0, 0, 1)
    snapText = snapFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    pcall(snapText.SetFont, snapText, "Fonts\\ARIALN.TTF", 15, "")
    snapText:SetTextColor(1, 1, 1)
    snapText:SetPoint("TOPLEFT", 12, -8)
    snapText:SetJustifyH("LEFT")
    snapText:SetJustifyV("TOP")
    if snapText.SetSpacing then snapText:SetSpacing(3) end
  end
  local lines = snapLines()
  snapText:SetText(table.concat(lines, "\n"))
  snapFrame:SetHeight(#lines * 18 + 20)
  snapFrame:Show()
  if ns.logEvent then ns.logEvent("snap", reason) end
  C_Timer.After(0.15, function() pcall(Screenshot) end)
  C_Timer.After(0.9, function() snapFrame:Hide() end)
  if reason == "manual" or reason == "button" or reason == "minimap" or reason == "keybind" then
    C_Timer.After(1, function() print(PREFIX .. "snapshot taken (a screenshot of your numbers).") end)
  end
end

------------------------------------------------------------------------
-- Minimap button
------------------------------------------------------------------------
local minimapButton
local function placeMinimapButton()
  local angle = math.rad(ui().minimapAngle or 215)
  local w = ((Minimap:GetWidth() or 140) / 2) + 10
  local h = ((Minimap:GetHeight() or 140) / 2) + 10
  minimapButton:ClearAllPoints()
  minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * w, math.sin(angle) * h)
end

local function createMinimapButton()
  if minimapButton or not Minimap then return end
  local b = CreateFrame("Button", "ClaudeCompanionMinimapButton", Minimap)
  minimapButton = b
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("AnyUp")
  b:RegisterForDrag("LeftButton")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local ground = b:CreateTexture(nil, "BACKGROUND")
  ground:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  ground:SetSize(24, 24)
  ground:SetPoint("CENTER", b, "CENTER", 0, 0)
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetTexture(S.noArt and ICON or (S.ART .. "med_storm_plain"))
  icon:SetSize(20, 20)
  icon:SetPoint("CENTER", b, "CENTER", 0, 0)
  local ring = b:CreateTexture(nil, "OVERLAY")
  ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  ring:SetSize(50, 50)
  ring:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)

  b:SetScript("OnClick", ns.safe("minimap click", function(_, button)
    if button == "RightButton" then
      if IsShiftKeyDown and IsShiftKeyDown() then ns.Snap("minimap") else ns.saveNow("minimap") end
    elseif button == "MiddleButton" then
      ns.Snap("minimap")
    else
      ns.ToggleNotes()
    end
  end))
  b:SetScript("OnEnter", ns.safe("minimap tooltip", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Claude Companion", 0.85, 0.47, 0.34)
    local s = ns.Signal()
    if s then GameTooltip:AddLine(tostring(s.over or "Next") .. ": " .. S.Plain(s.t), 1, 1, 1, true) end
    GameTooltip:AddLine(fundStatus(), 1, 0.82, 0, true)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: show or hide the panel", 1, 1, 1)
    GameTooltip:AddLine("Right-click: save to disk (reloads)", 1, 1, 1)
    GameTooltip:AddLine("Shift-right-click: snapshot, no reload", 1, 1, 1)
    GameTooltip:Show()
  end))
  b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  b:SetScript("OnDragStart", function(self)
    if GameTooltip then GameTooltip:Hide() end
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local px, py = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      if not (mx and px and scale) then return end
      local atan2 = math.atan2 or math.atan
      ui().minimapAngle = math.deg(atan2(py / scale - my, px / scale - mx)) % 360
      placeMinimapButton()
    end)
  end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  placeMinimapButton()
end

------------------------------------------------------------------------
-- Login
------------------------------------------------------------------------
local function tick()
  if ns.Busy and ns.Busy() then return end      -- nothing in combat
  R.Refresh()
  ns.SyncTarget()
  ns.LotusCheck()
  ns.SignalTick()
  -- The gear tab fills in as the client loads item data.
  if panel and panel:IsShown() and G.unloaded > 0 and G.passes < 80 then
    G.passes = G.passes + 1
    G.last = nil
    if mode == "gear" then ns.RedrawPanel(true) end
  end
end

function ns.OnLogin()
  pcall(ns.LotusHook)
  local ok, err = pcall(createMinimapButton)
  if not ok then ns.recordError("minimap button", err) end
  local n = notes()
  R.Refresh()
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(10, ns.safe("route ticker", tick)) end   -- 3 s to 10 s; quest changes refresh at once anyway
  -- gear changes redraw the gear tab
  local ev = CreateFrame("Frame")
  pcall(ev.RegisterEvent, ev, "PLAYER_EQUIPMENT_CHANGED")
  ev:SetScript("OnEvent", ns.safe("gear event", function()
    G.last = nil
    if mode == "gear" then lastDrawn = nil; ns.RedrawPanel(true) end
  end))
  if not n then return end
  local isNew = (n.generated or 0) > 0 and ui().notesSeen ~= n.generated
  if isNew then
    ui().notesSeen = n.generated
    ui().hidden = false
    mode = "now"
    print(PREFIX .. "new plan loaded: raids, gold and gear. The Now tab says what to do next.")
  end
  if not ui().hidden then
    createPanel()
    panel:Show()
  end
  -- warm the item cache quietly so the Gear tab and briefings are ready
  if n.gear and G.HasStats() and C_Timer and C_Timer.After then
    C_Timer.After(8, ns.safe("gear warm", function() G.Compute() end))
    C_Timer.After(20, ns.safe("gear warm", function() G.Compute() end))
    C_Timer.After(40, ns.safe("gear warm", function() G.Compute() end))
  end
end
