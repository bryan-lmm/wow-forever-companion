-- The scan log and, below it, the Auction Desk: the targeted auction house scan.
-- Every time an Auctionator full scan finishes, keep one snapshot of the whole auction house:
-- per item the lowest unit buyout, the quantity listed, the number of listings, and the quantity
-- priced within 10% of the lowest. Auctionator itself keeps only one lowest price per item per day.
-- Saved in ClaudeCompanionScans (its own SavedVariable, so the main save stays small). Reaches disk on
-- /reload or logout. Auctionator is not modified: this only listens for its "scan finished" message.
local ADDON, ns = ...
ns = ns or {}
local SL = {}
ns.ScanLog = SL

local MAX_SCANS = 16      -- newest kept (was 40; the Desk tape below replaces most full scans)
local CHUNK = 1500        -- auctions handled per frame
local PER_STRING = 400    -- items per saved string

local function say(msg)
  if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffd4a017Claude Companion:|r " .. msg) end
end

local function rowOf(e)
  if type(e) ~= "table" then return nil end
  -- summary ("browse") scan: one row per item with its lowest price and the total quantity listed
  if type(e.itemKey) == "table" then
    local id, unit, count = e.itemKey.itemID, e.minPrice, e.totalQuantity
    if type(id) ~= "number" or type(unit) ~= "number" or type(count) ~= "number" then return nil end
    if id <= 0 or unit <= 0 or count <= 0 then return nil end
    return id, unit, count
  end
  local info = e.auctionInfo or e.replicateInfo
  if type(info) ~= "table" then return nil end
  local count, buyout, id = info[3], info[10], info[17]
  if type(count) ~= "number" or type(buyout) ~= "number" or type(id) ~= "number" then return nil end
  if count <= 0 or buyout <= 0 or id <= 0 then return nil end
  return id, math.ceil(buyout / count), count
end

-- flat = { unit, count, unit, count, ... } sorted by unit price. Returns "price*qty,price*qty" for the
-- first maxSteps price steps; a listing within 1% of a step's first price joins that step.
function SL.Ladder(flat, maxSteps)
  local out, base, q = {}, nil, 0
  for x = 1, #flat, 2 do
    local u, c = flat[x], flat[x + 1]
    if base and u <= base * 1.01 then
      q = q + c
    else
      if base then
        out[#out + 1] = base .. "*" .. q
        if #out >= maxSteps then base = nil; break end
      end
      base, q = u, c
    end
  end
  if base and #out < maxSteps then out[#out + 1] = base .. "*" .. q end
  return table.concat(out, ",")
end

-- Whenever the game shows the listings of one stackable item (Auctionator's Sell or Buy page does this), keep
-- its price ladder: up to 25 steps. No extra requests are sent; this only reads what the game already returned.
local lastLadder = {}
function SL.OnCommodity(itemID)
  if type(itemID) ~= "number" or not (C_AuctionHouse and C_AuctionHouse.GetNumCommoditySearchResults) then return end
  if ns.Desk and ns.Desk.watching and ns.Desk.watching[itemID] then return end   -- the Desk keeps its own tape of these
  local now = time()
  if lastLadder[itemID] and now - lastLadder[itemID] < 20 then return end
  local n = C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0
  if n <= 0 then return end
  lastLadder[itemID] = now
  local flat, total = {}, 0
  for i = 1, math.min(n, 600) do
    local r = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
    if r and type(r.unitPrice) == "number" and type(r.quantity) == "number" and r.unitPrice > 0 then
      flat[#flat + 1] = r.unitPrice; flat[#flat + 1] = r.quantity; total = total + r.quantity
    end
  end
  if #flat == 0 then return end
  ClaudeCompanionScans = ClaudeCompanionScans or {}
  local S = ClaudeCompanionScans
  S.ladders = S.ladders or {}
  local L = S.ladders[itemID]
  if not L then L = {}; S.ladders[itemID] = L end
  L[#L + 1] = now .. "|" .. total .. "|" .. n .. "|" .. SL.Ladder(flat, 25)
  while #L > 12 do table.remove(L, 1) end
end

local job
local function step()
  local j = job
  if not j then return end
  local data, n = j.data, j.n
  local stop = math.min(j.i + CHUNK - 1, n)
  if j.pass == 1 then
    local mn, qty, cnt = j.mn, j.qty, j.cnt
    for i = j.i, stop do
      local id, unit, count = rowOf(data[i])
      if id then
        local m = mn[id]
        if not m or unit < m then mn[id] = unit end
        qty[id] = (qty[id] or 0) + count
        cnt[id] = (cnt[id] or 0) + 1
        if j.kind ~= "browse" then
          local r = j.rows[id]
          if not r then r = {}; j.rows[id] = r end
          r[#r + 1] = unit * 100000 + (count < 100000 and count or 99999)   -- price and count packed in one number
        end
      else
        j.skipped = j.skipped + 1
      end
    end
  else
    local mn, near = j.mn, j.near
    for i = j.i, stop do
      local id, unit, count = rowOf(data[i])
      if id and j.kind ~= "browse" and unit <= mn[id] * 1.1 then near[id] = (near[id] or 0) + count end
    end
  end
  j.i = stop + 1
  if j.i > n then
    if j.pass == 1 then
      j.pass, j.i = 2, 1
    elseif j.kind ~= "browse" and not j.ladderDone then
      -- pass 3 (full scans only): price ladder per item, 150 items a frame
      if not j.ids then
        j.ids = {}
        for id in pairs(j.mn) do j.ids[#j.ids + 1] = id end
        table.sort(j.ids)
        j.k, j.lad = 1, {}
      end
      local last = math.min(j.k + 149, #j.ids)
      for k = j.k, last do
        local id = j.ids[k]
        local r = j.rows[id]
        if r and #r > 1 then
          table.sort(r)
          local packed = {}
          for x = 1, #r do local u = math.floor(r[x] / 100000); packed[#packed + 1] = u; packed[#packed + 1] = r[x] - u * 100000 end
          j.lad[id] = SL.Ladder(packed, 8)
        end
      end
      j.k = last + 1
      if j.k > #j.ids then j.ladderDone = true; j.rows = nil end
      C_Timer.After(0, SL._step)
      return
    else
      job = nil
      local ids = {}
      for id in pairs(j.mn) do ids[#ids + 1] = id end
      table.sort(ids)
      local parts, buf = {}, {}
      for k = 1, #ids do
        local id = ids[k]
        local row = id .. ":" .. j.mn[id] .. ":" .. j.qty[id] .. ":" .. j.cnt[id] .. ":" .. (j.near[id] or 0)
        if j.lad and j.lad[id] then row = row .. ":" .. j.lad[id] end
        buf[#buf + 1] = row
        if #buf >= PER_STRING then parts[#parts + 1] = table.concat(buf, ";"); buf = {} end
      end
      if #buf > 0 then parts[#parts + 1] = table.concat(buf, ";") end
      ClaudeCompanionScans = ClaudeCompanionScans or {}
      local S = ClaudeCompanionScans
      S.v = 1
      S.cols = "id:min:qty:listings:nearQty (browse scans: listings = variants, nearQty = 0); full scans add :ladder = price*qty steps, cheapest first, prices within 1% merged"
      S.scans = S.scans or {}
      local who = (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
      local fac = UnitFactionGroup and UnitFactionGroup("player") or nil
      S.scans[#S.scans + 1] = { t = j.t, kind = j.kind, auctions = n, skipped = j.skipped, items = #ids, by = who, faction = fac, d = parts }
      while #S.scans > MAX_SCANS do table.remove(S.scans, 1) end
      -- full scans carry ladders and are about three times the size: keep the newest 10 of them
      local full = 0
      for k = #S.scans, 1, -1 do
        if S.scans[k].kind ~= "browse" then
          full = full + 1
          if full > 10 then table.remove(S.scans, k) end
        end
      end
      say(("scan logged: %d items (%s scan). It is saved to disk at your next /reload or logout."):format(#ids, j.kind == "browse" and "summary" or "full"))
      return
    end
  end
  C_Timer.After(0, SL._step)
end
SL._step = function()
  local ok, err = pcall(step)
  if not ok then
    job = nil
    if ns.recordError then ns.recordError("scanlog", err) end
  end
end

function SL.OnScan(data, kind)
  if type(data) ~= "table" or #data == 0 or job then return end
  job = { kind = kind, rows = {}, data = data, n = #data, i = 1, pass = 1, t = time(), mn = {}, qty = {}, cnt = {}, near = {}, skipped = 0 }
  C_Timer.After(0, SL._step)
end

function SL.Hook()
  if SL.hooked then return true end
  local A = _G.Auctionator
  if not (A and A.EventBus and A.EventBus.Register) then return false end
  local name = (A.FullScan and A.FullScan.Events and A.FullScan.Events.ScanComplete) or "get_all_scan_complete"
  local browse = (A.IncrementalScan and A.IncrementalScan.Events and A.IncrementalScan.Events.ScanComplete) or "full_incremental_scan_complete"
  local listener = { ReceiveEvent = function(_, event, data)
    if event == name or event == browse then
      local ok, err = pcall(SL.OnScan, data, event == browse and "browse" or "full")
      if not ok and ns.recordError then ns.recordError("scanlog recv", err) end
    end
  end }
  local ok = pcall(A.EventBus.Register, A.EventBus, listener, { name, browse })
  SL.hooked = ok and true or false
  return SL.hooked
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
pcall(f.RegisterEvent, f, "AUCTION_HOUSE_SHOW")
pcall(f.RegisterEvent, f, "COMMODITY_SEARCH_RESULTS_UPDATED")
f:SetScript("OnEvent", function(_, event, itemID)
  if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    local ok, err = pcall(SL.OnCommodity, itemID)
    if not ok and ns.recordError then ns.recordError("scanlog ladder", err) end
    return
  end
  if not SL.Hook() and C_Timer and C_Timer.After then C_Timer.After(5, SL.Hook) end
end)

SLASH_CLAUDESCANLOG1 = "/ccscans"
SlashCmdList.CLAUDESCANLOG = function()
  local S = ClaudeCompanionScans
  local n = S and S.scans and #S.scans or 0
  local last = n > 0 and S.scans[n] or nil
  local nl = 0
  if S and S.ladders then for _ in pairs(S.ladders) do nl = nl + 1 end end
  say(("%d scans kept%s. Price ladders for %d items. Auctionator hook: %s."):format(n, last and (", last " .. date("%b %d %H:%M", last.t) .. " with " .. last.items .. " items") or "", nl, SL.hooked and "on" or "OFF"))
end

------------------------------------------------------------------------
-- THE AUCTION DESK: a targeted auction house scan. Instead of scanning the whole house it asks only for the things you
-- trade, hold, craft with or raid with.
-- What this does while the auction house is open:
--   1. Asks the game for the listings of about 60 items (the playbook below, what you hold, what you posted),
--      one small request each, the same request the game sends when you click an item. About 30 seconds.
--      It gets every price step, not only the lowest price, so it knows where the walls are.
--   2. Turns that into calls in a panel beside the auction house: BUY, SELL, RELIST, HOLD, with the price.
--   3. Keeps a tape of each item (stock and price steps over the evening) in ClaudeCompanionScans.tape.
--   4. Optional (show = { picture = true } in Profile.lua): "Send picture" draws the fresh data as a block of colored
--      squares and takes a screenshot. tools/beacon.py turns that back into exact numbers, with no /reload.
--      (The game writes addon files only on /reload or logout.)
-- It never buys, posts or cancels. Auctionator is not modified; only the game's own auction house calls are used.
-- Lessons built in, keep them:
--   * When you open an item the game first reports an empty list marked as unfinished, and the real list a moment later.
--     An empty unfinished list is "still loading": never saved, never shown.
--   * The books learn of a purchase only when its mail is seen, so units in the mailbox and purchases noted the moment
--     the game confirms them count as yours. Otherwise the Desk says BUY twice.
--   * Every square of the picture is one texture. Over about 4,000 bytes the whole interface stops drawing for a moment.
------------------------------------------------------------------------
local function initDesk()
  local D = {}
  ns.Desk = D
  local floor, max, min, abs, ceil = math.floor, math.max, math.min, math.abs, math.ceil
  local AH = C_AuctionHouse

  local CFG = {
    gap = 0.12,           -- seconds between an answer and my next request (lets your own clicks go first)
    timeout = 6,          -- seconds to wait for one item's answer
    loadWait = 3,         -- seconds to wait for the list after the game answered "still loading" (0.27.4)
    infoWait = 2.5,       -- seconds to wait for the game to load an item it has not seen yet
    retries = 1,
    maxRows = 300,        -- price points read per item
    hotEvery = 240,       -- seconds between rescans of the items you hold, posted or have high conviction on
    fullEvery = 900,      -- seconds between rescans of the whole list
    foreignPause = 2.5,   -- seconds I stay quiet after an answer to a request that is not mine (your clicks, Auctionator)
    foreignWait = 8,      -- seconds I wait at most for that answer once such a request has gone out
    openWait = 4,         -- seconds after the window opens before my first request (the game sends its own first)
    failWait = 10,        -- seconds I stay quiet after the game refuses a request ("Internal auction error")
    quiet = 6,            -- an automatic pass only starts after this many seconds without your own requests
    snipeMinUnit = 5000,  -- a snipe is only for things worth 50s or more each ...
    snipeMinProfit = 20000,   -- ... and only when the lot makes 2g or more after the cut
    demandCap = 3,        -- buying measured at the cheap end may lift demand to this many times the daily average
    maxWatch = 72,
    tapeHot = 300, tapeCold = 120, tapeSteps = 10,   -- lines kept per item in the save (40 and 12 before 0.27.1)
    cell = 6, cols = 200, -- beacon: square size in screen pixels, squares per row
    beaconBytes = 4000,   -- most the picture carries: about 55 rows of squares. NEVER raise it: see 0.27.6 above
  }
  D.CFG = CFG

  ----------------------------------------------------------------------
  -- THE PLAYBOOK: what every scan looks at. Prices in copper. It ships WITHOUT buy or sell numbers, because a fair price
  -- differs by realm and week. Put your own items and numbers in Profile.lua (`watch`), same fields; they win over these.
  -- tier A = you flip it, B = you farm or make it to sell, C = a price that matters (watch only).
  -- Sell calls are made for tier A and B, and for anything you have listed.
  -- buy: buy at or under this. walk: do not chase over this. size: full position. sell: fair evening price.
  -- floor: never sell under this. peak: price to ask when the market is nearly empty. eve: false = no evening lift.
  -- prof: tier B only for someone with that profession, else watch only.
  ----------------------------------------------------------------------
  local PLAYBOOK = {
    ver = 1,
    asof = "",
    peakFrom = 19.5, peakTo = 23.75,      -- your server's busy evening hours by your own clock: `evening` in Profile.lua
    items = {
      { id = 13468, n = "Black Lotus", prof = "Herbalism" },
      { id = 13463, n = "Dreamfoil", prof = "Herbalism" },
      { id = 13464, n = "Golden Sansam", prof = "Herbalism" },
      { id = 13465, n = "Mountain Silversage", prof = "Herbalism" },
      { id = 13466, n = "Plaguebloom", prof = "Herbalism" },
      { id = 13467, n = "Icecap", prof = "Herbalism" },
      { id = 248821, n = "Demonsage", prof = "Herbalism" },
      { id = 248822, n = "Death Lotus", prof = "Herbalism" },
      { id = 248823, n = "Marefoil", prof = "Herbalism" },
      { id = 8846, n = "Gromsblood", prof = "Herbalism" },
      { id = 10620, n = "Thorium Ore", prof = "Mining", eve = false },
      { id = 12363, n = "Arcane Crystal", prof = "Mining", eve = false },
      { id = 12359, n = "Thorium Bar", prof = "Mining", eve = false },
      { id = 8170, n = "Rugged Leather", prof = "Skinning", eve = false },
      { id = 12360, n = "Arcanite Bar", prof = "Alchemy", eve = false },
      { id = 14342, n = "Mooncloth", prof = "Tailoring", eve = false },
      { id = 16203, n = "Greater Eternal Essence", prof = "Enchanting", eve = false },
      { id = 14344, n = "Large Brilliant Shard", prof = "Enchanting", eve = false },
      { id = 20725, n = "Nexus Crystal", prof = "Enchanting", eve = false },
      { id = 14047, n = "Runecloth", tier = "C", eve = false },
      { id = 7080, n = "Essence of Water", tier = "C", eve = false },
      { id = 13444, n = "Major Mana Potion", tier = "C" },
      { id = 13446, n = "Major Healing Potion", tier = "C" },
      { id = 13512, n = "Flask of Supreme Power", tier = "C" },
      { id = 13511, n = "Flask of Distilled Wisdom", tier = "C" },
      { id = 13510, n = "Flask of the Titans", tier = "C" },
    },
  }
  do
    local e = ns.P.Data().evening
    if type(e) == "table" and tonumber(e[1]) and tonumber(e[2]) then PLAYBOOK.peakFrom, PLAYBOOK.peakTo = e[1], e[2] end
  end
  D.PLAYBOOK = PLAYBOOK

  local COL = { green = "|cff6fd36b", red = "|cffff5a4d", gold = "|cfff2c14e", dim = "|cff988e7c", white = "|cfff3e9d6",
    yellow = "|cffffc94d", blue = "|cff9db0c4", purple = "|cffc58bff", orange = "|cffff9a3c" }

  ----------------------------------------------------------------------
  -- small helpers
  ----------------------------------------------------------------------
  local function chat(msg)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffd4a017Auction Desk:|r " .. msg) end
  end
  D.Say = chat

  local function store()
    ClaudeCompanionScans = ClaudeCompanionScans or {}
    local s = ClaudeCompanionScans
    if type(s.desk) ~= "table" then s.desk = {} end
    return s, s.desk
  end

  local function commas(n)
    local s = tostring(floor(n + 0.5))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    if out:sub(1, 1) == "," then out = out:sub(2) end
    return out
  end
  D.N = commas

  -- a price, exact: 14500 -> "1g 45s", 189998 -> "18g 99s 98c", 4497 -> "44s 97c", 85 -> "85c"
  local function P(c)
    if type(c) ~= "number" then return "?" end
    local neg = c < 0 and "-" or ""
    c = floor(abs(c) + 0.5)
    -- 0.31.0: written like the game writes it, still exact: 11650 -> "1g 16s 50c"
    local g, s, k = floor(c / 10000), floor(c / 100) % 100, c % 100
    local t = {}
    if g > 0 then t[#t + 1] = g .. "g" end
    if s > 0 then t[#t + 1] = s .. "s" end
    if k > 0 or #t == 0 then t[#t + 1] = k .. "c" end
    return neg .. table.concat(t, " ")
  end
  D.P = P
  -- a total or an average, rounded: 1412300 -> "141g", 831249 -> "83g 12s"
  local function T(c)
    if type(c) ~= "number" then return "?" end
    local neg = c < 0 and "-" or ""
    c = floor(abs(c) + 0.5)
    if c >= 1000000 then return neg .. commas(c / 10000) .. "g" end
    if c >= 10000 then return neg .. P(floor(c / 100 + 0.5) * 100) end
    return neg .. P(c)
  end
  D.T = T

  local function logLine(kind, text)
    local _, d = store()
    d.log = d.log or {}
    d.log[#d.log + 1] = time() .. " " .. kind .. " " .. tostring(text)
    while #d.log > 200 do table.remove(d.log, 1) end
  end

  -- 19.5 -> "7:30 PM"
  function D.Clock(h)
    local hh, mm = floor(h), floor((h - floor(h)) * 60 + 0.5)
    local ap = hh >= 12 and "PM" or "AM"
    hh = hh % 12
    if hh == 0 then hh = 12 end
    return ("%d:%02d %s"):format(hh, mm, ap)
  end

  local function hourNow()
    local ok, t = pcall(date, "*t")
    if ok and type(t) == "table" then return (t.hour or 0) + (t.min or 0) / 60 end
    return 12
  end
  D.HourNow = hourNow

  local function itemName(id)
    local w = D.watching and D.watching[id]
    if w and w.n then return w.n end
    local gi = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if gi then
      local ok, name = pcall(gi, id)
      if ok and type(name) == "string" then return name end
    end
    local md = ClaudeCompanionMarketData
    local m = md and md.items and md.items[tostring(id)]
    if m and m.n then return m.n end
    return "item " .. tostring(id)
  end

  local function soldPerDay(id)
    local md = ClaudeCompanionMarketData
    local m = md and md.items and md.items[tostring(id)]
    local v = m and tonumber(m.spd)
    if v and v > 0 then return v end
    return nil
  end

  -- what is in your bags right now (the game's count; the saved bag table as a fallback)
  local function bagCount(id)
    local c = 0
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    if fn then
      local ok, n = pcall(fn, id)
      if ok and type(n) == "number" then c = n end
    end
    local ch = ns.char
    if type(ch) == "table" then
      local saved = 0
      for _, k in ipairs({ "bags", "reagent" }) do
        local t = type(ch[k]) == "table" and ch[k][id]
        if type(t) == "table" then saved = saved + (tonumber(t.count) or 0) end
      end
      if c == 0 and saved > 0 and not fn then c = saved end
    end
    return c
  end
  D.BagCount = bagCount

  -- what you paid for the units you still have: the newest bought lots, as many units as the books say are unsold
  local costCache, costAt = nil, 0
  local function costTable()
    if costCache and GetTime() - costAt < 30 then return costCache end
    local out = {}
    local ch = ns.char
    local trades = type(ch) == "table" and type(ch.ledger) == "table" and ch.ledger.trades
    local by = {}
    if type(trades) == "table" then
      for _, r in ipairs(trades) do
        if type(r) == "table" and r.n and not r.seed then
          local e = by[r.n]
          if not e then e = { lots = {}, bought = 0, sold = 0 }; by[r.n] = e end
          local q = tonumber(r.q) or 1
          if r.k == "b" and tonumber(r.p) then
            e.lots[#e.lots + 1] = { q = q, each = r.p / max(1, q), t = r.t }
          elseif r.k == "s" then
            -- 0.27.5: a sale takes the oldest lots bought before it; what no lot covers was farmed. (Until now
            -- it was all buys minus all sales, so an item you also farm, like Demonsage, never showed a cost.)
            local need = q
            for _, lot in ipairs(e.lots) do
              if need <= 0 then break end
              local take = min(lot.q, need)
              lot.q = lot.q - take
              need = need - take
            end
          end
        end
      end
    end
    -- 0.27.5: purchases the Desk saw that the books do not hold yet (the books read a purchase from its mail)
    local _, dk = store()
    if type(dk.bought) == "table" then
      local me = D.CharKey and D.CharKey() or ""
      for _, w in ipairs(dk.bought) do
        if type(w) == "table" and (w.c == nil or w.c == me) and type(w.n) == "string" and type(w.q) == "number" and w.q > 0
            and type(w.p) == "number" and w.p > 0 then
          local e = by[w.n]
          if not e then e = { lots = {} }; by[w.n] = e end
          e.lots[#e.lots + 1] = { q = w.q, each = w.p / w.q, t = w.t }
        end
      end
    end
    for name, e in pairs(by) do
      local open = 0
      for _, lot in ipairs(e.lots) do open = open + lot.q end
      if open > 0 then out[name] = { open = open, lots = e.lots } end
    end
    costCache, costAt = out, GetTime()
    return out
  end
  function D.CostReset() costCache = nil end

  -- unit cost of `units` units of this item (newest lots first); nil when you did not buy them
  local function unitCost(name, units)
    local e = costTable()[name]
    if not e or units <= 0 then return nil end
    local need = min(units, e.open)
    local got, cost = 0, 0
    for i = #e.lots, 1, -1 do
      local lot = e.lots[i]
      local take = min(lot.q, need - got)
      if take > 0 then cost = cost + take * lot.each; got = got + take end
      if got >= need then break end
    end
    if got <= 0 then return nil end
    return cost / got, got
  end
  D.UnitCost = unitCost

  ----------------------------------------------------------------------
  -- 0.27.5: what is yours but neither in your bags nor listed: the mailbox
  ----------------------------------------------------------------------
  -- Two sources, and the Desk reads no mail itself.
  -- (1) The books' picture of the mailbox at your last visit: ns.char.ledger.inbox counts the auction mails by
  --     "kind|item|amount|units" (b = won, x = expired, c = cancelled; all three hold items, a sale holds gold).
  -- (2) Purchases the Desk saw the game confirm (D.BuyHook), kept in the save as desk.bought. The books cannot
  --     know of them yet: they log a purchase when its mail is first seen.
  -- [item name] = units
  function D.InboxUnits()
    local ch = ns.char
    local inbox = type(ch) == "table" and type(ch.ledger) == "table" and ch.ledger.inbox or nil
    if D.inboxMap and D.inboxOf == inbox and GetTime() - (D.inboxAt or 0) < 5 then return D.inboxMap end
    local out = {}
    if type(inbox) == "table" then
      for key, c in pairs(inbox) do
        if type(key) == "string" and type(c) == "number" and c > 0 then
          local name, q = key:match("^[bxc]|(.+)|[^|]*|(%d+)$")
          if name then out[name] = (out[name] or 0) + tonumber(q) * c end
        end
      end
    end
    D.inboxMap, D.inboxOf, D.inboxAt = out, inbox, GetTime()
    return out
  end

  -- This character as the addon keys it. The mailbox is one character's; the Desk's save is the whole account's,
  -- so every purchase noted carries the key (c) and counts only for that character.
  function D.CharKey()
    if D.charKey then return D.charKey end
    if ns.char and ns.db and type(ns.db.characters) == "table" then
      for k, v in pairs(ns.db.characters) do
        if v == ns.char and type(k) == "string" then D.charKey = k; return k end
      end
    end
    return ""
  end

  -- units of this item in the mailbox, and how many of them you bought since your last visit there
  function D.MailUnits(id, name)
    local n = D.InboxUnits()[name] or 0
    local fresh = 0
    local _, d = store()
    if type(d.bought) == "table" then
      local me = D.CharKey()
      for _, w in ipairs(d.bought) do
        if type(w) == "table" and w.id == id and type(w.q) == "number" and (w.c == nil or w.c == me) then fresh = fresh + w.q end
      end
    end
    return n + fresh, fresh
  end

  -- "All 71 are in your mailbox. " / "50 of your 83 are in your mailbox. ": the start of a call's second line
  function D.MailNote(mail, have)
    if type(mail) ~= "number" or mail <= 0 then return "" end
    if mail >= have then return mail == 1 and "It is in your mailbox. " or ("All %s are in your mailbox. "):format(commas(mail)) end
    return ("%s of your %s %s in your mailbox. "):format(commas(mail), commas(have), mail == 1 and "is" or "are")
  end

  -- A purchase the Desk noted leaves desk.bought when
  --   the books have logged it: they stamp a purchase with its mail's arrival time, so it is the same item bought
  --     from 5 minutes before to 65 minutes after (one mail, or several that add up). From then on source (1)
  --     above carries those units, so nothing is counted twice;
  --   or the whole mailbox was listed 2 minutes or more after the purchase and the books found no such mail
  --     (taken out before they could read it). Sooner than that the list can be an old one: the game refreshes
  --     the mailbox once a minute at most;
  --   or it is two days old.
  function D.MailSync()
    local _, d = store()
    local B = d.bought
    if type(B) ~= "table" or #B == 0 then return 0 end
    local nowT = time()
    local ch = ns.char
    local trades = type(ch) == "table" and type(ch.ledger) == "table" and ch.ledger.trades
    D.boughtUsed = D.boughtUsed or setmetatable({}, { __mode = "k" })
    local used = D.boughtUsed
    local look = D.mailLook
    local settled = look and look.full and GetTime() - look.gt >= 1 and not (ns.Busy and ns.Busy())
    local gone = 0
    local me = D.CharKey()
    local i = 1
    while i <= #B do
      local w = B[i]
      local why
      if type(w) ~= "table" or type(w.t) ~= "number" or type(w.q) ~= "number" or type(w.id) ~= "number" then
        why = "bad"
      elseif w.c ~= nil and w.c ~= me then
        if nowT - w.t > 2 * 86400 then why = "old" end      -- another character's: only its own mailbox settles it
      else
        if type(trades) == "table" then
          local hits, sum = {}, 0
          for k = #trades, max(1, #trades - 600), -1 do
            local r = trades[k]
            if type(r) == "table" and r.k == "b" and not r.seed and r.n == w.n and type(r.t) == "number"
                and r.t >= w.t - 300 and r.t <= w.t + 3900 and not used[r] then
              hits[#hits + 1] = r
              sum = sum + (tonumber(r.q) or 1)
            end
          end
          if sum >= w.q then
            local need = w.q
            for h = #hits, 1, -1 do      -- oldest first
              if need <= 0 then break end
              used[hits[h]] = true
              need = need - (tonumber(hits[h].q) or 1)
            end
            why = "seen"
          end
        end
        if not why and settled and look.t >= w.t + 120 then why = "gone" end
        if not why and nowT - w.t > 2 * 86400 then why = "old" end
      end
      if why then
        table.remove(B, i)
        gone = gone + 1
        if why ~= "bad" then logLine("mail", ("%s id=%d q=%d after=%d"):format(why, w.id, w.q, max(0, nowT - w.t))) end
      else
        i = i + 1
      end
    end
    if gone > 0 then D.CostReset(); D.dirtyAn = true; D.dirty = true end
    return gone
  end

  -- You pressed the final Buy on a commodity: the game's own C_AuctionHouse.ConfirmCommoditiesPurchase(itemID,
  -- quantity) was called (by its own window or by Auctionator's, it is the only way to buy one), and the game
  -- answers with COMMODITY_PURCHASE_SUCCEEDED or _FAILED. The Desk watches both. It never calls either.
  function D.BuyHook(itemID, quantity)
    if type(itemID) ~= "number" or type(quantity) ~= "number" or quantity < 1 then return end
    local try = { id = itemID, q = floor(quantity), at = GetTime(), gold = GetMoney and GetMoney() or nil }
    D.buyTry = try
    -- a client that sends neither answer: gold gone 3 seconds later means it went through
    C_Timer.After(3, function() pcall(D.BuyDone, try, "gold") end)
  end

  function D.BuyDone(try, how)
    if type(try) ~= "table" or try.done then return end
    local spent
    local m = GetMoney and GetMoney() or nil
    if type(m) == "number" and type(try.gold) == "number" and m < try.gold then spent = try.gold - m end
    if how == "gold" and not spent then return end      -- no answer yet and no gold gone: a late answer still counts
    try.done = true
    if D.buyTry == try then D.buyTry = nil end
    local _, d = store()
    if type(d.bought) ~= "table" then d.bought = {} end
    local me = D.CharKey()
    local w = { t = time(), id = try.id, n = itemName(try.id), q = try.q, p = spent, c = me ~= "" and me or nil }
    d.bought[#d.bought + 1] = w
    while #d.bought > 60 do table.remove(d.bought, 1) end
    logLine("bought", ("id=%d q=%d paid=%s by=%s"):format(try.id, try.q, tostring(spent or 0), how))
    D.CostReset()
    D.dirtyAn = true
    D.dirty = true
    if not spent then
      -- the gold can leave a moment after the answer
      C_Timer.After(1, function()
        local m2 = GetMoney and GetMoney() or nil
        if not w.p and type(m2) == "number" and type(try.gold) == "number" and m2 < try.gold then
          w.p = try.gold - m2
          D.CostReset()
          D.dirtyAn = true
          D.dirty = true
        end
      end)
    end
  end

  function D.HookBuys()
    if D.buyHooked then return true end
    if not (AH and hooksecurefunc and type(AH.ConfirmCommoditiesPurchase) == "function") then return false end
    local ok = pcall(hooksecurefunc, AH, "ConfirmCommoditiesPurchase", function(itemID, quantity)
      local okH, err = pcall(D.BuyHook, itemID, quantity)
      if not okH and ns.recordError then ns.recordError("desk buy hook", err) end
    end)
    D.buyHooked = ok and true or false
    return D.buyHooked
  end

  -- The mailbox is open and its list changed. The books read it 0.3 seconds after each change; the Desk notes
  -- how much is listed and settles up once the list has been still for a moment.
  function D.MailLook()
    if not GetInboxNumItems then return end
    local ok, n, total = pcall(GetInboxNumItems)
    if not ok or type(n) ~= "number" then return end
    if type(total) ~= "number" then total = n end
    local L = D.mailLook
    if not L or L.visit ~= D.mailVisit then L = { visit = D.mailVisit, most = 0 }; D.mailLook = L end
    if n > L.most then L.most = n end
    L.n, L.total, L.t, L.gt = n, total, time(), GetTime()
    -- full = the list is loaded (it shows mail, or showed some earlier in this visit) and nothing waits unlisted
    L.full = L.most > 0 and total <= n
  end

  function D.MailSettle()
    D.mailTimer = nil
    local L = D.mailLook
    if L and GetTime() - L.gt < 1.2 then D.MailSoon() return end     -- still changing
    D.inboxMap = nil
    pcall(D.MailSync)
    D.CostReset()
    D.dirtyAn = true
    D.dirty = true
  end

  function D.MailSoon()
    if D.mailTimer then return end
    D.mailTimer = true
    C_Timer.After(1.5, function() local ok, err = pcall(D.MailSettle); if not ok then D.mailTimer = nil; if ns.recordError then ns.recordError("desk mail", err) end end end)
  end

  ----------------------------------------------------------------------
  -- the watch list: playbook + your posted auctions + your Market page list + valuable things in your bags
  ----------------------------------------------------------------------
  D.watching, D.watch = {}, {}

  local function nameToId(name)
    if type(name) ~= "string" then return nil end
    for _, e in ipairs(PLAYBOOK.items) do if e.n == name then return e.id end end
    local gi = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if gi then
      local ok, _, link = pcall(gi, name)
      local id = ok and type(link) == "string" and tonumber(link:match("item:(%d+)"))
      if id then return id end
    end
    local md = ClaudeCompanionMarketData
    if md and md.items then
      for k, v in pairs(md.items) do if v.n == name then return tonumber(k) end end
    end
  end

  -- one playbook entry with outside limits laid over it; anything of the wrong type is left out, so a bad
  -- notes file cannot break a call
  local OVER_NUM = { buy = true, walk = true, size = true, sell = true, floor = true, peak = true, peakFrom = true, peakTo = true }
  function D.Overlay(e, s)
    local m = {}
    for k, v in pairs(e) do m[k] = v end
    for k, v in pairs(s) do
      if OVER_NUM[k] then
        -- false takes the built-in value away; buy = 0 or false means "no buying today": no BUY and no SNIPE call
        if v == false or (k == "buy" and v == 0) then
          m[k] = nil
          if k == "buy" then m.nobuy = true end
        elseif type(v) == "number" and v >= 0 and v < 1e9 then
          m[k] = v
          if k == "buy" then m.nobuy = nil end
        end
      elseif k == "tier" then
        if v == "A" or v == "B" or v == "C" then m.tier = v end
      elseif k == "n" or k == "why" then
        if type(v) == "string" then m[k] = v:sub(1, 200) end
      elseif k == "eve" then
        if type(v) == "boolean" then m.eve = v end
      end
    end
    return m
  end

  function D.BuildWatch()
    local list, seen = {}, {}
    local function add(id, tier, pb, n)
      if type(id) ~= "number" or id <= 0 or seen[id] or #list >= CFG.maxWatch then return end
      seen[id] = true
      local w = { id = id, tier = tier, pb = pb, n = (pb and pb.n) or n }
      list[#list + 1] = w
    end
    -- Limits from outside the game, in Notes.lua (read at /reload):
    --   ClaudeCompanionNotes.desk.items = a whole list that replaces the playbook's, or
    --   ClaudeCompanionNotes.desk.set[id] = { buy =, walk =, size =, sell =, floor =, peak =, why = } laid over the
    --   entry of that id field by field (an id the list does not have is added when it has a name n; false takes
    --   a built-in number away; buy = 0 or false = no buying today). With both, set is laid over items.
    --   ClaudeCompanionNotes.desk.asof = the text the panel shows as the playbook's date.
    local notes = type(ClaudeCompanionNotes) == "table" and type(ClaudeCompanionNotes.desk) == "table" and ClaudeCompanionNotes.desk or nil
    local over = notes and notes.items
    local items = type(over) == "table" and over or PLAYBOOK.items
    local mine = ns.P.Data().watch            -- your own, first: they win over the built-in entry of the same item
    if type(mine) == "table" then
      local all = {}
      for _, e in ipairs(mine) do all[#all + 1] = e end
      for _, e in ipairs(items) do all[#all + 1] = e end
      items = all
    end
    local set = notes and type(notes.set) == "table" and notes.set or nil
    local used = {}
    for _, e in ipairs(items) do
      if type(e) == "table" then
        local s = set and set[e.id]
        if type(s) == "table" then e = D.Overlay(e, s); used[e.id] = true end
        add(e.id, e.tier or (e.prof and ns.P.Has(e.prof) and "B") or "C", e)
      end
    end
    if set then
      local ids = {}
      for id, s in pairs(set) do
        if type(id) == "number" and type(s) == "table" and not used[id] and type(s.n) == "string" then ids[#ids + 1] = id end
      end
      table.sort(ids)
      for _, id in ipairs(ids) do
        local e = D.Overlay({ id = id }, set[id])
        add(id, e.tier or "C", e)
      end
    end
    D.asof = (notes and type(notes.asof) == "string" and notes.asof ~= "" and notes.asof:sub(1, 40)) or PLAYBOOK.asof
    local ch = ns.char
    -- things you posted in the last two days that the books have not seen sold or returned
    local posts = type(ch) == "table" and type(ch.ledger) == "table" and ch.ledger.posts
    if type(posts) == "table" then
      local cutoff = time() - 2 * 86400
      for name, lst in pairs(posts) do
        local recent = false
        if type(lst) == "table" then for _, p in ipairs(lst) do if type(p) == "table" and (p.t or 0) > cutoff then recent = true end end end
        if recent then local id = nameToId(name); if id then add(id, "B", nil, name) end end
      end
    end
    local m = type(ns.db) == "table" and type(ns.db.market) == "table" and ns.db.market.list
    if type(m) == "table" then for _, e in ipairs(m) do if type(e) == "table" then add(e.id, "C") end end end
    -- bags: anything the price list knows that is worth a gold or more in total
    local md = ClaudeCompanionMarketData
    if type(ch) == "table" and md and md.items then
      local cand = {}
      for _, k in ipairs({ "bags", "reagent" }) do
        if type(ch[k]) == "table" then
          for id, t in pairs(ch[k]) do
            local mi = type(id) == "number" and md.items[tostring(id)]
            if mi and type(t) == "table" and not seen[id] then
              local v = (tonumber(t.count) or 0) * (tonumber(mi.minp) or tonumber(mi.mkt) or 0)
              if v >= 10000 then cand[#cand + 1] = { id = id, v = v, n = t.name or mi.n } end
            end
          end
        end
      end
      table.sort(cand, function(a, b) return a.v > b.v end)
      for _, c in ipairs(cand) do add(c.id, "C", nil, c.n) end
    end
    local map = {}
    for _, w in ipairs(list) do map[w.id] = w end
    D.watch, D.watching = list, map
    return list
  end

  ----------------------------------------------------------------------
  -- reading what the game returned for one item
  ----------------------------------------------------------------------
  D.data, D.fail = {}, {}

  local function sortRows(rows)
    local t = {}
    for i = 1, #rows, 3 do t[#t + 1] = { rows[i], rows[i + 1], rows[i + 2] } end
    table.sort(t, function(a, b) return a[1] < b[1] end)
    local out = {}
    for _, r in ipairs(t) do out[#out + 1] = r[1]; out[#out + 1] = r[2]; out[#out + 1] = r[3] end
    return out
  end

  -- rows = { price, quantity, mine, price, quantity, mine, ... } cheapest first; mine = how many of that row are yours
  local function readCommodity(id, cap)
    local n = AH.GetNumCommoditySearchResults(id) or 0
    local rows, total, mine, last, sorted = {}, 0, 0, 0, true
    for i = 1, min(n, cap) do
      local r = AH.GetCommoditySearchResultInfo(id, i)
      if type(r) == "table" then
        local p, q = r.unitPrice, r.quantity
        if type(p) == "number" and type(q) == "number" and p > 0 and q > 0 then
          local m = 0
          if type(r.numOwnerItems) == "number" and r.numOwnerItems > 0 then m = min(q, r.numOwnerItems)
          elseif r.containsOwnerItem then m = q end
          rows[#rows + 1] = p; rows[#rows + 1] = q; rows[#rows + 1] = m
          total = total + q; mine = mine + m
          if p < last then sorted = false end
          last = p
        end
      end
    end
    if not sorted then rows = sortRows(rows) end
    if AH.GetCommoditySearchResultsQuantity then
      local ok, v = pcall(AH.GetCommoditySearchResultsQuantity, id)
      if ok and type(v) == "number" and v > total then total = v end
    end
    return rows, total, mine, n
  end

  local function readItems(key, cap)
    local n = AH.GetNumItemSearchResults(key) or 0
    local rows, total, mine = {}, 0, 0
    for i = 1, min(n, cap) do
      local r = AH.GetItemSearchResultInfo(key, i)
      if type(r) == "table" then
        local q = type(r.quantity) == "number" and r.quantity > 0 and r.quantity or 1
        local b = r.buyoutAmount
        if type(b) == "number" and b > 0 then
          local m = r.containsOwnerItem and q or 0
          rows[#rows + 1] = ceil(b / q); rows[#rows + 1] = q; rows[#rows + 1] = m
          total = total + q; mine = mine + m
        end
      end
    end
    return sortRows(rows), total, mine, n
  end

  -- price steps for the tape and the beacon: other sellers' steps (prices within 0.5% merged) and your own rows
  function D.StepList(rows, maxSteps)
    local others, mine = {}, {}
    local base, q = nil, 0
    local stop = false
    for i = 1, #rows, 3 do
      local p, qty, m = rows[i], rows[i + 1], rows[i + 2]
      if m > 0 then
        local k = #mine
        if k >= 2 and mine[k - 1] == p then mine[k] = mine[k] + m
        elseif k < 12 then mine[k + 1] = p; mine[k + 2] = m end
      end
      local o = qty - m
      if o > 0 and not stop then
        if base and p <= base * 1.005 then
          q = q + o
        else
          if base then
            others[#others + 1] = base; others[#others + 1] = q
            if #others >= maxSteps * 2 then stop = true; base = nil end
          end
          if not stop then base, q = p, o end
        end
      end
    end
    if base and #others < maxSteps * 2 then others[#others + 1] = base; others[#others + 1] = q end
    return others, mine
  end

  local function pairsText(t)
    local out = {}
    for i = 1, #t, 2 do out[#out + 1] = t[i] .. "*" .. t[i + 1] end
    return table.concat(out, ",")
  end

  -- the tape: ClaudeCompanionScans.tape[itemID] = { "time|listed|mine|rows|others' steps|my rows", ... }
  D.hist = {}
  D.eat = {}       -- [itemID] = { { t0, t, q = units that left from the cheap end between those two looks }, ... }
  local function histOf(id)
    local h = D.hist[id]
    if h then return h end
    h = {}
    local s = ClaudeCompanionScans
    local T = type(s) == "table" and type(s.tape) == "table" and s.tape[id]
    if type(T) == "table" then
      for _, line in ipairs(T) do
        local t, total, mine, nr, lad = tostring(line):match("^(%d+)|(%d+)|(%d+)|([^|]*)|([^|]*)")
        if t and not (total == "0" and nr == "0+") then
          h[#h + 1] = { t = tonumber(t), total = tonumber(total) - tonumber(mine), low = tonumber((lad or ""):match("^(%d+)%*")) }
        end
      end
    end
    D.hist[id] = h
    return h
  end
  D.HistOf = histOf

  local function tapeAdd(id, d)
    local s = store()
    s.tape = s.tape or {}
    s.tapeCols = "time|listed|mine|rows read (+ = the game had more)|other sellers' steps price*qty (within 0.5% merged)|your rows price*qty"
    local T = s.tape[id]
    if type(T) ~= "table" then T = {}; s.tape[id] = T end
    local others, mine = D.StepList(d.rows, CFG.tapeSteps)
    local body = d.total .. "|" .. d.mine .. "|" .. d.n .. (d.full and "" or "+") .. "|" .. pairsText(others) .. "|" .. pairsText(mine)
    local h = histOf(id)
    local lastLine = T[#T]
    if lastLine then
      local lt, rest = tostring(lastLine):match("^(%d+)|(.*)$")
      if rest == body and d.t - (tonumber(lt) or 0) < 1200 then return end
    end
    T[#T + 1] = d.t .. "|" .. body
    h[#h + 1] = { t = d.t, total = d.total - d.mine, low = others[1] }
    local w = D.watching[id]
    local keep = (w and w.hot) and CFG.tapeHot or CFG.tapeCold
    while #T > keep do table.remove(T, 1) end
    while #h > 60 do table.remove(h, 1) end
  end

  -- Lines that 0.27.0 to 0.27.3 saved from a list that was still loading ("time|0|0|0+||"): never data, out they go.
  function D.TapeClean()
    local s = ClaudeCompanionScans
    local tape = type(s) == "table" and type(s.tape) == "table" and s.tape
    if not tape then return 0 end
    local n = 0
    for id, T in pairs(tape) do
      if type(T) == "table" then
        for i = #T, 1, -1 do
          if tostring(T[i]):match("^%d+|0|0|0%+|") then table.remove(T, i); n = n + 1 end
        end
        D.hist[id] = nil
      end
    end
    return n
  end

  -- An empty list that the game itself marks as unfinished is a list that is still loading. It says nothing
  -- about the market, so it is counted and noted, and never saved or shown.
  D.pend = {}
  D.doubt = {}     -- [itemID] = when a click showed an empty list where a ladder was known; my next pass asks again
  function D.Pending(id, src)
    D.stats.loading = (D.stats.loading or 0) + 1
    local now = GetTime()
    local p = D.pend[id]
    if p and now - p.t < 30 then p.n = p.n + 1 return end
    D.pend[id] = { t = now, n = 1, src = src }
    D.pendLog = (D.pendLog or 0) + 1
    if D.pendLog <= 25 then
      local d = D.data[id]
      logLine("loading", ("%s %s had=%s"):format(tostring(id), tostring(src), d and tostring(d.total) or "none"))
    end
  end

  -- returns true when the reading was taken
  local function commit(id, rows, total, mine, n, full, kind, src)
    if #rows == 0 and not full then D.Pending(id, src) return false end
    local d = { t = time(), gt = GetTime(), rows = rows, total = total, mine = mine, n = n, full = full, kind = kind, src = src }
    D.doubt[id] = nil
    local p = D.pend[id]
    if p then
      D.pend[id] = nil
      if d.gt - p.t < 30 and (D.pendLog or 0) <= 25 then
        logLine("loaded", ("%s %s %.1fs later listed=%s rows=%d%s"):format(tostring(id), tostring(src), d.gt - p.t, tostring(total), floor(#rows / 3), full and "" or "+"))
      end
    end
    -- what left from the cheap end since the last look at this item (see D.Eaten); looks over 25 minutes apart say nothing
    local prev = D.data[id]
    if prev and prev.rows and d.t > prev.t and d.t - prev.t <= 1500 and D.Eaten then
      local okE, q = pcall(D.Eaten, prev.rows, rows)
      if okE and type(q) == "number" then
        local E = D.eat[id]
        if not E then E = {}; D.eat[id] = E end
        E[#E + 1] = { t0 = prev.t, t = d.t, q = q }
        while #E > 60 do table.remove(E, 1) end
      end
    end
    D.data[id] = d
    D.fail[id] = nil
    D.an = nil
    local ok, err = pcall(tapeAdd, id, d)
    if not ok and ns.recordError then ns.recordError("desk tape", err) end
    D.dirty = true
    return true
  end

  ----------------------------------------------------------------------
  -- the scanner
  ----------------------------------------------------------------------
  D.open, D.auto = false, true
  D.pauseUntil, D.nextSendAt, D.nextIdle, D.lastForeign, D.lastMine = 0, 0, 0, -100, -100
  D.passes, D.sent, D.recent = 0, 0, {}
  D.stats = { passes = 0, sent = 0, answered = 0, timeouts = 0, sendErrors = 0, dropped = 0, passive = 0, foreign = 0, refused = 0 }

  local function throttleReady()
    if not (AH and AH.IsThrottledMessageSystemReady) then return true end
    local ok, r = pcall(AH.IsThrottledMessageSystemReady)
    if not ok then return true end
    return r and true or false
  end

  local function sortsFor(try)
    if D.sortsBad or (try and try > 0) then return {} end
    if not D.sorts then
      local so = Enum and Enum.AuctionHouseSortOrder
      D.sorts = { { sortOrder = (so and so.Price) or 0, reverseSort = false } }
    end
    return D.sorts
  end

  local function begin(id)
    local c = { id = id, state = "info", t0 = GetTime(), tries = 0, more = 0 }
    local ok, key = pcall(AH.MakeItemKey, id)
    if not ok or type(key) ~= "table" then key = { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end
    c.key = key
    if not AH.GetItemKeyInfo then c.state = "send" end
    D.cur = c
  end

  local function finishCur(c, err)
    if not (c.rows and commit(c.id, c.rows, c.total, c.mine, c.n, c.full, c.kind, D.passKind or "scan")) then
      local f = D.fail[c.id]
      D.fail[c.id] = { t = time(), err = (c.loading and not c.rows) and "list still loading" or err or c.err or "no answer", n = (f and f.n or 0) + 1 }
      D.dirty = true
    end
    D.doubt[c.id] = nil
    if D.cur == c then D.cur = nil end
    D.nextSendAt = GetTime() + CFG.gap
  end

  local function retry(c, why)
    -- paused while this request was out: keep whatever came back and ask for nothing more
    if c.stop then
      if c.rows then finishCur(c) elseif D.cur == c then D.cur = nil end
      return
    end
    c.tries = c.tries + 1
    if why == "timeout" then D.stats.timeouts = D.stats.timeouts + 1 end
    if c.tries > CFG.retries then
      logLine("fail", c.id .. " " .. tostring(why) .. " " .. tostring(c.err or "") .. ((c.loading and not c.rows) and " (list still loading)" or ""))
      finishCur(c, why)
      return
    end
    c.state, c.t0 = "send", GetTime()
    D.nextSendAt = GetTime() + 0.6
  end

  local function send(c)
    local now = GetTime()
    D.lastMine = now
    c.sentSeen = false
    D.recent[c.id] = now
    local more = c.state == "more"
    -- the state changes first: an answer that arrives while the call is still running must find it waiting
    c.state, c.t0, c.moreWait = "wait", now, more
    c.loadingAt = nil
    D.sent = D.sent + 1
    D.stats.sent = D.stats.sent + 1
    D.sending = true
    local ok, err
    if more then ok, err = pcall(AH.RequestMoreCommoditySearchResults, c.id)
    else ok, err = pcall(AH.SendSearchQuery, c.key, sortsFor(c.tries), true) end
    D.sending = false
    if ok or D.cur ~= c or c.state ~= "wait" then return end
    if more then finishCur(c) return end
    c.err = tostring(err)
    D.stats.sendErrors = D.stats.sendErrors + 1
    retry(c, "send error")
  end

  -- the game answered for the item I asked about
  local function answered(c, kind)
    D.stats.answered = D.stats.answered + 1
    D.recent[c.id] = GetTime()
    local w = D.watching[c.id]
    local ok, rows, total, mine, n
    if kind == "c" then ok, rows, total, mine, n = pcall(readCommodity, c.id, CFG.maxRows)
    else ok, rows, total, mine, n = pcall(readItems, c.key, CFG.maxRows) end
    if not ok then
      c.err = tostring(rows)
      if ns.recordError then ns.recordError("desk read", rows) end
      retry(c, "read error")
      return
    end
    local full = true
    if kind == "c" then
      if AH.HasFullCommoditySearchResults then
        local okF, v = pcall(AH.HasFullCommoditySearchResults, c.id)
        if okF and v == false then full = false end
      end
    elseif AH.HasFullItemSearchResults then
      local okF, v = pcall(AH.HasFullItemSearchResults, c.key)
      if okF and v == false then full = false end
    end
    if #rows == 0 and not full then
      -- Still loading. After a request for more rows, what was read before stands. Otherwise the list comes with
      -- the next answer: I stay waiting for it, CFG.loadWait seconds at most (see tick). A list that comes later
      -- than that is still read, as one of "your" answers.
      c.loading = true
      c.loadingAt = c.loadingAt or GetTime()
      D.Pending(c.id, D.passKind or "scan")
      if c.moreWait and c.rows then finishCur(c) end
      return
    end
    c.rows, c.total, c.mine, c.n, c.kind, c.full = rows, total, mine, n, kind, (kind ~= "c") or full
    if c.err and c.tries > 0 and not D.sortsBad then D.sortsBad = true; logLine("note", "sort table refused: " .. tostring(c.err)) end
    local deep = (w and w.tier ~= "C") and 2 or 1
    if not c.stop and not c.full and not D.noMore and c.more < deep and n < CFG.maxRows then
      c.more = c.more + 1
      c.state, c.t0 = "more", GetTime()
      D.nextSendAt = GetTime() + CFG.gap
      return
    end
    finishCur(c)
  end

  -- A request that is not mine. sent = true: it has just gone out, so I stay out until its answer is in (a new
  -- request while the game is still answering a browse makes that browse fail with "Internal auction error").
  -- Otherwise this is its answer, or any other auction house answer that is not mine.
  local function foreign(sent)
    local now = GetTime()
    D.lastForeign = now
    D.stats.foreign = D.stats.foreign + 1
    if sent then
      D.foreignPending = now
      if now + CFG.foreignWait > D.pauseUntil then D.pauseUntil = now + CFG.foreignWait end
    elseif D.foreignPending then
      D.foreignPending = nil
      D.pauseUntil = max(now + CFG.foreignPause, D.failUntil or 0)
    elseif now + CFG.foreignPause > D.pauseUntil then
      D.pauseUntil = now + CFG.foreignPause
    end
  end
  D.Foreign = foreign

  -- you (or Auctionator) opened an item I watch: take the fresh listings, no request of mine needed
  local function passive(id, kind, key)
    local d = D.data[id]
    local now = GetTime()
    -- several answers in a row for one click: one finished list is enough
    if d and now - d.gt < 4 and d.full then return end
    local ok, rows, total, mine, n
    if kind == "c" then ok, rows, total, mine, n = pcall(readCommodity, id, CFG.maxRows)
    else ok, rows, total, mine, n = pcall(readItems, key, CFG.maxRows) end
    if not ok or type(rows) ~= "table" then return end
    local full = true
    if kind == "c" then
      if AH.HasFullCommoditySearchResults then
        local okF, v = pcall(AH.HasFullCommoditySearchResults, id)
        if okF and v == false then full = false end
      end
    elseif AH.HasFullItemSearchResults then
      local okF, v = pcall(AH.HasFullItemSearchResults, key)
      if okF and v == false then full = false end
    end
    if #rows == 0 then
      -- still loading: the real list comes with the next answer (0.27.4)
      if not full then D.Pending(id, "you") return end
      -- "nothing at all" where a ladder was known: a click does not settle that. My own next pass asks the game.
      if d and #d.rows > 0 then
        if not D.doubt[id] then
          D.pendLog = (D.pendLog or 0) + 1
          if D.pendLog <= 25 then logLine("doubt", ("%s you empty, had=%s %ds ago"):format(tostring(id), tostring(d.total), floor(now - d.gt))) end
        end
        D.doubt[id] = now
        return
      end
    elseif d and now - d.gt < 4 and not full and #rows <= #d.rows then
      return     -- the same unfinished list again
    end
    D.stats.passive = D.stats.passive + 1
    commit(id, rows, total, mine, n, full, kind, "you")
  end

  local function onResults(id, kind, key)
    if type(id) ~= "number" then return end
    local c = D.cur
    if c and c.id == id then
      if c.state == "wait" then answered(c, kind) end
      return
    end
    local r = D.recent[id]
    if r and GetTime() - r < 2.5 then return end   -- a late repeat of my own request
    if D.watching[id] then passive(id, kind, key) end
    foreign()
  end

  local function startPass(kind)
    if not (AH and AH.SendSearchQuery) then return false end
    D.BuildWatch()
    -- hot = high conviction, or you hold it, or you have it listed
    for _, w in ipairs(D.watch) do
      local d = D.data[w.id]
      w.hot = (w.tier == "A") or (d and d.mine > 0)
        or (w.tier ~= "C" and (bagCount(w.id) > 0 or D.MailUnits(w.id, w.n or itemName(w.id)) > 0)) or false
    end
    local q = {}
    local nowT = time()
    for _, w in ipairs(D.watch) do
      local f = D.fail[w.id]
      local dead = f and (f.n or 0) >= 2 and nowT - f.t < 900     -- no answer twice in a row: leave it for 15 minutes
      if (kind == "full" or w.hot or D.doubt[w.id]) and not dead then q[#q + 1] = w.id end
    end
    if #q == 0 then return false end
    -- ask the game to load every item now, so none of them holds up the line later
    if AH.GetItemKeyInfo and AH.MakeItemKey then
      for _, id in ipairs(q) do
        local ok, key = pcall(AH.MakeItemKey, id)
        if ok and key then pcall(AH.GetItemKeyInfo, key) end
      end
    end
    D.queue, D.qi, D.passKind, D.passT0, D.sent = q, 1, kind, GetTime(), 0
    D.pass0 = { foreign = D.stats.foreign, dropped = D.stats.dropped, refused = D.stats.refused }
    D.dirty = true
    return true
  end
  D.StartPass = startPass

  local function endPass()
    local now = GetTime()
    local n, kind = D.queue and #D.queue or 0, D.passKind
    D.queue, D.cur = nil, nil
    D.lastHot = now
    if kind == "full" then D.lastFull = now; D.lastFullT = time() end
    D.passes = D.passes + 1
    D.stats.passes = D.stats.passes + 1
    local fails = 0
    for _ in pairs(D.fail) do fails = fails + 1 end
    local secs = now - (D.passT0 or now)
    local p0 = D.pass0 or D.stats
    logLine("pass", ("%s items=%d secs=%.1f requests=%d noanswer=%d yours=%d dropped=%d refused=%d"):format(tostring(kind), n, secs, D.sent, fails,
      D.stats.foreign - p0.foreign, D.stats.dropped - p0.dropped, D.stats.refused - p0.refused))
    D.passKind = nil
    D.dirty = true
    -- say it once when a call to act appears (after the first pass, which only reports a count)
    local okA, list = pcall(D.Analysis)
    local acts, fresh = {}, {}
    if okA and type(list) == "table" then
      for _, a in ipairs(list) do
        local c = a.call
        if c and c.prio >= 60 then
          local key = a.id .. c.kind
          acts[key] = true
          if D.lastActs and not D.lastActs[key] then fresh[#fresh + 1] = a end
        end
      end
    end
    local nAct = 0
    for _ in pairs(acts) do nAct = nAct + 1 end
    if kind == "full" and D.passes == 1 then
      chat(("%d items checked in %d seconds.%s"):format(n, floor(secs + 0.5), nAct > 0 and (" " .. nAct .. (nAct == 1 and " call" or " calls") .. " waiting in the panel.") or ""))
    elseif #fresh > 0 then
      for i = 1, min(3, #fresh) do
        local a = fresh[i]
        chat(a.name .. ": " .. (a.call.color or "") .. a.call.text .. "|r" .. (a.call.detail and (". " .. a.call.detail) or ""))
      end
      local _, dd = store()
      if dd.sound ~= false and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.MAP_PING) or 3175, "Master") end
    end
    D.lastActs = acts
    if D.onPass then local f = D.onPass; D.onPass = nil; pcall(f) end
  end

  local function mouseOnAH()
    local f = _G.AuctionHouseFrame
    if f and f.IsMouseOver and f.IsShown and f:IsShown() then
      local ok, v = pcall(f.IsMouseOver, f)
      return ok and v and true or false
    end
    return false
  end

  local function idle(now)
    if not D.auto then return end
    if now - D.lastForeign < CFG.quiet then return end
    local due
    if not D.lastFull or now - D.lastFull >= CFG.fullEvery then due = "full"
    elseif now - (D.lastHot or D.lastFull) >= CFG.hotEvery then due = "hot" end
    if not due then return end
    -- the first pass after the auction house opens starts by itself, and so does one you asked for with Resume;
    -- later ones wait until your mouse is off that window
    if D.passes > 0 and not (D.kickUntil and now < D.kickUntil) and mouseOnAH() then return end
    startPass(due)
  end

  local function tick()
    if not D.open then return end
    local now = GetTime()
    local c = D.cur
    if c then
      if c.state == "wait" then
        if c.moreWait then
          if now - c.t0 > 2.5 then D.noMore = true; logLine("note", "no answer to a request for more rows"); finishCur(c) end   -- keep what was read
        elseif c.loadingAt and now - c.loadingAt > CFG.loadWait then
          -- the game said "still loading" and the list did not follow: no answer for this item this time
          logLine("fail", c.id .. " list still loading")
          finishCur(c, "list still loading")
        elseif now - c.t0 > CFG.timeout then
          retry(c, "timeout")
        end
        return
      end
      if D.queue and now - (D.passT0 or now) > 240 then endPass() return end
      if now < D.pauseUntil or now < D.nextSendAt then return end
      if c.state == "info" then
        local ok, info = pcall(AH.GetItemKeyInfo, c.key)
        if (ok and type(info) == "table") or now - c.t0 > CFG.infoWait then
          c.state = "send"
        else
          D.nextSendAt = now + 0.1
          return
        end
      end
      if not throttleReady() then return end
      send(c)
      return
    end
    local q = D.queue
    if q then
      if now - (D.passT0 or now) > 240 then endPass() return end   -- never let one pass run on forever
      if now < D.pauseUntil then return end
      if D.qi <= #q then
        begin(q[D.qi]); D.qi = D.qi + 1
        D.dirty = true
      else
        endPass()
      end
      return
    end
    if now >= D.nextIdle then D.nextIdle = now + 1; idle(now) end
  end
  D.Tick = function()
    local ok, err = pcall(tick)
    if not ok then
      D.queue, D.cur = nil, nil
      D.lastFull, D.lastHot = GetTime(), GetTime()     -- no instant restart
      D.broken = (D.broken or 0) + 1
      if ns.recordError then ns.recordError("desk scan", err) end
      if D.broken >= 3 and D.auto then
        D.auto = false
        D.dirty = true
        if D.TabUpdate then pcall(D.TabUpdate) end
        chat("paused itself for this session after an error (it is in ClaudeCompanionDB.errorLog). Resume and Scan still work.")
      end
    end
  end

  -- Pause and Resume (0.27.3). Paused = the Desk sends nothing by itself: no pass when the window opens, no
  -- rescans, and the pass in hand is dropped at once (an answer that is already on its way is kept, nothing more
  -- is asked). The Scan button still checks the list once, and listings you open yourself are still read.
  -- It is saved, so it stays paused until Resume.
  function D.SetAuto(on)
    on = on and true or false
    local _, d = store()
    local was = D.auto
    D.auto, d.auto = on, on
    if not on then
      local c, q = D.cur, D.queue
      if q then logLine("pause", ("on, stopped at %d of %d"):format(min(D.qi or 0, #q), #q))
      elseif was then logLine("pause", "on") end
      D.queue, D.passKind = nil, nil
      if c then
        if c.state == "wait" then c.stop = true
        elseif c.rows then finishCur(c)
        else D.cur = nil end
      end
    else
      if not was then logLine("pause", "off") end
      D.broken = 0
      local now = GetTime()
      -- numbers older than two minutes (or none yet): a full pass is due now. lastFullT is the last pass that
      -- really finished; lastFull is also pushed forward after a fault, so it is not asked here.
      if not D.lastFullT or time() - D.lastFullT > 120 then D.lastFull = nil end
      D.nextIdle, D.kickUntil = 0, now + 15
    end
    D.dirty = true
    if D.TabUpdate then pcall(D.TabUpdate) end
  end

  ----------------------------------------------------------------------
  -- reading the market: sell price, depth, drain, and the call for each item
  ----------------------------------------------------------------------
  -- other sellers' rows only: { price, qty, price, qty, ... }
  local function othersOf(rows)
    local o = {}
    for i = 1, #rows, 3 do
      local q = rows[i + 1] - rows[i + 2]
      if q > 0 then
        local k = #o
        if k >= 2 and o[k - 1] == rows[i] then o[k] = o[k] + q else o[k + 1] = rows[i]; o[k + 2] = q end
      end
    end
    return o
  end

  -- the highest price that leaves at most `aheadMax` units cheaper than you: one copper under the first step
  -- that would put you over. Returns price, units ahead, the step price, the step size; thin = true when the
  -- whole market is smaller than aheadMax (then the top listed price comes back).
  local function priceAhead(o, aheadMax, from)
    from = from or 1
    if from > #o then return nil end
    local cum = 0
    for i = from, #o, 2 do
      local p, q = o[i], o[i + 1]
      if cum + q > aheadMax then return p - 1, cum, p, q, false end
      cum = cum + q
    end
    return o[#o - 1], cum - o[#o], o[#o - 1], o[#o], true
  end
  D.PriceAhead = priceAhead

  -- Units of other sellers' stock that left from the CHEAP END between two looks at one item: everything that was
  -- priced under the new lowest price, plus what is missing at that price. Buyers always take the cheapest first,
  -- so this is what was bought (or the odd bargain that was pulled). Listings that expire or are cancelled further
  -- up the ladder do not count, and neither does a seller who undercuts: it is a floor on sales, never too high.
  function D.Eaten(prevRows, rows)
    local po, no = othersOf(prevRows), othersOf(rows)
    if #po == 0 or #no == 0 then return 0 end
    local low, lowQ = no[1], no[2]
    local q = 0
    for i = 1, #po, 2 do
      if po[i] < low then q = q + po[i + 1]
      elseif po[i] == low then q = q + max(0, po[i + 1] - lowQ) break
      else break end
    end
    return q
  end

  -- units an hour bought from the cheap end over the last hour of looks, and the seconds those looks cover
  -- (nil until 10 minutes are covered)
  function D.SoldRate(id, nowT)
    local E = D.eat[id]
    if not E then return nil end
    local q, span, hits = 0, 0, 0
    for i = #E, 1, -1 do
      local e = E[i]
      if nowT - e.t > 3600 then break end
      q = q + e.q; span = span + (e.t - e.t0)
      if e.q > 0 then hits = hits + 1 end
    end
    if span < 600 then return nil end
    return q * 3600 / span, span, hits
  end

  -- A snipe is a SMALL lot at the cheap end with a real gap above it. Rules (learned the hard way: without them the
  -- Desk once called for buying a whole wall at the evening top):
  --   the lot is at most 30 minutes of real demand, and you can pay for all of it;
  --   the resale price is the fast price of the ladder that is LEFT once the lot is gone (at most 30 minutes of
  --   buyers ahead of you there, or one copper under the next seller when little is left), never a wall further up;
  --   every unit clears 12% after the 5% cut;
  --   the thing is worth 50s or more each and the lot makes 2g or more;
  --   on a playbook item nothing over its walk-away price.
  function D.FindSnipe(o, dph, pb, gold)
    local best
    local qty, cost = 0, 0
    local maxQ = dph * 0.5
    local cap = pb and (pb.walk or pb.buy)
    for i = 1, #o - 2, 2 do
      local p, q = o[i], o[i + 1]
      qty = qty + q; cost = cost + p * q
      if qty > maxQ or cost > gold then break end
      if cap and p > cap then break end
      local resale, ahead, _, _, thin = priceAhead(o, maxQ, i + 2)
      if thin then resale, ahead = o[i + 2] - 1, 0 end
      if resale and resale >= CFG.snipeMinUnit and p <= resale * 0.95 * 0.88 then
        local profit = resale * 0.95 * qty - cost
        if profit >= CFG.snipeMinProfit and (not best or profit > best.profit) then
          best = { q = qty, top = p, resale = resale, ahead = ahead, profit = profit, cost = cost, nextP = o[i + 2], nextQ = o[i + 3] }
        end
      end
    end
    return best
  end

  -- units an hour that buyers take at this time of day: a share of the item's daily sales (Umbral Market, in
  -- MarketData.lua), more in the evening. NEVER the fall in listed stock: listings also expire and get cancelled
  -- (listings can fall 5,000 an hour while the item sells 4,700 a day).
  -- The share of a day's sales that falls in one hour, by the hour of the day: 1.5% an hour from 2 to 8 AM, 3.5%
  -- from 10 AM to 5 PM, a ramp up to 9% from 7 to 11 PM, then a ramp down to 2 AM (the pieces add up to about 1).
  -- No steps: one step late at night once cut the figure to a sixth while buyers were still buying.
  local SHARE = { 0, 0.065, 2, 0.015, 8, 0.015, 10, 0.035, 17, 0.035, 19, 0.09, 23, 0.09, 24, 0.065 }
  function D.HourShare(hour)
    hour = (tonumber(hour) or 12) % 24
    for i = 1, #SHARE - 3, 2 do
      local h0, s0, h1, s1 = SHARE[i], SHARE[i + 1], SHARE[i + 2], SHARE[i + 3]
      if hour >= h0 and hour <= h1 then return s0 + (s1 - s0) * (hour - h0) / (h1 - h0) end
    end
    return 0.015
  end
  local function demandPerHour(id, othersTotal, hour)
    local share = D.HourShare(hour)
    local spd = soldPerDay(id)
    if spd then return max(1, spd * share), true end
    return max(1, othersTotal * share * 0.4), false
  end

  -- how fast the LISTED stock is changing, in units an hour: against the newest tape entry that is 20 to 75
  -- minutes old (or, early in a session, 8 minutes or more). Shown for information only; it is not sales.
  local function drainOf(id, nowT, nowTotal)
    local h = histOf(id)
    local ref, early
    for i = #h, 1, -1 do
      local age = nowT - h[i].t
      if age > 75 * 60 then break end
      if age >= 20 * 60 then ref = h[i]; break end
      if age >= 8 * 60 and not early then early = h[i] end
    end
    ref = ref or early
    if not ref or not ref.total then return nil end
    local hours = (nowT - ref.t) / 3600
    if hours <= 0 then return nil end
    return (ref.total - nowTotal) / hours, ref
  end

  -- 0.31.0: how many of the units in your bags and mailbox belong to your raid kit (the list you chose on the Raid
  -- page). Those are never offered for sale and do not count as a trading position. /desk kit off turns it off.
  function D.Reserve(id, have)
    local u = type(ns.db) == "table" and type(ns.db.ui) == "table" and ns.db.ui or {}
    if u.deskKit == false or have <= 0 then return 0, 0 end
    local K2 = ns.Kit
    local ok, list = pcall(function() return K2.List() end)
    if not ok or type(list) ~= "table" then return 0, 0 end
    local bank = type(ns.char) == "table" and type(ns.char.bank) == "table" and ns.char.bank or {}
    local best, short = 0, 0
    for _, it in ipairs(list) do
      local mineIt = false
      for _, x in ipairs(it.ids or {}) do if x == id then mineIt = true end end
      if mineIt then
        -- equal items share one buff: what the bank and the ones listed before it cover is not kept twice
        local left = tonumber(it.want) or 1
        for _, x in ipairs(it.ids) do left = left - (type(bank[x]) == "table" and tonumber(bank[x].count) or 0) end
        local keep = 0
        for _, x in ipairs(it.ids) do
          local h = x == id and have or bagCount(x)
          local take = max(0, min(left, h))
          left = left - take
          if x == id then keep = take end
        end
        if keep > best then best = keep end
        if left > short then short = left end
      end
    end
    return best, short
  end

  local function analyze(w, hour, gold)
    local id = w.id
    local d = D.data[id]
    local pb = w.pb or {}
    local a = { id = id, name = w.n or itemName(id), tier = w.tier, pb = pb, d = d, bags = bagCount(id) }
    a.mail, a.mailNew = D.MailUnits(id, a.name)     -- 0.27.5: in the mailbox, and the part bought since your last visit
    if not d then
      local f = D.fail[id]
      a.call = { kind = "NONE", prio = 0, text = f and "no answer from the auction house" or "not scanned yet" }
      return a
    end
    local o = othersOf(d.rows)
    a.o = o
    a.mine = d.mine
    a.listed = max(0, d.total - d.mine)
    a.low, a.lowQ = o[1], o[2]
    a.age = time() - d.t
    for i = 1, #d.rows, 3 do
      if d.rows[i + 2] > 0 then a.myLow = a.myLow or d.rows[i]; a.myHigh = d.rows[i] end
    end
    local base, known = demandPerHour(id, a.listed, hour)
    local drain, ref = drainOf(id, d.t, a.listed)
    local sold, span, hits = D.SoldRate(id, d.t)
    a.drain, a.ref, a.base, a.sold, a.soldSpan, a.spd = drain, ref, base, sold, span, soldPerDay(id)
    -- demand = the daily average for this hour; buying actually seen at the cheap end may lift it, up to 3 times
    local dph = base
    if sold and sold > base then dph = min(sold, base * CFG.demandCap) end
    a.dph, a.dphKnown = dph, known
    -- the whole market gone within the evening: only on buying seen at the cheap end, in two looks or more, over 20 minutes
    if sold and sold > 0 and a.listed > 0 and span >= 1200 and hits >= 2 then a.eta = a.listed / sold end
    local position = a.bags + a.mine + a.mail
    a.keep, a.kitShort = D.Reserve(id, a.bags + a.mail)
    local cost = position > 0 and unitCost(a.name, position) or nil
    a.cost = cost
    a.be = cost and ceil(cost / 0.95) or nil
    local floorP = max(pb.floor or 0, a.be or 0)
    a.floor = floorP > 0 and floorP or nil
    local inPeak = hour >= (pb.peakFrom or PLAYBOOK.peakFrom) and hour < (pb.peakTo or PLAYBOOK.peakTo)
    a.inPeak = inPeak
    if #o > 0 then
      a.fast, a.fastAhead, a.wallP, a.wallQ, a.thin = priceAhead(o, dph * 0.5)
      a.patient, a.patAhead = priceAhead(o, dph * 2)
    end
    local draining = a.eta and a.eta < 1.5 and inPeak
    a.draining = draining
    local calls = {}
    local function call(kind, prio, text, detail, color)
      calls[#calls + 1] = { kind = kind, prio = prio, text = text, detail = detail, color = color }
    end

    -- a few units far under the next real price: buy them and relist just under that price
    if a.dphKnown and #o >= 4 and a.age <= 180 and not pb.nobuy then
      local sn = D.FindSnipe(o, dph, pb, gold)
      if sn then
        a.snipe = sn
        local where = (sn.ahead or 0) > 0
          and ("Relist at %s, behind only the %s that start at %s"):format(P(sn.resale), commas(sn.ahead), P(sn.nextP))
          or ("The next sellers start at %s, so relist at %s"):format(P(sn.nextP), P(sn.resale))
        call("SNIPE", 100, ("SNIPE %s at %s or less"):format(commas(sn.q), P(sn.top)),
          ("Costs %s. %s: about +%s after the cut."):format(T(sn.cost), where, T(sn.profit)), COL.orange)
      end
    end

    -- buying for a playbook position
    if pb.buy and pb.size then
      local need = pb.size - (position - a.keep)
      local lot = max(5, min(20, floor(pb.size * 0.1)))
      if need > 0 and #o > 0 and not (position > 0 and need < lot) then
        local avail, take, spend = 0, 0, 0
        for i = 1, #o, 2 do
          if o[i] > pb.buy then break end
          avail = avail + o[i + 1]
          local t = min(o[i + 1], need - take)
          if t > 0 and spend + t * o[i] > gold then t = max(0, floor((gold - spend) / o[i])) end
          if t > 0 then take = take + t; spend = spend + t * o[i] end
        end
        a.buyAvail, a.buyTake, a.buySpend = avail, take, spend
        if take >= lot then
          local short = (take < need and take < avail) and " That is all your gold covers." or ""
          local plan = pb.sell and (" Sell after %s at %s or more."):format(D.Clock(pb.peakFrom or PLAYBOOK.peakFrom), P(pb.sell)) or ""
          call("BUY", 90, ("BUY %s at %s or less"):format(commas(take), P(pb.buy)),
            ("%s listed under your limit. %s cost %s (%s each).%s%s%s"):format(commas(avail), commas(take), T(spend), T(spend / take), short,
              pb.walk and (" Walk away over " .. P(pb.walk) .. ".") or "", plan)
              .. (a.kitShort > 0 and (" %s of these fill your raid kit."):format(commas(min(a.kitShort, take))) or ""), COL.green)
        elseif avail >= lot then
          call("WAIT", 16, ("%s, under your limit but you have %s"):format(T(a.low), T(gold)), nil, COL.yellow)
        elseif avail > 0 then
          call("WAIT", 14, ("%s, only %s under your %s limit"):format(T(a.low), commas(avail), P(pb.buy)), nil, COL.yellow)
        elseif a.low <= (pb.walk or pb.buy) then
          call("WAIT", 14, ("%s, just over your %s limit"):format(T(a.low), P(pb.buy)), nil, COL.yellow)
        else
          call("WAIT", 12, ("%s, over your %s limit"):format(T(a.low), P(pb.buy)), nil, COL.dim)
        end
      end
    end

    -- what you have listed
    if a.mine > 0 and a.myLow then
      local under = 0
      for i = 1, #o, 2 do if o[i] < a.myLow then under = under + o[i + 1] else break end end
      a.under = under
      local hours = under / dph
      local mineText = ("your %s at %s"):format(commas(a.mine), P(a.myLow))
      if under <= dph * 0.5 then
        call("LISTED", 36, ("LISTED well: %s"):format(mineText),
          under == 0 and "Nothing cheaper than you." or ("%s cheaper ahead of you, about %d minutes of sales."):format(commas(under), max(1, floor(hours * 60 + 0.5))), COL.blue)
      elseif a.fast and a.floor and a.fast < a.floor then
        call("HOLD", 44, "HOLD, the market is under your floor",
          ("It sells near %s now and you need %s. %s cheaper ahead of %s."):format(P(a.fast), P(a.floor), commas(under), mineText), COL.yellow)
      elseif a.fast and (inPeak or hours > 3) then
        call("RELIST", 72, ("RELIST at %s"):format(P(draining and a.patient or a.fast)),
          ("%s cheaper ahead of %s, about %.1f hours of sales."):format(commas(under), mineText, hours), COL.orange)
      else
        call("LISTED", 34, ("LISTED: %s"):format(mineText),
          ("%s cheaper ahead of you, about %.1f hours of sales."):format(commas(under), hours), COL.blue)
      end
    end

    -- what you hold and have not listed: your bags and, since 0.27.5, the mailbox (only for things you trade:
    -- tier A and B, or anything you have listed). A call that covers mailbox units says so first.
    local trade = w.tier ~= "C" or a.mine > 0
    local have = a.bags + a.mail - a.keep
    a.have = have
    local note = D.MailNote(min(a.mail, have), have)
    if a.keep > 0 then note = commas(a.keep) .. " kept for your raid kit. " .. note end
    if not trade then
      -- watch only
    elseif have <= 0 and a.keep > 0 then
      if #calls == 0 then call("KIT", 31, ("KIT, %s kept for raid night"):format(commas(a.keep)), "Your raid kit needs all of these, so there is nothing to sell. /desk kit off changes that.", COL.blue) end
    elseif have > 0 and #o == 0 then
      call("SELL", 88, pb.peak and ("SELL %s at %s or higher"):format(commas(have), P(max(pb.peak, a.floor or 0))) or ("SELL %s, name your price"):format(commas(have)),
        note .. "Nobody else has any listed right now.", COL.green)
    elseif have > 0 and a.fast then
      local where
      if a.thin then where = ""
      elseif (a.fastAhead or 0) == 0 then where = ("You would be the cheapest, just under %s at %s."):format(commas(a.wallQ or 0), P(a.wallP))
      else where = ("%s cheaper ahead of you, just under %s at %s."):format(commas(a.fastAhead), commas(a.wallQ or 0), P(a.wallP)) end
      local pat = (a.patient and a.patient > a.fast) and (" Patient price %s."):format(P(a.patient)) or ""
      -- a position bigger than an hour and a half of buyers: say how long it takes, so you list early enough
      if have / dph > 1.5 then pat = pat .. (" Your %s are about %.1f hours of sales."):format(commas(have), have / dph) end
      if a.thin then
        local ask = max(a.fast, pb.peak or 0, a.floor or 0)
        call("SELL", 86, ("SELL %s at %s or higher"):format(commas(have), P(ask)),
          note .. ("Only %s listed in the whole market. Name your price."):format(commas(a.listed)), COL.green)
      elseif a.floor and a.fast < a.floor then
        call("HOLD", 46, "HOLD, the market is under your floor",
          note .. ("It sells near %s now and you need %s%s. %s listed."):format(P(a.fast), P(a.floor), a.be and a.be >= (pb.floor or 0) and " to break even" or "", commas(a.listed)), COL.yellow)
      elseif draining and a.patient then
        call("SELL", 84, ("SELL %s at %s"):format(commas(have), P(max(a.patient, a.floor or 0))),
          note .. ("Buyers are taking %s an hour from the cheap end, and at that rate the market is empty in about %d minutes, so price up. The fast price is %s."):format(commas(a.sold), max(1, floor(a.eta * 60 + 0.5)), P(a.fast)), COL.green)
      elseif pb.sell and a.fast >= pb.sell then
        call("SELL", 82, ("SELL %s at %s"):format(commas(have), P(a.fast)),
          note .. ("At or over your %s target. %s%s"):format(P(pb.sell), where, pat), COL.green)
      elseif inPeak or pb.eve == false then
        call("SELL", pb.sell and 62 or 78, ("SELL %s at %s"):format(commas(have), P(a.fast)),
          note .. (pb.sell and ("Under your %s target, but this is the evening window. "):format(P(pb.sell)) or "") .. where .. pat,
          pb.sell and COL.yellow or COL.green)
      else
        call("HOLD", 42, "HOLD for tonight",
          note .. ("It sells near %s now. Sell after %s%s."):format(P(a.fast), D.Clock(pb.peakFrom or PLAYBOOK.peakFrom), pb.sell and (", target " .. P(pb.sell)) or ""), COL.blue)
      end
    end

    table.sort(calls, function(x, y) return x.prio > y.prio end)
    -- old numbers are not a reason to act: after 10 minutes a call drops out of ACT NOW and says how old it is
    if a.age > 600 then
      for _, c in ipairs(calls) do
        if c.prio >= 60 then c.prio = 50 end
        if c.detail then c.detail = c.detail .. " Checked " .. D.AgeText(a.age) .. "." end
      end
    end
    a.calls = calls
    a.call = calls[1] or { kind = "WATCH", prio = 5 }
    return a
  end

  -- every watched item analyzed, best call first
  function D.Analysis()
    local now = GetTime()
    if D.an and now - D.anAt < 20 and not D.dirtyAn then return D.an end
    pcall(D.MailSync)
    if #D.watch == 0 then D.BuildWatch() end
    local hour = hourNow()
    local gold = GetMoney and GetMoney() or 0
    local list = {}
    for i, w in ipairs(D.watch) do
      local ok, a = pcall(analyze, w, hour, gold)
      if ok and a then
        a.order = i
        list[#list + 1] = a
      elseif ns.recordError then
        ns.recordError("desk analyze", a)
      end
    end
    table.sort(list, function(x, y)
      if x.call.prio ~= y.call.prio then return x.call.prio > y.call.prio end
      return x.order < y.order
    end)
    D.an, D.anAt, D.dirtyAn = list, now, false
    return list
  end

  ----------------------------------------------------------------------
  -- the panel
  ----------------------------------------------------------------------
  local S = ns.Skin
  local PW, PH, ROW3, ROW2, ROW1, HEAD = 452, 600, 66, 50, 22, 30
  local BX, BW, CALLX = 14, 420, 238                  -- rows: left edge, width, where the call starts
  local F, K, win

  local function fs(parent, style)
    local t = parent:CreateFontString(nil, "OVERLAY")
    t:SetFontObject(S.Font(style))
    t:SetJustifyH("LEFT")
    if t.SetWordWrap then t:SetWordWrap(false) end
    return t
  end

  -- three textures and a label; b:Look("btn_p") turns it into the blue "do this" button
  local function smallButton(parent, label, w, onClick, tip)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, 26)
    local art = {}
    for i = 1, 3 do
      local t = b:CreateTexture(nil, "BACKGROUND")
      t:SetPoint("TOPLEFT", i == 1 and 0 or i == 2 and 7 or w - 7, 0)
      t:SetSize(i == 2 and w - 14 or 7, 26)
      art[i] = t
    end
    function b:Look(cell)
      if self.cell == cell then return end
      self.cell = cell
      S.Cell(art[1], cell, nil, nil, 0, 0.109, 0, 1)
      S.Cell(art[2], cell, nil, nil, 0.109, 0.891, 0, 1)
      S.Cell(art[3], cell, nil, nil, 0.891, 1, 0, 1)
    end
    b:Look("btn_n")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    S.Cell(hl, "btn_hl")
    hl:SetBlendMode("ADD")
    hl:SetAlpha(0.28)
    b.label = fs(b, "btn")
    b.label:SetPoint("CENTER", 0, 0.5)
    b.label:SetText(label)
    b:SetScript("OnClick", function() local ok, err = pcall(onClick); if not ok and ns.recordError then ns.recordError("desk click", err) end end)
    if tip then
      b:SetScript("OnEnter", function(self)
        local text = tip
        if type(tip) == "function" then local okT, v = pcall(tip); text = okT and v or nil end
        if type(text) ~= "string" then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(text, 1, 1, 1, 1, true)
        GameTooltip:Show()
      end)
      b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    return b
  end

  local function ageText(sec)
    if not sec then return "" end
    if sec < 90 then return "just now" end
    if sec < 3600 then return floor(sec / 60 + 0.5) .. " min ago" end
    return ("%.1f h ago"):format(sec / 3600)
  end
  D.AgeText = ageText

  local function rowTooltip(self)
    local a = self.a
    if not a then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(a.name, 1, 0.82, 0)
    if not a.d then
      GameTooltip:AddLine(a.call.text or "not scanned yet", 0.7, 0.7, 0.7)
      GameTooltip:Show()
      return
    end
    GameTooltip:AddLine(("%s listed by others, checked %s"):format(commas(a.listed), ageText(a.age)), 0.75, 0.75, 0.78)
    for i = 2, #(a.calls or {}) do
      local c = a.calls[i]
      GameTooltip:AddLine((c.color or "") .. c.text .. "|r" .. (c.detail and ("  " .. COL.dim .. c.detail .. "|r") or ""), 1, 1, 1, true)
    end
    if a.bags > 0 or a.mine > 0 or (a.mail or 0) > 0 then
      GameTooltip:AddLine(("You: %s in bags, %s listed%s%s"):format(commas(a.bags), commas(a.mine), a.myLow and (" from " .. P(a.myLow)) or "",
        (a.mail or 0) > 0 and (", " .. commas(a.mail) .. " in the mailbox") or ""), 0.9, 0.9, 0.9)
    end
    if a.cost then
      GameTooltip:AddLine(("You paid %s each. Break-even %s."):format(T(a.cost), P(a.be)), 0.9, 0.9, 0.9)
    end
    if a.drain and a.ref then
      local mins = floor((a.d.t - a.ref.t) / 60 + 0.5)
      GameTooltip:AddLine(("Listed %s %d min ago, %s now. Listings also expire, so that is not sales."):format(commas(a.ref.total), mins, commas(a.listed)), 0.75, 0.75, 0.78)
    end
    if a.dphKnown and a.base then
      local seen = ""
      if a.sold and a.soldSpan then seen = (" Seen leaving the cheap end: %s an hour (last %d min)."):format(commas(a.sold), floor(a.soldSpan / 60 + 0.5)) end
      GameTooltip:AddLine(("Buyers take about %s an hour at this hour%s.%s"):format(commas(a.base), a.spd and (" (" .. commas(a.spd) .. " a day)") or "", seen), 0.75, 0.75, 0.78, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Price steps (cheapest first)", 0.55, 0.55, 0.58)
    local cum = 0
    local steps = D.StepList(a.d.rows, 9)
    for i = 1, #steps, 2 do
      cum = cum + steps[i + 1]
      GameTooltip:AddDoubleLine(P(steps[i]), commas(steps[i + 1]) .. "   (" .. commas(cum) .. " so far)", 1, 1, 1, 0.75, 0.75, 0.78)
    end
    if a.fast then
      GameTooltip:AddLine(" ")
      GameTooltip:AddDoubleLine(("Sell fast (%s cheaper ahead, about 30 min)"):format(commas(a.fastAhead or 0)), P(a.fast), 0.75, 0.75, 0.78, 0.32, 0.85, 0.31)
      if a.patient and a.patient > a.fast then GameTooltip:AddDoubleLine(("Sell patient (%s ahead, about 2 hours)"):format(commas(a.patAhead or 0)), P(a.patient), 0.75, 0.75, 0.78, 0.32, 0.85, 0.31) end
    end
    local pb = a.pb or {}
    if pb.buy then GameTooltip:AddDoubleLine("Buy at or under", P(pb.buy) .. (pb.walk and ("  (walk away over " .. P(pb.walk) .. ")") or ""), 0.75, 0.75, 0.78, 1, 1, 1)
    elseif pb.nobuy then GameTooltip:AddDoubleLine("Buy", "not today", 0.75, 0.75, 0.78, 1, 1, 1) end
    if pb.sell then GameTooltip:AddDoubleLine("Evening target", P(pb.sell), 0.75, 0.75, 0.78, 1, 1, 1) end
    if pb.why then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(COL.purple .. "Why: " .. pb.why .. "|r", 1, 1, 1, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click to open it in Auctionator.", 0.5, 0.5, 0.52)
    GameTooltip:Show()
  end

  local function rowClick(self)
    local a = self.a
    if not a then return end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if D.open and api and api.MultiSearchExact then
      local ok = pcall(api.MultiSearchExact, "ClaudeCompanion", { a.name })
      if ok then return end
    end
    chat(a.name .. ": " .. ((a.call and a.call.text) or ""))
  end

  local rows = {}
  local function getRow(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, F.body)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    S.Cell(r.hl, "row_hl")
    r.hl:SetBlendMode("ADD")
    r.name = fs(r, "name")
    r.right = fs(r, "numB")
    r.detail = fs(r, "body")
    if r.detail.SetWordWrap then r.detail:SetWordWrap(true) end
    if r.detail.SetMaxLines then r.detail:SetMaxLines(2) end
    if r.detail.SetJustifyV then r.detail:SetJustifyV("TOP") end
    r:SetScript("OnEnter", function(self) local ok = pcall(rowTooltip, self); if not ok then GameTooltip:Hide() end end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnClick", function(self) pcall(rowClick, self) end)
    rows[i] = r
    return r
  end

  local icons = {}
  local function iconOf(a)
    local e = icons[a.id]
    if e then return e[1], e[2] end
    local _, q, tex = S.Item(a.id, a.name)
    if tex and not tostring(tex):find("QuestionMark", 1, true) then icons[a.id] = { tex, q } end
    return tex, q
  end

  -- the first word of a call is its chip, the rest stands beside it: "BUY" + "70 at 1g 20s or less"
  local CHIP = { KIT = "done", BUY = "buy", SELL = "sell", HOLD = "hold", SNIPE = "snipe", RELIST = "wait", LISTED = "hold" }
  local STRIPE = { BUY = "ready", SELL = "gold", SNIPE = "snipe", RELIST = "wait", HOLD = "steel", LISTED = "steel" }
  local function splitCall(text)
    local word, rest = tostring(text or ""):match("^(%u+)[,:]?%s*(.*)$")
    if not word or not CHIP[word] then return nil, text or "" end
    return word, rest
  end

  local function trendText(a)
    if not a.drain or abs(a.drain) < 1 then return "" end
    local pct = a.listed > 0 and abs(a.drain) / a.listed or 0
    if pct < 0.05 then return "" end
    return COL.dim .. (a.drain > 0 and ", falling|r" or ", rising|r")
  end

  -- the list the panel shows: { head = "..." } or an analysis row, in three groups
  local function displayList()
    local list = D.Analysis()
    local act, pos, watch = {}, {}, {}
    for _, a in ipairs(list) do
      local p = a.call.prio
      if p >= 60 then act[#act + 1] = a
      elseif p >= 30 then pos[#pos + 1] = a
      else watch[#watch + 1] = a end
    end
    local out = {}
    local function group(title, t)
      if #t > 0 then out[#out + 1] = { head = title, n = #t }; for _, a in ipairs(t) do out[#out + 1] = a end end
    end
    group("Act now", act); group("Your positions", pos); group("Watching", watch)
    return out, #act
  end
  D.DisplayList = displayList

  -- 0.31.0: what the Desk said when the auction house closed, kept for the panel's Now list (it was lost before).
  function D.SaveVisit()
    if not next(D.data) then return end
    local newest = 0
    for _, d in pairs(D.data) do if (tonumber(d.t) or 0) > newest then newest = d.t end end
    local _, dk = store()
    if newest == 0 or (type(dk.last) == "table" and (dk.last.t or 0) >= newest) then return end
    local calls = {}
    D.dirtyAn = true
    for _, a in ipairs(D.Analysis()) do
      if a.d and a.call.prio >= 30 and #calls < 12 then
        calls[#calls + 1] = { id = a.id, n = a.name, k = a.call.kind, x = S.Plain(a.call.text), have = a.have or 0 }
      end
    end
    dk.last = { t = newest, c = D.CharKey(), calls = calls }
  end
  local function planStale()
    local N = type(ClaudeCompanionNotes) == "table" and type(ClaudeCompanionNotes.desk) == "table" and ClaudeCompanionNotes.desk
    return N and type(N.asof) == "string" and N.asof:find("^STALE") and true or false
  end
  D.PlanStale = planStale
  function D.InPeak()
    local h = hourNow()
    return h >= PLAYBOOK.peakFrom and h < PLAYBOOK.peakTo
  end
  -- things you trade that sit in your bags and may be listed this evening (a plan that holds one until a later day wins)
  function D.ToList()
    local out = {}
    if planStale() then return out end
    if #D.watch == 0 then D.BuildWatch() end
    local N = type(ClaudeCompanionNotes) == "table" and type(ClaudeCompanionNotes.desk) == "table" and ClaudeCompanionNotes.desk or {}
    local set, today = type(N.set) == "table" and N.set or {}, date("%Y-%m-%d")
    for _, w in ipairs(D.watch) do
      local s = set[w.id]
      local later = type(s) == "table" and type(s.hold) == "string" and s.hold > today
      if w.tier ~= "C" and not later then
        local b = bagCount(w.id)
        local n = b - (D.Reserve(w.id, b))
        if n > 0 then out[#out + 1] = { id = w.id, n = w.n or itemName(w.id), q = n } end
      end
    end
    return out
  end
  -- the rows for the Now list: { { id, n, k, x } }, its age in seconds, and whether the plan behind it is an old one
  function D.LastVisit()
    local _, dk = store()
    local L = dk.last
    if type(L) ~= "table" or type(L.calls) ~= "table" or (L.c and L.c ~= D.CharKey()) then return nil end
    local age = time() - (tonumber(L.t) or 0)
    if age > 12 * 3600 or age < 0 then return nil end
    local may, old = {}, planStale()
    if D.InPeak() and not old then for _, e in ipairs(D.ToList()) do may[e.id] = e.q end end
    local rows = {}
    for _, c in ipairs(L.calls) do
      local k, x = c.k, tostring(c.x or "")
      local mail = D.MailUnits(c.id, c.n)
      local gone = (k == "SELL" or k == "HOLD") and bagCount(c.id) + mail == 0 and not x:find("under your floor", 1, true)
      if not gone then
        if k == "HOLD" and may[c.id] and x:find("for tonight", 1, true) then k, x = "LIST NOW", "The sell window is open. Open the auction house for today's price." end
        rows[#rows + 1] = { id = c.id, n = c.n, k = k, x = x }
      end
    end
    if #rows == 0 then return nil end
    return rows, age, old
  end

  local function statusText()
    if D.queue then
      if GetTime() < D.pauseUntil then return "waiting for you" end
      return ("checking %d of %d"):format(min(D.qi, #D.queue), #D.queue)
    end
    if not D.auto then return COL.orange .. "PAUSED|r" end
    local n = 0
    for _ in pairs(D.data) do n = n + 1 end
    if n == 0 then return D.open and "starting" or "auction house closed" end
    local age = D.lastFullT and (time() - D.lastFullT) or nil
    if not age then return ("%d items so far"):format(n) end
    return ("%d items, %s"):format(n, ageText(age))
  end

  -- nothing to act on: one quiet card says what the Desk is doing instead
  local function calmCard(y)
    local t, sub, glyph, frac
    if D.queue then
      t, sub, glyph = "Checking prices", "Calls show up here as soon as something is worth doing.", "hourglass"
      frac = min(D.qi or 0, #D.queue) / max(1, #D.queue)
    elseif not D.open and not next(D.data) then t, sub, glyph = "The auction house is closed", "Open it and the list fills in about 30 seconds.", "lock"
    elseif not next(D.data) then t, sub, glyph = "Starting", "The first check begins in a moment.", "hourglass"
    else t, sub, glyph = "Nothing to do right now", "I keep checking. A good price shows up here first.", "check" end
    K:card(BX, y, BW, 46)
    K:glyph(glyph, BX + 14, y + 13, 20, S.c.leatherText)
    K:t(BX + 46, y + 16, t, "heroS")
    K:t(BX + 46, y + 32, sub, "foot")
    if frac then K:progress(BX + BW - 104, y + 12, 92, 8, frac, S.c.amber) end
    return 52
  end

  function D.Redraw()
    if not F or not F:IsShown() then return end
    D.dirty = false
    D.dirtyAn = true
    local list, nAct = displayList()
    F.status:SetText(statusText())
    local gold = GetMoney and GetMoney() or 0
    F.foot:SetText(("%s to spend."):format(T(gold)) .. ((D.asof or "") ~= "" and ("  Limits: " .. D.asof .. ".") or ""))
    F.pause.label:SetText(D.auto and "Pause" or "Resume")
    F.pause:Look(D.auto and "btn_n" or "btn_p")
    local maxScroll = max(0, #list - 6)
    if (D.scroll or 0) > maxScroll then D.scroll = maxScroll end
    local first = D.scroll or 0
    K:reset()
    F.heads = {}
    local avail = F.body:GetHeight() or 0
    if avail < 100 then avail = (F:GetHeight() or PH) - 134 end
    K:still("gavel", BX, 0, BW, avail, 210, 0.13)
    local y, hi, ri, shown = 0, 0, 0, 0
    -- paused: one line across the top of the list says so, and how old the numbers are
    if D.auto then
      F.banner:Hide()
    else
      local age = D.lastFullT and (time() - D.lastFullT) or nil
      F.banner:SetText("PAUSED. Nothing goes out until you press Resume or Scan." .. (age and (" Checked " .. ageText(age) .. ".") or ""))
      F.banner:Show()
      K:rect(BX, 0, BW, 22, { 0.29, 0.19, 0.08 }, "BORDER", 2, 0.95)
      K:rect(BX, 0, 3, 22, S.c.ember, "ARTWORK", 1)
      K:glyph("hourglass", BX + 9, 4, 14, S.c.ember)
      y = 27
    end
    if D.auto and nAct == 0 and first == 0 then y = y + calmCard(y) end
    local unseen = 0
    for _, e in ipairs(list) do if not e.head and not e.d and e.call.text == "not scanned yet" then unseen = unseen + 1 end end
    local zebra = false
    for i = 1 + first, #list do
      local e = list[i]
      local big = e.call and e.call.prio >= 30
      local h = ROW1
      if e.head then h = HEAD
      elseif big then h = (e.call.detail and #e.call.detail > 70) and ROW3 or (e.call.detail and ROW2 or 34) end
      if y + h > avail then break end
      shown = shown + 1
      if e.head then
        hi = hi + 1
        local act = e.head == "Act now"
        F.heads[hi] = { y, e.head }
        K:bar(BX, y + 1, BW, e.head, { h = 24, count = e.n, glyph = act and "bolt" or nil,
          right = e.head == "Watching" and unseen > 0 and (unseen == e.n and "not scanned yet" or (unseen .. " not scanned yet")) or nil })
        zebra = false
      else
        ri = ri + 1
        local r = getRow(ri)
        r.a = e
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", F.body, "TOPLEFT", BX, -y)
        local c = e.call
        local own = e.bags + (e.mine or 0) + (e.mail or 0)      -- bags, listed, mailbox
        local qty = own > 0 and (COL.dim .. "  " .. commas(own) .. "|r") or ""
        local tex, q = iconOf(e)
        r.name:ClearAllPoints(); r.right:ClearAllPoints(); r.detail:ClearAllPoints()
        r.name:SetFontObject(S.Font(big and "name" or "nameS"))
        r.name:SetText(e.name .. qty)
        if big then
          local ch = h - 4
          r:SetSize(BW, ch)
          local word, rest = splitCall(c.text)
          if c.prio >= 60 and i == 2 and D.auto then K:hero(BX, y, BW, ch, { pulse = D.open })
          else K:card(BX, y, BW, ch, c.prio >= 60 and STRIPE[c.kind] or nil) end
          K:icon(BX + 10, y + 7, 28, tex, { q = q })
          r.name:SetPoint("LEFT", r, "TOPLEFT", 46, -14)
          r.name:SetWidth(CALLX - BX - 52)
          local cx = CALLX - BX
          rest = rest:gsub("^the market is under", "market is under")
          r.full = c.text      -- the whole call, for the tests
          if word then cx = cx + K:chip(CALLX, y + 6, word, (c.kind == "HOLD" and rest:find("under your floor", 1, true)) and "wait" or CHIP[word]) + 7 end
          r.right:SetFontObject(S.Font("numB"))
          r.right:SetPoint("LEFT", r, "TOPLEFT", cx, -14)
          r.right:SetJustifyH("LEFT")
          r.right:SetWidth(BW - cx - 8)
          r.right:SetText(rest)
          r.detail:SetPoint("TOPLEFT", 46, -24)
          r.detail:SetWidth(BW - 58)
          r.detail:SetText(c.detail or "")
          r.detail:SetShown(c.detail and true or false)
        else
          r:SetSize(BW, h)
          zebra = not zebra
          if zebra then K:rect(BX, y, BW, h, S.c.white, "BORDER", 1, 0.025) end
          K:icon(BX + 6, y + 3, 16, tex, { q = q })
          r.name:SetPoint("LEFT", r, "TOPLEFT", 29, -h / 2)
          r.name:SetWidth(190)
          local txt
          if not e.d then txt = COL.dim .. (c.text or "") .. "|r"
          elseif c.kind == "WAIT" then txt = (c.color or COL.dim) .. c.text .. "|r"
          elseif e.low then txt = COL.white .. T(e.low) .. "|r" .. COL.dim .. "  " .. commas(e.listed) .. " listed|r" .. trendText(e)
          else txt = COL.dim .. "none listed|r" end
          r.full = nil
          r.right:SetFontObject(S.Font("num"))
          r.right:SetPoint("RIGHT", r, "TOPRIGHT", -8, -h / 2)
          r.right:SetJustifyH("RIGHT")
          r.right:SetWidth(0)
          r.right:SetText(txt)
          -- a whole column of "not scanned yet" says nothing: the bar above says it once
          if not e.d and c.text == "not scanned yet" then r.right:SetText(COL.dim .. "-|r") end
          r.detail:Hide()
        end
        r:Show()
      end
      y = y + h
    end
    for i = ri + 1, #rows do rows[i]:Hide() end
    if #list > shown then K:scroll(BX + BW + 2, 0, avail, first, shown, #list) end
    F.empty:SetShown(#list == 0 and D.auto)
    K:done()
  end
  local function place()
    local _, d = store()
    F:ClearAllPoints()
    local ahf = _G.AuctionHouseFrame
    if type(d.pos) == "table" and d.pos[1] then
      F:SetPoint(d.pos[1], UIParent, d.pos[4] or d.pos[1], d.pos[2] or 0, d.pos[3] or 0)
      F:SetHeight(PH)
    elseif ahf and ahf.IsShown and ahf:IsShown() then
      F:SetPoint("TOPLEFT", ahf, "TOPRIGHT", 8, 0)
      local h = ahf:GetHeight() or 0
      F:SetHeight(max(h, PH))
    else
      F:SetPoint("RIGHT", UIParent, "RIGHT", -160, 0)
      F:SetHeight(PH)
    end
    win:Fit()
  end

  local function createPanel()
    if F then return end
    F = CreateFrame("Frame", "ClaudeDeskPanel", UIParent)
    D.frame = F
    F:SetSize(PW, PH)
    F:SetFrameStrata("HIGH")
    F:SetClampedToScreen(true)
    F:EnableMouse(true)
    F:SetMovable(true)
    F:RegisterForDrag("LeftButton")
    F:SetScript("OnDragStart", F.StartMoving)
    F:SetScript("OnDragStop", function(self)
      self:StopMovingOrSizing()
      local _, d = store()
      local p, _, rp, x, y = self:GetPoint(1)
      d.pos = { p, x, y, rp }
    end)
    F:EnableMouseWheel(true)
    F:SetScript("OnMouseWheel", function(_, delta)
      D.scroll = max(0, (D.scroll or 0) - delta * 2)
      D.Redraw()
    end)
    win = S.Window(F, { tb = 62, med = 64, titleStyle = "titleS", oy = 12, ty = 27, medallion = "med_market", painting = "market", over = "", title = "Auction Desk",
      close = function() F:Hide(); pcall(D.Closed) end })
    F.title = win.titleT
    F.status = fs(F, "body")
    F.status:SetPoint("LEFT", F, "TOPLEFT", 65, -45)
    F.status:SetWidth(200)
    F.close = win.close
    F.close:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:SetText("Close. The Auction Desk tab on the auction house window brings it back.", 1, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    F.close:SetScript("OnLeave", function() GameTooltip:Hide() end)
    F.send = smallButton(F, "Send picture", 170, function() D.Beacon("button") end,
      "Flashes a block of colored squares in the corner and takes a screenshot of it. tools/beacon.py reads the exact numbers from that picture, with no /reload.")
    if not ns.P.Show("picture") then F.send:Hide() end
    F.send:SetPoint("TOPRIGHT", -18, -70)
    F.scan = smallButton(F, "Scan", 119, function() D.ScanNow() end, "Check every item on the list now, once. About 30 seconds. It works while paused too.")
    if ns.P.Show("picture") then F.scan:SetPoint("RIGHT", F.send, "LEFT", -6, 0) else F.scan:SetPoint("TOPRIGHT", -18, -70) end
    F.pause = smallButton(F, "Pause", 119, function() D.SetAuto(not D.auto); D.Redraw() end, function()
      if D.auto then
        return "Stops everything the Desk sends to the auction house, at once, so the window is all yours. It stays paused until you press Resume."
      end
      return "The Desk goes back to checking the list by itself."
    end)
    F.pause:SetPoint("RIGHT", F.scan, "LEFT", -6, 0)
    F.body = CreateFrame("Frame", nil, F)
    F.body:SetPoint("TOPLEFT", 0, -104)
    F.body:SetPoint("BOTTOMRIGHT", 0, 30)
    K = S.Kit(F.body)
    F.empty = fs(F.body, "bodyL")
    F.empty:SetPoint("TOPLEFT", 18, -14)
    F.empty:SetWidth(PW - 36)
    if F.empty.SetWordWrap then F.empty:SetWordWrap(true) end
    F.empty:SetText("Open the auction house and the list fills in about 30 seconds.")
    F.empty:Hide()
    F.banner = fs(F.body, "body")
    F.banner:SetPoint("TOPLEFT", 42, -4)
    F.banner:SetWidth(PW - 64)
    F.banner:SetTextColor(S.c.ember[1], S.c.ember[2], S.c.ember[3])
    F.banner:Hide()
    F.foot = fs(F, "foot")
    F.foot:SetPoint("BOTTOMLEFT", 18, 13)
    local fb = CreateFrame("Button", nil, F)
    fb:SetPoint("BOTTOMLEFT", 14, 8); fb:SetSize(BW, 18)
    fb:SetScript("OnClick", function() if ns.HasPlan and ns.OpenPlan then ns.safe("plan open", ns.OpenPlan)() end end)
    fb:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText("Click: the market plan, if you keep one.", 1, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    fb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local acc = 0
    F:SetScript("OnUpdate", function(_, el)
      acc = acc + (el or 0)
      if (D.dirty and acc > 0.35) or acc > 30 then
        acc = 0
        local ok, err = pcall(D.Redraw)
        if not ok and ns.recordError then ns.recordError("desk draw", err) end
      end
    end)
    F:SetScript("OnShow", function() D.dirty = true; pcall(D.TabUpdate) end)
    F:SetScript("OnHide", function() pcall(D.TabUpdate) end)
    if UISpecialFrames then table.insert(UISpecialFrames, "ClaudeDeskPanel") end
    F:Hide()
  end

  function D.Show()
    if ns.Busy and ns.Busy() then return end
    createPanel()
    place()
    F:Show()
    D.dirty = true
  end

  function D.Toggle()
    createPanel()
    if F:IsShown() then F:Hide(); D.Closed() else D.Show() end
  end

  -- said once a session when you close the panel at the auction house
  function D.Closed()
    if D.open and not D.saidTab then
      D.saidTab = true
      chat("closed. The Auction Desk tab at the top right corner of the auction house window brings it back.")
    end
  end

  -- The way back (0.27.3): a small tab at the top right corner of the auction house window, there whenever that
  -- window is open and the panel is not. One click opens the panel.
  function D.TabUpdate()
    local tab = D.tab
    if not D.open or (F and F:IsShown()) then
      if tab then tab:Hide() end
      return
    end
    if not tab then
      tab = CreateFrame("Button", "ClaudeDeskTab", UIParent)
      D.tab = tab
      tab:SetSize(132, 28)
      tab:SetFrameStrata("HIGH")
      tab.kit = S.Kit(tab)
      local hl = tab:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints()
      S.Cell(hl, "btn_hl"); hl:SetBlendMode("ADD"); hl:SetAlpha(0.28)
      tab.label = fs(tab, "btn")
      tab.label:SetPoint("LEFT", 34, 0.5)
      tab:SetScript("OnClick", function()
        local ok, err = pcall(D.Show)
        if not ok and ns.recordError then ns.recordError("desk tab", err) end
        if ok and not (F and F:IsShown()) then chat("the panel opens when you are out of combat.") end
      end)
      tab:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Open the Auction Desk panel.", 1, 1, 1, 1, true)
        GameTooltip:Show()
      end)
      tab:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    tab:ClearAllPoints()
    local ahf = _G.AuctionHouseFrame
    if ahf and ahf.IsShown and ahf:IsShown() then tab:SetPoint("TOPLEFT", ahf, "TOPRIGHT", 8, 0)
    else tab:SetPoint("TOPLEFT", UIParent, "RIGHT", -160 - PW, 280) end
    tab.label:SetText("Auction Desk" .. (D.auto and "" or (COL.orange .. "  paused|r")))
    local w = max(132, S.Width(tab.label) + 46)
    tab:SetWidth(w)
    local k = tab.kit
    k:reset()
    k:slice3("btn_n", 0, 0, w, 28, 7, 0.109, nil, "BACKGROUND", 1)
    k:pic(S.ART .. "med_market", 1, -4, 36, 36, nil, "ARTWORK", 2)
    k:done()
    tab:Show()
  end

  function D.ScanNow()
    if not D.open then chat("open the auction house first.") return end
    if D.queue then chat("already checking.") return end
    D.pauseUntil = 0
    if not startPass("full") then chat("this client does not offer the auction house search call.") end
  end

  ----------------------------------------------------------------------
  -- the beacon: fresh data as colored squares + a screenshot, so an assistant can read it with no /reload
  ----------------------------------------------------------------------
  -- bytes: "CD" 2, length (3 bytes), adler32 (4 bytes), then the payload.
  -- payload (numbers are LEB128 varints): time, gold, seconds since the last full pass, playbook version, item count,
  -- then per item: id, in bags, age in seconds, listed, rows read*2 + (1 if the game had more), my rows (count, then
  -- price and qty each), other sellers' steps (count, then price as a step up from the one before, and qty).
  -- Version 2 goes on with everything the save file on disk does not have yet (it is only written at /reload and
  -- logout): the character's key in the save (length, bytes), this account's tag (ClaudeCompanionScans.desk.acct),
  -- seconds since this session began, the trades logged this session (count, then: age in ms, kind b0 s1 x2 c3,
  -- item id or 0 + name, qty, flags 1 price 2 net 4 cut 8 deposit 16 estimate, then those numbers), this session's
  -- older tape lines newest first (count, then: id, age, listed, mine, rows*2 + more, my rows, steps as above),
  -- and a last number: 1 = older tape lines left out for size, 2 = more than 80 trades, 4 = trades not known yet,
  -- 8 = this whole part could not be built (the fault is in the addon's error log).
  -- The version 2 part, built apart from the ladders so that a fault here can never cost the picture its ladders.
  -- Returns its bytes and { trades, lines, cut }.
  function D.PayloadTail(nowT, ids, usedBefore)
    local out = {}
    local function vi(n, t)
      t = t or out
      n = floor(max(0, tonumber(n) or 0) + 0.5)
      while n >= 128 do t[#t + 1] = n % 128 + 128; n = floor(n / 128) end
      t[#t + 1] = n
    end
    local function str(s, cap)
      s = type(s) == "string" and s or ""
      local n = min(#s, cap)
      vi(n)
      for i = 1, n do vi(s:byte(i)) end
    end
    local cut = 0
    local key = ""
    if ns.char and ns.db and type(ns.db.characters) == "table" then
      for k, v in pairs(ns.db.characters) do if v == ns.char and type(k) == "string" then key = k break end end
    end
    str(key, 48)
    local _, dsk = store()
    vi(type(dsk.acct) == "number" and dsk.acct or 0)
    local loginT = D.loginT or nowT
    vi(nowT - loginT)
    -- trades logged since login, newest first
    if not D.tradeSeen then cut = cut + 4 end
    local fresh = {}
    local okL, led = pcall(function() return ns.Ledger and ns.Ledger.Data and ns.Ledger.Data() end)
    if okL and type(led) == "table" and type(led.trades) == "table" and D.tradeSeen then
      for i = #led.trades, 1, -1 do
        local r = led.trades[i]
        if type(r) == "table" and not D.tradeSeen[r] and type(r.t) == "number" then
          if #fresh >= 80 then cut = cut + 2 break end
          fresh[#fresh + 1] = r
        end
      end
    end
    vi(#fresh)
    local KIND = { b = 0, s = 1, x = 2, c = 3 }
    for _, r in ipairs(fresh) do
      vi(nowT * 1000 - floor(r.t * 1000 + 0.5))
      vi(KIND[r.k] or 4)
      local id = type(r.id) == "number" and r.id or 0
      vi(id)
      if id == 0 then str(r.n, 64) end
      vi(r.q or 0)
      local fl = (r.p and 1 or 0) + (r.net and 2 or 0) + (r.cut and 4 or 0) + (r.dep and 8 or 0) + (r.est and 16 or 0)
      vi(fl)
      if r.p then vi(r.p) end
      if r.net then vi(r.net) end
      if r.cut then vi(r.cut) end
      if r.dep then vi(r.dep) end
    end
    -- this session's older tape lines, newest first, as many as fit
    local lines = {}
    local tape = type(ClaudeCompanionScans) == "table" and ClaudeCompanionScans.tape
    if type(tape) == "table" then
      for _, id in ipairs(ids) do
        local T, cur = tape[id], D.data[id] and D.data[id].t
        if type(T) == "table" then
          for i = #T, 1, -1 do
            local line = tostring(T[i])
            local t = tonumber(line:match("^(%d+)|"))
            if not t or t <= loginT then break end
            if t ~= cur then lines[#lines + 1] = { t = t, id = id, s = line } end
          end
        end
      end
    end
    table.sort(lines, function(x, y) if x.t ~= y.t then return x.t > y.t end return x.id < y.id end)
    local packed = {}
    local used = (usedBefore or 0) + #out + 4
    for _, L in ipairs(lines) do
      local _, total, mine, rowsTxt, others, my = L.s:match("^(%d+)|(%d+)|(%d+)|([^|]*)|([^|]*)|?(.*)$")
      if total then
        local buf = {}
        vi(L.id, buf); vi(nowT - L.t, buf); vi(total, buf); vi(mine, buf)
        vi((tonumber(rowsTxt:match("^(%d+)")) or 0) * 2 + (rowsTxt:find("+", 1, true) and 1 or 0), buf)
        local mp = {}
        for p, q in (my or ""):gmatch("(%d+)%*(%d+)") do mp[#mp + 1] = tonumber(p); mp[#mp + 1] = tonumber(q) end
        vi(#mp / 2, buf)
        for i = 1, #mp do vi(mp[i], buf) end
        local op = {}
        for p, q in others:gmatch("(%d+)%*(%d+)") do op[#op + 1] = tonumber(p); op[#op + 1] = tonumber(q) end
        vi(#op / 2, buf)
        local prev = 0
        for i = 1, #op, 2 do vi(op[i] - prev, buf); vi(op[i + 1], buf); prev = op[i] end
        if used + #buf > CFG.beaconBytes then cut = cut + 1 break end
        used = used + #buf
        packed[#packed + 1] = buf
      end
    end
    vi(#packed)
    for _, buf in ipairs(packed) do for i = 1, #buf do out[#out + 1] = buf[i] end end
    vi(cut)
    return out, { trades = #fresh, lines = #packed, cut = cut }
  end

  local function payload()
    local out = {}
    local function vi(n)
      n = floor(max(0, tonumber(n) or 0) + 0.5)
      while n >= 128 do out[#out + 1] = n % 128 + 128; n = floor(n / 128) end
      out[#out + 1] = n
    end
    local nowT = time()
    vi(nowT); vi(GetMoney and GetMoney() or 0)
    vi(D.lastFullT and (nowT - D.lastFullT) or 0); vi(PLAYBOOK.ver)
    local ids = {}
    for _, w in ipairs(D.watch) do if D.data[w.id] then ids[#ids + 1] = w.id end end
    vi(#ids)
    for _, id in ipairs(ids) do
      local d = D.data[id]
      local others, mine = D.StepList(d.rows, 12)
      vi(id); vi(bagCount(id)); vi(nowT - d.t); vi(d.total); vi(d.n * 2 + (d.full and 0 or 1))
      vi(#mine / 2)
      for i = 1, #mine, 2 do vi(mine[i]); vi(mine[i + 1]) end
      vi(#others / 2)
      local prev = 0
      for i = 1, #others, 2 do vi(others[i] - prev); vi(others[i + 1]); prev = others[i] end
    end
    -- version 2: who, how long this session has run, and what the save file does not have yet
    local okT, tail, info = pcall(D.PayloadTail, nowT, ids, #out)
    if not okT or type(tail) ~= "table" or type(info) ~= "table" then
      if ns.recordError then pcall(ns.recordError, "desk beacon tail", tail) end
      -- no key, no tag, no session time, no trades, no tape lines; 8 = this part could not be built
      tail, info = { 0, 0, 0, 0, 0, 8 }, { trades = 0, lines = 0, cut = 8 }
    end
    for i = 1, #tail do out[#out + 1] = tail[i] end
    D.lastPayload = info
    local a, b = 1, 0
    for i = 1, #out do a = (a + out[i]) % 65521; b = (b + a) % 65521 end
    local n = #out
    local head = { 67, 68, 2, floor(n / 65536) % 256, floor(n / 256) % 256, n % 256, floor(b / 256), b % 256, floor(a / 256), a % 256 }
    local bytes = {}
    for i = 1, #head do bytes[i] = head[i] end
    for i = 1, n do bytes[#bytes + 1] = out[i] end
    return bytes, #ids
  end
  D.Payload = payload

  -- 3 bytes -> 8 squares, each one of 8 colors (red, green and blue each fully on or off)
  local function cellsOf(bytes)
    local cells = {}
    local n = #bytes
    for i = 1, n, 3 do
      local v = bytes[i] * 65536 + (bytes[i + 1] or 0) * 256 + (bytes[i + 2] or 0)
      local div = 2097152
      for _ = 1, 8 do
        cells[#cells + 1] = floor(v / div) % 8
        div = div / 8
      end
    end
    return cells
  end
  D.CellsOf = cellsOf

  local CAL = { 7, 0, 4, 2, 1, 3, 5, 6 }   -- row 0 repeats white, black, red, green, blue, cyan, magenta, yellow
  local B
  local function beaconFrame()
    if B then return B end
    B = CreateFrame("Frame", "ClaudeDeskBeacon", UIParent)
    B:SetFrameStrata("TOOLTIP")
    B:SetFrameLevel(9000)
    B:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
    B.bg = B:CreateTexture(nil, "BACKGROUND")
    B.bg:SetAllPoints()
    B.bg:SetColorTexture(0, 0, 0, 1)
    B.tex = {}
    B.caption = B:CreateFontString(nil, "OVERLAY")
    B.caption:SetFontObject(S.Font("num"))
    B.caption:SetTextColor(1, 1, 1)
    B:Hide()
    return B
  end

  local function setCell(t, v)
    t:SetColorTexture(v >= 4 and 1 or 0, (v % 4) >= 2 and 1 or 0, (v % 2) == 1 and 1 or 0, 1)
  end

  function D.Beacon(reason)
    if ns.Busy and ns.Busy() then chat("not in combat.") return end
    if D.beaconBusy then return end
    if #D.watch == 0 then D.BuildWatch() end
    local bytes, nItems = payload()
    if nItems == 0 then chat("nothing scanned yet. Open the auction house first.") return end
    local cells = cellsOf(bytes)
    local cols, cell = CFG.cols, CFG.cell
    local per = cols - 1
    local nRows = ceil(#cells / per) + 1
    local f = beaconFrame()
    -- one unit of this frame = one screen pixel
    local physH
    if GetPhysicalScreenSize then local ok, _, h = pcall(GetPhysicalScreenSize); if ok and type(h) == "number" and h > 0 then physH = h end end
    local es = UIParent:GetEffectiveScale() or 1
    if physH and es > 0 then f:SetScale((768 / physH) / es) else f:SetScale(1) end
    f:SetSize((cols + 2) * cell, (nRows + 2) * cell + 18)
    f.caption:ClearAllPoints()
    f.caption:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -((nRows + 1) * cell + 2))
    local lp = D.lastPayload or {}
    f.caption:SetText(("CLAUDE DESK  %s  %d items  %d trades  %d older ladders  %d bytes"):format(date("%H:%M:%S"), nItems,
      lp.trades or 0, lp.lines or 0, #bytes))
    local total = cols * nRows
    D.beaconBusy = true
    local i = 0
    local function shoot()
      local _, d = store()
      d.beacons = d.beacons or {}
      local rec = { t = time(), bytes = #bytes, items = nItems, rows = nRows, why = reason, trades = lp.trades, lines = lp.lines, cut = lp.cut }
      d.beacons[#d.beacons + 1] = rec
      while #d.beacons > 12 do table.remove(d.beacons, 1) end
      D.beaconRec = rec
      local ok = Screenshot and pcall(Screenshot) or false
      rec.called = ok and true or false
      local function done(msg)
        if not D.beaconBusy then return end
        D.beaconBusy = false
        f:Hide()
        if msg then chat(msg) end
      end
      D.beaconDone = done
      C_Timer.After(2.5, function()
        if not D.beaconBusy then return end
        if rec.shot then done() return end
        chat("the screenshot did not fire by itself. Press your screenshot key now; the squares stay up for 15 seconds.")
        C_Timer.After(15, function() done() end)
      end)
    end
    local function step()
      local stop = min(i + 1500, total)
      while i < stop do
        local r, c = floor(i / cols), i % cols
        local t = f.tex[i + 1]
        if not t then
          t = f:CreateTexture(nil, "ARTWORK")
          t:SetSize(cell, cell)
          t:SetPoint("TOPLEFT", f, "TOPLEFT", c * cell, -r * cell)
          f.tex[i + 1] = t
        end
        local v
        if r == 0 then v = CAL[c % 8 + 1]
        elseif c == 0 then v = (r % 2 == 1) and 0 or 7
        else v = cells[(r - 1) * per + c] or 0 end
        if v == 0 then t:Hide() else setCell(t, v); t:Show() end   -- black is the background: one thing less to draw
        i = i + 1
      end
      if i < total then C_Timer.After(0, D._beaconStep) return end
      for k = total + 1, #f.tex do f.tex[k]:Hide() end
      f:Show()
      C_Timer.After(0.12, function() local ok, err = pcall(shoot); if not ok then D.beaconBusy = false; f:Hide(); if ns.recordError then ns.recordError("desk beacon", err) end end end)
    end
    D._beaconStep = function()
      local ok, err = pcall(step)
      if not ok then D.beaconBusy = false; f:Hide(); if ns.recordError then ns.recordError("desk beacon", err) end end
    end
    D._beaconStep()
  end

  ----------------------------------------------------------------------
  -- events and slash command
  ----------------------------------------------------------------------
  local ev = CreateFrame("Frame")
  D.ev = ev
  local function reg(name) pcall(ev.RegisterEvent, ev, name) end
  for _, name in ipairs({ "PLAYER_LOGIN", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "COMMODITY_SEARCH_RESULTS_UPDATED",
    "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "BAG_UPDATE_DELAYED",
    "SCREENSHOT_SUCCEEDED", "SCREENSHOT_FAILED",
    -- 0.27.2: the game refusing a request, and the answers to requests that are not mine
    "AUCTION_HOUSE_BROWSE_FAILURE", "AUCTION_HOUSE_SHOW_ERROR", "OWNED_AUCTIONS_UPDATED", "BIDS_UPDATED",
    "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_CANCELED", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
    "COMMODITY_PRICE_UPDATED",
    -- 0.27.4: the rest of a list that was still loading at its first answer
    "COMMODITY_SEARCH_RESULTS_ADDED", "ITEM_SEARCH_RESULTS_ADDED",
    -- 0.27.5: the mailbox
    "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED" }) do reg(name) end

  local handlers = {}
  -- the trades that are in the save file on disk: everything logged after this is new, whatever time it carries
  -- (a sale is stamped with the time its mail arrived, which can be before this login)
  function D.MarkTrades(tries)
    local ok, led = pcall(function() return ns.Ledger and ns.Ledger.Data and ns.Ledger.Data() end)
    if ok and type(led) == "table" and type(led.trades) == "table" then
      local seen = setmetatable({}, { __mode = "k" })
      for _, r in ipairs(led.trades) do seen[r] = true end
      D.tradeSeen = seen
    elseif (tries or 0) < 10 then
      C_Timer.After(1, function() D.MarkTrades((tries or 0) + 1) end)
    end
  end
  function handlers.PLAYER_LOGIN()
    local _, d = store()
    if d.auto == false then D.auto = false end
    d.show = nil     -- before 0.27.3 the x was saved and kept the panel closed for good
    D.loginT = time()
    D.MarkTrades(0)
    -- a number that stays with this WoW account's save file, so a picture can be matched to the right account
    -- (two accounts can have a character of the same name)
    if type(d.acct) ~= "number" then
      local ok, r = pcall(math.random, 1, 2000000000)
      d.acct = (ok and type(r) == "number") and floor(r) or (time() % 1000000) * 1000 + floor((GetTime() * 1000) % 1000)
    end
    d.v = "0.31.0"
    pcall(D.HookBuys)
    d.buys = D.buyHooked and true or false     -- the save says whether purchases are watched
    C_Timer.After(8, function() pcall(D.MailSync) end)
    local okC, gone = pcall(D.TapeClean)
    if okC and type(gone) == "number" and gone > 0 then logLine("note", gone .. " tape lines from a list that was still loading removed") end
    C_Timer.After(12, function()
      pcall(D.BuildWatch)
      -- have the game load the playbook items early, so the first pass does not wait on them
      local req = C_Item and C_Item.RequestLoadItemDataByID
      if req then for _, w in ipairs(D.watch) do pcall(req, w.id) end end
    end)
  end
  function handlers.AUCTION_HOUSE_SHOW()
    if not (AH and AH.SendSearchQuery) then return end
    pcall(D.HookBuys)
    if not D.buyNoted then
      D.buyNoted = true
      local _, d = store()
      d.buys = D.buyHooked and true or false
      if not D.buyHooked then logLine("note", "purchases are not watched: no ConfirmCommoditiesPurchase to hook") end
    end
    D.open = true
    D.passes = 0
    D.noMore = false
    D.queue, D.cur = nil, nil
    -- The game sends a request of its own as the window opens (your favorites list), and you often click at once.
    -- My first request waits 4 seconds, and for the answer to anything that is already on its way.
    local now = GetTime()
    D.foreignPending, D.failUntil = nil, nil
    D.pauseUntil = now + CFG.openWait
    D.lastForeign = now - CFG.quiet + CFG.openWait
    if D.lastAnySent and now - D.lastAnySent < 1.5 then foreign(true) end
    if D.lastFull and GetTime() - D.lastFull > 120 then D.lastFull = nil end
    -- the panel comes up every time the window opens; if it cannot, the tab is there to open it
    C_Timer.After(0.3, function() if D.open then pcall(D.Show); pcall(D.TabUpdate) end end)
    ev:SetScript("OnUpdate", D.Tick)
  end
  function handlers.AUCTION_HOUSE_CLOSED()
    D.open = false
    if ns.Busy and ns.Busy() then ns.Defer("desk visit", D.SaveVisit) else ns.safe("desk visit", D.SaveVisit)() end
    D.queue, D.cur = nil, nil
    ev:SetScript("OnUpdate", nil)
    if F then F:Hide() end
    pcall(D.TabUpdate)
  end
  function handlers.COMMODITY_SEARCH_RESULTS_UPDATED(itemID)
    if D.open then onResults(itemID, "c") end
  end
  function handlers.ITEM_SEARCH_RESULTS_UPDATED(itemKey)
    if D.open and type(itemKey) == "table" then onResults(itemKey.itemID, "i", itemKey) end
  end
  handlers.COMMODITY_SEARCH_RESULTS_ADDED = handlers.COMMODITY_SEARCH_RESULTS_UPDATED
  handlers.ITEM_SEARCH_RESULTS_ADDED = handlers.ITEM_SEARCH_RESULTS_UPDATED
  function handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_SENT()
    D.lastAnySent = GetTime()
    if not D.open then return end
    local c = D.cur
    if D.sending then if c then c.sentSeen = true end return end
    if c and c.state == "wait" and not c.sentSeen and GetTime() - D.lastMine < 0.75 then c.sentSeen = true return end
    foreign(true)
  end
  -- The game refused a request. A browse that fails shows "Internal auction error" in the list. I note how long
  -- after my own last request it came (so the log shows whether my scans are the cause) and stand aside.
  local function refused(what, code)
    if not D.open then return end
    local now = GetTime()
    D.stats.refused = D.stats.refused + 1
    logLine("refused", ("%s%s %.1fs after my last request, pass=%s, waiting=%s"):format(what, code ~= nil and (" code=" .. tostring(code)) or "",
      min(999, now - D.lastMine), tostring(D.passKind or "none"), tostring(D.cur and D.cur.state or "no")))
    D.failUntil = now + CFG.failWait
    foreign()
    if D.failUntil > D.pauseUntil then D.pauseUntil = D.failUntil end
  end
  function handlers.AUCTION_HOUSE_BROWSE_FAILURE() refused("browse") end
  function handlers.AUCTION_HOUSE_SHOW_ERROR(code) refused("error", code) end
  -- answers to things you did (your auctions list, a post, a cancel, a purchase): not mine, so I wait a moment more
  local function yours() if D.open then foreign() end end
  handlers.OWNED_AUCTIONS_UPDATED, handlers.BIDS_UPDATED, handlers.AUCTION_HOUSE_AUCTION_CREATED = yours, yours, yours
  handlers.AUCTION_CANCELED = yours
  handlers.COMMODITY_PRICE_UPDATED = yours
  -- 0.27.5: the answer to your purchase
  function handlers.COMMODITY_PURCHASE_SUCCEEDED()
    yours()
    local try = D.buyTry
    if try and GetTime() - try.at < 30 then
      D.BuyDone(try, "answer")
    else
      -- the game says a purchase went through, and the Desk did not see it being made: say so in the save
      D.buyMissed = (D.buyMissed or 0) + 1
      if D.buyMissed <= 5 then logLine("note", "a purchase went through that the Desk did not see being made") end
    end
  end
  function handlers.COMMODITY_PURCHASE_FAILED()
    yours()
    if D.buyTry then D.buyTry.done = true; D.buyTry = nil end
  end
  function handlers.MAIL_SHOW()
    D.mailOpen = true
    D.mailVisit = (D.mailVisit or 0) + 1
  end
  function handlers.MAIL_INBOX_UPDATE()
    if not D.mailOpen then return end
    D.MailLook()
    D.MailSoon()
  end
  function handlers.MAIL_CLOSED()
    if not D.mailOpen then return end
    D.mailOpen = false
    D.MailSoon()
  end
  function handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED()
    if not D.open then return end
    local c = D.cur
    D.stats.dropped = D.stats.dropped + 1
    if c and c.state == "wait" and GetTime() - D.lastMine < 1.5 then retry(c, "dropped") end
  end
  function handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED() if D.open then foreign() end end
  handlers.AUCTION_HOUSE_BROWSE_RESULTS_ADDED = handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED
  function handlers.BAG_UPDATE_DELAYED() if F and F:IsShown() then D.dirty = true end end
  function handlers.SCREENSHOT_SUCCEEDED()
    if D.beaconBusy and D.beaconRec then
      D.beaconRec.shot = true
      local done = D.beaconDone
      C_Timer.After(0.05, function() if done then done("picture taken. tools/beacon.py reads it.") end end)
    end
  end
  function handlers.SCREENSHOT_FAILED()
    if D.beaconBusy and D.beaconRec then D.beaconRec.failed = true end
  end
  ev:SetScript("OnEvent", function(_, event, ...)
    local h = handlers[event]
    if not h then return end
    local ok, err = pcall(h, ...)
    if not ok and ns.recordError then ns.recordError("desk " .. tostring(event), err) end
  end)

  SLASH_CLAUDEDESK1 = "/desk"
  SLASH_CLAUDEDESK2 = "/ccdesk"
  SlashCmdList.CLAUDEDESK = function(msg)
    msg = tostring(msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local ok, err = pcall(function()
      if msg == "scan" then D.ScanNow()
      elseif msg == "send" or msg == "beacon" then D.Beacon("slash")
      elseif msg == "auto" or msg == "pause" or msg == "resume" or msg == "stop" or msg == "start" then
        local on = not D.auto
        if msg == "pause" or msg == "stop" then on = false elseif msg == "resume" or msg == "start" then on = true end
        D.SetAuto(on)
        chat(on and "running. It checks the list by itself again." or "paused. Nothing goes to the auction house until you press Resume or Scan (/desk resume).")
      elseif msg:sub(1, 3) == "kit" then
        ns.db.ui = ns.db.ui or {}
        local on = ns.db.ui.deskKit == false
        if msg:find("off", 1, true) then on = false elseif msg:find(" on", 1, true) then on = true end
        ns.db.ui.deskKit = on
        D.dirtyAn, D.dirty = true, true
        chat(on and "your raid kit is kept: SELL covers only what is left over." or "your raid kit is no longer kept back from SELL calls (/desk kit on).")
      elseif msg == "show" or msg == "open" then
        D.Show()
      elseif msg == "sound" then
        local _, d = store()
        d.sound = (d.sound == false)
        chat("the ping for a new call is " .. (d.sound and "on." or "off."))
      elseif msg == "reset" then
        local _, d = store()
        d.pos = nil
        if F then place() end
      elseif msg == "status" then
        local s = D.stats
        local n = 0
        for _ in pairs(D.data) do n = n + 1 end
        chat(("%d items read. passes %d, requests %d, answers %d, timeouts %d, send errors %d, dropped %d, refused by the game %d, from your own clicks %d, lists still loading %d. %s."):format(
          n, s.passes, s.sent, s.answered, s.timeouts, s.sendErrors, s.dropped, s.refused, s.passive, s.loading or 0, D.auto and "Running" or "Paused"))
        local _, dk = store()
        local nb, units = 0, 0
        for _, w in ipairs(type(dk.bought) == "table" and dk.bought or {}) do nb = nb + 1; units = units + (tonumber(w.q) or 0) end
        local inMail = 0
        for _, q in pairs(D.InboxUnits()) do inMail = inMail + q end
        chat(("Mailbox: %s units at your last visit, %d purchases since (%s units). Purchases are %s."):format(
          commas(inMail), nb, commas(units), D.buyHooked and "watched" or "NOT watched"))
      else
        D.Toggle()
      end
    end)
    if not ok and ns.recordError then ns.recordError("desk slash", err) end
  end
end

do
  local ok, err = pcall(initDesk)
  if not ok then
    if ns.recordError then ns.recordError("desk load", err) end
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffd4a017Auction Desk:|r did not load: " .. tostring(err)) end
  end
end
