-- The Gold window: Profits, Stock and Market, the Herbs and crafting pages, and Raid night (the Raid Coach and the raid kit).
-- Profits and Stock are a trade ledger with stats; Market is a buy and sell watchlist with price charts.
--
-- Where the numbers come from:
--   * Trades: the addon logs them itself from auction house mail (Auctionator does not keep completed trades).
--     Sold, won, expired and cancelled mails are read when the mailbox opens; GetInboxInvoiceInfo gives price, AH cut
--     and deposit. Deposits lost on expired or cancelled auctions come from the money you paid when you posted them.
--   * Gold and net worth: a snapshot whenever your money changes (at most one point per 5 minutes).
--   * Prices: Auctionator's last scan, its daily history, the addon's own hourly record, the daily averages in the
--     notes, and MarketData.lua (Umbral Market daily averages, if present).
-- Nothing here runs in combat; mail and money events in combat wait until it ends.

local ADDON, ns = ...
local LG = {}
ns.Ledger = LG

local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local W, H = 960, 664
local DAY = 86400
local AH_DAYS = 30            -- auction house mail lives 30 days, so arrival = now - (30 - daysLeft) days
local GOLD = { 0.95, 0.757, 0.306 }
local C = { label = "|cffa89d8a", white = "|cfff3e9d6", green = "|cff6fd36b", red = "|cffff5a4d", gold = "|cfff2c14e", silver = "|cffc7c7cf", dim = "|cff857b6c" }

------------------------------------------------------------------------
-- Small helpers
------------------------------------------------------------------------
local function plain(v)
  if v == nil then return nil end
  local ok, s = pcall(function() return (tostring(v):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end)
  return ok and s or nil
end

local function now() return time() end

local function commas(n)
  local s = tostring(floor(n))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  if out:sub(1, 1) == "," then out = out:sub(2) end
  return out
end

-- "+517g 43s" with the g and s letters in gold and silver, the number in `col` (or green/red when signed)
local function money(c, o)
  o = o or {}
  if not c then return C.dim .. "?|r" end
  local neg = c < 0
  c = floor(abs(c) + 0.5)
  local g, s, k = floor(c / 10000), floor(c / 100) % 100, c % 100
  local col = o.col or (o.sign and (neg and C.red or (c > 0 and C.green or C.white))) or C.white
  local sign = neg and "-" or ((o.sign and c > 0) and "+" or "")
  local parts = {}
  local function part(v, unit) parts[#parts + 1] = col .. sign .. v .. "|r" .. unit; sign = "" end
  if g > 0 then part(commas(g), C.gold .. "g|r") end
  if s > 0 and (o.silver or g < 100) then part(s, C.silver .. "s|r") end
  if g == 0 and (k > 0 or s == 0) then part(k, "|cffeda55fc|r") end
  return table.concat(parts, " ")
end
LG.Money = money

-- "3g50s", "35s", "2.5g", "13468" style input to copper
local function parseCoins(txt)
  txt = plain(txt or "") or ""
  txt = txt:lower():gsub(",", "")
  local c, any = 0, false
  for num, unit in txt:gmatch("([%d%.]+)%s*([gsc]?)") do
    local v = tonumber(num)
    if v then
      any = true
      c = c + v * (unit == "s" and 100 or unit == "c" and 1 or 10000)
    end
  end
  return any and floor(c + 0.5) or nil
end

local function itemInfo(id)
  if not id then return nil end
  local gi = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not gi then return nil end
  local ok, name, link, q, _, _, _, _, _, _, icon = pcall(gi, id)
  if ok and name then return name, link, q, icon end
  if C_Item and C_Item.RequestLoadItemDataByID and type(id) == "number" then pcall(C_Item.RequestLoadItemDataByID, id) end
end

local QCOL = { [0] = "|cff9d9d9d", [1] = "|cffffffff", [2] = "|cff1eff00", [3] = "|cff0070dd", [4] = "|cffa335ee", [5] = "|cffff8000" }

local function market() return ClaudeCompanionMarketData end   -- MarketData.lua (optional)

local function idByName(name)
  if not name then return nil end
  local _, link = itemInfo(name)
  local id = link and tonumber(link:match("item:(%d+)"))
  if id then return id end
  local md = market()
  if md and md.items then
    local low = name:lower()
    for k, v in pairs(md.items) do if v.n and v.n:lower() == low then return tonumber(k) end end
  end
  if C_Container and C_Container.GetContainerNumSlots then
    for bag = 0, 5 do
      local okN, n = pcall(C_Container.GetContainerNumSlots, bag)
      for slot = 1, (okN and n or 0) do
        local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        if okI and type(info) == "table" and info.itemID and info.hyperlink then
          local nm = plain(info.hyperlink):match("%[(.-)%]")
          if nm and nm:lower() == name:lower() then return info.itemID end
        end
      end
    end
  end
end

-- name, colored name, icon for a ledger row or market entry
local function nameIcon(id, n)
  local name, _, q, icon = itemInfo(id or n)
  local md = market()
  local m = id and md and md.items and md.items[tostring(id)]
  name = name or n or (m and m.n) or ("item " .. tostring(id))
  if not icon and m and m.ic then icon = "Interface\\Icons\\" .. m.ic end
  q = q or (m and m.q) or 1
  return name, (QCOL[q] or QCOL[1]) .. name .. "|r", icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function ahPrice(id) if ns.AHPrice and id then local p = ns.AHPrice(id); return p end end

local function held(id)
  if not id then return 0 end
  -- the count call lives in C_Item on this client; older clients only have the global
  local c = 0
  local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
  if fn then
    local ok, n = pcall(fn, id, true)
    if ok and type(n) == "number" then c = n end
  end
  local ch = ns.char
  if ch then
    local saved = 0
    for _, k in ipairs({ "bags", "reagent", "bank" }) do
      local t = type(ch[k]) == "table" and ch[k][id]
      if type(t) == "table" then saved = saved + (tonumber(t.count) or 0) end
    end
    if saved > c then c = saved end
  end
  return c
end

------------------------------------------------------------------------
-- The ledger: saved data
------------------------------------------------------------------------
-- ns.char.ledger = { trades = { {t, k, n, id, q, p, cut, dep, net, est, seed} }, mail = { [sig] = count },
--                    posts = { [name] = { {t, dep, q} } }, worth = { {t, gold, stock} }, seeded = version }
-- k: "s" sold (p = gross, cut, dep returned, net = money in the mail), "b" bought (p = total paid),
--    "x" expired, "c" cancelled (dep = deposit lost)
local function sec(y, mo, d, h, mi) -- UTC calendar time to epoch (no time() with tables: that is local time)
  local days = 0
  for yy = 1970, y - 1 do days = days + ((yy % 4 == 0 and (yy % 100 ~= 0 or yy % 400 == 0)) and 366 or 365) end
  local ml = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
  if y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0) then ml[2] = 29 end
  for m = 1, mo - 1 do days = days + ml[m] end
  return ((days + d - 1) * 24 + h) * 3600 + mi * 60
end
LG._sec = sec

local function L()
  local ch = ns.char
  if type(ch) ~= "table" then return nil end
  local l = ch.ledger
  if type(l) ~= "table" then l = {}; ch.ledger = l end
  l.trades = l.trades or {}
  l.posts = l.posts or {}
  l.worth = l.worth or {}
  return l
end
LG.Data = L


local function addTrade(r)
  local l = L()
  if not l then return end
  local tr = l.trades
  local i = #tr
  while i > 0 and tr[i].t > r.t do i = i - 1 end
  table.insert(tr, i + 1, r)
  while #tr > 5000 do table.remove(tr, 1) end
  LG.dirty = true
end
LG.AddTrade = addTrade

------------------------------------------------------------------------
-- Auction house mail
------------------------------------------------------------------------
local function subjPattern(fmt, fallback)
  fmt = type(fmt) == "string" and fmt or fallback
  local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)"):gsub("%%s", "(.+)")
  return "^" .. p .. "$"
end
local SUBJ
local function subjects()
  if SUBJ then return SUBJ end
  SUBJ = {
    { "s", subjPattern(AUCTION_SOLD_MAIL_SUBJECT, "Auction successful: %s") },
    { "b", subjPattern(AUCTION_WON_MAIL_SUBJECT, "Auction won: %s") },
    { "x", subjPattern(AUCTION_EXPIRED_MAIL_SUBJECT, "Auction expired: %s") },
    { "c", subjPattern(AUCTION_REMOVED_MAIL_SUBJECT, "Auction cancelled: %s") },
  }
  return SUBJ
end

local function parseSubject(subject)
  subject = plain(subject)
  if not subject then return nil end
  for _, s in ipairs(subjects()) do
    local name = subject:match(s[2])
    if name then
      local base, q = name:match("^(.-)%s*%((%d+)%)$")
      if base then return s[1], base, tonumber(q) end
      return s[1], name, nil
    end
  end
end
LG._parseSubject = parseSubject

-- the deposit you paid when you posted this item (oldest post first); nil when we never saw the post
local function takePost(name)
  local l = L()
  local list = l and l.posts[name]
  if not list or #list == 0 then return nil end
  local p = table.remove(list, 1)
  if #list == 0 then l.posts[name] = nil end
  return p.dep
end

-- a mail is known by kind|item|amount|qty (amount = the invoice's price, else the money in it) and the inbox
-- is a multiset: l.inbox = { [key] = count } as last seen, and a scan logs only the mails beyond that count.
-- Time is not in the key: unread sale mail reports about 30 days left until it is opened, so its arrival time moves.
-- A sale mail whose money was just taken shows 0 money for a moment: it is skipped. (Both logged sales twice.)
local function ledgerMatches(l, kind, name, amount, q, t)
  local c = 0
  for _, r in ipairs(l.trades) do
    if not r.seed and r.k == kind and r.n == name and (r.q or 1) == q and r.t >= t - (AH_DAYS + 1) * DAY
        and (r.p == amount or r.net == amount or (amount == 0 and not r.p)) then c = c + 1 end
  end
  return c
end

function LG.ScanMail()
  local l = L()
  if not l or not GetInboxNumItems then return end
  local okN, n = pcall(GetInboxNumItems)
  if not okN or not n then return end
  if n == 0 then
    -- an inbox that had mail this visit and is empty now was looted; before it loads it also reads 0, so wait for that
    if LG._sawMail and l.inbox then l.inbox = {} end
    return
  end
  LG._sawMail = true
  local t = now()
  local cur, list = {}, {}
  for i = 1, n do
    local ok, _, _, _, subject, mny, _, daysLeft = pcall(GetInboxHeaderInfo, i)
    local kind, name, sq
    if ok then kind, name, sq = parseSubject(subject) end
    mny = tonumber(mny) or 0
    if kind and name and not (kind == "s" and mny <= 0) then
      local okI, itype, _, _, bid, _, deposit, consignment, _, _, _, count = pcall(GetInboxInvoiceInfo, i)
      if not okI then itype = nil end
      local amount = (itype and tonumber(bid)) or mny
      local q = tonumber(count) or sq or 1
      local key = kind .. "|" .. name .. "|" .. amount .. "|" .. q
      cur[key] = (cur[key] or 0) + 1
      list[#list + 1] = { key = key, kind = kind, name = name, q = q, money = mny, amount = amount, itype = itype, bid = tonumber(bid),
        deposit = tonumber(deposit), cut = tonumber(consignment), t = t - (AH_DAYS - min(AH_DAYS, tonumber(daysLeft) or AH_DAYS)) * DAY }
    end
  end
  if not l.inbox then
    -- first scan: whatever the ledger already holds from these mails is not logged again
    l.inbox = {}
    for key, c in pairs(cur) do
      local m
      for _, x in ipairs(list) do if x.key == key then m = x; break end end
      l.inbox[key] = min(c, ledgerMatches(l, m.kind, m.name, m.amount, m.q, t))
    end
    l.mail = nil
  end
  local seenNow = {}
  for _, m in ipairs(list) do
    seenNow[m.key] = (seenNow[m.key] or 0) + 1
    if seenNow[m.key] > (l.inbox[m.key] or 0) then
      local id = idByName(m.name)
      local r = { t = m.t, k = m.kind, n = m.name, id = id, q = m.q }
      if m.kind == "s" then
        if m.itype == "seller" and m.bid then
          r.p, r.cut, r.dep = m.bid, m.cut or 0, m.deposit or 0
          r.net = m.money > 0 and m.money or (r.p + r.dep - r.cut)
        else
          r.net = m.money
          r.p = floor(m.money / 0.95 + 0.5)
          r.cut, r.dep, r.est = r.p - m.money, 0, true
        end
        takePost(m.name)   -- this post is done; its deposit came back in the mail
      elseif m.kind == "b" then
        if m.itype == "buyer" and m.bid then r.p = m.bid
        else
          local pr = ahPrice(id)
          r.p, r.est = pr and pr * r.q or 0, true
        end
      else
        local dep = takePost(m.name)
        r.dep, r.est = dep or 0, dep == nil or nil
      end
      addTrade(r)
    end
  end
  l.inbox = cur
  if LG.dirty then LG.Snapshot(true) end
end

------------------------------------------------------------------------
-- Posting: remember the deposit (the money that left when the post went through)
------------------------------------------------------------------------
local pendingPost, lastMoney
local function onPost(name, q)
  if not name then return end
  pendingPost = { name = name, q = q or 1, at = GetTime(), money = GetMoney and GetMoney() or nil }
end

local function hookPosting()
  if LG._hooked then return end
  LG._hooked = true
  if hooksecurefunc and PostAuction then
    pcall(hooksecurefunc, "PostAuction", function(_, _, _, stack, num)
      local ok, name = pcall(GetAuctionSellItemInfo)
      if ok and name then onPost(plain(name), (stack or 1) * (num or 1)) end
    end)
  end
  local AH = C_AuctionHouse
  if hooksecurefunc and AH then
    local function locName(loc)
      local ok, id = pcall(C_Item.GetItemID, loc)
      if ok and id then return (itemInfo(id)), id end
    end
    if AH.PostItem then pcall(hooksecurefunc, AH, "PostItem", function(loc, _, q) onPost(locName(loc), q) end) end
    if AH.PostCommodity then pcall(hooksecurefunc, AH, "PostCommodity", function(loc, _, q) onPost(locName(loc), q) end) end
  end
end

local function onMoney()
  local m = GetMoney and GetMoney()
  if pendingPost and m and pendingPost.money and GetTime() - pendingPost.at < 5 and m < pendingPost.money then
    local l = L()
    if l then
      l.posts[pendingPost.name] = l.posts[pendingPost.name] or {}
      local list = l.posts[pendingPost.name]
      list[#list + 1] = { t = now(), dep = pendingPost.money - m, q = pendingPost.q }
      while #list > 200 do table.remove(list, 1) end
    end
    pendingPost = nil
  end
  lastMoney = m
end

------------------------------------------------------------------------
-- The books: FIFO cost of each sale, open lots, stats over a time range
------------------------------------------------------------------------
-- Walks every trade in time order. Each sale takes its cost from the oldest bought lots of that item;
-- units with no buy on record (farmed, looted) cost nothing.
function LG.Books()
  local l = L()
  if not l then return nil end
  local lots, sales, losses = {}, {}, {}
  for _, r in ipairs(l.trades) do
    local key = r.n
    if r.k == "b" then
      lots[key] = lots[key] or {}
      local each = (r.p or 0) / max(1, r.q or 1)
      table.insert(lots[key], { q = r.q or 1, each = each, t = r.t, id = r.id })
    elseif r.k == "s" then
      local need, cost, holdW, known = r.q or 1, 0, 0, 0
      local list = lots[key] or {}
      while need > 0 and #list > 0 do
        local lot = list[1]
        local take = min(need, lot.q)
        cost = cost + take * lot.each
        holdW = holdW + take * (r.t - lot.t)
        known = known + take
        lot.q = lot.q - take
        need = need - take
        if lot.q <= 0 then table.remove(list, 1) end
      end
      local proceeds = (r.p or 0) - (r.cut or 0)
      sales[#sales + 1] = { r = r, cost = cost, profit = proceeds - cost, hold = known > 0 and holdW / known or nil, held = known }
    elseif r.k == "x" or r.k == "c" then
      losses[#losses + 1] = r
    end
  end
  -- open lots, capped by what you really hold (used or vendored items leave the books)
  local stock = {}
  for key, list in pairs(lots) do
    local q, cost, id = 0, 0, nil
    for _, lot in ipairs(list) do q = q + lot.q; cost = cost + lot.q * lot.each; id = id or lot.id end
    if q > 0 then
      id = id or idByName(key)
      local have = id and held(id)
      if have and have < q then cost = cost * have / q; q = have end
      if q > 0 then 
        local p, src, pt
        if LG._P then p, src, pt = LG._P.price(id) else p = ahPrice(id) end
        if src == "umbral" and ns.Fresh(pt) == "stale" then p, pt = nil, nil end     -- days old: no price at all
        stock[#stock + 1] = { n = key, id = id, q = q, cost = cost, price = p, src = src, pt = pt }
      end
    end
  end
  return { sales = sales, losses = losses, stock = stock, trades = l.trades }
end

function LG.StockValue(b)
  b = b or LG.Books()
  local atSale, atCost, pSale, pCost, n = 0, 0, 0, 0, 0
  for _, s in ipairs(b and b.stock or {}) do
    atCost = atCost + s.cost
    atSale = atSale + (s.price and s.price * s.q or s.cost)
    if s.price then pSale = pSale + s.price * s.q; pCost = pCost + s.cost; n = n + 1 end
  end
  -- net worth takes the cost where there is no price; the last three count priced items only
  return floor(atSale), floor(atCost), floor(pSale), floor(pCost), n
end

function LG.Stats(b, t0)
  local s = { profit = 0, salesProfit = 0, deposits = 0, sales = 0, buys = 0, proceeds = 0, cut = 0, spend = 0, cogs = 0, holdW = 0, holdN = 0 }
  for _, x in ipairs(b.sales) do
    if x.r.t >= t0 then
      s.sales = s.sales + 1
      s.proceeds = s.proceeds + (x.r.p or 0)
      s.cut = s.cut + (x.r.cut or 0)
      s.salesProfit = s.salesProfit + x.profit
      s.cogs = s.cogs + x.cost
      if x.hold then s.holdW = s.holdW + x.hold * x.held; s.holdN = s.holdN + x.held end
    end
  end
  for _, r in ipairs(b.losses) do if r.t >= t0 then s.deposits = s.deposits + (r.dep or 0) end end
  for _, r in ipairs(b.trades) do if r.k == "b" and r.t >= t0 then s.buys = s.buys + 1; s.spend = s.spend + (r.p or 0) end end
  s.profit = s.salesProfit - s.deposits
  s.ret = s.proceeds > 0 and (s.profit / s.proceeds) or nil   -- profit as a share of what the sales brought in
  s.hold = s.holdN > 0 and s.holdW / s.holdN or nil
  return s
end

-- Cumulative profit as steps, from t0
function LG.ProfitSeries(b, t0)
  local ev = {}
  for _, x in ipairs(b.sales) do if x.r.t >= t0 then ev[#ev + 1] = { x.r.t, x.profit } end end
  for _, r in ipairs(b.losses) do if r.t >= t0 then ev[#ev + 1] = { r.t, -(r.dep or 0) } end end
  table.sort(ev, function(a, c) return a[1] < c[1] end)
  local pts, acc = { { t0, 0 } }, 0
  for _, e in ipairs(ev) do acc = acc + e[2]; pts[#pts + 1] = { e[1], acc } end
  pts[#pts + 1] = { now(), acc }
  return pts
end

------------------------------------------------------------------------
-- Gold and net worth snapshots
------------------------------------------------------------------------
local lastSnap = 0
function LG.Snapshot(force)
  local l = L()
  if not l or not GetMoney then return end
  local g = GetMoney()
  if not g or g <= 0 then return end   -- the client answers 0 during /reload and logout
  local t = now()
  if not force and t - lastSnap < 300 then return end
  lastSnap = t
  local atSale = LG.StockValue()
  local w = l.worth
  local last = w[#w]
  if last and last.gold == g and last.stock == atSale then return end
  if last and not last.seed and t - last.t < 300 then last.t, last.gold, last.stock = t, g, atSale
  else w[#w + 1] = { t = t, gold = g, stock = atSale } end
  while #w > 4000 do table.remove(w, 1) end
end

------------------------------------------------------------------------
-- Market list (account wide) and price record
------------------------------------------------------------------------
local DEFAULT_MARKET = {
  { id = 13468, intent = "watch" }, { id = 12360, intent = "watch" }, { id = 12363, intent = "watch" },
  { id = 13463, intent = "watch" }, { id = 248821, intent = "watch" }, { id = 248823, intent = "watch" },
  { id = 248822, intent = "watch" }, { id = 7080, intent = "watch" }, { id = 16203, intent = "watch" },
}

local function M()
  local db = ns.db
  if type(db) ~= "table" then return nil end
  db.market = db.market or {}
  local m = db.market
  if not m.list then
    m.list = {}
    for _, e in ipairs(DEFAULT_MARKET) do
      m.list[#m.list + 1] = { id = e.id, intent = e.intent, target = e.target, note = e.note, t = now() }
    end
  end
  m.v = 24
  return m
end
LG.Market = M

-- An hourly price point for each listed item into ClaudeCompanionDB.econ.seen, where the Gold charts look too.
function LG.RecordPrices()
  local m, db = M(), ns.db
  if not m or not db then return end
  db.econ = db.econ or {}
  db.econ.seen = db.econ.seen or {}
  local t = now()
  for _, e in ipairs(m.list) do
    local p = ahPrice(e.id)
    if p then
      local list = db.econ.seen[e.id] or {}
      db.econ.seen[e.id] = list
      local last = list[#list]
      if not last or (last[2] ~= p and t - last[1] >= 3600) then
        list[#list + 1] = { t, p }
        while #list > 300 do table.remove(list, 1) end
      end
    end
  end
end

-- Every price we know, oldest first: MarketData daily averages, then the Gold tab's series (notes history,
-- Auctionator's daily lows, our own record, the latest scan).
function LG.Series(id)
  local pts = {}
  local md = market()
  local m = md and md.items and md.items[tostring(id)]
  if m and md.days and m.h then
    for i, v in ipairs(m.h) do if v and v ~= false and md.days[i] then pts[#pts + 1] = { md.days[i] + 43200, v } end end
  end
  local more, nowP = {}, nil
  if ns.PriceSeries then
    local ok, p2, p = pcall(ns.PriceSeries, id)
    if ok and type(p2) == "table" then more, nowP = p2, p end
  end
  local last = #pts > 0 and pts[#pts][1] or 0
  for i, p in ipairs(more) do if p[1] > last + 43200 or (i == #more and p[1] > last) then pts[#pts + 1] = p end end
  if not nowP then nowP = ahPrice(id) end
  if not nowP and m then nowP = m.mkt end
  return pts, nowP, m
end

------------------------------------------------------------------------
-- Drawing kit: one window, pooled textures, texts and buttons per redraw
------------------------------------------------------------------------
local F
local ui = { page = "stats", sub = "overview", range = "24h", series = "profit", mrange = "30d", msel = nil, hscroll = 0, mscroll = 0 }
-- everything in this window is drawn on one Skin surface (Skin.lua: S.Kit), KT. The small helpers below keep the
-- old names for the chart and the odd line of text; the pages call KT directly.
local S = ns.Skin
local SC, SH = S.c, S.h
local KT, WIN
local STYLES = { [9] = "cap", [10] = "foot", [11] = "num", [12] = "num", [13] = "numB", [15] = "numL", [20] = "big" }

local function rect(x, y, w, h, c, layer) return KT:rect(x, y, max(1, w), max(1, h), c, layer or "ARTWORK", layer == "BORDER" and 3 or 0) end
-- text by its top edge (o.r, o.g, o.b color; o.wrap = paragraph)
local function text(x, y, s, size, o)
  o = o or {}
  local st = o.style or STYLES[size or 12] or "body"
  local c = o.r and { o.r, o.g, o.b } or nil
  if o.wrap then return (KT:para(x, y, o.w or 300, s, st, { c = c, align = o.align })) end
  return KT:t(x, y + (size or 12) / 2 + 1, s, st, { align = o.align, w = o.w, c = c })
end
local function btn(x, y, w, h, onClick, tip) return KT:hit(x, y, w, h, onClick, tip, onClick and "row" or false) end
-- an item's name, quality, icon and quality-colored name
local function item(id, n)
  local name, q, ic = S.Item(id, n)
  return name, q, ic, S.QName(name, q)
end
local function itemTip(id) return id and function(tt) tt:SetHyperlink("item:" .. id) end or nil end
-- the right edge of a column heading
local function colcap(x, ym, s) KT:t(x, ym, s:upper(), "cap", { align = "RIGHT" }) end
local function num(x, ym, s, c) return KT:t(x, ym, s, "num", { align = "RIGHT", c = c }) end
local DASH = C.dim .. "-|r"
------------------------------------------------------------------------
-- Step chart with a gold line and a soft fill, hover readout
------------------------------------------------------------------------
local function niceStep(span)
  local raw = span / 3
  local mag = 10 ^ floor(math.log10(max(raw, 1)))
  for _, m in ipairs({ 1, 2, 2.5, 5, 10 }) do if raw <= m * mag then return m * mag end end
  return 10 * mag
end

local function dateLabel(t, span)
  if span <= 2 * DAY then return date("%H:%M", t) end
  return date("%b ", t) .. tonumber(date("%d", t))
end

-- pts = { {t, copper} } sorted; step = true holds each value until the next point
local function chart(x, y, w, h, pts, t0, t1, o)
  o = o or {}
  local lx, ty, plotW, plotH = x + 46, y + 8, w - 58, h - 30
  if t1 <= t0 then t1 = t0 + 1 end
  -- values at each column
  local cols = max(20, floor(plotW / 3))
  local vals, j, cur = {}, 1, nil
  for i = 1, cols do
    local tc = (i == cols) and t1 or (t0 + (t1 - t0) * (i - 0.5) / cols)
    while j <= #pts and pts[j][1] <= tc do cur = pts[j][2]; j = j + 1 end
    if not o.step and cur and j <= #pts and j > 1 then
      local a, b = pts[j - 1], pts[j]
      if b[1] > a[1] then cur = a[2] + (b[2] - a[2]) * (tc - a[1]) / (b[1] - a[1]) end
    end
    vals[i] = cur
  end
  local lo, hi = o.zero and 0 or nil, o.zero and 0 or nil
  for i = 1, cols do local v = vals[i]; if v then lo = lo and min(lo, v) or v; hi = hi and max(hi, v) or v end end
  if o.base then lo = lo and min(lo, o.base) or o.base; hi = hi and max(hi, o.base) or o.base end
  if not lo then
    KT:t(x + w / 2, y + h / 2, o.empty or "No data in this range yet", "body", { align = "CENTER" })
    return
  end
  if hi - lo < 1 then hi = lo + 10000 end
  -- gold ticks
  local stepC = niceStep((hi - lo))
  if stepC >= 10000 then stepC = floor(stepC / 10000 + 0.5) * 10000 end
  local tlo = floor(lo / stepC) * stepC
  local thi = math.ceil(hi / stepC) * stepC
  if o.zero and lo >= 0 then tlo = 0 end
  lo, hi = tlo, thi
  local function Y(v) return ty + plotH - (v - lo) / (hi - lo) * plotH end
  for v = tlo, thi, stepC do
    local yy = Y(v)
    rect(lx, yy, plotW, 1, { 1, 0.9, 0.7, 0.07 }, "BORDER")
    local av = abs(v)
    local gg, ss = floor(av / 10000), floor(av / 100 + 0.5) % 100
    local lab = (gg > 0 or av == 0) and (commas(gg) .. "|r" .. C.gold .. " g|r" .. (ss > 0 and (C.label .. " " .. ss .. "|r" .. C.silver .. " s|r") or ""))
      or (ss .. "|r" .. C.silver .. " s|r")
    KT:t(lx - 6, yy, (v < 0 and "-" or "") .. C.label .. lab, "numS", { align = "RIGHT" })
  end
  -- time labels
  local span = t1 - t0
  local nLab = 6
  for i = 1, nLab do
    local tt = t0 + span * (i - 0.5) / nLab
    text(lx + plotW * (i - 0.5) / nLab, ty + plotH + 6, dateLabel(tt, span), 10, { align = "CENTER", style = "numS", r = 0.66, g = 0.61, b = 0.54 })
  end
  local zeroY = Y(max(lo, min(hi, o.fillTo or lo)))
  local cw = plotW / cols
  local lc = o.color or GOLD
  -- runs of equal value: one fill block and one line segment each
  local i = 1
  local prevY
  while i <= cols do
    local v = vals[i]
    local k = i
    while k < cols and vals[k + 1] == v do k = k + 1 end
    if v then
      local yy = Y(v)
      local xA, wA = lx + (i - 1) * cw, (k - i + 1) * cw
      local top, bot = min(yy, zeroY), max(yy, zeroY)
      rect(xA, top, wA, max(1, bot - top), { lc[1], lc[2], lc[3], 0.15 }, "BORDER")
      rect(xA, yy - 1, wA, 2, { lc[1], lc[2], lc[3], 1 }, "ARTWORK")
      if prevY then
        local a, b = min(prevY, yy), max(prevY, yy)
        rect(xA - 1, a - 1, 2, b - a + 2, { lc[1], lc[2], lc[3], 1 }, "ARTWORK")
      end
      prevY = yy
    else prevY = nil end
    i = k + 1
  end
  if o.base then
    local by = Y(o.base)
    for dx = 0, plotW - 6, 8 do rect(lx + dx, by, 4, 1, { 0.62, 0.69, 0.77, 0.9 }, "OVERLAY") end
    text(lx + plotW - 2, by - 13, o.baseLabel or "", 10, { align = "RIGHT", r = 0.62, g = 0.69, b = 0.77 })
  end
  -- hover readout
  local hb = btn(lx, ty, plotW, plotH, nil)
  local cursor = rect(lx, ty, 1, plotH, { 1, 1, 1, 0.25 }, "OVERLAY")
  cursor:SetAlpha(0)
  hb.onEnter = function(self)
    self:SetScript("OnUpdate", function(s2)
      local cx = GetCursorPosition() / s2:GetEffectiveScale() - s2:GetLeft()
      local ci = max(1, min(cols, floor(cx / cw) + 1))
      cursor:ClearAllPoints()
      cursor:SetPoint("TOPLEFT", F.canvas, "TOPLEFT", lx + (ci - 0.5) * cw, -ty)
      cursor:SetAlpha(1)
      GameTooltip:SetOwner(s2, "ANCHOR_CURSOR")
      local tt = t0 + (t1 - t0) * (ci - 0.5) / cols
      GameTooltip:SetText(date(span <= 2 * DAY and "%b %d %H:%M" or "%b %d", tt), 1, 1, 1)
      GameTooltip:AddLine(vals[ci] and money(vals[ci], { sign = o.signed, silver = true }) or "no data", 1, 1, 1)
      GameTooltip:Show()
    end)
  end
  hb.onLeave = function(self) self:SetScript("OnUpdate", nil); cursor:SetAlpha(0); GameTooltip:Hide() end
end

------------------------------------------------------------------------
-- Window
------------------------------------------------------------------------
local RANGES = { { "24h", "24 h" }, { "7d", "7 days" }, { "30d", "30 days" }, { "all", "All" } }
local function rangeStart(r, b)
  local t = now()
  if r == "24h" then return t - DAY end
  if r == "7d" then return t - 7 * DAY end
  if r == "30d" then return t - 30 * DAY end
  local first = t - DAY
  for _, x in ipairs(b and b.trades or {}) do first = min(first, x.t); break end
  local l = L()
  if l and l.worth[1] then first = min(first, l.worth[1].t) end
  return first
end
local RANGE_NAME = { ["24h"] = "24 h", ["7d"] = "7 days", ["30d"] = "30 days", all = "all time" }

local function createWindow()
  if F then return end
  F = CreateFrame("Frame", "ClaudeCompanionLedger", UIParent)
  F:SetSize(W, H)
  F:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
  F:SetFrameStrata("HIGH")
  F:SetToplevel(true)
  F:SetClampedToScreen(true)
  F:EnableMouse(true)
  F:SetMovable(true)
  F:RegisterForDrag("LeftButton")
  F:SetScript("OnDragStart", F.StartMoving)
  F:SetScript("OnDragStop", F.StopMovingOrSizing)
  F:EnableMouseWheel(true)
  F:SetScript("OnMouseWheel", function(_, d)
    if ui.page == "stats" and ui.sub == "history" then ui.hscroll = max(0, ui.hscroll - d * 3); LG.Redraw()
    elseif ui.page == "trades" then ui.tscroll = max(0, (ui.tscroll or 0) - d); LG.Redraw()
    elseif ui.page == "market" then ui.mscroll = max(0, ui.mscroll - d); LG.Redraw()
    elseif ui.page == "herbs" then ui.hbscroll = max(0, (ui.hbscroll or 0) - d * 2); LG.Redraw()
    elseif ui.page == "alch" then ui.ascroll = max(0, (ui.ascroll or 0) - d * 2); LG.Redraw()
    elseif ui.page == "raid" then ui.pwscroll = max(0, (ui.pwscroll or 0) - d * 2); LG.Redraw() end
  end)
  WIN = S.Window(F, { tb = 84, med = 86, mx = -14, my = 14, titleStyle = "titleL", oy = 27, ty = 50, tx = 80, medallion = "med_gold", painting = "stats", close = function() F:Hide() end })
  F.canvas = CreateFrame("Frame", nil, F)
  F.canvas:SetAllPoints()
  KT = S.Kit(F.canvas)
  if UISpecialFrames then table.insert(UISpecialFrames, "ClaudeCompanionLedger") end
  -- Market inputs (real edit boxes live across redraws)
  local function edit(w)
    local e = CreateFrame("EditBox", nil, F)
    e:SetSize(w, 22)
    e:SetAutoFocus(false)
    e:SetFontObject(S.Font("body"))
    e:SetTextInsets(8, 6, 0, 0)
    e:SetFrameLevel(F:GetFrameLevel() + 15)
    local ln = e:CreateTexture(nil, "BACKGROUND", nil, 0)
    ln:SetAllPoints()
    ln:SetTexture(S.W8); ln:SetVertexColor(SC.hair[1], SC.hair[2], SC.hair[3], 1)
    local b = e:CreateTexture(nil, "BACKGROUND", nil, 1)
    b:SetPoint("TOPLEFT", 1, -1); b:SetPoint("BOTTOMRIGHT", -1, 1)
    b:SetTexture(S.W8); b:SetVertexColor(SC.trough[1], SC.trough[2], SC.trough[3], 1)
    e.hint = e:CreateFontString(nil, "ARTWORK")
    e.hint:SetFontObject(S.Font("foot"))
    e.hint:SetPoint("LEFT", 8, 0)
    e:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    e:SetScript("OnTextChanged", function(s) s.hint:SetShown(s:GetText() == "") end)
    e:Hide()
    return e
  end
  F.add = edit(306)
  F.add.hint:SetText("Add: shift-click an item, or type its name")
  F.add:SetScript("OnEnterPressed", function(s) ns.safe("market add", LG.AddFromText)(s:GetText()); s:SetText(""); s:ClearFocus() end)
  F.target = edit(90)
  F.target.hint:SetText("12g 50s")
  F.target:SetScript("OnEnterPressed", function(s)
    local e = LG.SelEntry()
    if e then e.target = parseCoins(s:GetText()) end
    s:ClearFocus()
    LG.Redraw()
  end)
  -- shift-click an item link while the add box has focus
  if hooksecurefunc and ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", function(link)
      if F:IsShown() and F.add:IsShown() and F.add:HasFocus() and link then F.add:SetText(plain(link) and link or "") end
    end)
  end
  F:SetScript("OnShow", function() LG.Redraw() end)
  F:Hide()
end

local PAGES = {
  stats = { "Profits", "med_gold", "stats", "coins" }, trades = { "Stock", "med_trades", "trades", "scales" }, market = { "Market", "med_market", "market", "gavel" },
  herbs = { "Herbs", "med_herbs", "herbs", "herbs" }, alch = { "Alchemy", "emb_alchemy", "alchemy", "alchemy" }, raid = { "Raid night", "med_raid", "raid", "wartable" },
}
local CRAFT_ICON = { Alchemy = "Trade_Alchemy", Blacksmithing = "Trade_BlackSmithing", Leatherworking = "Trade_LeatherWorking", Tailoring = "Trade_Tailoring",
  Engineering = "Trade_Engineering", Enchanting = "Trade_Engraving", Cooking = "INV_Misc_Food_15" }
local ICONS = "Interface\\Icons\\"
local TOP, BOT = 95, H - 40          -- the pages draw between these lines; the hint bar is under them
local function header()
  local p = PAGES[ui.page] or PAGES.market
  if ui.page == "alch" then local cr = ns.P.Craft() or "Crafting"; p = { #cr > 9 and "Crafting" or cr, p[2], p[3], p[4] } end
  WIN:Page({ medallion = p[2], painting = p[3], title = p[1], over = "CLAUDE COMPANION, GOLD" })
  local tabs = { { "stats", "Profits", ICONS .. "INV_Misc_Coin_02" }, { "trades", "Stock", ICONS .. "INV_Misc_Bag_10" }, { "market", "Market", ICONS .. "INV_Hammer_15" } }
  if ns.P.Show("herbs") then tabs[#tabs + 1] = { "herbs", "Herbs", ICONS .. "INV_Misc_Flower_02" } end
  if ns.P.Show("craft") then
    local craft = ns.P.Craft() or "Crafting"
    tabs[#tabs + 1] = { "alch", craft, ICONS .. (CRAFT_ICON[craft] or "INV_Misc_Gear_01"), #craft > 9 and 122 or nil }
  end
  tabs[#tabs + 1] = { "raid", "Raid night", ICONS .. "INV_Helmet_08", 112 }
  KT:tabs(238, 83, tabs, ui.page,
    function(k) ui.page = k; LG.Redraw() end, { w = 92, h = 28 })
  local g = GetMoney and GetMoney() or 0
  local right = 640
  local gt = KT:t(right, 30, money(g, { silver = true }), "numL", { align = "RIGHT" })
  right = right - S.Width(gt) - 16
  local pt, ps = LG._P.newest()
  local fr = ns.Fresh(pt)
  local f = KT:t(right, 31, pt and ("Newest prices: " .. ps .. ", " .. ns.Kit.Ago(now() - pt) .. " ago") or "no auction prices yet", "foot", { align = "RIGHT", c = fr == "live" and SC.sand or SC.ash })
  KT:cell("disc", right - S.Width(f) - 13, 27, 8, 8, fr == "live" and SC.ready or fr == "old" and SC.ember or SC.urgent, "ARTWORK", 3)
end
local function hint(s) -- the line at the bottom of the window
  KT:rect(14, H - 34, W - 28, 20, SC.black, "BORDER", 0, 0.35)
  KT:rect(14, H - 34, W - 28, 1, SC.hair, "BORDER", 1, 0.8)
  KT:t(22, H - 23.5, s, "foot", { w = W - 44 })
end
local function still(x, y, w, h, size, a) KT:still((PAGES[ui.page] or PAGES.market)[4], x, y, w, h, size, a) end
LG._draw = { hint = hint, still = still, item = item }
------------------------------------------------------------------------
-- Profits: chart, flips, the week in numbers; and the full history
------------------------------------------------------------------------
local function flipRows(x, y, w, title, list, valueOf, dateOf, none)
  KT:caps(x, y, w, title)
  for i = 1, 5 do
    local e = list[i]
    local yy = y + 15 + (i - 1) * 17.5
    if e then
      local _, q, ic, cname = item(e.id, e.n)
      KT:icon(x, yy, 16, ic, { q = q })
      KT:t(x + 23, yy + 8, cname, "nameS", { w = w - 23 - (dateOf and 112 or 76) })
      if dateOf then KT:t(x + w - 74, yy + 8, dateOf(e), "foot", { align = "RIGHT" }) end
      num(x + w, yy + 8, money(valueOf(e), { sign = true, silver = true }))
      KT:hit(x - 3, yy - 1, w + 6, 18, nil, function(tt)
        tt:SetText(e.n, 1, 1, 1)
        if e.tip then for _, l in pairs(e.tip) do tt:AddLine(l, 0.85, 0.85, 0.85, true) end end
      end)
    end
  end
  if #list == 0 then KT:t(x, y + 24, none or "Nothing here in this range.", "foot") end
end

local function md(t) return tonumber(date("%m", t)) .. "/" .. tonumber(date("%d", t)) end

local function drawStatsOverview(b)
  local t0 = rangeStart(ui.range, b)
  local tnow = now()
  local st = LG.Stats(b, t0)
  local rn = RANGE_NAME[ui.range]
  local days = max(1, (tnow - t0) / DAY)
  -- the answer first
  local ty = TOP + 30
  KT:hero(14, ty, 300, 64, { gold = true })
  KT:t(28, ty + 15, ("Profit, " .. rn):upper(), "cap", { c = SC.gold })
  KT:t(28, ty + 41, st.profit == 0 and (C.dim .. "0g|r") or money(st.profit, { sign = true, silver = true }), "big")
  local tile = { { "Per day", money(st.profit / days, { sign = true, silver = true }) }, { "Return on sales", st.ret and (C.white .. ("%.1f%%"):format(st.ret * 100) .. "|r") or DASH },
    { "Deposits lost", money(-st.deposits, { sign = true, silver = true }) } }
  for i, t in ipairs(tile) do KT:tile(324 + (i - 1) * 210, ty, i == 3 and 202 or 200, 64, t[1], t[2], { style = "bigS", c = SC.cream }) end
  -- chart
  local cx, cy, cw, ch = 14, ty + 74, 600, 188
  KT:pane(cx, cy, cw, ch)
  KT:toggles(cx + 10, cy + 9, { { "worth", "Net worth" }, { "gold", "Gold" }, { "profit", "Profit" } }, ui.series, function(k) ui.series = k; LG.Redraw() end)
  local l = L()
  local pts, head, headLabel, signed = {}, 0, "", false
  if ui.series == "profit" then
    pts = LG.ProfitSeries(b, t0)
    head, headLabel, signed = st.profit, "Profit, " .. rn, true
  else
    local before
    for _, p in ipairs(l.worth) do
      local v = ui.series == "gold" and p.gold or (p.gold + (p.stock or 0))
      if p.t < t0 then before = v else pts[#pts + 1] = { p.t, v } end
    end
    if before then table.insert(pts, 1, { t0, before }) end
    local g = GetMoney and GetMoney() or 0
    local cur = ui.series == "gold" and g or (g + LG.StockValue(b))
    if g > 0 then pts[#pts + 1] = { tnow, cur } end
    head, headLabel = cur, (ui.series == "gold" and "Gold" or "Net worth") .. ", now"
  end
  local hf = KT:t(cx + cw - 14, cy + 19, money(head, { sign = signed, silver = true }), "numL", { align = "RIGHT" })
  KT:t(cx + cw - 22 - S.Width(hf), cy + 19, headLabel, "body", { align = "RIGHT" })
  KT:plate(cx + 10, cy + 36, cw - 20, ch - 46)
  chart(cx + 12, cy + 38, cw - 26, ch - 50, pts, t0, tnow, { step = true, zero = ui.series == "profit", fillTo = ui.series == "profit" and 0 or nil, signed = signed,
    empty = ui.series == "profit" and "Your first sale in this range will draw this line. Sales log themselves at the mailbox." or nil })
  -- flips
  local fx, fy, fw = 14, cy + ch + 10, 600
  local fh = BOT - fy
  KT:pane(fx, fy, fw, fh)
  local sales = {}
  for _, x in ipairs(b.sales) do if x.r.t >= t0 then sales[#sales + 1] = x end end
  local function flipEntry(x)
    local r = x.r
    return { id = r.id, n = r.n, v = x.profit, t = r.t, tip = {
      "Sold " .. (r.q or 1) .. " for " .. money(r.p) .. (r.est and " (estimate)" or ""),
      "AH cut " .. money(r.cut or 0) .. ", cost " .. (x.held > 0 and money(x.cost) or "nothing on record (farmed?)"),
      x.hold and ("Held " .. floor(x.hold / 3600 + 0.5) .. " h") or nil, r.seed and "Entered by hand" or nil } }
  end
  table.sort(sales, function(a, c) return a.profit > c.profit end)
  local best, worst = {}, {}
  for i = 1, min(5, #sales) do if sales[i].profit > 0 then best[#best + 1] = flipEntry(sales[i]) end end
  for i = #sales, max(1, #sales - 4), -1 do if sales[i] and sales[i].profit < 0 then worst[#worst + 1] = flipEntry(sales[i]) end end
  local byItem = {}
  for _, x in ipairs(sales) do
    local k = x.r.n
    byItem[k] = byItem[k] or { id = x.r.id, n = k, v = 0, c = 0 }
    byItem[k].v = byItem[k].v + x.profit
    byItem[k].c = byItem[k].c + 1
  end
  for _, r in ipairs(b.losses) do
    if r.t >= t0 then
      byItem[r.n] = byItem[r.n] or { id = r.id, n = r.n, v = 0, c = 0 }
      byItem[r.n].v = byItem[r.n].v - (r.dep or 0)
    end
  end
  local items = {}
  for _, v in pairs(byItem) do v.tip = { v.c .. " sale" .. (v.c == 1 and "" or "s") .. " in this range, deposits lost included" }; items[#items + 1] = v end
  table.sort(items, function(a, c) return a.v > c.v end)
  local top, losing = {}, {}
  for i = 1, min(5, #items) do if items[i].v > 0 then top[#top + 1] = items[i] end end
  for i = #items, max(1, #items - 4), -1 do if items[i] and items[i].v < 0 then losing[#losing + 1] = items[i] end end
  local function val(e) return e.v end
  local function dt(e) return md(e.t) end
  local half, fw2 = fh / 2, 278
  flipRows(fx + 14, fy + 8, fw2, "Best flips, " .. rn, best, val, dt)
  flipRows(fx + 308, fy + 8, fw2, "Worst flips, " .. rn, worst, val, dt, "No sale lost money.")
  flipRows(fx + 14, fy + 6 + half, fw2, "Top items, " .. rn, top, val)
  flipRows(fx + 308, fy + 6 + half, fw2, "Losing items, " .. rn, losing, val, nil, "No item lost money.")
  -- right panel
  local px, py, pw = 624, cy, 322
  local ph = BOT - py
  KT:pane(px, py, pw, ph)
  still(px, py, pw, ph, 230, 0.15)
  KT:bar(px + 1, py + 1, pw - 2, "In numbers")
  local x, w = px + 14, pw - 28
  local y = py + 34
  KT:caps(x, y, w, "Profit by range"); y = y + 16
  local midnight = tnow - (tonumber(date("%H", tnow)) * 3600 + tonumber(date("%M", tnow)) * 60 + tonumber(date("%S", tnow)))
  local cols = { { "Today", midnight }, { "7 days", tnow - 7 * DAY }, { "30 days", tnow - 30 * DAY }, { "All time", 0 } }
  for i, c in ipairs(cols) do
    local v = LG.Stats(b, c[2]).profit
    KT:tile(x + (i - 1) * (w + 4) / 4, y, (w + 4) / 4 - 4, 42, c[1], v == 0 and (C.dim .. "0|r") or money(v, { sign = true }), { a = 0.75 })
  end
  y = y + 52
  KT:caps(x, y, w, "Trades, " .. rn); y = y + 15
  local function kvs(lab, v) KT:kv(x, y, w, lab, v); y = y + 18 end
  kvs("Sales", C.white .. st.sales .. "|r")
  kvs("Buys", C.white .. st.buys .. "|r")
  kvs("Average hold", st.hold and (C.white .. (st.hold >= 2 * DAY and (floor(st.hold / DAY + 0.5) .. " d") or (floor(st.hold / 3600 + 0.5) .. " h")) .. "|r") or DASH)
  kvs("Sale proceeds", money(st.proceeds))
  kvs("AH cut", money(st.cut))
  kvs("Invoice spend", money(st.spend))
  y = y + 8
  KT:caps(x, y, w, "Stock"); y = y + 15
  local atSale, atCost = LG.StockValue(b)
  kvs("Held, at sale price", money(atSale))
  kvs("Held, at cost", money(atCost))
  hint("Net worth is your gold plus what you still hold from your buys at Auctionator's price (its cost where it has none). Units sold with no buy on record count as cost-free.")
end

local KIND = { s = { "Sold", "ready" }, b = { "Bought", "hold" }, x = { "Expired", "urgent" }, c = { "Cancelled", "wait" } }

local function drawHistory(b)
  local x, y, w = 14, TOP + 30, W - 28
  local h = BOT - y
  KT:pane(x, y, w, h)
  still(x, y, w, h, 300, 0.07)
  local profitOf = {}
  for _, s in ipairs(b.sales) do profitOf[s.r] = s end
  local cQ, cP, cC, cR = x + 520, x + 660, x + 780, x + 906
  for _, c in ipairs({ { "When", 12 }, { "State", 112 }, { "Item", 200 } }) do KT:t(x + c[2], y + 15, c[1]:upper(), "cap") end
  colcap(cQ, y + 15, "Qty"); colcap(cP, y + 15, "Price"); colcap(cC, y + 15, "AH cut"); colcap(cR, y + 15, "Profit")
  KT:rect(x + 8, y + 26, w - 16, 1, SC.hair, "ARTWORK", 0, 0.9)
  local rows = {}
  for i = #b.trades, 1, -1 do rows[#rows + 1] = b.trades[i] end
  local rh = 22
  local per = floor((h - 32) / rh)
  ui.hscroll = min(ui.hscroll, max(0, #rows - per))
  for i = 1, per do
    local r = rows[i + ui.hscroll]
    if not r then break end
    local yy = y + 29 + (i - 1) * rh
    local m = yy + rh / 2
    local k = KIND[r.k] or { r.k, "info" }
    KT:zebra(x + 4, yy, w - 14, rh, i + ui.hscroll)
    KT:t(x + 12, m, date("%m/%d %H:%M", r.t), "num", { c = SC.sand })
    KT:chip(x + 112, m - 8, k[1], k[2], { w = 66 })
    local _, q, ic, cname = item(r.id, r.n)
    KT:icon(x + 200, m - 9, 18, ic, { q = q })
    KT:t(x + 226, m, cname, "name", { w = 250 })
    num(cQ, m, C.white .. (r.q or 1) .. "|r")
    local lost = r.k == "x" or r.k == "c"
    local price = lost and ((r.est or not r.dep) and nil or -r.dep) or r.p
    num(cP, m, price and money(price, { silver = true, sign = r.k == "x" or r.k == "c" }) or DASH)
    num(cC, m, r.cut and money(r.cut, { silver = true, col = C.label }) or DASH)
    local s = profitOf[r]
    local pr = s and s.profit or ((lost and not r.est) and -(r.dep or 0)) or nil
    num(cR, m, pr and money(pr, { sign = true, silver = true }) or DASH)
    if r.est or r.seed then KT:t(cR + 5, m, "~", "foot") end
    KT:hit(x + 4, yy, w - 14, rh, nil, function(tt)
      tt:SetText(r.n, 1, 1, 1)
      tt:AddLine(k[1] .. " " .. (r.q or 1) .. ", " .. date("%b %d %H:%M", r.t), 0.85, 0.85, 0.85)
      if r.net then tt:AddLine("In the mail: " .. money(r.net, { silver = true }) .. (r.dep and r.dep > 0 and (" (deposit back " .. money(r.dep, { silver = true }) .. ")") or ""), 0.85, 0.85, 0.85) end
      if s then tt:AddLine("Cost: " .. (s.held > 0 and money(s.cost, { silver = true }) or "none on record"), 0.85, 0.85, 0.85) end
      if lost and r.est then tt:AddLine("The post happened before the addon logged deposits, so the deposit lost is unknown.", 0.6, 0.6, 0.6, true) end
      if r.seed then tt:AddLine("Entered by hand; amounts may be rounded.", 0.6, 0.6, 0.6, true)
      elseif r.est then tt:AddLine("The mail had no invoice, so price and cut are estimates.", 0.6, 0.6, 0.6, true) end
    end)
  end
  KT:scroll(x + w - 9, y + 30, h - 36, ui.hscroll, per, #rows)
  if #rows == 0 then KT:empty(x + w / 2 - 220, y + 120, 440, "No trades yet", "Open your mailbox after a sale and it shows up here.", "hourglass", 60) end
  hint((#rows > 0 and ((ui.hscroll + 1) .. " to " .. min(#rows, ui.hscroll + per) .. " of " .. #rows .. ". Mouse wheel scrolls. ") or "") .. "~ marks an estimate. Hover a row for its cost.")
end

local function drawStats()
  local b = LG.Books()
  if not b then KT:empty(W / 2 - 200, 200, 400, "Log in on your character first", nil, "lock"); return end
  KT:toggles(15, TOP, { { "overview", "Overview" }, { "history", "History" } }, ui.sub, function(k) ui.sub = k; ui.hscroll = 0; LG.Redraw() end, { h = 22 })
  if ui.sub == "history" then drawHistory(b); return end
  KT:toggles(W - 15, TOP, RANGES, ui.range, function(k) ui.range = k; LG.Redraw() end, { right = true, h = 22 })
  drawStatsOverview(b)
end

------------------------------------------------------------------------
-- Stock page: open stock (what you hold from buys) and recent sales, like a Bought/Listings tab
------------------------------------------------------------------------
local function drawTrades()
  local b = LG.Books()
  if not b then return end
  local _, atCost, pSale, pCost, nP = LG.StockValue(b)
  local some = nP > 0 and nP < #b.stock and (nP .. " of " .. #b.stock .. " have a price") or nil
  local none = #b.stock > 0 and nP == 0 and "no prices yet: open the auction house" or nil
  local S24, S7 = LG.Stats(b, now() - DAY), LG.Stats(b, now() - 7 * DAY)
  local strip = {
    { "If all of it sold", none or some or "after the 5% cut", none and DASH or money(floor(pSale * 0.95 - pCost), { sign = true }) },
    { "Holding", #b.stock .. (#b.stock == 1 and " item" or " items") .. ", at cost", money(atCost) },
    { "Worth now", none or some or "at the newest prices", none and DASH or money(pSale) },
    { "Sold, 24 h", "before the cut", money(S24.proceeds) },
    { "Profit, 7 days", "after cost", money(S7.profit, { sign = true }) },
  }
  local cw = (W - 28 + 10) / 5
  for i, s in ipairs(strip) do
    local x, w = 14 + (i - 1) * cw, cw - 10
    if i == 1 then KT:hero(x, TOP, w, 66, { gold = true }) else KT:card(x, TOP, w, 66) end
    KT:t(x + 12, TOP + 14, s[1]:upper(), "cap", { c = i == 1 and SC.gold or nil })
    KT:t(x + 12, TOP + 34, s[3], "bigS", { c = SC.cream })
    KT:t(x + 12, TOP + 53, s[2], "foot", { w = w - 20 })
  end
  -- stock table
  local x, y, w, h = 14, TOP + 76, W - 28, 226
  KT:pane(x, y, w, h)
  local unpriced = 0
  for _, s in ipairs(b.stock) do if not s.price then unpriced = unpriced + 1 end end
  local _, rx = KT:bar(x + 1, y + 1, w - 2, "Stock from your buys", { count = #b.stock })
  if unpriced > 0 then KT:chip(rx, y + 5, unpriced .. " without a price: open the auction house", "wait", { right = true }) end
  local c = { q = x + 410, cost = x + 530, now = x + 650, gain = x + 790, held = x + 906 }
  KT:t(x + 14, y + 37, "ITEM", "cap")
  colcap(c.q, y + 37, "Qty"); colcap(c.cost, y + 37, "Cost each"); colcap(c.now, y + 37, "Price now"); colcap(c.gain, y + 37, "Gain after cut"); colcap(c.held, y + 37, "Held")
  KT:rect(x + 8, y + 47, w - 16, 1, SC.hair, "ARTWORK", 0, 0.9)
  local firstBuy = {}
  for _, r in ipairs(b.trades) do if r.k == "b" and not firstBuy[r.n] then firstBuy[r.n] = r.t end end
  table.sort(b.stock, function(a, d) return a.cost > d.cost end)
  local per = 7
  ui.tscroll = max(0, min(ui.tscroll or 0, max(0, #b.stock - per)))
  for i = 1, per do
    local s = b.stock[i + ui.tscroll]
    if not s then break end
    local yy = y + 50 + (i - 1) * 24
    local m = yy + 12
    local _, q, ic, cname = item(s.id, s.n)
    KT:zebra(x + 4, yy, w - 14, 24, i)
    KT:icon(x + 14, m - 10, 20, ic, { q = q })
    KT:t(x + 42, m, cname, "name", { w = 300 })
    num(c.q, m, C.white .. s.q .. "|r")
    num(c.cost, m, money(s.cost / s.q, { silver = true }))
    num(c.now, m, s.price and money(s.price, { silver = true }) or DASH)
    num(c.gain, m, s.price and money(s.price * s.q * 0.95 - s.cost, { sign = true, silver = true }) or DASH)
    local ft = firstBuy[s.n]
    num(c.held, m, ft and (floor((now() - ft) / DAY + 0.5) .. " d") or DASH, SC.sand)
    KT:hit(x + 4, yy, w - 14, 24, nil, itemTip(s.id), nil, { item = s.id })
  end
  KT:scroll(x + w - 9, y + 50, 168, ui.tscroll, per, #b.stock)
  if #b.stock == 0 then KT:empty(x + w / 2 - 200, y + 90, 400, "Nothing held from buys", "What you buy at the auction house lands here.", "check", 60) end
  -- recent sales
  y = y + h + 10
  h = BOT - y
  KT:pane(x, y, w, h)
  still(x, y, w, h, 220, 0.12)
  KT:bar(x + 1, y + 1, w - 2, "Recent sales", { count = #b.sales })
  local n = 0
  local rh = 22
  for i = #b.sales, 1, -1 do
    local s = b.sales[i]
    n = n + 1
    local yy = y + 28 + (n - 1) * rh
    if yy + rh > y + h then break end
    local m = yy + rh / 2
    local r = s.r
    local _, q, ic, cname = item(r.id, r.n)
    KT:zebra(x + 4, yy, w - 8, rh, n)
    KT:t(x + 14, m, md(r.t) .. date(" %H:%M", r.t), "num", { c = SC.sand })
    KT:icon(x + 100, m - 9, 18, ic, { q = q })
    KT:t(x + 126, m, cname .. SH.sand .. "  x" .. (r.q or 1) .. "|r", "name", { w = 330 })
    num(c.now, m, money(r.p, { silver = true }))
    num(c.gain, m, money(s.profit, { sign = true, silver = true }))
    num(c.held, m, money((r.p or 0) - (r.cut or 0), { silver = true, col = C.label }) .. SH.ash .. " mailed|r")
    KT:hit(x + 4, yy, w - 8, rh, nil, itemTip(r.id), nil, { item = r.id })
  end
  if n == 0 then KT:empty(x + w / 2 - 200, y + 60, 400, "No sales logged yet", "Open your mailbox after a sale.", "hourglass", 60) end
  hint("Prices: the newest of the Desk, Auctionator and MarketData.lua. An item with no price counts in no total. The mail pays the sale price less the auction house's 5%.")
end

------------------------------------------------------------------------
-- Market page: buy/sell watchlist on the left, price chart on the right
------------------------------------------------------------------------
local INTENT = { buy = { "BUY", "buy" }, sell = { "SELL", "sell" }, watch = { "WATCH", "hold" } }

function LG.SelEntry()
  local m = M()
  if not m then return nil end
  for _, e in ipairs(m.list) do if e.id == ui.msel then return e end end
  local e = m.list[1]
  ui.msel = e and e.id
  return e
end

local function signal(e, nowP)
  if not nowP then return C.dim .. "no price|r", 0 end
  if e.target and e.intent == "buy" then
    if nowP <= e.target then return C.green .. "BUY NOW|r", 2 end
    return C.label .. ("%d%% above"):format(floor((nowP / e.target - 1) * 100 + 0.5)) .. "|r", 0
  elseif e.target and e.intent == "sell" then
    if nowP >= e.target then return C.gold .. "SELL NOW|r", 2 end
    return C.label .. ("%d%% below"):format(floor((1 - nowP / e.target) * 100 + 0.5)) .. "|r", 0
  end
  return "", 0
end

local function change(pts, nowP, secs)
  if not nowP or #pts < 2 then return nil end
  local cut, ref = now() - secs, nil
  for _, p in ipairs(pts) do if p[1] <= cut then ref = p[2] end end
  ref = ref or pts[1][2]
  if not ref or ref <= 0 then return nil end
  return (nowP - ref) / ref * 100
end
local function pct(v)
  if not v then return C.dim .. "-|r" end
  return (v >= 0 and C.green .. "+" or C.red) .. floor(v + (v >= 0 and 0.5 or -0.5)) .. "%|r"
end

function LG.AddFromText(txt)
  local m = M()
  if not m or not txt or txt == "" then return end
  local id = tonumber(txt:match("item:(%d+)")) or tonumber(txt:match("^%s*(%d+)%s*$"))
  if not id then id = idByName(plain(txt):gsub("^%s+", ""):gsub("%s+$", "")) end
  if not id then print("|cffd97757Claude Companion|r: I can't find '" .. tostring(txt) .. "'. Shift-click the item, or type its exact name.") return end
  for _, e in ipairs(m.list) do if e.id == id then ui.msel = id; LG.Redraw(); return end end
  table.insert(m.list, 1, { id = id, intent = "watch", t = now() })
  ui.msel, ui.mscroll = id, 0
  LG.RecordPrices()
  LG.Redraw()
end

local function drawMarket()
  local m = M()
  if not m then return end
  -- left: list
  local lx, ly, lw, lh = 14, TOP, 330, BOT - TOP
  KT:pane(lx, ly, lw, lh)
  KT:bar(lx + 1, ly + 1, lw - 2, "Your list", { count = #m.list })
  F.add:ClearAllPoints()
  F.add:SetPoint("TOPLEFT", F, "TOPLEFT", lx + 12, -(ly + 33))
  F.add:SetWidth(lw - 24)
  F.add:Show()
  colcap(lx + lw - 56, ly + 67, "Price"); colcap(lx + lw - 16, ly + 67, "7d")
  local sel = LG.SelEntry()
  local rh = 40
  local per = floor((lh - 80) / rh)
  ui.mscroll = min(ui.mscroll, max(0, #m.list - per))
  for i = 1, per do
    local e = m.list[i + ui.mscroll]
    if not e then break end
    local yy = ly + 76 + (i - 1) * rh
    local pts, nowP = LG.Series(e.id)
    local _, q, ic, cname = item(e.id)
    if sel == e then KT:selrow(lx + 3, yy, lw - 14, rh) else KT:zebra(lx + 3, yy, lw - 14, rh, i) end
    KT:icon(lx + 12, yy + 6, 28, ic, { q = q })
    KT:t(lx + 50, yy + 12, cname, "name", { w = 160 })
    local it = INTENT[e.intent] or INTENT.watch
    local sig, lvl = signal(e, nowP)
    KT:chip(lx + 50, yy + 21, it[1], it[2], { w = 46, h = 15 })
    KT:t(lx + 102, yy + 29, (e.target and (money(e.target, { col = C.label }) .. "  ") or "") .. sig, "numS", { w = 150 })
    num(lx + lw - 56, yy + 12, nowP and money(nowP, { col = C.white }) or DASH)
    num(lx + lw - 16, yy + 12, pct(change(pts, nowP, 7 * DAY)))
    if lvl == 2 then KT:glyph("alert", lx + lw - 30, yy + 21, 14, SC.gold) end
    local id = e.id
    KT:hit(lx + 3, yy, lw - 14, rh, function() ui.msel = id; LG.Redraw() end)
  end
  KT:scroll(lx + lw - 9, ly + 76, lh - 84, ui.mscroll, per, #m.list)
  if #m.list == 0 then KT:empty(lx + 12, ly + 90, lw - 24, "Your list is empty", "Shift-click an item, or type a name above.", "plus", 60) end
  -- right: detail
  local rx, ry, rw, rh2 = 354, TOP, W - 368, BOT - TOP
  KT:pane(rx, ry, rw, rh2)
  still(rx, ry, rw, rh2, 260, sel and 0.12 or 0.24)
  hint("Mouse wheel scrolls the list. Daily averages by Umbral Market (umbralmarket.com/forever); newer points are your own Auctionator scans.")
  if not sel then F.target:Hide(); return end
  local pts, nowP, mdat = LG.Series(sel.id)
  local name, q, ic, cname = item(sel.id)
  local sig, lvl = signal(sel, nowP)
  local x, w = rx + 14, rw - 28
  local y = ry + 14
  KT:hero(x, y, w, 64, lvl == 2 and { pulse = true } or { gold = false, calm = true })
  KT:icon(x + 12, y + 11, 42, ic, { q = q, item = sel.id })
  KT:t(x + 68, y + 21, cname, "heroL", { w = 260 })
  KT:t(x + 68, y + 45, SH.sand .. "24 h|r " .. pct(change(pts, nowP, DAY)) .. "    " .. SH.sand .. "7 days|r " .. pct(change(pts, nowP, 7 * DAY)), "num")
  KT:t(x + w - 14, y + 22, nowP and money(nowP, { silver = true }) or (C.dim .. "no price yet|r"), "bigS", { align = "RIGHT", c = SC.cream })
  if lvl == 2 then KT:chip(x + w - 14, y + 38, plain(sig), sel.intent == "sell" and "sell" or "buy", { right = true, h = 18 })
  elseif sig ~= "" then KT:t(x + w - 14, y + 46, plain(sig) .. " your " .. (sel.intent == "sell" and "sell" or "buy") .. " line", "body", { align = "RIGHT" }) end
  -- intent + target + remove
  local iy = y + 76
  local tw = KT:toggles(x + 1, iy, { { "buy", "Buy" }, { "sell", "Sell" }, { "watch", "Watch" } }, sel.intent, function(k) sel.intent = k; LG.Redraw() end, { h = 22 })
  local lf = KT:t(x + tw + 16, iy + 11, sel.intent == "buy" and "Buy at or under" or sel.intent == "sell" and "Sell at or over" or "Alert price", "body")
  F.target:ClearAllPoints()
  F.target:SetPoint("TOPLEFT", F, "TOPLEFT", x + tw + 24 + S.Width(lf), -iy)
  F.target:SetText(sel.target and ((floor(sel.target / 10000) > 0 and (floor(sel.target / 10000) .. "g") or "") .. ((floor(sel.target / 100) % 100 > 0) and ((floor(sel.target / 100) % 100) .. "s") or "")) or "")
  F.target:Show()
  KT:button(x + w - 72, iy, 72, 22, "Remove", function()
    for i, e in ipairs(m.list) do if e == sel then table.remove(m.list, i); break end end
    ui.msel = nil
    LG.Redraw()
  end, { lc = SC.urgent, tip = function(tt) tt:SetText("Take it off your list", 1, 1, 1) end })
  KT:toggles(x + w - 82, iy, { { "7d", "7d" }, { "30d", "30d" }, { "all", "All" } }, ui.mrange, function(k) ui.mrange = k; LG.Redraw() end, { right = true, h = 22 })
  -- chart
  local t1 = now()
  local t0 = ui.mrange == "7d" and t1 - 7 * DAY or ui.mrange == "30d" and t1 - 30 * DAY or ((pts[1] and pts[1][1]) or (t1 - 30 * DAY))
  local vis = {}
  local before
  for _, p in ipairs(pts) do if p[1] < t0 then before = p else vis[#vis + 1] = p end end
  if before then table.insert(vis, 1, { t0, before[2] }) end
  local base, baseLabel
  if sel.target then base = sel.target; baseLabel = "your " .. (sel.intent == "sell" and "sell" or sel.intent == "buy" and "buy" or "alert") .. " line" end
  local cy = iy + 32
  local chh = 236
  KT:plate(x, cy, w, chh, 0.86)
  chart(x + 2, cy + 4, w - 6, chh - 6, vis, t0, t1, { base = base, baseLabel = baseLabel, empty = "No prices yet. Scan the auction house with Auctionator." })
  -- facts
  local lo, hi, sum, n = nil, nil, 0, 0
  for _, p in ipairs(pts) do if p[1] >= t1 - 30 * DAY then lo = lo and min(lo, p[2]) or p[2]; hi = hi and max(hi, p[2]) or p[2]; sum = sum + p[2]; n = n + 1 end end
  local fy = cy + chh + 8
  local tw2 = (w + 8) / 3
  local function fact(i, row, label, value) KT:tile(x + (i - 1) * tw2, fy + row * 48, tw2 - 8, 43, label, value, { a = 0.8, style = "num" }) end
  fact(1, 0, "30 day low", lo and money(lo, { silver = true }) or DASH)
  fact(2, 0, "30 day average", n > 0 and money(sum / n, { silver = true }) or DASH)
  fact(3, 0, "30 day high", hi and money(hi, { silver = true }) or DASH)
  fact(1, 1, "You hold", C.white .. held(sel.id) .. "|r" .. (nowP and held(sel.id) > 0 and ("   " .. C.label .. "worth|r " .. money(nowP * held(sel.id), { col = C.white })) or ""))
  fact(2, 1, "Sold per day", mdat and mdat.spd and (C.white .. commas(mdat.spd) .. "|r") or DASH)
  -- your trades of this item
  local lastB, lastS
  local l = L()
  for _, r in ipairs(l and l.trades or {}) do
    if r.n == name or (r.id and r.id == sel.id) then
      if r.k == "b" then lastB = r elseif r.k == "s" then lastS = r end
    end
  end
  local yt = (lastB and ("bought " .. money(lastB.p / max(1, lastB.q), { col = C.white }) .. " " .. md(lastB.t)) or "")
    .. ((lastB and lastS) and C.label .. ", |r" or "") .. (lastS and ("sold " .. money(lastS.p / max(1, lastS.q), { col = C.white }) .. " " .. md(lastS.t)) or "")
  fact(3, 1, "Your last trades", yt ~= "" and yt or (C.dim .. "none|r"))
  if sel.note and fy + 96 < ry + rh2 - 22 then KT:t(x, (fy + 96 + ry + rh2) / 2, C.gold .. "Why:|r " .. sel.note, "body", { w = w }) end
end
------------------------------------------------------------------------
-- Herbs page (every herb's price, moves and what yours are worth) and the crafting page (what each recipe of your
-- crafting profession costs to make against what it sells for). They show only when your professions call for them.
-- Both read MarketData.lua (tools/gen_marketdata.js: `herbs` = ids, `recipes` = recipes with reagents and prof) and
-- your own Auctionator scan where it has a price. Nothing here runs in combat (LG.Redraw waits).
------------------------------------------------------------------------
do
  local P = {}
  LG._P = P
  local CUT = 0.95   -- the auction house keeps 5%

  function P.item(id)
    local md = market()
    return md and md.items and md.items[tostring(id)] or nil
  end
  -- "live" (under 12 h), "old" (under 48 h) or "stale". Old prices make no calls.
  function ns.Fresh(t)
    if type(t) ~= "number" then return "stale" end
    local a = now() - t
    return a <= 12 * 3600 and "live" or a <= 48 * 3600 and "old" or "stale"
  end
  -- copper each, where it was read ("scan" = the Desk, "Auctionator", "PC", "umbral") and when. The newest one wins:
  -- the Desk's own tape, your Auctionator scan, then the Umbral snapshot.
  local memo, memoAt, memoKey = {}, 0, nil
  function P.price(id)
    if not id then return nil end
    local key = tostring(ns.Desk and ns.Desk.passes)
    if now() - memoAt > 10 or key ~= memoKey then memo, memoAt, memoKey = {}, now(), key end
    local e = memo[id]
    if e == nil then
      local p, t, src
      if ns.Kit then
        local ok, a, b, c = pcall(ns.Kit.Price, id, 1)
        if ok and type(a) == "number" and a > 0 then p, t, src = a, b, c end
      end
      local md, m = market(), P.item(id)
      local mt = tonumber(md and md.ts)
      if m and (tonumber(m.mkt) or 0) > 0 and (not p or (mt and t and mt > t)) then p, t, src = m.mkt, mt, "umbral" end
      if not p then
        local ap = ahPrice(id)
        if type(ap) == "number" and ap > 0 then p, t, src = ap, nil, "Auctionator" end
      end
      e = p and { p, src, t } or false
      memo[id] = e
    end
    if e then return e[1], e[2], e[3] end
    return nil
  end
  local SRC = { scan = "your Desk scan", Auctionator = "your Auctionator scan", PC = "the price list", umbral = "Umbral average" }
  function P.srcText(src, t)
    return (SRC[src] or "no source") .. (t and (", " .. ns.Kit.Ago(now() - t) .. " old") or ", date unknown")
  end
  -- the newest price source there is, for the line at the top of the window
  function P.newest()
    local best, src
    local function try(t, s) t = tonumber(t); if t and t > 0 and t <= now() + 60 and (not best or t > best) then best, src = t, s end end
    local D, S2 = ns.Desk, ClaudeCompanionScans
    try(D and D.lastFullT, "your Desk scan")
    if type(S2) == "table" then
      local sc = type(S2.scans) == "table" and S2.scans[#S2.scans]
      try(type(sc) == "table" and sc.t, "your Auctionator scan")
      local dk = type(S2.desk) == "table" and S2.desk.last
      try(type(dk) == "table" and dk.t, "your Desk scan")
    end
    local kd = ns.Kit and ns.Kit.Data and ns.Kit.Data()
    try(kd and kd.limT, "the price list")
    try(market() and market().ts, "Umbral")
    return best, src
  end
  -- the amber strip that stands where a call would stand when the prices are too old to act on
  function P.oldStrip(x, y, w, h, t, sub)
    KT:card(x, y, w, h, "wait")
    KT:glyph("hourglass", x + 14, y + h / 2 - 10, 20, SC.ember)
    KT:t(x + 46, y + h / 2 - 11, t and ("PRICES ARE " .. ns.Kit.Ago(now() - t):upper() .. " OLD (" .. date("%b %d", t):upper():gsub(" 0", " ") .. ")") or "NO DATED PRICES YET", "cap", { c = SC.ember })
    KT:t(x + 46, y + h / 2 + 9, sub or "Open the auction house for today's prices.", "body", { w = w - 60, c = SC.cream })
  end
  -- what a reagent costs: a market price, else a vendor guess (four times what a vendor pays for it)
  function P.cost(id)
    local p, _, t = P.price(id)
    if p then return p, false, t end
    local gi = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if gi then
      local ok, _, _, _, _, _, _, _, _, _, _, sell = pcall(gi, id)
      if ok and type(sell) == "number" and sell > 0 then return sell * 4, true end
    end
    return nil
  end
  -- percent change of `nowP` against the daily average `nd` days before the last day on record
  function P.histChange(m, nd, nowP)
    if not (m and type(m.h) == "table" and nowP) then return nil end
    local li
    for i = #m.h, 1, -1 do if m.h[i] then li = i; break end end
    if not li then return nil end
    local ref
    for i = li - nd, 1, -1 do if m.h[i] then ref = m.h[i]; break end end
    if not ref or ref <= 0 then return nil end
    return (nowP - ref) / ref * 100
  end
  function P.asof()
    local md = market()
    return (md and (tonumber(md.ts) or 0) > 0) and date("%b %d %H:%M", md.ts) or nil
  end
  function P.creditText()
    local a = P.asof()
    return "Data by Umbral Market, umbralmarket.com/forever" .. (a and (", as of " .. a) or "") .. ". Your own Auctionator scan wins where it is newer."
  end
  function P.empty(t, sub)
    KT:pane(14, TOP, W - 28, BOT - TOP)
    still(14, TOP, W - 28, BOT - TOP, 320, 0.22)
    KT:empty(W / 2 - 230, 230, 460, t, sub, "lock", 64)
  end
  function P.itemTip(id)
    return function(tt)
      tt:SetHyperlink("item:" .. id)
    end
  end
  function P.src(name)
    local n = ns.notes and ns.notes()
    local t = n and type(n.gold) == "table" and type(n.gold.alchSrc) == "table" and n.gold.alchSrc or nil
    return (t and type(name) == "string") and t[name:lower()] or nil
  end
  function P.note(key)
    local n = ns.notes and ns.notes()
    local g = n and type(n.gold) == "table" and n.gold or nil
    return g and type(g[key]) == "string" and g[key] or nil
  end

  ----------------------------------------------------------------------
  -- Herbs
  ----------------------------------------------------------------------
  function P.herbRows()
    local md = market()
    local rows = {}
    for _, id in ipairs(md and type(md.herbs) == "table" and md.herbs or {}) do
      local m = P.item(id)
      if m then
        local p, src, pt = P.price(id)
        rows[#rows + 1] = { id = id, m = m, p = p, src = src, pt = pt, stale = ns.Fresh(pt) == "stale", d1 = tonumber(m.chg), d7 = P.histChange(m, 7, m.mkt), spd = tonumber(m.spd) or 0, qty = tonumber(m.qty), have = held(id) }
      end
    end
    local key = ui.hsort
    table.sort(rows, function(a, b)
      local va, vb
      if key == "sold" then va, vb = a.spd, b.spd
      elseif key == "move" then va, vb = a.d7 or -1e9, b.d7 or -1e9
      elseif key == "mine" then va, vb = (a.have or 0) * (a.p or 0), (b.have or 0) * (b.p or 0)
      else
        -- price, with herbs that barely trade (under 25 a day) below the rest
        va = (a.spd >= 25 and 1e9 or 0) + (a.p or 0)
        vb = (b.spd >= 25 and 1e9 or 0) + (b.p or 0)
      end
      if va ~= vb then return va > vb end
      return a.id < b.id
    end)
    return rows
  end

  function LG.DrawHerbs()
    ui.hsort = ui.hsort or "price"
    ui.hrange = ui.hrange or "30d"
    ui.hbscroll = ui.hbscroll or 0
    local rows = P.herbRows()
    if #rows == 0 then
      P.empty("No herb prices yet", "They come with MarketData.lua: run tools/gen_marketdata.js, or ask your assistant to.")
      return
    end
    local sel
    for _, r in ipairs(rows) do if r.id == ui.hsel then sel = r end end
    if not sel then sel = rows[1]; ui.hsel = sel.id end
    local mineN, mineV = 0, 0
    for _, r in ipairs(rows) do
      if (r.have or 0) > 0 then mineN = mineN + r.have; mineV = mineV + r.have * (r.p or 0) end
    end
    -- top: what your herbs are worth, and the advice
    local note = P.note("herbNote")
    local ty, th = TOP, 58
    -- too old to act on: most of what you hold (or, with none held, most of the herbs that trade)
    local nOld, nAll, oldT = 0, 0, nil
    for _, r in ipairs(rows) do
      if r.p and ((mineN > 0 and (r.have or 0) > 0) or (mineN == 0 and r.spd >= 25)) then
        nAll = nAll + 1
        if r.stale then nOld = nOld + 1; if r.pt and (not oldT or r.pt > oldT) then oldT = r.pt end end
      end
    end
    local mdT = tonumber(market() and market().ts)
    local mdOld = ns.Fresh(mdT) == "stale"
    if nAll > 0 and nOld * 2 > nAll then
      P.oldStrip(14, ty, W - 28, th, oldT, "Open the auction house for today's prices." .. (mineN > 0 and (" At the old ones your " .. commas(mineN) .. " herbs were worth " .. plain(money(mineV * CUT, { silver = true })) .. " after the cut.") or ""))
      note = nil
    elseif mineN > 0 then
      KT:hero(14, ty, W - 28, th, { gold = true })
      KT:icon(24, ty + 17, 24, "Interface\\Icons\\INV_Misc_Flower_02", { q = 1 })
      KT:t(56, ty + 15, "YOUR HERBS ARE WORTH", "cap", { c = SC.gold })
      KT:t(56, ty + 37, money(mineV * CUT, { silver = true }), "bigS")
      KT:t(200, ty + 15, SH.cream .. commas(mineN) .. "|r in bags and bank, after the 5% cut", "body")
      if note then KT:t(200, ty + 37, note, "body", { w = W - 230 }) end
    else
      KT:card(14, ty, W - 28, th)
      KT:icon(28, ty + 12, 34, "Interface\\Icons\\INV_Misc_Flower_02", { q = 1 })
      KT:t(76, ty + 18, "No herbs in your bags or bank", "hero")
      if note then KT:t(76, ty + 40, note, "body", { w = W - 110 }) end
    end
    if note then KT:hit(14, ty, W - 28, th, nil, function(tt) tt:SetText("Herb market", 1, 0.82, 0.3); tt:AddLine(note, 0.9, 0.87, 0.8, true) end, false) end
    -- left: the list
    local lx, ly, lw = 14, ty + th + 10, 520
    local lh = BOT - ly
    KT:pane(lx, ly, lw, lh)
    KT:bar(lx + 1, ly + 1, lw - 2, "Herbs", { count = #rows })
    KT:toggles(lx + lw - 22, ly + 3, { { "price", "Price" }, { "sold", "Sold" }, { "move", "7d move" }, { "mine", "Yours" } }, ui.hsort,
      function(k) ui.hsort = k; ui.hbscroll = 0; LG.Redraw() end, { right = true, h = 19 })
    local cP, c1, c7, cS, cH = lx + 280, lx + 330, lx + 380, lx + 442, lx + lw - 18
    colcap(cP, ly + 36, "Price"); colcap(c1, ly + 36, "24h"); colcap(c7, ly + 36, "7d"); colcap(cS, ly + 36, "Sold/day")
    local function move(v) return mdOld and (C.dim .. S.Plain(pct(v)) .. "|r") or pct(v) end      -- grey: the move of an older day; colcap(cH, ly + 36, "You hold")
    KT:t(lx + 12, ly + 36, "HERB", "cap")
    KT:rect(lx + 8, ly + 45, lw - 16, 1, SC.hair, "ARTWORK", 0, 0.9)
    local rowH = 23
    local per = floor((lh - 50) / rowH)
    ui.hbscroll = max(0, min(ui.hbscroll, max(0, #rows - per)))
    for i = 1, per do
      local r = rows[i + ui.hbscroll]
      if not r then break end
      local yy = ly + 47 + (i - 1) * rowH
      local mid = yy + rowH / 2
      local thin = r.spd < 25
      local _, q, ic, cname = item(r.id, r.m.n)
      if sel == r then KT:selrow(lx + 3, yy, lw - 14, rowH) else KT:zebra(lx + 3, yy, lw - 14, rowH, i) end
      KT:icon(lx + 11, mid - 9, 18, ic, { q = q, dim = thin })
      KT:t(lx + 36, mid, thin and (C.dim .. (r.m.n or "?") .. "|r") or cname, "name", { w = 172 })
      num(cP, mid, r.p and money(r.p, { col = r.stale and C.dim or thin and C.label or C.white, silver = true }) or DASH)
      num(c1, mid, move(r.d1))
      num(c7, mid, move(r.d7))
      num(cS, mid, (thin and C.dim or C.white) .. commas(r.spd) .. "|r")
      num(cH, mid, (r.have or 0) > 0 and (C.gold .. commas(r.have) .. "|r") or DASH)
      local id = r.id
      KT:hit(lx + 3, yy, lw - 14, rowH, function() ui.hsel = id; LG.Redraw() end, P.itemTip(id), nil, { item = id })
    end
    KT:scroll(lx + lw - 9, ly + 48, lh - 54, ui.hbscroll, per, #rows)
    -- right: the herb you picked
    local rx, ry, rw = 544, ly, W - 558
    local rh = BOT - ry
    KT:pane(rx, ry, rw, rh)
    still(rx, ry, rw, rh, 250, 0.16)
    local pts, nowP = LG.Series(sel.id)
    nowP = sel.p or nowP
    local _, q, ic, cname = item(sel.id, sel.m.n)
    local x, w = rx + 14, rw - 28
    KT:icon(x, ry + 14, 42, ic, { q = q, item = sel.id })
    KT:t(x + 54, ry + 24, cname, "heroL", { w = w - 54 })
    local pf = KT:t(x + 54, ry + 46, nowP and money(nowP, { silver = true }) or (C.dim .. "no price|r"), "numL")
    KT:t(x + 62 + S.Width(pf), ry + 47, P.srcText(sel.src, sel.pt), "foot", { c = sel.stale and SC.ember or nil })
    KT:toggles(x + 1, ry + 68, { { "7d", "7d" }, { "30d", "30d" }, { "all", "All" } }, ui.hrange, function(k) ui.hrange = k; LG.Redraw() end)
    KT:t(x + w, ry + 78, (mdOld and mdT and (SH.ash .. "on " .. date("%b %d", mdT):gsub(" 0", " ") .. "|r  ") or "") .. SH.sand .. "24 h|r " .. move(sel.d1) .. "   " .. SH.sand .. "7 days|r " .. move(sel.d7), "num", { align = "RIGHT" })
    local t1 = now()
    local t0 = ui.hrange == "7d" and t1 - 7 * DAY or ui.hrange == "30d" and t1 - 30 * DAY or ((pts[1] and pts[1][1]) or (t1 - 30 * DAY))
    local vis, before = {}, nil
    for _, p in ipairs(pts) do if p[1] < t0 then before = p else vis[#vis + 1] = p end end
    if before then table.insert(vis, 1, { t0, before[2] }) end
    KT:plate(x, ry + 96, w, 176, 0.86)
    chart(x + 2, ry + 100, w - 6, 170, vis, t0, t1, { empty = "No price history for this herb yet." })
    local lo, hi, sum, n = nil, nil, 0, 0
    for _, p in ipairs(pts) do if p[1] >= t1 - 30 * DAY then lo = lo and min(lo, p[2]) or p[2]; hi = hi and max(hi, p[2]) or p[2]; sum = sum + p[2]; n = n + 1 end end
    local fy = ry + 282
    local tw = (w + 8) / 2
    local fhh = min(48, (rh - 282 - 8) / 3)
    local function fact(i, row, label, value) KT:tile(x + (i - 1) * tw, fy + row * fhh, tw - 8, fhh - 5, label, value, { a = 0.78, style = "num" }) end
    fact(1, 0, "30 day low / high", (lo and money(lo, { silver = true }) or DASH) .. C.label .. "  /  |r" .. (hi and money(hi, { silver = true }) or DASH))
    fact(2, 0, "30 day average", n > 0 and money(sum / n, { silver = true }) or DASH)
    fact(1, 1, "Sold a day", C.white .. commas(sel.spd) .. "|r")
    fact(2, 1, "Listed now", sel.qty and (C.white .. commas(sel.qty) .. "|r") or DASH)
    fact(1, 2, "You hold", (sel.have or 0) > 0 and (C.gold .. commas(sel.have) .. "|r") or (C.dim .. "none|r"))
    fact(2, 2, "Worth after the cut", ((sel.have or 0) > 0 and nowP) and money(sel.have * nowP * CUT, { silver = true }) or DASH)
    -- onto the Market list, for a buy or sell line
    local onList = false
    local m = M()
    for _, e in ipairs(m and m.list or {}) do if e.id == sel.id then onList = true end end
    if m and not onList then
      local id = sel.id
      KT:button(x + w - 112, ry + 36, 112, 22, "Market list", function() LG.AddFromText(tostring(id)) end,
        { glyph = "plus", tip = function(tt) tt:SetText("Put it on the Market page, where you can set a buy or sell price", 1, 1, 1, 1, true) end })
    end
    hint("Grey names sell fewer than 25 a day, grey prices are over 2 days old. " .. P.creditText())
  end
  ----------------------------------------------------------------------
  -- Alchemy
  ----------------------------------------------------------------------
  function P.known()
    local byId, byName, n, t = {}, {}, 0, nil
    local rec = ns.char and type(ns.char.recipes) == "table" and ns.char.recipes[ns.P.Craft() or ""]
    if type(rec) == "table" and type(rec.list) == "table" then
      t = rec.t
      for _, r in ipairs(rec.list) do
        if type(r) == "table" then
          n = n + 1
          if type(r.id) == "number" then byId[r.id] = true end
          pcall(function() byName[r.name:lower()] = true end)
        end
      end
    end
    return byId, byName, n, t
  end

  function P.recipeRows()
    local md = market()
    local byId, byName, nKnown, seenAt = P.known()
    local rows = {}
    local craft = ns.P.Craft()
    for _, rc in ipairs(md and type(md.recipes) == "table" and md.recipes or {}) do if (rc.prof or "Alchemy") == craft then
      local e = { rc = rc, mats = {}, matCost = 0 }
      e.known = (byId[rc.sp] or (type(rc.n) == "string" and byName[rc.n:lower()])) and true or false
      for _, rg in ipairs(rc.r or {}) do
        local c, guess, ct = P.cost(rg[1])
        if c and not guess then if not ct then e.undated = true elseif not e.t or ct < e.t then e.t = ct end end
        local have = held(rg[1])
        e.mats[#e.mats + 1] = { id = rg[1], n = rg[2], c = c, guess = guess, have = have }
        if c then e.matCost = e.matCost + c * rg[2] else e.matUnknown = true end
        if guess then e.guess = true end
        local can = floor(have / max(1, rg[2]))
        e.can = e.can and min(e.can, can) or can
      end
      local p, _, pt = P.price(rc.id)
      if p then if not pt then e.undated = true elseif not e.t or pt < e.t then e.t = pt end end
      e.stale = e.undated or ns.Fresh(e.t) == "stale"        -- as old as its oldest price
      local m = P.item(rc.id)
      e.spd = m and tonumber(m.spd) or nil
      if p then
        e.price = p
        e.net = floor(p * (rc.y or 1) * CUT)
        if not e.matUnknown then e.profit = e.net - e.matCost end
      end
      e.trans = type(rc.n) == "string" and rc.n:find("^Transmute") and true or false
      rows[#rows + 1] = e
    end end
    table.sort(rows, function(a, b)
      local va, vb = a.profit or -1e12, b.profit or -1e12
      if va ~= vb then return va > vb end
      return (a.rc.sp or 0) < (b.rc.sp or 0)
    end)
    return rows, nKnown, seenAt
  end

  -- what is missing for one craft: "1 Thorium Bar and 1 Arcane Crystal", and its cost
  function P.missing(e)
    local t, c = {}, 0
    for _, mt in ipairs(e.mats) do
      local n = mt.n - (mt.have or 0)
      if n > 0 then t[#t + 1] = n .. " " .. tostring((nameIcon(mt.id))); c = c + (mt.c or 0) * n end
    end
    return #t > 1 and (table.concat(t, ", ", 1, #t - 1) .. " and " .. t[#t]) or t[1], c
  end
  -- the transmute worth doing right now: known, off cooldown, the materials in hand and a price that is not old
  local trAt, tr = -1000, nil
  function P.TransmuteNow()
    local g = GetTime and GetTime() or 0
    if g - trAt < 60 and g >= trAt then return tr end
    trAt, tr = g, nil
    if not ns.P.Show("transmute") then return nil end
    local cd = ns.Goals and ns.Goals._RD and ns.Goals._RD.cooldown and ns.Goals._RD.cooldown(17187)
    if not cd or not cd:find("ready now", 1, true) then return nil end
    for _, e in ipairs((P.recipeRows())) do
      if e.trans and e.known and e.profit and e.profit > 0 and (e.can or 0) > 0 and not e.stale then tr = e; break end
    end
    return tr
  end

  function P.recipeName(e)
    if e.trans then return e.rc.n, "|cffffffff" .. e.rc.n .. "|r", select(3, nameIcon(e.rc.id, e.rc.n)) end
    return nameIcon(e.rc.id, e.rc.n)
  end

  function LG.DrawAlch()
    ui.afilter = ui.afilter or "known"
    ui.ascroll = ui.ascroll or 0
    local all, nKnown, seenAt = P.recipeRows()
    if #all == 0 then
      P.empty("No recipe data yet", "It comes with MarketData.lua: run tools/gen_marketdata.js, or ask your assistant to.")
      return
    end
    if nKnown == 0 then ui.afilter = "all" end
    local rows = {}
    for _, e in ipairs(all) do if ui.afilter == "all" or e.known then rows[#rows + 1] = e end end
    local sel
    for _, e in ipairs(rows) do if e.rc.sp == ui.asel then sel = e end end
    if not sel then sel = rows[1]; ui.asel = sel and sel.rc.sp end
    local function pick(e) return function() ui.asel = e.rc.sp; if not e.known then ui.afilter = "all" end; LG.Redraw() end end
    -- top: the transmute, the best craft, the recipe count
    local bestT, bestC
    for _, e in ipairs(all) do
      if e.known and e.profit then
        if e.trans then if not bestT then bestT = e end
        elseif (e.spd or 0) >= 5 and not bestC then bestC = e end
      end
    end
    local cd = ns.Goals and ns.Goals._RD and ns.Goals._RD.cooldown and ns.Goals._RD.cooldown(17187)
    local cdl, cdk = S.State(cd)
    local offCd = bestT and bestT.profit > 0 and cdk == "ready" and not bestT.stale
    local tReady = offCd and (bestT.can or 0) > 0
    local cReady = not tReady and bestC and bestC.profit > 0 and (bestC.can or 0) > 0 and not bestC.stale
    local ty, th = TOP, 64
    local function top(x, w, label, e, hot, chip, kind, none)
      if hot then KT:hero(x, ty, w, th, { pulse = true }) else KT:card(x, ty, w, th) end
      if not e then
        KT:glyph("hourglass", x + 16, ty + 22, 20, SC.ash)
        KT:t(x + 46, ty + 16, label:upper(), "cap")
        KT:t(x + 46, ty + 38, none, "body", { w = w - 56 })
        return
      end
      local _, q, ic = item(e.rc.id, e.rc.n)
      KT:icon(x + 12, ty + 12, 40, ic, { q = q })
      local cw = 0
      if chip then cw = KT:chip(x + w - 10, ty + 8, chip, kind, { right = true }) end
      KT:t(x + 64, ty + 16, label:upper(), "cap", { c = hot and SC.storm or SC.gold, w = w - 80 - cw })
      local pf = KT:t(x + w - 14, ty + 43, money(e.profit, { sign = true }), "numL", { align = "RIGHT" })
      local need, cost
      if (e.can or 0) == 0 then need, cost = P.missing(e) end
      KT:t(x + 64, ty + (need and 34 or 42), (e.rc.n:gsub("^Transmute: ", "")), need and "name" or "hero", { w = w - 84 - S.Width(pf) })
      if need then
        KT:t(x + 64, ty + 52, "Buy " .. need .. " (" .. plain(money(cost)) .. ")", "foot", { w = w - 74 })
        pf:ClearAllPoints(); pf:SetPoint("RIGHT", KT.f, "TOPLEFT", x + w - 14, -(ty + 34))
      end
      KT:hit(x, ty, w, th, pick(e), P.itemTip(e.rc.id))
    end
    local c2 = (bestC and bestC.profit > 0) and bestC or nil
    local oldSub = "Open the auction house for fresh prices."
    if bestT and bestT.stale and (not c2 or c2.stale) then
      P.oldStrip(14, ty, 660, th, bestT.t, oldSub .. (cdk == "ready" and " Your transmute is off cooldown." or ""))
    else
      if bestT and bestT.stale then P.oldStrip(14, ty, 340, th, bestT.t, "The transmute's prices need a scan.")
      else top(14, 340, tReady and "Transmute now" or offCd and "Transmute ready" or "Transmute", bestT, tReady, cdl, cdk, ns.P.Show("transmute") and "No transmute with a price" or "Only alchemists have these") end
      if c2 and c2.stale then P.oldStrip(364, ty, 310, th, c2.t, "Crafts wait for a scan.")
      else top(364, 310, "Best craft you know", c2, cReady, nil, nil, "Nothing you know sells above its materials") end
    end
    KT:card(684, ty, 262, th)
    KT:t(698, ty + 16, "RECIPES", "cap", { c = SC.gold })
    KT:t(934, ty + 16, seenAt and ("read " .. date("%b %d", seenAt)) or (C.red .. "open your " .. (ns.P.Craft() or "profession") .. " window|r"), "foot", { align = "RIGHT" })
    KT:t(698, ty + 34, SH.cream .. nKnown .. "|r known of " .. #all, "bodyL")
    KT:progress(698, ty + 47, 236, 8, #all > 0 and nKnown / #all or 0)
    -- left: the list
    local lx, ly, lw = 14, ty + th + 10, 520
    local lh = BOT - ly
    KT:pane(lx, ly, lw, lh)
    KT:bar(lx + 1, ly + 1, lw - 2, ui.afilter == "all" and "Every recipe" or "Recipes you know", { count = #rows })
    KT:toggles(lx + lw - 22, ly + 3, { { "known", "Known" }, { "all", "All" } }, ui.afilter, function(k) ui.afilter = k; ui.ascroll = 0; LG.Redraw() end, { right = true, h = 19 })
    local cM, cS, cP, cD = lx + 314, lx + 386, lx + 458, lx + lw - 18
    KT:t(lx + 12, ly + 36, "MAKES", "cap")
    colcap(cM, ly + 36, "Materials"); colcap(cS, ly + 36, "Sells"); colcap(cP, ly + 36, "Profit"); colcap(cD, ly + 36, "/day")
    KT:rect(lx + 8, ly + 45, lw - 16, 1, SC.hair, "ARTWORK", 0, 0.9)
    local rowH = 23
    local per = floor((lh - 50) / rowH)
    ui.ascroll = max(0, min(ui.ascroll, max(0, #rows - per)))
    for i = 1, per do
      local e = rows[i + ui.ascroll]
      if not e then break end
      local yy = ly + 47 + (i - 1) * rowH
      local m = yy + rowH / 2
      local _, q, ic = item(e.rc.id, e.rc.n)
      local name, cname = P.recipeName(e)
      if sel == e then KT:selrow(lx + 3, yy, lw - 14, rowH) else KT:zebra(lx + 3, yy, lw - 14, rowH, i) end
      KT:icon(lx + 11, m - 9, 18, ic, { q = q, dim = not e.known })
      KT:t(lx + 36, m, e.known and (e.trans and (SH.cream .. e.rc.n .. "|r") or S.QName(name, q)) or (C.dim .. tostring(name) .. "|r"), "name", { w = 212 })
      num(cM, m, e.matUnknown and (C.dim .. "?|r") or money(e.matCost, { col = C.label }))
      num(cS, m, e.net and money(e.net, { col = e.stale and C.dim or C.white }) or DASH)
      num(cP, m, e.profit and (e.stale and (C.dim .. plain(money(e.profit, { sign = true })) .. "|r") or money(e.profit, { sign = true })) or DASH)
      num(cD, m, e.spd and (((e.spd < 5) and C.dim or C.white) .. commas(e.spd) .. "|r") or DASH)
      KT:hit(lx + 3, yy, lw - 14, rowH, pick(e), P.itemTip(e.rc.id), nil, { item = e.rc.id })
    end
    KT:scroll(lx + lw - 9, ly + 48, lh - 54, ui.ascroll, per, #rows)
    hint("Profit = price x yield, less the 5% cut, less materials. Grey: a price in it is over 2 days old. " .. P.creditText())
    -- right: one recipe, line by line
    local rx, ry, rw, rh = 544, ly, W - 558, lh
    KT:pane(rx, ry, rw, rh)
    still(rx, ry, rw, rh, 290, sel and 0.17 or 0.28)
    if not sel then
      KT:empty(rx + 20, ry + 100, rw - 40, "Open your " .. (ns.P.Craft() or "profession") .. " window once", "Then I can read what you know.", "lock", 60)
      return
    end
    local rc = sel.rc
    local _, q, ic = item(rc.id, rc.n)
    local name = P.recipeName(sel)
    local x, w = rx + 14, rw - 28
    KT:icon(x, ry + 14, 42, ic, { q = q, item = rc.id })
    KT:t(x + 54, ry + 25, sel.trans and name or S.QName(name, q), "heroL", { w = w - 54 })
    KT:t(x + 54, ry + 46, (sel.known and (C.green .. "you know it|r") or (C.red .. "not learned|r")) .. (rc.sk and ("    skill " .. rc.sk) or "") .. ((rc.y or 1) > 1 and ("    makes " .. rc.y) or ""), "body", { w = w - 54 })
    local y = ry + 68
    KT:caps(x, y, w, "Reagents", "each / you have"); y = y + 17
    for _, mt in ipairs(sel.mats) do
      local _, mq, mi, mc = item(mt.id)
      KT:icon(x + 1, y + 1, 20, mi, { q = mq })
      KT:t(x + 28, y + 11, SH.cream .. mt.n .. " x|r " .. mc, "name", { w = w - 158 })
      num(x + w - 48, y + 11, mt.c and (money(mt.c, { col = C.white }) .. (mt.guess and (C.dim .. "*|r") or "")) or (C.red .. "?|r"))
      num(x + w, y + 11, ((mt.have or 0) >= mt.n) and (C.green .. commas(mt.have) .. "|r") or (C.red .. commas(mt.have or 0) .. "|r"))
      KT:hit(x - 4, y - 1, w + 8, 24, nil, P.itemTip(mt.id), nil, { item = mt.id })
      y = y + 24
    end
    y = y + 6
    KT:caps(x, y, w, "The numbers"); y = y + 15
    local function kvs(lab, v) KT:kv(x, y, w, lab, v); y = y + 18 end
    kvs("Materials", sel.matUnknown and (C.dim .. "a price is missing|r") or money(sel.matCost, { silver = true }))
    kvs("Sells for" .. ((rc.y or 1) > 1 and (" (" .. rc.y .. ")") or ""), sel.price and money(sel.price * (rc.y or 1), { silver = true }) or (C.dim .. "no price|r"))
    kvs("Auction cut, 5%", sel.price and money(-(sel.price * (rc.y or 1) * (1 - CUT)), { col = C.label, silver = true }) or DASH)
    KT:rect(x, y + 1, w, 1, SC.hair, "ARTWORK", 0, 0.8); y = y + 4
    KT:t(x, y + 10, "Profit a craft", "name")
    KT:t(x + w, y + 10, sel.profit and money(sel.profit, { sign = true, silver = true }) or DASH, "numL", { align = "RIGHT" }); y = y + 23
    kvs("Sold a day", sel.spd and (((sel.spd < 5) and C.red or C.white) .. commas(sel.spd) .. "|r") or DASH)
    kvs("You can make now", (sel.known and (sel.can or 0) > 0) and (C.green .. commas(sel.can) .. "|r") or (C.dim .. (sel.known and "0" or "-") .. "|r"))
    y = y + 5
    local warn
    if sel.trans then warn = "Transmutes share one cooldown, so this is profit per cooldown."
    elseif sel.spd and sel.spd < 5 and sel.profit and sel.profit > 0 then warn = "Thin market: fewer than 5 sell a day, so make a few, not a stack."
    elseif sel.profit and sel.profit < 0 then warn = "Buying it on the auction house costs less than its materials right now."
    elseif sel.guess then warn = "* vendor price guessed from what a vendor pays for it." end
    if not sel.known then
      local tb
      for _, id in ipairs(type(rc.tb) == "table" and rc.tb or {}) do
        local p = P.price(id)
        if p then tb = "The recipe is on the auction house at about " .. money(p, { silver = true }) .. "." end
      end
      local src = P.src(rc.n)
      warn = (src and ("Where: " .. src .. ((sel.profit and sel.profit < 0) and " Right now buying it costs less than making it." or ""))) or tb or (warn or "Not learned. The recipe has no auction price in the data: trainer, vendor, quest or drop.")
    end
    if warn then
      if sel.guess and not warn:find("^%* vendor") then warn = warn .. " * vendor price guessed." end
      y = y + KT:why(x, y, w, warn, 3) + 6
    end
    local room = (ry + rh - 8) - y
    if room >= 64 then
      local pts = LG.Series(rc.id)
      local t1 = now()
      local t0 = t1 - 30 * DAY
      local vis, before = {}, nil
      for _, p in ipairs(pts) do if p[1] < t0 then before = p else vis[#vis + 1] = p end end
      if before then table.insert(vis, 1, { t0, before[2] }) end
      local hh = min(room, 130)
      KT:plate(x, y, w, hh, 0.72)
      chart(x + 2, y + 3, w - 6, hh - 4, vis, t0, t1, { empty = "No price history for what this makes." })
    end
  end
end
------------------------------------------------------------------------
-- The Raid Coach.
--   * Turns the game's combat log on when you enter a raid (and advanced logging), and off when you leave if it
--     turned it on. An assistant with access to your PC can read Logs\WoWCombatLog*.txt afterwards.
--   * Keeps its own record of each raid night without the combat log: pulls (ENCOUNTER_START/END), kills and wipes,
--     your deaths and when in the fight, what consumables you had on at each pull, and repairs and vendor spending.
--   * Ready check: what you are missing from your raid kit (flask, elixirs, food, weapon imbue), shown on entering a
--     raid and on a ready check.
--   * The Raid page in this window: the coach on the left, the raid shopping list on the right.
--     (ClaudeCompanionNotes.coach.nights can hold a written report per night; format in AGENTS.md.)
-- Nothing heavy runs in combat: combat events only append a row.
------------------------------------------------------------------------
do
  local CO = {}
  ns.Coach = CO
  LG.Coach = CO
  local NIGHT_GAP = 4 * 3600      -- a new raid entry within 4 h of the last continues the same night
  local MAX_NIGHTS, MAX_PULLS, MAX_SPEND = 30, 80, 400

  local function cdb()
    local d = ns.db
    if type(d) ~= "table" then return nil end
    d.coach = d.coach or {}
    local c = d.coach
    c.v = 1
    c.nights = c.nights or {}
    c.spend = c.spend or {}
    if c.autolog == nil then c.autolog = true end
    if c.alert == nil then c.alert = true end
    return c
  end
  CO.db = cdb
  local function notes() local n = ClaudeCompanionNotes; return type(n) == "table" and n or {} end
  local function who() local c = ns.char; return (type(c) == "table" and c.name) or (UnitName and UnitName("player")) or "?" end
  local function say(msg) print("|cffd97757Raid Coach|r: " .. msg) end
  CO.say = say

  ----------------------------------------------------------------------
  -- Combat log switch
  ----------------------------------------------------------------------
  local function LC() return LoggingCombat or (C_ChatInfo and C_ChatInfo.LoggingCombat) end
  function CO.IsLogging()
    local f = LC()
    if not f then return nil end
    local ok, v = pcall(f)
    return ok and v and true or false
  end
  local function cvar(name)
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    if not get then return nil end
    local ok, v = pcall(get, name)
    return ok and v or nil
  end
  local function setCvar(name, v)
    local set = (C_CVar and C_CVar.SetCVar) or SetCVar
    if set then return pcall(set, name, v) end
  end
  CO.weStarted = false
  function CO.SetLogging(on, why, byHand)
    local f = LC()
    if not f then CO.logNote = "this client has no LoggingCombat"; return false end
    if on then
      if cvar("advancedCombatLogging") ~= "1" then setCvar("advancedCombatLogging", "1") end
      if not CO.IsLogging() then
        local ok, err = pcall(f, true)
        if not ok then CO.logNote = tostring(err); return false end
        CO.weStarted = not byHand
        local c = cdb(); if c then c.autoOn = CO.weStarted or nil end   -- survives a /reload inside the raid
        say("combat log ON" .. (why and (" (" .. why .. ")") or "") .. ". It writes Logs\\WoWCombatLog*.txt.")
      end
    else
      if CO.IsLogging() then
        pcall(f, false)
        say("combat log OFF" .. (why and (" (" .. why .. ")") or "") .. ".")
      end
      CO.weStarted = false
    end
    if not on then local c = cdb(); if c then c.autoOn = nil end end
    CO.logNote = nil
    return CO.IsLogging()
  end

  ----------------------------------------------------------------------
  -- Ready check: what of the raid kit is on you now
  ----------------------------------------------------------------------
  -- k, label, need (counts as missing when absent), any = lowercase pieces of buff names
  CO.KIT = {
    { k = "flask", label = "Flask", need = true, any = { "flask", "supreme power", "distilled wisdom", "chromatic resistance", "natural accuracy", "natural aggression", "natural precision", "natural swiftness" } },
    { k = "agi", label = "Agility elixir", need = true, any = { "mongoose", "greater agility", "grizzly", "ferocity", "cunning" } },
    { k = "sp", label = "Greater Arcane Elixir", need = true, any = { "arcane elixir", "greater arcane", "nature power" } },
    { k = "str", label = "Strength elixir", need = false, any = { "elixir of the giants", "elixir of giants", "greater strength", "brute force", "juju power" } },
    { k = "food", label = "Food buff", need = true, any = { "well fed", "increased agility", "increased strength", "increased stamina", "nourished", "squid", "hachee", "dumpling", "yellowtail" } },
    { k = "imbue", label = "Weapon imbue", need = true, weapon = true },
    { k = "shield", label = "Lightning or Water Shield", need = false, any = { "lightning shield", "water shield" } },
    { k = "roids", label = "R.O.I.D.S. / Scorpok", need = false, any = { "rage of ages", "scorpok" } },
  }
  local function kit()
    local k = notes().coach and notes().coach.kit
    if type(k) == "table" and #k > 0 then return k end
    local ok, mine = pcall(function() return ns.Kit and ns.Kit.CoachKit() end)     -- by role and tier
    return ok and type(mine) == "table" and mine or CO.KIT
  end

  -- the names of the buffs on you (plain strings only; secret values are skipped)
  function CO.Auras()
    local out, hidden = {}, 0
    for i = 1, 40 do
      local name
      if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok or type(a) ~= "table" then break end
        name = a.name
      elseif UnitAura then
        local ok, n = pcall(UnitAura, "player", i, "HELPFUL")
        if not ok or not n then break end
        name = n
      elseif UnitBuff then
        local ok, n = pcall(UnitBuff, "player", i)
        if not ok or not n then break end
        name = n
      else break end
      if issecretvalue and issecretvalue(name) then hidden = hidden + 1
      else
        local s = plain(name)
        if s and s ~= "" then out[#out + 1] = s end
      end
    end
    return out, hidden
  end

  local function hasImbue()
    if not GetWeaponEnchantInfo then return nil end
    local ok, mh = pcall(GetWeaponEnchantInfo)
    if not ok then return nil end
    if issecretvalue and issecretvalue(mh) then return nil end
    return mh and true or false
  end

  -- returns rows { k, label, need, have }, the missing labels (need only) and the aura names
  function CO.Ready()
    local names, hidden = CO.Auras()
    -- in a fight the client may hide buffs: a buff not seen is then unknown, not missing
    local blind = (hidden or 0) > 0 or (#names == 0 and ns.Busy and ns.Busy())
    local low = {}
    for i, n in ipairs(names) do low[i] = n:lower() end
    local rows, miss = {}, {}
    for _, it in ipairs(kit()) do
      local have
      if it.weapon then
        have = hasImbue()
      else
        have = false
        for _, n in ipairs(low) do
          for _, p in ipairs(it.any or {}) do
            if n:find(p, 1, true) then have = true; break end
          end
          if have then break end
        end
        if not have and blind then have = nil end
      end
      rows[#rows + 1] = { k = it.k, label = it.label, need = it.need, have = have }
      if it.need and have == false then miss[#miss + 1] = it.label end
    end
    return rows, miss, names
  end

  function CO.Alert(why, loud)
    local c = cdb()
    if not c or not c.alert then return end
    local _, miss = CO.Ready()
    if #miss == 0 then
      if why == "ready check" then say("raid kit complete.") end
      return
    end
    local msg = "missing " .. table.concat(miss, ", ")
    say(msg .. (why and ("  (" .. why .. ")") or ""))
    if loud then
      if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
        pcall(RaidNotice_AddMessage, RaidWarningFrame, "Coach: " .. msg, ChatTypeInfo["RAID_WARNING"])
      end
      if PlaySound then pcall(PlaySound, 8959, "Master") end
    end
  end

  ----------------------------------------------------------------------
  -- Raid nights: entry and exit, pulls, deaths
  ----------------------------------------------------------------------
  function CO.Night()
    local c = cdb()
    return c and c.cur and c.nights[c.cur] or nil
  end
  local inRaid = false

  local function enter(name, size, iid)
    local c = cdb()
    if not c then return end
    local t = time()
    local n = c.cur and c.nights[c.cur]
    if not (n and n.who == who() and (t - (n.t1 or n.t0 or 0)) < NIGHT_GAP) then
      n = { who = who(), t0 = t, m0 = GetMoney and GetMoney() or nil, insts = {}, pulls = {}, deaths = {}, v = 1 }
      c.nights[#c.nights + 1] = n
      while #c.nights > MAX_NIGHTS do table.remove(c.nights, 1) end
      c.cur = #c.nights
    end
    n.inst = name
    n.size = size
    n.insts[name or "?"] = true
    n.t1 = t
    n.open = true
    inRaid = true
    if c.autolog then
      if ns.Busy() then ns.Defer("coach log on", function() CO.SetLogging(true, name) end)
      else CO.SetLogging(true, name) end
    end
    n.log = CO.IsLogging()
    if C_Timer and C_Timer.After then
      C_Timer.After(6, function()
        if inRaid and not ns.Busy() then pcall(CO.Alert, "entering " .. tostring(name), false) end
      end)
    end
  end

  local function leave()
    if not inRaid then return end
    inRaid = false
    local n = CO.Night()
    if n then n.t1 = time(); n.m1 = GetMoney and GetMoney() or n.m1; n.open = nil end
    CO.cur = nil
    local c = cdb()
    if c and c.autolog and (CO.weStarted or c.autoOn) then CO.SetLogging(false, "left the raid") end
  end

  function CO.Zone()
    local ok, inInst, typ = pcall(IsInInstance)
    if ok and inInst and typ == "raid" then
      local name, _, _, _, size, _, _, iid
      if GetInstanceInfo then
        local ok2, a, b, c2, d2, e, f2, g, h = pcall(GetInstanceInfo)
        if ok2 then name, size, iid = a, e, h end
      end
      name = plain(name) or "Raid"
      if not inRaid or (CO.Night() and CO.Night().inst ~= name) then enter(name, size, iid) end
    else
      leave()
    end
  end

  local curPull
  local function onStart(id, name, _, size)
    local n = CO.Night()
    if not n then return end
    local _, miss, names = CO.Ready()
    local p = { id = id, n = plain(name) or "?", t0 = time(), size = size, miss = table.concat(miss, ", "), auras = table.concat(names, "|"):sub(1, 600) }
    n.pulls[#n.pulls + 1] = p
    while #n.pulls > MAX_PULLS do table.remove(n.pulls, 1) end
    curPull = p
    n.t1 = time()
    n.warned = n.warned or {}
    if #miss > 0 and miss[1] == "Flask" and not n.warned[p.n] then n.warned[p.n] = true; say("pulled " .. p.n .. " without a flask.") end
  end
  local function onEnd(id, name, _, _, success)
    local n = CO.Night()
    if not n then return end
    local p = curPull
    if not (p and (p.id == id or p.n == plain(name))) then
      for i = #n.pulls, 1, -1 do if n.pulls[i].id == id and not n.pulls[i].t1 then p = n.pulls[i]; break end end
    end
    if p then p.t1 = time(); p.ok = (success == 1 or success == true) end
    curPull = nil
    n.t1 = time()
  end
  local function onDead()
    local n = CO.Night()
    if not n then return end
    local t = time()
    local p = curPull
    n.deaths[#n.deaths + 1] = { t = t, b = p and p.n or nil, into = p and (t - p.t0) or nil }
    if p then p.dead = (p.dead or 0) + 1 end
  end

  ----------------------------------------------------------------------
  -- Repairs and vendor spending (merchant window only): db.coach.spend = { {t, k = "repair"|"buy"|"sell", c} }
  ----------------------------------------------------------------------
  local atMerchant, lastM, lastRepair = false, nil, 0
  local function repairCost()
    if not GetRepairAllCost then return 0 end
    local ok, c = pcall(GetRepairAllCost)
    return ok and tonumber(c) or 0
  end
  local function addSpend(k, c)
    local d = cdb()
    if not d or not c or c == 0 then return end
    d.spend[#d.spend + 1] = { t = time(), k = k, c = c }
    while #d.spend > MAX_SPEND do table.remove(d.spend, 1) end
  end
  local function onMerchantMoney()
    local m = GetMoney and GetMoney()
    if not (m and lastM) then lastM = m; return end
    local d = m - lastM
    lastM = m
    if d > 0 then addSpend("sell", d); return end
    if d == 0 then return end
    local spent = -d
    local nowRep = repairCost()
    local rep = 0
    if lastRepair > nowRep then rep = min(spent, lastRepair - nowRep) end
    lastRepair = nowRep
    if rep > 0 then addSpend("repair", rep) end
    if spent - rep > 0 then addSpend("buy", spent - rep) end
  end

  -- what a night cost: repairs and vendor buys from 2 h before it until 1 h after it, and the gold change
  function CO.NightCost(n)
    local d = cdb()
    local r = { repair = 0, buy = 0, sell = 0 }
    if not (d and n) then return r end
    local a, b = (n.t0 or 0) - 7200, (n.t1 or n.t0 or 0) + 3600
    for _, s in ipairs(d.spend) do
      if s.t >= a and s.t <= b and r[s.k] then r[s.k] = r[s.k] + s.c end
    end
    return r
  end

  ----------------------------------------------------------------------
  -- The Raid page
  ----------------------------------------------------------------------
  local function hm(t) return t and date("%H:%M", t) or "?" end
  local function mmss(s) if not s then return "" end; return string.format("%d:%02d", floor(s / 60), s % 60) end
  local function day(t) return t and (date("%a ", t) .. tonumber(date("%m", t)) .. "/" .. tonumber(date("%d", t))) or "?" end

  -- the written report for a night (ClaudeCompanionNotes.coach.nights, matched by start time within 4 h)
  function CO.Report(n)
    local co = notes().coach
    if not (co and type(co.nights) == "table") then return nil end
    local best
    for _, r in ipairs(co.nights) do
      if n and r.t0 and n.t0 and abs(r.t0 - n.t0) < NIGHT_GAP then best = r end
    end
    if not n then best = co.nights[#co.nights] end
    return best
  end

  local function bosses(n)
    local order, by = {}, {}
    for _, p in ipairs(n.pulls or {}) do
      local b = by[p.n]
      if not b then b = { n = p.n, tries = 0, kill = false, dead = 0, best = nil }; by[p.n] = b; order[#order + 1] = b end
      b.tries = b.tries + 1
      b.dead = b.dead + (p.dead or 0)
      if p.ok then b.kill = true; local dur = (p.t1 or p.t0) - p.t0; b.best = b.best and min(b.best, dur) or dur end
      if p.miss and p.miss ~= "" then b.miss = p.miss end
    end
    return order
  end

  local KITICON = { flask = "INV_Potion_41", agi = "INV_Potion_32", crit = "INV_Potion_32", sp = "INV_Potion_25", str = "INV_Potion_61", food = "INV_Misc_Food_15", imbue = "INV_Potion_105", shield = "Spell_Nature_LightningShield",
    roids = "INV_Stone_15", mana = "INV_Potion_45", heal = "INV_Potion_27" }
  local function drawCoach(x, y, w, h)
    KT:pane(x, y, w, h)
    LG._draw.still(x, y, w, h, 300, 0.17)
    KT:bar(x + 1, y + 1, w - 2, "Raid coach")
    local lx, lw = x + 14, w - 28
    local ly = y + 34
    -- combat log status and the auto switch
    local d = cdb() or {}
    local on = CO.IsLogging()
    local f = KT:t(lx, ly + 10, "Combat log", "name")
    local cw = KT:chip(lx + S.Width(f) + 8, ly + 2, on and "ON" or "OFF", on and "ready" or "hold")
    KT:t(lx + S.Width(f) + 16 + cw, ly + 10, d.autolog and "turns on in raids" or "auto is off", "foot")
    KT:toggles(x + w - 14, ly, { { "auto", "Auto" }, { "manual", "Off" } }, d.autolog and "auto" or "manual", function(k)
      local c = cdb(); if c then c.autolog = (k == "auto"); if not c.autolog and CO.weStarted then CO.SetLogging(false, "auto off") end end
      LG.Redraw()
    end, { right = true })
    if CO.logNote then KT:t(lx, ly + 25, C.red .. CO.logNote .. "|r", "foot", { w = lw }) end
    -- ready now
    ly = ly + 32
    local rows, miss = CO.Ready()
    KT:caps(lx, ly, lw, "Buffs on you now", #miss == 0 and (C.green .. "complete|r") or (C.red .. #miss .. " missing|r"))
    local tw = (lw + 6) / 2
    for i, r in ipairs(rows) do
      local cx = lx + ((i - 1) % 2) * tw
      local cy = ly + 17 + floor((i - 1) / 2) * 36
      local bad = r.need and r.have == false
      KT:card(cx, cy, tw - 6, 32, r.have and "done" or (bad and "urgent" or nil), { a = 0.85 })
      KT:icon(cx + 9, cy + 5, 22, "Interface\\Icons\\" .. (KITICON[r.k] or "INV_Potion_54"), { q = r.have and 2 or 1, dim = not r.have })
      KT:t(cx + 38, cy + 16, r.label, "nameS", { w = tw - 66, c = r.have and SC.cream or (bad and SC.cream or SC.ash) })
      KT:glyph(r.have and "check" or (bad and "alert" or "minus"), cx + tw - 25, cy + 9, 13, r.have and SC.ready or (bad and SC.urgent or SC.ash))
    end
    ly = ly + 17 + math.ceil(#rows / 2) * 36 + 6
    -- the last night
    local n = CO.Night() or (d.nights and d.nights[#d.nights])
    if not n then
      KT:caps(lx, ly, lw, "Last raid")
      KT:card(lx, ly + 17, lw, 74, nil, { a = 0.8 })
      KT:para(lx + 12, ly + 25, lw - 24, "No raid recorded yet. Enter a raid and the coach starts its record: pulls, kills, your deaths, what you had on, repairs and the combat log.", "body")
      return
    end
    local cost = CO.NightCost(n)
    local kills, wipes = 0, 0
    for _, p in ipairs(n.pulls or {}) do if p.ok then kills = kills + 1 elseif p.t1 then wipes = wipes + 1 end end
    KT:caps(lx, ly, lw, "Last raid", day(n.t0) .. "  " .. hm(n.t0) .. " to " .. (n.open and "now" or hm(n.t1)))
    local inst = {}
    for k in pairs(n.insts or {}) do inst[#inst + 1] = k end
    table.sort(inst)
    KT:card(lx, ly + 17, lw, 62, nil, { a = 0.8 })
    KT:t(lx + 12, ly + 31, table.concat(inst, ", "), "hero", { w = lw - 150 })
    local dead = #(n.deaths or {})
    KT:t(lx + lw - 12, ly + 31, C.green .. kills .. (kills == 1 and " kill|r" or " kills|r") .. "   " .. (wipes > 0 and C.red or C.dim) .. wipes .. (wipes == 1 and " wipe|r" or " wipes|r"), "numB", { align = "RIGHT" })
    KT:t(lx + 12, ly + 49, dead == 0 and "You did not die." or ("You died " .. dead .. (dead == 1 and " time." or " times.")), "body")
    local gold = (n.m1 and n.m0) and (n.m1 - n.m0) or nil
    KT:t(lx + 12, ly + 66, SH.sand .. "Repairs|r " .. money(cost.repair) .. SH.sand .. "    vendor|r " .. money(cost.buy) .. SH.sand .. "    gold change|r " .. (gold and money(gold, { sign = true }) or (C.dim .. "open|r")), "num")
    ly = ly + 88
    -- bosses
    local bs = bosses(n)
    local rep = CO.Report(n)
    local maxRows = min(rep and 6 or 12, floor((y + h - 30 - ly) / 21))
    for i = 1, min(#bs, maxRows) do
      local b = bs[i]
      local yy = ly + (i - 1) * 21
      KT:zebra(lx - 4, yy, lw + 8, 21, i)
      KT:glyph(b.kill and "check" or "skull", lx, yy + 4, 13, b.kill and SC.ready or SC.urgent)
      KT:t(lx + 20, yy + 10, b.n, "name", { w = 160 })
      KT:t(lx + 190, yy + 10, b.tries .. (b.tries == 1 and " pull" or " pulls"), "body")
      KT:t(lx + 250, yy + 10, b.kill and (C.green .. mmss(b.best) .. "|r") or (C.red .. "no kill|r"), "num")
      if b.dead > 0 then KT:t(lx + lw, yy + 10, C.red .. b.dead .. " dead|r", "num", { align = "RIGHT" }) end
      KT:hit(lx - 4, yy, lw + 8, 21, nil, function(tt)
        tt:AddLine(b.n)
        tt:AddLine(b.tries .. " pulls, " .. (b.kill and ("killed in " .. mmss(b.best)) or "not killed"), 1, 1, 1)
        if b.dead > 0 then tt:AddLine("You died " .. b.dead .. " times here.", 1, 0.4, 0.4) end
        if b.miss then tt:AddLine("Missing at a pull: " .. b.miss, 1, 0.6, 0.2, true) end
        local r = rep and rep.bosses and rep.bosses[b.n]
        if type(r) == "table" then for _, l in ipairs(r) do tt:AddLine(l, 0.9, 0.9, 0.9, true) end end
      end)
    end
    if #bs == 0 then KT:t(lx, ly + 8, n.open and "No boss pulled yet tonight." or "No boss was pulled that night.", "body") end
    ly = ly + min(#bs, maxRows) * 21 + 8
    -- the written report on the combat log
    if rep and type(rep.lines) == "table" then
      KT:caps(lx, ly, lw, "What the combat log says", rep.asof)
      local yy = ly + 17
      for _, l in ipairs(rep.lines) do
        if yy > y + h - 30 then break end
        local _, hh = KT:para(lx, yy, lw, l, "body", { c = SC.cream })
        yy = yy + max(15, hh + 4)
      end
    elseif on or n.log then
      KT:t(lx, y + h - 16, on and "The combat log is recording. After the raid, your assistant can read it." or "This night was logged. Your assistant can read it.", "foot", { w = lw })
    end
  end

  function CO.DrawPage()
    drawCoach(14, TOP, 390, BOT - TOP)
    ns.Kit.DrawPanel(414, TOP, W - 428, BOT - TOP)
  end
  ----------------------------------------------------------------------
  -- Events (own frame)
  ----------------------------------------------------------------------
  local ev = CreateFrame("Frame")
  ev:SetScript("OnEvent", function(_, e, ...)
    if e == "PLAYER_ENTERING_WORLD" or e == "ZONE_CHANGED_NEW_AREA" then
      local f = ns.safe("coach zone", CO.Zone)
      if C_Timer and C_Timer.After then C_Timer.After(1, f) else f() end
    elseif e == "ENCOUNTER_START" then ns.safe("coach pull", onStart)(...)
    elseif e == "ENCOUNTER_END" then ns.safe("coach pull end", onEnd)(...)
    elseif e == "PLAYER_DEAD" then ns.safe("coach death", onDead)()
    elseif e == "READY_CHECK" then ns.safe("coach ready", CO.Alert)("ready check", true)
    elseif e == "MERCHANT_SHOW" then atMerchant = true; lastM = GetMoney and GetMoney(); lastRepair = repairCost()
    elseif e == "MERCHANT_CLOSED" then atMerchant = false
    elseif e == "UPDATE_INVENTORY_DURABILITY" then if atMerchant then ns.safe("coach repair", onMerchantMoney)() end
    elseif e == "PLAYER_MONEY" then if atMerchant then ns.safe("coach money", onMerchantMoney)() end
    end
  end)
  for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ENCOUNTER_START", "ENCOUNTER_END", "PLAYER_DEAD", "READY_CHECK", "MERCHANT_SHOW", "MERCHANT_CLOSED", "PLAYER_MONEY", "UPDATE_INVENTORY_DURABILITY" }) do
    pcall(ev.RegisterEvent, ev, e)
  end

  SLASH_CLAUDECOACH1 = "/coach"
  SlashCmdList.CLAUDECOACH = ns.safe("coach slash", function(msg)
    msg = (msg or ""):lower()
    if msg == "log" or msg == "log on" then local c = cdb(); if c then c.autolog = true end; CO.SetLogging(true, "by hand", true)
    elseif msg == "log off" then local c = cdb(); if c then c.autolog = false end; CO.SetLogging(false, "by hand", true)
    elseif msg == "check" then local _, miss = CO.Ready(); if #miss == 0 then say("raid kit complete.") else say("missing " .. table.concat(miss, ", ")) end
    elseif msg == "alert" then local c = cdb(); if c then c.alert = not c.alert; say("alerts " .. (c.alert and "on" or "off")) end
    elseif msg == "buffs" then say(table.concat(CO.Auras(), ", "))
    else LG.Toggle("raid") end
  end)
end

------------------------------------------------------------------------
-- The raid kit: consumables, food, enchants, and whether to buy now or wait.
--   * One choice of set (main / off) and tier (bis / budget), saved in ui.kitSpec and ui.kitTier. The Raid page, the
--     Goals page and the Loot tab all read it through ns.Kit.
--   * The lists come from ClaudeCompanionNotes.kit (by role) or from your class pack or Profile.lua.
--     The limits come from the prices your own Desk scans have seen: buy at or under the cheapest quarter of the last
--     7 days, else wait for that price. No scans yet = no limit, and the row just shows the price.
--   * Prices: the Desk's own scan, else Auctionator's; the newest one wins.
--   * After every full pass of the Desk, and after an Auctionator scan, the calls go to chat and the page redraws.
-- Nothing here runs in combat, and the only timer runs while the auction house is open.
------------------------------------------------------------------------
do
  local K = {}
  ns.Kit = K
  LG.Kit = K
  local OLD_PRICE = 12 * 3600        -- an older price gets no firm call
  local OLD_LIMIT = 3 * DAY          -- older limits are flagged
  local SMALL = 2000                 -- waiting that saves under 20s is not worth it
  local SPEC_NAME = setmetatable({}, { __index = function(_, k) return ns.P.Name(k) end })
  local TIER_NAME = { bis = "BiS", budget = "Budget" }
  K.SPEC_NAME, K.TIER_NAME = SPEC_NAME, TIER_NAME

  local function say(msg) print("|cffd97757Raid Kit|r: " .. msg) end
  local function uidb() local d = ns.db; if type(d) ~= "table" then return {} end; d.ui = d.ui or {}; return d.ui end
  local function data() local n = ClaudeCompanionNotes; return type(n) == "table" and type(n.kit) == "table" and n.kit or nil end
  K.Data = data

  ---------------------------------------------------------------- the choice
  -- until you pick one yourself, it follows the set you wear
  function K.Spec()
    local v = uidb().kitSpec
    if not ns.P.HasOff() then return "main" end
    if v == "main" or v == "off" then return v end
    local ok, off = pcall(ns.OffSetOn)
    return ok and off and "off" or "main"
  end
  -- a field of one of your two specs: Profile.lua first, then the class pack (Class_*.lua), else nil
  function K.Of(spec, field)
    local sp = ns.P.Spec(spec)
    if not sp then return nil end
    local mine = type(ns.P.Data().specs) == "table" and ns.P.Data().specs[spec]
    if type(mine) == "table" and mine[field] ~= nil then return mine[field] end
    local pack = ns.P.Pack()
    pack = pack and type(pack.specs) == "table" and pack.specs[sp.name]
    return pack and pack[field] or nil
  end
  function K.Tier() return uidb().kitTier == "budget" and "budget" or "bis" end
  function K.Set(spec, tier)
    local u = uidb()
    if spec then u.kitSpec = spec end
    if tier then u.kitTier = tier end
    ui.pwscroll = 0
    K.memo = nil
    if K.Watch then pcall(K.Watch) end           -- the next scan prices the new list
    if LG.Redraw then LG.Redraw() end
    if ns.Goals and ns.Goals.RedrawPage and ns.Goals.PageShown and ns.Goals.PageShown() then pcall(ns.Goals.RedrawPage) end
    if ns.RedrawPanel then pcall(ns.RedrawPanel, true) end
  end
  function K.Title() return SPEC_NAME[K.Spec()] .. ", " .. TIER_NAME[K.Tier()] end

  -- "raiding tonight" is good until 6 AM: then it switches itself off
  local function nightKey() return date("%Y-%m-%d", now() - 6 * 3600) end
  function K.Tonight() return uidb().kitNight == nightKey() end
  function K.SetTonight(on) 
    uidb().kitNight = on and nightKey() or nil
    K.memo = nil
    LG.Redraw()
    if ns.SignalUpdate then pcall(ns.SignalUpdate) end
    if ns.RedrawPanel then pcall(ns.RedrawPanel, true) end
  end

  ---------------------------------------------------------------- prices and limits
  -- the limit of an item: a list in Notes.lua (kit.limits) if there is one, else worked out from your own Desk scans:
  -- the cheapest quarter of the lowest prices seen in the last 7 days. Fewer than 8 looks give no limit.
  local own, ownKey = {}, nil
  local function limits(id)
    local d = data()
    local l = d and type(d.limits) == "table" and d.limits[id]
    if type(l) == "table" then return l end
    local D = ns.Desk
    if not (D and D.HistOf) then return nil end
    local key = tostring(D.passes)
    if key ~= ownKey then own, ownKey = {}, key end
    if own[id] == nil then
      own[id] = false
      local ok, h = pcall(D.HistOf, id)
      local v, sum = {}, 0
      for _, e in ipairs(ok and type(h) == "table" and h or {}) do
        if e.low and e.t and e.t >= now() - 7 * DAY then v[#v + 1] = e.low; sum = sum + e.low end
      end
      if #v >= 8 then
        table.sort(v)
        own[id] = { lim = v[math.ceil(#v / 4)], lo = v[1], avg = floor(sum / #v + 0.5) }
      end
    end
    return own[id] or nil
  end
  function K.LimitAge() local d = data(); local t = d and tonumber(d.limT) or 0; return t > 0 and now() - t or nil end

  local function lastScanT()
    local S = ClaudeCompanionScans
    local L2 = type(S) == "table" and type(S.scans) == "table" and S.scans
    local s = L2 and L2[#L2]
    return s and tonumber(s.t) or nil
  end
  -- what `need` units cost each on the auction house right now: the Desk's listings, cheapest first
  local function walk(rows, need)
    local left, cost, got = max(1, need), 0, 0
    for i = 1, #rows, 3 do
      local p, q, mine = tonumber(rows[i]), tonumber(rows[i + 1]) or 0, tonumber(rows[i + 2]) or 0
      local take = min(left, q - mine)
      if p and take > 0 then cost = cost + p * take; got = got + take; left = left - take end
      if left <= 0 then break end
    end
    if got == 0 then return nil end
    return floor(cost / got + 0.5)
  end
  -- price each, when it was read, where from ("scan", "Auctionator", "PC")
  function K.Price(id, need)
    local p, t, src
    local D = ns.Desk
    if D then
      local d = type(D.data) == "table" and D.data[id]
      if type(d) == "table" and type(d.rows) == "table" then
        local v = walk(d.rows, need or 1)
        if v then p, t, src = v, tonumber(d.t) or now(), "scan" end
      end
      if not p and D.HistOf then
        local ok, h = pcall(D.HistOf, id)
        local last = ok and type(h) == "table" and h[#h]
        if type(last) == "table" and last.low and last.t then p, t, src = last.low, last.t, "scan" end
      end
    end
    if ns.AHPrice then
      local ok, ap, age = pcall(ns.AHPrice, id)
      if ok and ap and tonumber(age) then
        -- Auctionator only knows the day: use the scan the addon logged when that is today's, else count a day back
        local st = lastScanT()
        local at = (age == 0 and st and now() - st < DAY) and st or now() - max(age, 0.6) * DAY
        if not t or at > t + 600 then p, t, src = ap, at, "Auctionator" end
      end
    end
    local l = limits(id)
    if l and l.p and l.t and (not t or l.t > t + 600) then p, t, src = l.p, l.t, "PC" end
    return p, t, src
  end

  -- one row of the list, worked out: which of the equal items to buy, how many are missing, and the call
  function K.Row(it, tonight)
    local r = { it = it, have = 0 }
    for _, id in ipairs(it.ids or {}) do r.have = r.have + held(id) end
    r.need = max(0, (it.want or 1) - r.have)
    for _, id in ipairs(it.ids or {}) do
      local p, t, src = K.Price(id, r.need)
      if p and (not r.p or p < r.p) then r.id, r.p, r.t, r.src = id, p, t, src end
    end
    r.id = r.id or (it.ids and it.ids[1])
    local d = data()
    r.name = (d and d.names and d.names[r.id]) or nameIcon(r.id)
    -- the equal items share one buff, so the cheapest limit of them is the one to wait for
    for _, id in ipairs(it.ids or {}) do
      local l = limits(id)
      if l and l.lim and (not r.lim or l.lim < r.lim) then r.lim, r.avg, r.lo = l.lim, l.avg, l.lo end
    end
    -- the morning plan's own buy limit wins when it is higher: two pages must not disagree on one item
    local N = ClaudeCompanionNotes
    local ds = N and type(N.desk) == "table" and type(N.desk.set) == "table" and r.id and N.desk.set[r.id]
    if type(ds) == "table" and type(ds.buy) == "number" and ds.buy > 0 and r.lim and ds.buy > r.lim then r.lim, r.plan = ds.buy, true end
    local age = r.t and now() - r.t or nil
    r.age = age
    if r.need == 0 then r.call = "HAVE"
    elseif it.farm then r.call = "FARM"
    elseif not r.p then r.call = "SCAN"; r.why = "No price seen yet. Open the auction house and let the scan finish."
    else
      r.cost = r.p * r.need
      local save = r.lim and (r.p - r.lim) * r.need or 0
      if tonight then r.call = "BUY"; r.why = "You raid tonight, so there is no time to wait."
      elseif age > OLD_PRICE then r.call = "SCAN"; r.why = "This price is " .. K.Ago(age) .. " old. Scan before you decide."
      elseif not r.lim then r.call = "PRICE"; r.why = "Too few looks at the auction house yet to say whether this is cheap. A few more visits with the Desk scanning and it can."
      elseif r.p <= r.lim then r.call = "BUY"; r.why = r.plan and "It is under today's plan limit (/plan)." or "It is in the cheapest quarter of the last 7 days."
      elseif save < SMALL then r.call = "BUY"; r.why = "Waiting would save only " .. plain(money(save)) .. "."
      elseif r.plan then r.call = "WAIT"; r.why = "Today's plan (/plan) buys it at or under " .. plain(money(r.lim)) .. "."
      else r.call = "WAIT"; r.why = "It has been at or under " .. plain(money(r.lim)) .. " a quarter of the last 7 days. Waiting would save about " .. plain(money(save)) .. "." end
    end
    return r
  end
  function K.Ago(s)
    s = max(0, s or 0)
    if s < 90 * 60 then return max(1, floor(s / 60 + 0.5)) .. " min" end
    if s < 2 * DAY then return floor(s / 3600 + 0.5) .. " h" end
    return floor(s / DAY + 0.5) .. " days"
  end

  -- how far the next raid night is stocked: for the small panel
  function K.Ready()
    local m, n = K.Rows(), 0
    for _, r in ipairs(m.rows) do if r.call == "HAVE" then n = n + 1 end end
    return { ready = n, total = #m.rows, buy = m.buy, wait = m.wait, nBuy = m.nBuy, nScan = m.nScan }
  end
  function K.List(spec, tier)
    local d = data()
    spec, tier = spec or K.Spec(), tier or K.Tier()
    local L2 = K.Of(spec, "consumables")
    local sp = ns.P.Spec(spec)
    if type(L2) ~= "table" then L2 = d and type(d.lists) == "table" and sp and d.lists[sp.kit] end
    return type(L2) == "table" and L2[tier] or {}
  end
  -- the whole list with totals; kept for 5 seconds so a redraw of three pages does the work once
  function K.Rows()
    local key = K.Spec() .. K.Tier() .. tostring(K.Tonight()) .. tostring(ns.Desk and ns.Desk.passes)
    local m = K.memo
    if m and m.key == key and now() - m.t < 5 then return m end
    m = { key = key, t = now(), rows = {}, buy = 0, wait = 0, nBuy = 0, nWait = 0, nScan = 0, nPrice = 0, full = 0 }
    for _, it in ipairs(K.List()) do
      local r = K.Row(it, K.Tonight())
      m.rows[#m.rows + 1] = r
      if r.p and not it.farm then m.full = m.full + r.p * (it.want or 1) end
      if r.call == "BUY" then m.buy = m.buy + (r.cost or 0); m.nBuy = m.nBuy + 1
      elseif r.call == "WAIT" then m.wait = m.wait + (r.cost or 0); m.nWait = m.nWait + 1
      elseif r.call == "PRICE" then m.nPrice = m.nPrice + 1
      elseif r.call == "SCAN" and not it.opt then m.nScan = m.nScan + 1 end
    end
    K.memo = m
    return m
  end

  ---------------------------------------------------------------- what the Goals page and the Loot tab use
  -- the enchants of one spec and tier: { inv, slot, name, eid, note, mats }
  function K.Enchants(spec, tier)
    spec, tier = spec or K.Spec(), tier or K.Tier()
    local d = data()
    local out = {}
    for _, e in ipairs(K.Of(spec, "enchants") or {}) do
      if (tier == "bis" and e.budget ~= "only") or (tier == "budget" and e.budget) then out[#out + 1] = e end
    end
    return out
  end
  function K.MatCost(e)
    if type(e.mats) ~= "table" or #e.mats == 0 then return nil end
    local c = 0
    for _, m in ipairs(e.mats) do
      local p = K.Price(m[1], m[2])
      if not p then return nil end
      c = c + p * m[2]
    end
    return c
  end
  -- the enchant number on a piece of one set
  function K.EnchantOn(spec, inv)
    local ok, link = pcall(ns.SpecLink, spec, inv)
    if not ok or type(link) ~= "string" then return nil, false end
    local n = tonumber(link:match("item:%d+:(%d*)") or "")
    return n and n > 0 and n or nil, true
  end
  local function raidDrop(src)
    src = tostring(src or "")
    return (src:find("Hyjal Summit", 1, true) or src:find("Barrow Deeps", 1, true) or src:find("Tier 1", 1, true) or src:find("Watchers, Exalted", 1, true)) and true or false
  end
  -- the Goals page's gear slots for the chosen spec and tier. Budget = nothing that drops in a raid; a raid piece you
  -- already wear still counts as done.
  function K.Slots(slots)
    local d = data()
    if not d then return slots end
    local spec, tier = K.Spec(), K.Tier()
    local base = K.Of(spec, "slots") or slots
    local budget = K.Of(spec, "budget")
    if tier == "bis" then return base end
    local out = {}
    for _, sl in ipairs(base or {}) do
      local n = { s = sl.s, inv = sl.inv, prio = sl.prio, nogain = sl.nogain, bis = {}, alts = {}, over = {} }
      local function put(o) if raidDrop(o[3]) then n.over[#n.over + 1] = o elseif #n.bis < #(sl.inv or {}) then n.bis[#n.bis + 1] = o else n.alts[#n.alts + 1] = o end end
      for _, o in ipairs(sl.bis or {}) do put(o) end
      for _, o in ipairs(sl.alts or {}) do put(o) end
      if budget then for _, o in ipairs(budget[sl.s] or {}) do
        local seen
        for _, L2 in ipairs({ n.bis, n.alts }) do for _, x in ipairs(L2) do if x[1] == o[1] then seen = true end end end
        if not seen then put(o) end
      end end
      out[#out + 1] = n
    end
    return out
  end
  -- a goal as the chosen spec and tier sees it (enchants, consumables, Reals); any other goal comes back untouched
  function K.Goal(g)
    local d = data()
    if not d or type(g) ~= "table" then return g end
    local over
    if g.id == "GEAR-ENCH" then
      local list = {}
      for _, e in ipairs(K.Enchants()) do
        local c = K.MatCost(e)
        list[#list + 1] = { e.inv, e.slot, e.name, e.eid, e.note .. (c and (". Materials about " .. plain(money(c))) or "") }
      end
      over = { list = list, spec = K.Spec(), t = "Enchants (" .. K.Title() .. ")", why = "The enchants listed for " .. SPEC_NAME[K.Spec()] .. (K.Tier() == "budget" and ", with the cheap one where the best costs many times more." or ".") .. " Switch the spec or BiS and Budget at the top right.",
        tips = { "Judged on your " .. SPEC_NAME[K.Spec()] .. " set, also while you wear the other one.", "Enchant the pieces you will keep; a slot loses its tick when you swap in a new item." } }
    elseif g.id == "CONS" then
      local list = {}
      for _, r in ipairs(K.Rows().rows) do
        local it = r.it
        local names = {}
        for i, id in ipairs(it.ids) do names[i] = d.names and d.names[id] or tostring(id) end
        local how = it.farm
        if r.call == "BUY" then how = "Buy now at " .. plain(money(r.p)) .. " each. " .. (r.why or "")
        elseif r.call == "WAIT" then how = "Wait: " .. plain(money(r.p)) .. " each now, buy at " .. plain(money(r.lim)) .. "."
        elseif r.call == "SCAN" or r.call == "PRICE" then how = r.why end
        list[#list + 1] = { names = names, items = it.ids, want = it.want, effect = it.cat .. ": " .. tostring(it.eff), how = how }
      end
      over = { list = list, t = "Raid consumables (" .. K.Title() .. ")", why = "One raid night for " .. SPEC_NAME[K.Spec()] .. ". The Raid page (/kit) has the prices and says buy now or wait.",
        tips = { d.stack, "The amounts are a guess at one raid night. They count your bags and bank." } }
    elseif g.id == "CUR-REALS" and K.Of(K.Spec(), "reals") then
      over = { buy = K.Of(K.Spec(), "reals") }
    end
    if not over then return g end
    return setmetatable(over, { __index = g })
  end
  -- the chase list sections of the Loot tab for the chosen spec and tier
  function K.Chase(c)
    local d = data()
    local spec, tier = K.Spec(), K.Tier()
    local mine = K.Of(spec, "chase")
    if type(mine) ~= "table" then return c or {} end
    local s = mine[tier] or mine.bis
    if not s then return {} end
    return { { t = SPEC_NAME[spec]:upper() .. (tier == "budget" and mine.budget and ", WITHOUT RAIDS" or ""), note = s.note, items = s.items } }
  end

  ---------------------------------------------------------------- the panel on the Raid page
  local CHIP = { BUY = { "buy", "BUY" }, WAIT = { "wait", "WAIT" }, HAVE = { "done", "HAVE" }, FARM = { "hold", "FARM IT" }, SCAN = { "info", "SCAN FIRST" }, PRICE = { "info", "NO LIMIT YET" } }

  local function rowTip(tt, r)
    local it = r.it
    tt:AddLine(r.name)
    tt:AddLine(it.cat .. ": " .. tostring(it.eff), 1, 1, 1, true)
    if it.dps and it.dps > 0 then tt:AddLine("About +" .. it.dps .. " DPS on top of the rest of the kit, in a simulation of one geared set. Yours will differ.", 0.3, 0.9, 0.3, true) end
    if it.note then tt:AddLine(it.note, 0.72, 0.62, 0.95, true) end
    if it.farm then tt:AddLine(it.farm, 0.85, 0.85, 0.85, true) end
    if #it.ids > 1 then
      local d, t = data(), {}
      for _, id in ipairs(it.ids) do local p = K.Price(id, r.need); t[#t + 1] = (d.names[id] or id) .. (p and (" " .. plain(money(p))) or "") end
      tt:AddLine("Same buff: " .. table.concat(t, ", "), 0.85, 0.85, 0.85, true)
    end
    tt:AddLine(" ")
    tt:AddLine("You have " .. r.have .. " of " .. it.want .. " for one raid night.", 1, 1, 1)
    if r.p then tt:AddLine("Price " .. plain(money(r.p)) .. " each, " .. K.Ago(r.age) .. " old (" .. (r.src == "PC" and "the price list" or r.src == "scan" and "the Desk's scan" or "Auctionator's scan") .. ").", 1, 1, 1, true) end
    if r.lim then tt:AddLine("Last 7 days: low " .. plain(money(r.lo)) .. ", average " .. plain(money(r.avg)) .. ". Buy at or under " .. plain(money(r.lim)) .. ".", 1, 1, 1, true) end
    if r.why then tt:AddLine(r.why, 1, 0.82, 0.2, true) end
    if it.opt then tt:AddLine("Optional.", 0.6, 0.6, 0.6) end
    tt:AddLine("Click: search it at the auction house. You buy it yourself.", 0.5, 0.5, 0.52)
  end

  local function drawKit(x, y, w, h, lx, top)
    local m = K.Rows()
    if #m.rows == 0 then
      KT:empty(lx, top + 10, w - 28, "No kit list in this version of the notes", nil, "lock")
      return
    end
    -- the answer first
    local iw = w - 28
    local stocked = m.nBuy == 0 and m.nWait == 0 and m.nScan == 0 and m.nPrice == 0
    if m.nBuy > 0 then
      KT:hero(lx, top, iw, 52, { pulse = true })
      KT:badge(lx + 12, top + 16, "bolt", true, 20)
      KT:t(lx + 42, top + 14, "BUY NOW, " .. m.nBuy .. (m.nBuy == 1 and " ITEM" or " ITEMS"), "cap", { c = SC.storm })
      KT:t(lx + 42, top + 34, money(m.buy), "bigS", { c = SC.cream })
    else
      KT:card(lx, top, iw, 52, stocked and "ready" or "wait")
      KT:glyph(stocked and "check" or "hourglass", lx + 14, top + 16, 20, stocked and SC.ready or SC.ember)
      KT:t(lx + 46, top + 26, stocked and "You are stocked for a raid night" or (m.nScan > 0 and "Open the auction house for fresh prices") or m.nPrice > 0 and "Prices only: too few scans to judge them" or "Nothing worth buying yet", "hero")
    end
    local rx = lx + iw - 12
    if m.nWait > 0 then
      local f = KT:t(rx, top + 16, money(m.wait), "numB", { align = "RIGHT" })
      KT:chip(rx - S.Width(f) - 6, top + 8, "WAIT ON " .. m.nWait, "wait", { right = true })
    end
    KT:t(rx, top + 37, SH.ash .. "a full raid night|r  " .. money(m.full), "num", { align = "RIGHT" })
    top = top + 60
    local per = 38
    local bottom = y + h - 6
    local room = floor((bottom - top) / per)
    local first = max(0, min(ui.pwscroll or 0, max(0, #m.rows - room)))
    ui.pwscroll = first
    local cHave, cPrice, cChip = x + w - 232, x + w - 122, x + w - 22
    for i = first + 1, min(#m.rows, first + room) do
      local r = m.rows[i]
      local it = r.it
      local yy = top + (i - first - 1) * per
      KT:zebra(lx - 8, yy, w - 24, per, i)
      local _, q, ic = item(r.id, r.name)
      local dim = r.call == "HAVE" or it.opt
      KT:icon(lx, yy + 4, 30, ic, { q = q, dim = r.call == "HAVE" })
      KT:t(lx + 40, yy + 12, dim and (SH.ash .. r.name .. "|r") or S.QName(r.name, q), "name", { w = cHave - 48 - lx - 40 })
      KT:t(lx + 40, yy + 27, SH.steel .. it.cat .. "|r  " .. tostring(it.eff), "foot", { w = cHave - 48 - lx - 40 })
      KT:t(cHave, yy + 12, (r.need == 0 and C.green or C.white) .. r.have .. "|r" .. C.label .. "/" .. it.want .. "|r", "num", { align = "RIGHT" })
      KT:progress(cHave - 38, yy + 23, 38, 7, r.have / max(1, it.want))
      if r.p and not it.farm then num(cPrice, yy + 12, money(r.p)) end
      if it.dps and it.dps > 0 then KT:t(cPrice, yy + 27, C.green .. "+" .. it.dps .. "|r DPS", "foot", { align = "RIGHT" }) end
      local ch = CHIP[r.call]
      local under = r.call == "WAIT" or r.call == "BUY"
      KT:chip(cChip, yy + (under and 4 or 11), ch[2], ch[1], { w = 78, right = true })
      if r.call == "WAIT" then KT:t(cChip, yy + 28, "for " .. money(r.lim), "numS", { align = "RIGHT", c = SC.ash })
      elseif r.call == "BUY" then KT:t(cChip, yy + 28, r.need .. " for " .. money(r.cost), "numS", { align = "RIGHT", c = SC.ash }) end
      KT:hit(lx - 8, yy, w - 24, per - 1, function()
        -- with the auction house open, look the item up in Auctionator
        local api = Auctionator and Auctionator.API and Auctionator.API.v1
        if ns.Desk and ns.Desk.open and api and api.MultiSearchExact then pcall(api.MultiSearchExact, "ClaudeCompanion", { r.name }) end
      end, function(tt) rowTip(tt, r) end)
    end
    KT:scroll(x + w - 9, top, bottom - top, first, room, #m.rows)
    -- how fresh the prices are, and that there is more below
    local newest, oldest
    for _, r in ipairs(m.rows) do if r.age and r.need > 0 and not r.it.farm then newest = min(newest or r.age, r.age); oldest = max(oldest or r.age, r.age) end end
    local la = K.LimitAge()
    local foot = oldest and ("Prices " .. K.Ago(newest) .. (oldest - newest > 5400 and (" to " .. K.Ago(oldest)) or "") .. " old") or "No prices yet"
    if la and la > OLD_LIMIT then foot = foot .. ". " .. C.red .. "The buy limits are " .. K.Ago(la) .. " old|r" end
    LG._draw.hint(foot .. ". Hover a row for why. With the auction house open, click a row to look it up." .. (#m.rows > room and ("  Scroll: " .. (first + 1) .. " to " .. min(#m.rows, first + room) .. " of " .. #m.rows) or ""))
  end
  -- buy once: enchants, and gear from the auction house (field `once` of a spec)
  local function onceRows()
    local spec, tier = K.Spec(), K.Tier()
    local out = {}
    local sp = ns.P.Spec(spec)
    local d = data()
    for _, e in ipairs(K.Enchants()) do
      local on = K.EnchantOn(spec, e.inv)
      out[#out + 1] = { n = e.slot .. ": " .. e.name, cost = K.MatCost(e), have = on and true or false, note = e.note .. "." .. (#(e.mats or {}) > 0 and " The price is the materials at the auction house; an enchanter puts it on." or ""), tag = (#(e.mats or {}) == 0) and "quest" or nil }
    end
    if tier == "bis" then
      for _, g in ipairs(K.Of(spec, "once") or {}) do
        local up
        if ns.Gear and ns.Gear.Upgrade then local ok, u = pcall(ns.Gear.Upgrade, g[1]); up = ok and type(u) == "table" and type(u[spec]) == "table" and u[spec].d or nil end
        if not up or up > 0 then
          out[#out + 1] = { n = g[2], gain = up and ("+" .. up), cost = K.Price(g[1]), have = held(g[1]) > 0, note = g[4] .. (up and " The gain is worked out from the item's stats and your stat weights, not from a sim." or ""), item = g[1] }
        end
      end
    end
    return out, sp.unit, d and d.asof
  end
  K.OnceRows = onceRows
  local function drawOnce(x, y, w, h, lx, top)
    local rows, unit, asof = onceRows()
    local g = GetMoney and GetMoney() or 0
    local iw = w - 28
    -- the first row your gold covers is the one to buy
    local hot
    for _, r in ipairs(rows) do if not hot and not r.have and r.cost and r.cost > 0 and r.cost <= g then hot = r end end
    if hot then
      KT:hero(lx, top, iw, 52, { pulse = true })
      KT:badge(lx + 12, top + 16, "bolt", true, 20)
      KT:t(lx + 42, top + 14, "BEST BUY YOU CAN AFFORD", "cap", { c = SC.storm })
      KT:t(lx + 42, top + 34, tostring(hot.n), "hero", { w = iw - 190 })
      KT:t(lx + iw - 12, top + 17, money(hot.cost), "numL", { align = "RIGHT" })
      if hot.gain then KT:t(lx + iw - 12, top + 37, C.green .. hot.gain .. "|r " .. unit, "body", { align = "RIGHT" }) end
    else
      KT:card(lx, top, iw, 52)
      KT:glyph("check", lx + 14, top + 16, 20, SC.ready)
      KT:t(lx + 46, top + 26, "Nothing here your gold covers right now", "hero")
    end
    top = top + 60
    local cG, cC = x + w - 122, x + w - 22
    KT:t(lx, top + 5, "ENCHANTS AND GEAR", "cap")
    colcap(cG, top + 5, "+" .. unit); colcap(cC, top + 5, "cost")
    KT:rect(lx - 6, top + 14, w - 24, 1, SC.hair, "ARTWORK", 0, 0.9)
    top = top + 17
    local per = 24
    local room = floor((y + h - 6 - top) / per)
    local first = max(0, min(ui.pwscroll or 0, max(0, #rows - room)))
    ui.pwscroll = first
    for i = first + 1, min(#rows, first + room) do
      local r = rows[i]
      local yy = top + (i - first - 1) * per
      local m = yy + per / 2
      KT:zebra(lx - 8, yy, w - 24, per, i)
      local can = not r.have and r.cost and r.cost > 0 and r.cost <= g
      if can then KT:rect(lx - 6, yy + 4, 3, per - 8, SC.ready, "ARTWORK", 2) end
      KT:glyph(r.have and "check" or "caret", lx + 1, m - 6, 12, r.have and SC.done or (can and SC.ready or SC.hair))
      KT:t(lx + 20, m, (r.have and SH.ash or SH.cream) .. tostring(r.n) .. "|r", "name", { w = cG - 60 - lx - 20 })
      if r.have then KT:chip(cG, m - 8, "DONE", "done", { right = true }) elseif r.gain then num(cG, m, C.green .. r.gain .. "|r") end
      num(cC, m, r.cost and r.cost > 0 and money(r.cost) or (C.label .. (r.tag or (r.cost and "free" or "?")) .. "|r"))
      KT:hit(lx - 8, yy, w - 24, per, nil, function(tt)
        tt:AddLine(tostring(r.n))
        if r.have then tt:AddLine("This slot is done.", 0.5, 0.9, 0.5) end
        if r.note then tt:AddLine(r.note, 0.85, 0.85, 0.85, true) end
      end)
    end
    KT:scroll(x + w - 9, top, y + h - 6 - top, first, room, #rows)
    LG._draw.hint("Green: your gold covers that row. " .. "Enchants show no number. Prices from the auction house.")
  end

  function K.DrawPanel(x, y, w, h)
    KT:pane(x, y, w, h)
    KT:bar(x + 1, y + 1, w - 2, "Raid shopping", { right = SH.sand .. "you have|r " .. money(GetMoney and GetMoney() or 0), rstyle = "numB" })
    local lx, ly = x + 14, y + 34
    local two = ns.P.Toggles()
    if two then KT:toggles(lx + 1, ly, two, K.Spec(), function(k) K.Set(k) end, { h = 22 }) else KT:t(lx + 2, ly + 11, ns.P.Name("main"), "name") end
    KT:toggles(x + w - 15, ly, { { "bis", "BiS" }, { "budget", "Budget" } }, K.Tier(), function(k) K.Set(nil, k) end, { right = true, h = 22 })
    ui.kview = ui.kview or "kit"
    ly = ly + 28
    KT:toggles(lx + 1, ly, { { "kit", "Consumables" }, { "once", "Buy once" } }, ui.kview, function(k) ui.kview = k; ui.pwscroll = 0; LG.Redraw() end, { h = 22 })
    if ui.kview ~= "once" then
      KT:toggles(x + w - 15, ly, { { "off", "No rush" }, { "on", "Raiding tonight" } }, K.Tonight() and "on" or "off", function(k) K.SetTonight(k == "on") end, { right = true, h = 22 })
    end
    if ui.kview == "once" then drawOnce(x, y, w, h, lx, ly + 34) else drawKit(x, y, w, h, lx, ly + 34) end
  end
  ---------------------------------------------------------------- the ready check of the Raid Coach
  function K.CoachKit()
    local L2 = K.List()
    if #L2 == 0 then return nil end
    local budget = K.Tier() == "budget"
    local flask = { k = "flask", label = "Flask", need = not budget, any = { "flask", "supreme power", "distilled wisdom", "chromatic resistance", "natural accuracy", "natural aggression", "natural precision", "natural swiftness" } }
    local food = { k = "food", label = "Food buff", need = true, any = { "well fed", "nourished", "tea", "smoothie", "squid", "hachee" } }
    local imbue = { k = "imbue", label = "Weapon oil or imbue", need = true, weapon = true }
    local crit = { k = "crit", label = "Crit elixir", need = true, any = { "mongoose", "grizzly", "sages", "whale", "of the owl" } }
    local mana = { k = "mana", label = "Mageblood", need = false, any = { "mageblood", "mana regeneration" } }
    local role = ns.P.Spec(K.Spec()).role
    local list = { flask, food }
    local function put(...) for _, r in ipairs({ ... }) do list[#list + 1] = r end end
    if role == "healer" then put({ k = "heal", label = "Healing elixir", need = true, any = { "cleric" } }, crit, mana, imbue)
    elseif role == "caster" then put({ k = "sp", label = "Arcane elixir", need = true, any = { "arcane elixir", "greater arcane" } }, crit, mana, imbue)
    elseif role == "tank" then
      put({ k = "arm", label = "Armor elixir", need = true, any = { "phalanx", "superior defense", "greater armor" } }, { k = "hp", label = "Health elixir", need = false, any = { "fortitude", "phalanx" } }, imbue)
    elseif role == "ranged" then put(crit, mana)
    else put(crit, { k = "str", label = "Strength elixir", need = false, any = { "elixir of the giants", "elixir of giants", "greater strength", "ogre strength", "juju power" } }, imbue) end
    if ns.P.Class() == "SHAMAN" then
      if role == "melee" then put({ k = "sp", label = "Arcane elixir", need = true, any = { "arcane elixir", "greater arcane" } }, mana) end
      put({ k = "shield", label = "Lightning or Water Shield", need = false, any = { "lightning shield", "water shield" } })
    end
    return list
  end

  ---------------------------------------------------------------- the scans
  -- the kit of the chosen spec goes on the Desk's watch list as "watch only", so every scan prices it
  function K.Watch()
    local d, D, N = data(), ns.Desk, ClaudeCompanionNotes
    if not (d and D and D.BuildWatch) then return 0 end
    N.desk = type(N.desk) == "table" and N.desk or {}
    N.desk.set = type(N.desk.set) == "table" and N.desk.set or {}
    local set, added = N.desk.set, 0
    for id, s in pairs(set) do if type(s) == "table" and s.kit then set[id] = nil end end
    pcall(D.BuildWatch)
    -- only the list you look at: every item more is about half a second of scan
    for _, it in ipairs(K.List()) do
      if not it.farm then
        for _, id in ipairs(it.ids) do
          if not (D.watching and D.watching[id]) then
            if type(set[id]) == "table" then set[id].n = set[id].n or d.names[id]
            else set[id] = { n = d.names[id], tier = "C", why = "Raid kit (/kit). Watch only.", kit = true } end
            added = added + 1
          end
        end
      end
    end
    if added > 0 then pcall(D.BuildWatch) end
    return added
  end

  -- the calls in chat: what to buy now, what to wait for
  function K.Report(force)
    K.memo = nil
    local m = K.Rows()
    if #m.rows == 0 then return end
    local buy, wait, sig = {}, {}, {}
    for _, r in ipairs(m.rows) do
      sig[#sig + 1] = r.call .. r.need
      if r.call == "BUY" then buy[#buy + 1] = r.need .. " " .. r.name .. " at " .. ns.Coins(r.p)
      elseif r.call == "WAIT" then wait[#wait + 1] = r.name .. " (" .. ns.Coins(r.p) .. ", wait for " .. ns.Coins(r.lim) .. ")" end
    end
    local key = K.Spec() .. K.Tier() .. table.concat(sig, ",")
    if not force and K.lastSig == key then return end
    K.lastSig = key
    if #buy == 0 and #wait == 0 then
      say(K.Title() .. ": " .. (m.nScan > 0 and "no fresh price for " .. m.nScan .. " items yet." or m.nPrice > 0 and "too few scans yet to call " .. m.nPrice .. " items cheap or dear." or "you are stocked for a raid night."))
      return
    end
    if #buy > 0 then say(K.Title() .. ", |cff9df59abuy now|r (" .. ns.Coins(m.buy) .. "): " .. table.concat(buy, ", ") .. ".") end
    if #wait > 0 then say((#buy == 0 and (K.Title() .. ", ") or "") .. "|cffffd76await|r: " .. table.concat(wait, ", ") .. ". /kit has the page.") end
  end

  local ticker, seenT, seenScan
  local function poll()
    if ns.Busy and ns.Busy() then return end
    local D = ns.Desk
    local t, s = D and D.lastFullT, lastScanT()
    local fresh = (t and t ~= seenT and not D.passKind) or (s and s ~= seenScan)
    if not fresh then return end
    seenT, seenScan = t, s
    K.Report(false)
    if LG.Redraw then LG.Redraw() end
  end
  K.Poll = poll
  local function stop() if ticker then pcall(ticker.Cancel, ticker); ticker = nil end end
  local ev = CreateFrame("Frame")
  ev:SetScript("OnEvent", ns.safe("raid kit", function(_, e)
    if e == "AUCTION_HOUSE_SHOW" then
      K.lastSig = nil                               -- each visit gets its own report
      seenT, seenScan = ns.Desk and ns.Desk.lastFullT, lastScanT()
      K.Watch()
      stop()
      if C_Timer and C_Timer.NewTicker then ticker = C_Timer.NewTicker(2, ns.safe("raid kit poll", poll)) end
    elseif e == "AUCTION_HOUSE_CLOSED" then
      pcall(poll)
      stop()
    elseif e == "PLAYER_LOGIN" then K.Watch() end
  end))
  for _, e in ipairs({ "PLAYER_LOGIN", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do pcall(ev.RegisterEvent, ev, e) end

  SLASH_CLAUDEKIT1 = "/kit"
  SlashCmdList.CLAUDEKIT = ns.safe("kit slash", function(msg)
    msg = (msg or ""):lower()
    local spec
    for _, key in ipairs(ns.P.HasOff() and ns.P.Keys() or {}) do
      if msg:find(key, 1, true) or msg:find(ns.P.Name(key):lower(), 1, true) then spec = key end
    end
    local tier = (msg:find("bis") and "bis") or (msg:find("budget") and "budget") or nil
    if spec or tier then K.Set(spec, tier); K.Report(true); return end
    if msg:find("say") or msg:find("list") then K.Report(true); return end
    if msg:find("tonight") then K.SetTonight(not K.Tonight()); K.Report(true); return end
    ui.kview = "kit"
    LG.Toggle("raid")
  end)
end

------------------------------------------------------------------------
-- Redraw / open
------------------------------------------------------------------------
function LG.Redraw()
  if not F or not F:IsShown() then return end
  if ns.Busy and ns.Busy() then ns.Defer("ledger redraw", LG.Redraw); return end
  KT:reset()
  F.add:Hide()
  F.target:Hide()
  header()
  if ui.page == "stats" then drawStats()
  elseif ui.page == "trades" then drawTrades()
  elseif ui.page == "herbs" then LG.DrawHerbs()
  elseif ui.page == "alch" then LG.DrawAlch()
  elseif ui.page == "raid" then LG.Coach.DrawPage()
  else drawMarket() end
  KT:done()
  LG.dirty = false
end

function LG.OpenPage(page)
  if ns.Busy and ns.Busy() then print("|cffd97757Claude Companion|r: the Gold page opens after combat."); ns.Defer("ledger open", function() LG.OpenPage(page) end); return true end
  createWindow()
  if page then ui.page = page end
  if F:IsShown() then LG.Redraw() else F:Show() end
  return true
end

function LG.Toggle(page)
  createWindow()
  if F:IsShown() and (not page or ui.page == page) then F:Hide() else LG.OpenPage(page) end
end
LG._ui = ui

------------------------------------------------------------------------
-- Events (own frame; Core.lua is untouched)
------------------------------------------------------------------------
do
  local ev = CreateFrame("Frame")
  local mailOpen = false
  local function later(name, fn, delay)
    if ns.Busy and ns.Busy() then ns.Defer(name, fn); return end
    if C_Timer and C_Timer.After then C_Timer.After(delay or 0.3, ns.safe(name, fn)) else ns.safe(name, fn)() end
  end
  ev:SetScript("OnEvent", function(_, e)
    if e == "PLAYER_LOGIN" then
      later("ledger login", function()
        L()
        hookPosting()
        lastMoney = GetMoney and GetMoney()
        LG.Snapshot(true)
        if C_Timer and C_Timer.NewTicker then
          C_Timer.NewTicker(600, function()
            if ns.Busy and ns.Busy() then return end
            pcall(LG.Snapshot)
            pcall(LG.RecordPrices)
          end)
        end
      end, 6)
    elseif e == "MAIL_SHOW" then mailOpen = true; LG._sawMail = false; later("ledger mail", LG.ScanMail, 0.8)
    elseif e == "MAIL_INBOX_UPDATE" then if mailOpen then later("ledger mail", LG.ScanMail, 0.3) end
    elseif e == "MAIL_CLOSED" then mailOpen = false; later("ledger mail redraw", LG.Redraw, 0.2)
    elseif e == "PLAYER_MONEY" then
      ns.safe("ledger money", onMoney)()
      later("ledger snapshot", function() LG.Snapshot(); if F and F:IsShown() and ui.page ~= "market" then LG.Redraw() end end, 1)
    elseif e == "GET_ITEM_INFO_RECEIVED" then
      if F and F:IsShown() and not LG._infoPending then
        LG._infoPending = true
        later("ledger iteminfo", function() LG._infoPending = false; LG.Redraw() end, 0.5)
      end
    elseif e == "AUCTION_HOUSE_SHOW" then hookPosting()
    elseif e == "AUCTION_HOUSE_CLOSED" then later("ledger prices", function() LG.RecordPrices(); LG.Snapshot(true) end, 2)
    end
  end)
  for _, e in ipairs({ "PLAYER_LOGIN", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED", "PLAYER_MONEY", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "GET_ITEM_INFO_RECEIVED" }) do
    pcall(ev.RegisterEvent, ev, e)
  end
end

SLASH_CLAUDELEDGER1 = "/ccgold"
SlashCmdList.CLAUDELEDGER = function() ns.safe("ledger slash", LG.Toggle)("stats") end
SLASH_CLAUDEMARKET1 = "/ccmarket"
SlashCmdList.CLAUDEMARKET = function() ns.safe("market slash", LG.Toggle)("market") end

------------------------------------------------------------------------
-- THE FARM BOOK: farming as a measured business. This logs every
-- gather (node, place, time, yield, bonus Black Lotus), cuts the gathers into laps, and prices each lap
-- with the freshest price there is (the Desk's live ladder, then Auctionator, then the daily average).
--   * A small panel shows the lap while you farm: clock, haul, gold an hour, Black Lotus, the next stop.
--   * Gold an hour is shown twice: as picked, and "lotus-even" (your Black Lotus luck replaced by your average
--     rate), because one lap had 6 flowers and the next 2.
--   * Each kind of node gets a value a minute (its haul over the time it took to reach it), so the panel can
--     say which nodes are worth the detour.
--   * Your loop is redrawn from your own picks once three laps exist in a zone (before that: farmLoops in Profile.lua, if any).
--   * Before the evening peak it tells you when to head back so the haul posts into it.
-- Saved in ClaudeCompanionDB.farm (g = gathers as text lines, laps = one table each).
-- Nothing heavy runs on a timer: the panel's 1 s update sets a few strings; stats and the loop are rebuilt only
-- when a lap ends, when the details open, or on /farm loop, and never in combat.
------------------------------------------------------------------------
local function initFarm()
  local F = {}
  ns.Farm = F
  local floor, max, min, abs, sqrt = math.floor, math.max, math.min, math.abs, math.sqrt
  local FARM_V = "0.28.0"
  local LOTUS = 13468
  local CUT = 0.95
  local CFG = {
    idleEnd = 600,        -- a lap ends after 10 minutes with no pick
    keepG = 4000,         -- gathers kept in the save
    pendWait = 8,         -- seconds between the gather cast and its loot window
    gapCap = 180,         -- longer than this between two picks is travel or a break, not "time for this node"
    reach = 2.0,          -- map % to count a loop stop as reached
    cell = 1.6,           -- map % grid for grouping your picks into spots
    lotusPrior = 0.02, lotusPriorPicks = 150,   -- 2% bonus rate until your own picks say otherwise
    minLapPicks = 4,
  }

  -- a loop to follow in a zone until three laps of your own replace it: ["Zone name"] = { { x, y }, ... } in map percent
  local GUIDE = ns.P.Data().farmLoops or {}

  local function now() return time() end
  local function plain(v)
    if v == nil then return nil end
    if issecretvalue then local ok, s = pcall(issecretvalue, v); if ok and s then return nil end end
    if type(v) == "number" then return v end
    if type(v) ~= "string" then return nil end
    return v
  end
  local function busy() return ns.Busy and ns.Busy() end

  local function store()
    local db = ns.db
    if type(db) ~= "table" then return nil end
    local s = db.farm
    if type(s) ~= "table" then s = {}; db.farm = s end
    s.v = FARM_V
    s.gcols = "t|char|kind|mapID|zone|x|y|node|objEntry|items id*qty,...|net copper at pick time|lap id|subzone|worldX|worldY"
    s.g = type(s.g) == "table" and s.g or {}
    s.laps = type(s.laps) == "table" and s.laps or {}
    s.hud = type(s.hud) == "table" and s.hud or {}
    s.loops = type(s.loops) == "table" and s.loops or {}
    return s
  end
  F.Store = store

  local function charKey()
    local n = UnitName and UnitName("player")
    return plain(n) or "?"
  end

  ---------------------------------------------------------------- money and prices
  local function coins(c)
    if ns.Coins then return ns.Coins(c) end
    return floor((c or 0) / 100 + 0.5) / 100 .. "g"
  end
  local function gold1(c)   -- 12345678 -> "1234.6g"
    c = c or 0
    local g = c / 10000
    if abs(g) >= 100 then return floor(g + 0.5) .. "g" end
    if abs(g) >= 1 then return ("%.1fg"):format(g) end
    return floor(c / 100 + 0.5) .. "s"
  end
  F.Gold = gold1

  local priceMemo, priceMemoAt = {}, 0
  -- price each (copper, before the cut) and where it came from: live = the Desk's ladder in the last 6 hours,
  -- ah = Auctionator's last scan, daily = Umbral's daily average baked into MarketData.lua, vendor
  local function price(id)
    if not id then return nil end
    local t = GetTime and GetTime() or 0
    if t - priceMemoAt > 20 then priceMemo, priceMemoAt = {}, t end
    local m = priceMemo[id]
    if m then return m[1], m[2] end
    local p, src
    local D = ns.Desk
    if D and D.HistOf then
      local ok, h = pcall(D.HistOf, id)
      local last = ok and type(h) == "table" and h[#h]
      if last and last.low and last.t and now() - last.t < 6 * 3600 then p, src = last.low, "live" end
    end
    if not p and ns.AHPrice then
      local ok, ap, agev = pcall(ns.AHPrice, id)
      if ok and ap and ((agev or 0) <= 2) then p, src = ap, "ah" end
    end
    if not p then
      local md = ClaudeCompanionMarketData and ClaudeCompanionMarketData.items and ClaudeCompanionMarketData.items[tostring(id)]
      if type(md) == "table" then p = tonumber(md.minp) or tonumber(md.mkt); src = p and "daily" or nil end
    end
    if not p and ns.AHPrice then
      local ok, ap = pcall(ns.AHPrice, id)
      if ok and ap then p, src = ap, "ah old" end
    end
    if not p and GetItemInfo then
      local ok, _, _, _, _, _, _, _, _, _, _, sell = pcall(GetItemInfo, id)
      if ok and tonumber(sell) and sell > 0 then p, src = sell / CUT, "vendor" end
    end
    priceMemo[id] = { p, src }
    return p, src
  end
  F.Price = price
  local function net(id, q) local p = price(id); return p and floor(p * CUT * (q or 1) + 0.5) or 0 end

  local nameMemo = {}
  local function itemName(id)
    if nameMemo[id] then return nameMemo[id] end
    local n
    if C_Item and C_Item.GetItemNameByID then local ok, v = pcall(C_Item.GetItemNameByID, id); if ok then n = plain(v) end end
    if not n and GetItemInfo then local ok, v = pcall(GetItemInfo, id); if ok then n = plain(v) end end
    if not n then
      local md = ClaudeCompanionMarketData and ClaudeCompanionMarketData.items and ClaudeCompanionMarketData.items[tostring(id)]
      n = type(md) == "table" and md.n or nil
    end
    if n then nameMemo[id] = n end
    return n or ("item " .. id)
  end
  F.ItemName = itemName

  -- 7 = trade goods; 9 herb, 7 metal and stone, 6 leather
  local function classOf(id)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not fn then return nil end
    local ok, _, _, _, _, _, cls, sub = pcall(fn, id)
    if ok then return tonumber(cls), tonumber(sub) end
  end

  ---------------------------------------------------------------- where am I
  local function position()
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
    local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
    if not ok or not map then return nil end
    local x, y
    if C_Map.GetPlayerMapPosition then
      local ok2, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")
      if ok2 and pos and pos.GetXY then
        local ok3, a, b = pcall(pos.GetXY, pos)
        if ok3 and a and b and (a > 0 or b > 0) then x, y = floor(a * 10000 + 0.5) / 100, floor(b * 10000 + 0.5) / 100 end
      end
    end
    return map, x, y
  end
  local worldSize = {}
  -- world position in yards (the game's UnitPosition), used to learn a map's size when the client has no
  -- C_Map.GetMapWorldSize: yards per map % from pairs of picks
  local function worldPos()
    if not UnitPosition then return nil end
    local ok, wy, wx = pcall(UnitPosition, "player")
    if ok and tonumber(wx) and tonumber(wy) then return floor(wx * 10 + 0.5) / 10, floor(wy * 10 + 0.5) / 10 end
  end
  local calib, lastW = {}, {}
  local function calibrate(map, x, y, wx, wy)
    local p = lastW[map]
    lastW[map] = { x, y, wx, wy }
    if not p then return end
    local dx, dy, dwx, dwy = abs(x - p[1]), abs(y - p[2]), abs(wx - p[3]), abs(wy - p[4])
    local c = calib[map] or { 0, 0, 0, 0 }
    calib[map] = c
    if dx > 2 then c[1], c[2] = c[1] + dwx, c[2] + dx end
    if dy > 2 then c[3], c[4] = c[3] + dwy, c[4] + dy end
  end
  local function yardsPerPct(map)    -- yards per 1% of map width and height
    local w = map and worldSize[map]
    if w == nil and map and C_Map and C_Map.GetMapWorldSize then
      local ok, a, b = pcall(C_Map.GetMapWorldSize, map)
      w = (ok and tonumber(a) and a > 0) and { a / 100, (tonumber(b) or a) / 100 } or false
      worldSize[map] = w
    end
    if not w and map and calib[map] then
      local c = calib[map]
      if c[2] > 20 and c[4] > 20 then return { c[1] / c[2], c[3] / c[4] } end
      if c[2] > 20 then return { c[1] / c[2], c[1] / c[2] * 0.67 } end
    end
    return w or nil
  end
  local function dist(map, x1, y1, x2, y2)     -- yards when the map size is known, else map % (x 10 as a rough guess)
    local w = yardsPerPct(map)
    local dx, dy = (x2 - x1), (y2 - y1)
    if w then dx, dy = dx * w[1], dy * w[2] else dx, dy = dx * 10, dy * 10 end
    return sqrt(dx * dx + dy * dy)
  end
  local function zoneName()
    local z = GetRealZoneText and GetRealZoneText()
    z = plain(z)
    if not z or z == "" then z = plain(GetZoneText and GetZoneText()) end
    return z or "?"
  end
  local function resting()
    if not IsResting then return false end
    local ok, r = pcall(IsResting)
    return ok and r and true or false
  end

  ---------------------------------------------------------------- the gather log
  -- gather spells by name (the client's spell ids are not known for sure); kind from the name
  local KINDS = { ["herb gathering"] = "herb", ["herbalism"] = "herb", ["mining"] = "mine", ["skinning"] = "skin" }
  local spellKind = {}
  local function kindOfSpell(spellID)
    if not spellID then return nil end
    local k = spellKind[spellID]
    if k ~= nil then return k or nil end
    local n
    if C_Spell and C_Spell.GetSpellName then local ok, v = pcall(C_Spell.GetSpellName, spellID); if ok then n = plain(v) end end
    if not n and C_Spell and C_Spell.GetSpellInfo then
      local ok, v = pcall(C_Spell.GetSpellInfo, spellID)
      if ok and type(v) == "table" then n = plain(v.name) end
    end
    if not n and GetSpellInfo then local ok, v = pcall(GetSpellInfo, spellID); if ok then n = plain(v) end end
    k = n and KINDS[n:lower()] or false
    spellKind[spellID] = k
    return k or nil
  end
  F._KindOfSpell = kindOfSpell

  local pend            -- { kind, target, t, ok }
  local lastLootKey, lastLootAt = nil, -100
  F.cur = nil            -- the open lap

  local function itemsText(items)
    local ids = {}
    for id in pairs(items) do ids[#ids + 1] = id end
    table.sort(ids)
    local out = {}
    for _, id in ipairs(ids) do out[#out + 1] = id .. "*" .. items[id] end
    return table.concat(out, ",")
  end
  local function parseItems(txt)
    local t = {}
    for id, q in tostring(txt or ""):gmatch("(%d+)%*(%d+)") do t[tonumber(id)] = (t[tonumber(id)] or 0) + tonumber(q) end
    return t
  end
  F.ParseItems = parseItems

  local openLap, closeLap   -- defined below

  local function recordGather(kind, node, entry, items, how)
    local s = store()
    if not s then return end
    local map, x, y = position()
    local zone = zoneName()
    local sub = plain(GetSubZoneText and GetSubZoneText()) or ""
    local t = now()
    local v = 0
    for id, q in pairs(items) do v = v + net(id, q) end
    local lap = F.cur
    if lap and lap.zone ~= zone then closeLap("left zone", t) lap = nil end
    if not lap then lap = openLap(zone, map, kind, t) end
    local wx, wy = worldPos()
    if x and wx then calibrate(map, x, y, wx, wy) end
    local line = table.concat({ t, charKey(), kind, map or "", zone, x or "", y or "", ((node or ""):gsub("|", "/")),
      entry or "", itemsText(items), v, lap.id, (sub:gsub("|", "/")), wx or "", wy or "" }, "|")
    s.g[#s.g + 1] = line
    while #s.g > CFG.keepG do table.remove(s.g, 1) end
    -- the open lap
    lap.picks = lap.picks + 1
    for id, q in pairs(items) do lap.items[id] = (lap.items[id] or 0) + q end
    lap.v = lap.v + v
    if items[LOTUS] then lap.lotus = lap.lotus + items[LOTUS]; lap.lotusPicks = (lap.lotusPicks or 0) + 1 end
    if x and lap.lx then lap.path = (lap.path or 0) + dist(map, lap.lx, lap.ly, x, y) end
    if x then lap.lx, lap.ly = x, y end
    lap.last = t
    if lap.picks == 3 and s.hud.auto ~= false and F.ShowHud and not (F.HudShown and F.HudShown()) then pcall(F.ShowHud, true) end
    lap.how = lap.how or {}
    lap.how[how] = (lap.how[how] or 0) + 1
    F.lastPick = { t = t, node = node, v = v, items = items, x = x, y = y }
    if F.OnPick then pcall(F.OnPick, x, y, map) end
    F.dirty = true
    if not F.saidFirst then
      F.saidFirst = true
      local parts = {}
      for id, q in pairs(items) do parts[#parts + 1] = itemName(id) .. " x" .. q end
      print(("|cffd97757Farm|r: logging your picks. First: %s from %s, %s. /farm shows the lap."):format(table.concat(parts, ", "), node or "?", gold1(v)))
    end
    if items[LOTUS] then
      print(("|cffd97757Claude Companion|r: |cff6fd36bBlack Lotus x%d|r from %s. That is %s after the cut."):format(items[LOTUS], node or "a node", gold1(net(LOTUS, items[LOTUS]))))
    end
  end
  F._Record = recordGather

  -- reads the open loot window; returns true when it was a gather
  local function readLoot()
    if not GetNumLootItems then return end
    local okN, nn = pcall(GetNumLootItems)
    local n = okN and tonumber(nn) or 0
    if n <= 0 then return end
    local items, src, any, allGather = {}, nil, false, true
    local gt = GetTime()
    for i = 1, n do
      local link = GetLootSlotLink and select(2, pcall(GetLootSlotLink, i))
      link = plain(link)
      local id = link and tonumber(link:match("item:(%d+)"))
      if id then
        local q = 1
        if GetLootSlotInfo then
          local ok, _, _, qq = pcall(GetLootSlotInfo, i)
          if ok and tonumber(qq) and qq > 0 then q = qq end
        end
        items[id] = (items[id] or 0) + q
        any = true
        local cls, sub = classOf(id)
        if not (cls == 7 and (sub == 9 or sub == 7 or sub == 6)) and id ~= LOTUS then allGather = false end
      end
      if not src and GetLootSourceInfo then
        local ok, g = pcall(GetLootSourceInfo, i)
        if ok then src = plain(g) end
      end
    end
    if not any then return end
    -- the same window fires LOOT_READY and LOOT_OPENED
    local key = (src or "") .. ":" .. itemsText(items)
    if key == lastLootKey and gt - lastLootAt < 3 then return true end
    local isObj = src and src:find("^GameObject") ~= nil
    local kind, node
    if pend and gt - pend.t < CFG.pendWait then kind, node = pend.kind, pend.target end
    local how = "loot"
    -- no known gather cast: a node (or, with no source at all, a window of nothing but herbs or ore) still counts,
    -- and the spell that was cast is kept in farm.diag so its name can be added
    if not kind and allGather and (isObj or not src) and not busy() then
      kind, how = "herb", isObj and "node" or "guess"
      for id in pairs(items) do local _, sub = classOf(id); if sub == 7 then kind = "mine" end end
      local s = store()
      if s then
        local lc = F.lastCast
        local nm
        if lc and GetTime() - lc.t < CFG.pendWait then
          local okN, v = pcall(function() return (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(lc.id)) or (GetSpellInfo and GetSpellInfo(lc.id)) end)
          nm = okN and plain(v) or nil
        end
        s.diag = { t = now(), how = how, spell = lc and lc.id, spellName = nm, src = src }
      end
    end
    if not kind then return end
    if kind == "skin" and isObj then return end
    lastLootKey, lastLootAt = key, gt
    local entry = isObj and src:match("^GameObject%-%d+%-%d+%-%d+%-%d+%-(%d+)") or nil
    if not node or node == "" then
      local best, bq = nil, -1
      for id, q in pairs(items) do if id ~= LOTUS and q > bq then best, bq = id, q end end
      node = best and itemName(best) or "?"
    end
    pend = nil
    recordGather(kind, node, entry, items, how)
    return true
  end
  F._ReadLoot = readLoot

  -- fallback when no loot window was readable: the loot lines in chat during the cast's window
  local chatItems
  local function onChatLoot(msg)
    if not (pend and pend.ok) then return end
    msg = plain(msg)
    if not msg then return end
    if not (msg:find("^You receive") or msg:find("^You create")) then return end
    local id = tonumber(msg:match("item:(%d+)"))
    if not id then return end
    local q = tonumber(msg:match("|rx(%d+)")) or tonumber(msg:match("x(%d+)%.?$")) or 1
    chatItems = chatItems or {}
    chatItems[id] = (chatItems[id] or 0) + q
  end
  local function settleChat(p)
    if pend ~= p then chatItems = nil return end    -- the loot window took it
    local items = chatItems
    chatItems, pend = nil, nil
    if items and next(items) then recordGather(p.kind, p.target, nil, items, "chat") end
  end

  ---------------------------------------------------------------- laps
  local zoneIn, zoneInAt, restOffAt, wasResting = nil, 0, 0, nil
  F._Z = function() return zoneIn, zoneInAt, restOffAt end

  openLap = function(zone, map, kind, t)
    local s = store()
    -- the clock starts when you arrived: entering the zone or leaving town, if that was in the last 15 minutes
    local t0 = t - 30
    if zoneIn == zone and zoneInAt > 0 and t - zoneInAt <= 1200 then t0 = zoneInAt end
    if restOffAt > 0 and t - restOffAt <= 1200 and restOffAt < t0 then t0 = restOffAt end
    local lap = { id = ("%d%s"):format(t, charKey():sub(1, 3)), char = charKey(), zone = zone, map = map, kind = kind,
      t0 = t0, tz = (zoneIn == zone) and zoneInAt or nil, tr = restOffAt > 0 and restOffAt or nil,
      first = t, picks = 0, items = {}, v = 0, lotus = 0, path = 0 }
    F.cur = lap
    if s then s.cur = lap end
    F.navReset = true
    return lap
  end

  closeLap = function(why, t)
    local lap = F.cur
    if not lap then return end
    F.cur = nil
    local s = store()
    if s then s.cur = nil end
    t = t or now()
    lap.t1 = min(t, (lap.last or t) + 60)
    if why == "back in town" or why == "hearth" or why == "flight" then lap.t1 = t end
    lap.why = why
    local rec = { id = lap.id, char = lap.char, zone = lap.zone, map = lap.map, kind = lap.kind, t0 = lap.t0, t1 = lap.t1,
      first = lap.first, last = lap.last, picks = lap.picks, items = itemsText(lap.items), v = lap.v, lotus = lap.lotus,
      path = floor(lap.path or 0), why = why, tz = lap.tz, tr = lap.tr, how = lap.how }
    if lap.picks < CFG.minLapPicks then rec.short = 1 end
    if s then s.laps[#s.laps + 1] = rec; while #s.laps > 400 do table.remove(s.laps, 1) end end
    F.statsDirty = true
    if not rec.short then
      local hrs = max(1 / 60, (rec.t1 - rec.t0) / 3600)
      local st = F.Stats and F.Stats()
      local z = st and st.zones[rec.zone]
      local even = F.LotusEven and F.LotusEven(rec) or rec.v
      print(("|cffd97757Claude Companion|r: lap done in %s, %d min, %d picks: |cfff2c14e%s|r (%s an hour; %s an hour at your usual Black Lotus luck).%s")
        :format(rec.zone, floor((rec.t1 - rec.t0) / 60 + 0.5), rec.picks, gold1(rec.v), gold1(rec.v / hrs), gold1(even / hrs),
          (z and z.n > 1) and (" Your average here: " .. gold1(z.gph) .. " an hour over " .. z.n .. " laps.") or ""))
      if C_Timer and C_Timer.After then
        C_Timer.After(2, function() if not busy() and F.BuildLoop then pcall(F.BuildLoop, rec.zone) end end)
      end
    end
    F.dirty = true
  end
  F.CloseLap = closeLap

  ---------------------------------------------------------------- stats (built on demand, cached)
  local function parseG(line)
    local f = {}
    for v in (line .. "|"):gmatch("([^|]*)|") do f[#f + 1] = v end
    if #f < 11 then return nil end
    return { t = tonumber(f[1]), char = f[2], kind = f[3], map = tonumber(f[4]), zone = f[5], x = tonumber(f[6]), y = tonumber(f[7]),
      node = f[8], entry = tonumber(f[9]), items = parseItems(f[10]), v = tonumber(f[11]) or 0, lap = f[12], sub = f[13] }
  end
  F.ParseG = parseG

  local statsCache
  function F.Stats(force)
    if statsCache and not F.statsDirty and not force then return statsCache end
    local s = store()
    if not s then return nil end
    local st = { zones = {}, nodes = {}, lotus = 0, lotusPicks = 0, picks = 0, built = now() }
    -- per kind of node: value now, seconds it took (gap from the previous pick in the same lap), Black Lotus
    local prev
    for _, line in ipairs(s.g) do
      local g = parseG(line)
      if g and g.t then
        local nd = st.nodes[g.node]
        if not nd then nd = { name = g.node, picks = 0, vNow = 0, secs = 0, timed = 0, lotus = 0, items = {}, zones = {} }; st.nodes[g.node] = nd end
        nd.picks = nd.picks + 1
        nd.zones[g.zone] = true
        for id, q in pairs(g.items) do
          if id == LOTUS and g.node ~= "Black Lotus" then nd.lotus = nd.lotus + q else nd.vNow = nd.vNow + net(id, q) end
          nd.items[id] = (nd.items[id] or 0) + q
        end
        if g.kind == "herb" and g.node ~= "Black Lotus" then
          st.picks = st.picks + 1
          if g.items[LOTUS] then st.lotus = st.lotus + g.items[LOTUS]; st.lotusPicks = st.lotusPicks + 1 end
        end
        if prev and prev.lap == g.lap and g.t - prev.t > 0 and g.t - prev.t <= CFG.gapCap then
          nd.secs = nd.secs + (g.t - prev.t); nd.timed = nd.timed + 1
        end
        prev = g
      end
    end
    -- the bonus rate, pulled toward 2% until there are enough picks
    st.lotusRate = (st.lotus + CFG.lotusPrior * CFG.lotusPriorPicks) / (st.picks + CFG.lotusPriorPicks)
    local lotusNet = net(LOTUS, 1)
    st.lotusNet = lotusNet
    local list = {}
    for _, nd in pairs(st.nodes) do
      nd.vPick = nd.picks > 0 and nd.vNow / nd.picks or 0
      nd.vPickEven = nd.vPick + ((nd.name ~= "Black Lotus") and st.lotusRate * lotusNet or 0)
      nd.secPick = nd.timed > 0 and nd.secs / nd.timed or nil
      nd.perMin = nd.secPick and nd.vPickEven / (nd.secPick / 60) or nil
      list[#list + 1] = nd
    end
    table.sort(list, function(a, b) return (a.perMin or -1) > (b.perMin or -1) end)
    st.nodeList = list
    -- the node kinds worth skipping: a third or less of the average gold a minute, on 10 picks or more
    local tv, ts = 0, 0
    for _, nd in ipairs(list) do if nd.secPick then tv = tv + nd.vPickEven * nd.timed; ts = ts + nd.secs end end
    st.avgPerMin = ts > 0 and tv / (ts / 60) or nil
    st.skip = {}
    if st.avgPerMin then
      for _, nd in ipairs(list) do
        if nd.perMin and nd.timed >= 10 and nd.name ~= "Black Lotus" and nd.perMin <= st.avgPerMin / 3 then st.skip[#st.skip + 1] = nd end
      end
    end
    -- per zone, from the laps
    for _, l in ipairs(s.laps) do
      if not l.short and l.t1 and l.t0 and l.t1 - l.t0 >= 900 then
        local z = st.zones[l.zone]
        if not z then z = { zone = l.zone, n = 0, secs = 0, v = 0, vEven = 0, best = 0, picks = 0, laps = {} }; st.zones[l.zone] = z end
        local secs = (l.tb or l.t1) - l.t0
        local hrs = secs / 3600
        local even = l.v
        if not l.seed then even = l.v - (l.lotus or 0) * lotusNet + (l.picks or 0) * st.lotusRate * lotusNet end
        z.n = z.n + 1; z.secs = z.secs + secs; z.v = z.v + l.v; z.vEven = z.vEven + even; z.picks = z.picks + (l.picks or 0)
        z.best = max(z.best, l.v / hrs)
        z.laps[#z.laps + 1] = l
        z.measured = (z.measured or 0) + (l.seed and 0 or 1)
      end
    end
    -- minutes from the end of a lap to town (median), for the "head back" time
    local backs = {}
    for _, l in ipairs(s.laps) do if l.tb and l.t1 and l.tb > l.t1 then backs[#backs + 1] = (l.tb - l.t1) / 60 end end
    table.sort(backs)
    if #backs > 0 then st.backMin = max(2, floor(backs[floor((#backs + 1) / 2)] + 0.5)) end
    for _, z in pairs(st.zones) do
      z.gph = z.v / max(1 / 60, z.secs / 3600)
      z.gphEven = z.vEven / max(1 / 60, z.secs / 3600)
      z.min = z.secs / max(1, z.n) / 60
    end
    -- the farm's own books: today and the last 7 days, from the laps the addon timed
    local okD, d = pcall(date, "*t")
    local dayStart = now() - ((okD and type(d) == "table") and (d.hour * 3600 + d.min * 60 + d.sec) or 0)
    st.today, st.week = { v = 0, secs = 0, n = 0 }, { v = 0, secs = 0, n = 0 }
    for _, l in ipairs(s.laps) do
      if not l.seed and l.t1 and l.t0 and l.t1 > l.t0 and (l.picks or 0) > 0 then
        local secs = (l.tb or l.t1) - l.t0
        if l.t0 >= now() - 7 * 86400 then st.week.v, st.week.secs, st.week.n = st.week.v + l.v, st.week.secs + secs, st.week.n + 1 end
        if l.t0 >= dayStart then st.today.v, st.today.secs, st.today.n = st.today.v + l.v, st.today.secs + secs, st.today.n + 1 end
      end
    end
    statsCache = st
    F.statsDirty = false
    return st
  end
  function F.LotusEven(l)
    local st = F.Stats()
    if not st or l.seed then return l.v end
    return l.v - (l.lotus or 0) * st.lotusNet + (l.picks or 0) * st.lotusRate * st.lotusNet
  end

  ---------------------------------------------------------------- the loop, from your own picks
  -- Groups the picks in a zone into spots, keeps the spots that paid on more than one lap, orders them as a
  -- closed loop (nearest neighbour, then 2-opt), then drops spots whose detour pays less than half the loop's
  -- gold per yard. Under three laps in the zone the guide's loop is used.
  function F.BuildLoop(zone)
    local s = store()
    if not s or busy() then return nil end
    local laps, lapSet = 0, {}
    for _, l in ipairs(s.laps) do if l.zone == zone and not l.short and not l.seed then laps = laps + 1; lapSet[l.id] = true end end
    -- the zone's main map: a cave or a building can report its own map, whose coordinates do not match
    local mapN, map = {}, nil
    for _, line in ipairs(s.g) do
      local g = parseG(line)
      if g and g.zone == zone and g.map and lapSet[g.lap] then mapN[g.map] = (mapN[g.map] or 0) + 1 end
    end
    local bestN = 0
    for m, n in pairs(mapN) do if n > bestN then map, bestN = m, n end end
    local cells = {}
    for _, line in ipairs(s.g) do
      local g = parseG(line)
      if g and g.zone == zone and g.x and lapSet[g.lap] and g.kind ~= "skin" and g.map == map then
        local cx, cy = floor(g.x / CFG.cell), floor(g.y / CFG.cell)
        local k = cx .. ":" .. cy
        local c = cells[k]
        if not c then c = { sx = 0, sy = 0, n = 0, v = 0, laps = {}, nl = 0, names = {} }; cells[k] = c end
        c.sx, c.sy, c.n = c.sx + g.x, c.sy + g.y, c.n + 1
        local v = 0
        for id, q in pairs(g.items) do if id ~= LOTUS then v = v + net(id, q) end end
        c.v = c.v + v
        if not c.laps[g.lap] then c.laps[g.lap] = true; c.nl = c.nl + 1 end
        c.names[g.node] = (c.names[g.node] or 0) + 1
      end
    end
    if laps < 3 then
      s.loops[zone] = nil
      return nil
    end
    -- one spot can straddle two grid cells: merge cells whose centres are under 2.4% apart
    local cl = {}
    for _, c in pairs(cells) do c.cx, c.cy = c.sx / c.n, c.sy / c.n; cl[#cl + 1] = c end
    local merged = true
    while merged do
      merged = false
      for i = 1, #cl do
        for j = i + 1, #cl do
          local a, b = cl[i], cl[j]
          if abs(a.cx - b.cx) < 2.4 and abs(a.cy - b.cy) < 2.4 and (a.cx - b.cx) ^ 2 + (a.cy - b.cy) ^ 2 < 2.4 ^ 2 then
            a.sx, a.sy, a.n, a.v = a.sx + b.sx, a.sy + b.sy, a.n + b.n, a.v + b.v
            for k in pairs(b.laps) do if not a.laps[k] then a.laps[k] = true; a.nl = a.nl + 1 end end
            for nm, n in pairs(b.names) do a.names[nm] = (a.names[nm] or 0) + n end
            a.cx, a.cy = a.sx / a.n, a.sy / a.n
            table.remove(cl, j)
            merged = true
            break
          end
        end
        if merged then break end
      end
    end
    cells = cl
    local pts = {}
    for _, c in pairs(cells) do
      if c.nl >= 2 or c.n >= 3 then
        local top, tn = nil, 0
        for nm, n in pairs(c.names) do if n > tn then top, tn = nm, n end end
        pts[#pts + 1] = { x = floor(c.sx / c.n * 10 + 0.5) / 10, y = floor(c.sy / c.n * 10 + 0.5) / 10, v = c.v / laps, n = c.n, nl = c.nl, name = top }
      end
    end
    if #pts < 4 then return nil end
    table.sort(pts, function(a, b) return a.v > b.v end)
    while #pts > 45 do table.remove(pts) end
    local function d(a, b) return dist(map, a.x, a.y, b.x, b.y) end
    local function tour(list)
      local out, used = { list[1] }, { [1] = true }
      for _ = 2, #list do
        local last, bi, bd = out[#out], nil, math.huge
        for j = 2, #list do if not used[j] then local dd = d(last, list[j]); if dd < bd then bi, bd = j, dd end end end
        used[bi] = true; out[#out + 1] = list[bi]
      end
      -- 2-opt on the closed loop
      local n, improved, rounds = #out, true, 0
      while improved and rounds < 30 do
        improved, rounds = false, rounds + 1
        for i = 1, n - 2 do
          for j = i + 2, n do
            local a, b, c, e = out[i], out[i + 1], out[j], out[(j % n) + 1]
            if e ~= a and d(a, c) + d(b, e) < d(a, b) + d(c, e) - 0.01 then
              local lo, hi = i + 1, j
              while lo < hi do out[lo], out[hi] = out[hi], out[lo]; lo, hi = lo + 1, hi - 1 end
              improved = true
            end
          end
        end
      end
      return out
    end
    local loop = tour(pts)
    local dropped = {}
    for _ = 1, 10 do
      local n = #loop
      if n <= 5 then break end
      local total, vsum = 0, 0
      for i = 1, n do total = total + d(loop[i], loop[(i % n) + 1]); vsum = vsum + loop[i].v end
      local perYd = vsum / max(1, total)
      local worst, wr = nil, math.huge
      for i = 1, n do
        local p, a, b = loop[i], loop[((i - 2) % n) + 1], loop[(i % n) + 1]
        local saved = d(a, p) + d(p, b) - d(a, b)
        local r = saved > 1 and (p.v / saved) / perYd or math.huge
        if r < wr then worst, wr = i, r end
      end
      if not worst or wr >= 0.5 then break end
      dropped[#dropped + 1] = table.remove(loop, worst)
    end
    local total, vsum = 0, 0
    for i = 1, #loop do total = total + d(loop[i], loop[(i % #loop) + 1]); vsum = vsum + loop[i].v end
    local rec = { built = now(), laps = laps, map = map, yards = floor(total), v = floor(vsum), pts = {}, dropped = {} }
    for _, p in ipairs(loop) do rec.pts[#rec.pts + 1] = { p.x, p.y, floor(p.v), p.name, p.nl } end
    for _, p in ipairs(dropped) do rec.dropped[#rec.dropped + 1] = { p.x, p.y, floor(p.v), p.name } end
    s.loops[zone] = rec
    F.navReset = true
    return rec
  end

  local function loopFor(zone)
    local s = store()
    local own = s and s.loops[zone]
    if own and own.pts and #own.pts >= 4 then return own.pts, "yours" end
    local g = GUIDE[zone]
    if g then return g, "guide" end
  end
  F.LoopFor = loopFor

  ---------------------------------------------------------------- navigation: the next stop on the loop
  local nav = { i = nil, zone = nil, uid = nil }
  local function setArrow(p, zone, map)
    local s = store()
    if not (s and s.hud.arrow ~= false and TomTom and TomTom.AddWaypoint) then return end
    if nav.uid and TomTom.RemoveWaypoint then pcall(TomTom.RemoveWaypoint, TomTom, nav.uid) end
    local ok, uid = pcall(TomTom.AddWaypoint, TomTom, map, p[1] / 100, p[2] / 100, {
      title = "Farm stop " .. nav.i .. (p[4] and (": " .. p[4]) or ""), from = "ClaudeCompanion", persistent = false,
      minimap = true, world = true, crazy = true, silent = true })
    nav.uid = ok and uid or nil
  end
  local function navUpdate(x, y, map, picked)
    local lap = F.cur
    if not (lap and x) then return end
    local pts, src = loopFor(lap.zone)
    if not pts then nav.i = nil return end
    local s = store()
    local own = src == "yours" and s and s.loops[lap.zone]
    if own and own.map and map ~= own.map then return end      -- in a cave or building: keep the stop
    if F.navReset or nav.zone ~= lap.zone or not nav.i then
      F.navReset = false
      nav.zone = lap.zone
      -- start at the nearest stop, then go round in order
      local bi, bd = 1, math.huge
      for i, p in ipairs(pts) do local dd = dist(map, x, y, p[1], p[2]); if dd < bd then bi, bd = i, dd end end
      nav.i = bi
      setArrow(pts[bi], lap.zone, map)
    end
    local p = pts[nav.i]
    if not p then nav.i = 1 return end
    local w = yardsPerPct(map)
    local reach = w and (CFG.reach * w[1]) or (CFG.reach * 10)
    local near = dist(map, x, y, p[1], p[2]) <= reach
    -- a pick near a later stop means you skipped ahead
    if picked and not near then
      for k = 1, 3 do
        local j = ((nav.i + k - 1) % #pts) + 1
        local q = pts[j]
        if dist(map, x, y, q[1], q[2]) <= reach then nav.i = j; near = true; break end
      end
    end
    if near then
      nav.i = (nav.i % #pts) + 1
      setArrow(pts[nav.i], lap.zone, map)
    end
  end
  F.OnPick = function(x, y, map) navUpdate(x, y, map, true) end
  F.Nav = nav

  ---------------------------------------------------------------- the panel
  local P = {}
  local function etClock(t)   -- local clock text from Unix time
    local ok, v = pcall(date, "%I:%M %p", t)
    v = ok and v or "?"
    return (v:gsub("^0", ""))
  end
  local function localHM()
    local ok, d = pcall(date, "*t")
    if ok and type(d) == "table" then return d.hour, d.min end
    return 12, 0
  end

  -- "When to head back": the evening peak starts at Profile.lua `evening`; allow the trip back plus 5 min to post
  local function peakLine(lap)
    local h, m = localHM()
    local mins = h * 60 + m
    local haul = lap and lap.v or 0
    local back = 8
    local st = statsCache
    if st and st.backMin then back = st.backMin end
    local D = ns.Desk
    local from = D and D.PLAYBOOK and D.PLAYBOOK.peakFrom or 19.5
    local leaveAt = floor(from * 60) - back - 5
    if mins >= leaveAt - 135 and mins < leaveAt then
      local left = leaveAt - mins
      return ("|cfff2c14ePeak %s.|r Head back in %d min%s to post into it."):format(D and D.Clock and D.Clock(from) or "7:30 PM", left, left <= 15 and " |cffff8040(soon)|r" or "")
    elseif mins >= leaveAt and mins < 22 * 60 and haul >= 100000 then
      return "|cff6fd36bThe evening peak is on.|r Post the haul tonight: prices drift down day by day."
    end
  end

  local function hudLines()
    local lap = F.cur
    local s = store()
    local L = {}
    if lap then
      local t = now()
      local secs = max(60, t - lap.t0)
      local hrs = secs / 3600
      local st = F.Stats()
      local even = st and (lap.v - lap.lotus * st.lotusNet + lap.picks * st.lotusRate * st.lotusNet) or lap.v
      L[1] = ("|cfff2c14eFARM|r  %s  |cffe6e6e6%d:%02d|r  %d picks"):format(lap.zone, floor(secs / 3600), floor(secs / 60) % 60, lap.picks)
      L[2] = ("Haul |cfff2c14e%s|r   |cfff2c14e%s|r/h   lotus-even |cffc7c7cf%s|r/h"):format(gold1(lap.v), gold1(lap.v / hrs), gold1(even / hrs))
      -- the biggest items of the haul
      local list = {}
      for id, q in pairs(lap.items) do list[#list + 1] = { id = id, q = q, v = net(id, q) } end
      table.sort(list, function(a, b) return a.v > b.v end)
      local parts = {}
      for i = 1, min(4, #list) do
        local it = list[i]
        local nm = itemName(it.id):gsub("Mountain ", "")
        parts[#parts + 1] = (it.id == LOTUS and "|cff6fd36b" or "|cffc7c7cf") .. nm .. " " .. it.q .. "|r"
      end
      L[3] = #parts > 0 and table.concat(parts, "  ") or "|cff8c8c94Nothing picked yet.|r"
      local z = st and st.zones[lap.zone]
      if z and z.n > 0 then
        -- the average is door to door, so the lap gets the usual way home added before comparing
        local pace = lap.v / ((secs + ((st and st.backMin) or 8) * 60) / 3600)
        local col = pace >= z.gph and "|cff52d84f" or "|cffef5b5b"
        L[#L + 1] = ("Your average here %s/h over %d laps; this lap %s%s|r"):format(gold1(z.gph), z.n, col, pace >= z.gph and "ahead" or "behind")
      end
      local pts, src = loopFor(lap.zone)
      if pts and nav.i and pts[nav.i] then
        local p = pts[nav.i]
        local map, x, y = position()
        local dtxt = ""
        if x then dtxt = (" %d yd"):format(floor(dist(map, x, y, p[1], p[2]) / 10 + 0.5) * 10) end
        L[#L + 1] = ("Next |cffffffff%d,%d|r%s%s  |cff8c8c94(stop %d of %d, %s)|r"):format(floor(p[1] + 0.5), floor(p[2] + 0.5), p[4] and (" " .. p[4]) or "", dtxt, nav.i, #pts, src == "yours" and "your loop" or "guide's loop")
      end
      if st and st.skip and #st.skip > 0 and st.avgPerMin then
        local names = {}
        for i = 1, min(2, #st.skip) do names[#names + 1] = st.skip[i].name .. " " .. gold1(st.skip[i].perMin) .. "/min" end
        L[#L + 1] = ("|cffef5b5bSkip lone|r %s |cff8c8c94(your average %s/min; pick it only when it is on the way)|r"):format(table.concat(names, ", "), gold1(st.avgPerMin))
      end
      local pk = peakLine(lap)
      if pk then L[#L + 1] = pk end
    else
      local last
      for i = #s.laps, 1, -1 do if not s.laps[i].short then last = s.laps[i] break end end
      L[1] = "|cfff2c14eFARM|r  no lap running. Pick a herb to start one."
      if last then
        local hrs = max(1 / 60, (last.t1 - last.t0) / 3600)
        L[2] = ("Last lap: %s, %s, %d min, |cfff2c14e%s|r (%s/h)"):format(last.zone, etClock(last.t0), floor((last.t1 - last.t0) / 60 + 0.5), gold1(last.v), gold1(last.v / hrs))
      end
    end
    return L
  end
  F.HudLines = hudLines

  local function detailLines()
    local st = F.Stats(true)
    local s = store()
    local L = {}
    if not st then return L end
    local function book(name, b)
      if b.n == 0 then return ("%s: no laps yet"):format(name) end
      return ("%s: |cfff2c14e%s|r in %d laps, %d:%02d h, %s an hour"):format(name, gold1(b.v), b.n, floor(b.secs / 3600), floor(b.secs / 60) % 60, gold1(b.v / max(1 / 60, b.secs / 3600)))
    end
    L[#L + 1] = "|cfff2c14eTHE FARM'S BOOKS|r  " .. book("today", st.today) .. ".  " .. book("7 days", st.week)
    L[#L + 1] = "|cfff2c14eBY ZONE|r   (gold an hour door to door, laps of 15 min or more; lotus-even = your luck replaced by your average)"
    local zl = {}
    for _, z in pairs(st.zones) do zl[#zl + 1] = z end
    table.sort(zl, function(a, b) return a.gph > b.gph end)
    for _, z in ipairs(zl) do
      L[#L + 1] = ("  %s: |cfff2c14e%s|r/h, lotus-even %s/h, best %s/h, %d laps (%d timed by the addon), %d min a lap"):format(
        z.zone, gold1(z.gph), gold1(z.gphEven), gold1(z.best), z.n, z.measured or 0, floor(z.min + 0.5))
    end
    L[#L + 1] = ("|cfff2c14eBLACK LOTUS|r  %d from %d herb picks = 1 in %d (planning with %.1f%%), %s each after the cut"):format(
      st.lotus, st.picks, st.lotus > 0 and floor(st.picks / st.lotus + 0.5) or 0, st.lotusRate * 100, gold1(st.lotusNet))
    L[#L + 1] = "|cfff2c14eBY NODE|r   (value a pick at today's prices incl. your lotus rate, seconds to reach it, gold a minute)"
    local shown = 0
    for _, nd in ipairs(st.nodeList) do
      if nd.picks >= 3 and shown < 9 then
        shown = shown + 1
        L[#L + 1] = ("  %s: %s a pick, %s, |cfff2c14e%s|r/min, %d picks%s"):format(nd.name, gold1(nd.vPickEven),
          nd.secPick and (floor(nd.secPick + 0.5) .. " s") or "? s", nd.perMin and gold1(nd.perMin) or "?", nd.picks,
          nd.lotus > 0 and (", |cff6fd36b" .. nd.lotus .. " lotus|r") or "")
      end
    end
    if shown == 0 then L[#L + 1] = "  |cff8c8c94Fills in as you pick.|r" end
    local cur = F.cur
    local zone = cur and cur.zone or (zl[1] and zl[1].zone)
    local lp = zone and s.loops[zone]
    if lp then
      L[#L + 1] = ("|cfff2c14eYOUR LOOP|r %s: %d stops, %d yd, from %d laps; dropped %d spots that paid too little for the detour"):format(zone, #lp.pts, lp.yards, lp.laps, #lp.dropped)
    elseif zone then
      L[#L + 1] = ("|cfff2c14eLOOP|r %s: the guide's loop until 3 laps are logged here."):format(zone)
    end
    L[#L + 1] = "|cfff2c14eLAST LAPS|r"
    local n = 0
    for i = #s.laps, 1, -1 do
      local l = s.laps[i]
      if not l.short then
        n = n + 1
        if n > 6 then break end
        local hrs = max(1 / 60, (l.t1 - l.t0) / 3600)
        L[#L + 1] = ("  %s %s: %d min, %s picks, |cfff2c14e%s|r = %s/h%s%s"):format(etClock(l.t0), l.zone, floor((l.t1 - l.t0) / 60 + 0.5),
          l.picks and tostring(l.picks) or "?", gold1(l.v), gold1(l.v / hrs), (l.lotus or 0) > 0 and (", " .. l.lotus .. " lotus") or "",
          l.seed and " |cff8c8c94(by hand)|r" or "")
      end
    end
    return L
  end
  F.DetailLines = detailLines

  local function makeHud()
    if P.frame then return P.frame end
    local s = store()
    local f = CreateFrame("Frame", "ClaudeCompanionFarmHud", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    P.frame = f
    f:SetSize(380, 96)
    f:SetFrameStrata("MEDIUM")
    local pos = s and s.hud.pos
    f:ClearAllPoints()
    if type(pos) == "table" and pos[1] then f:SetPoint(pos[1], UIParent, pos[1], pos[2] or 0, pos[3] or 0)
    else f:SetPoint("TOP", UIParent, "TOP", 0, -140) end
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(f)
    bg:SetColorTexture(SC.night[1], SC.night[2], SC.night[3], 0.82)
    -- it lies over the world: no art, a thin bronze line and one stripe that is green while a lap runs
    local function edge(a, b, w, h)
      local t = f:CreateTexture(nil, "BORDER")
      t:SetPoint(a); t:SetPoint(b)
      if w then t:SetWidth(w) end
      if h then t:SetHeight(h) end
      t:SetColorTexture(SC.bronze[1], SC.bronze[2], SC.bronze[3], 0.55)
      return t
    end
    edge("TOPLEFT", "TOPRIGHT", nil, 1); edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1); edge("TOPRIGHT", "BOTTOMRIGHT", 1)
    P.stripe = edge("TOPLEFT", "BOTTOMLEFT", 3)
    f:EnableMouse(true)
    f:SetMovable(true)
    if f.RegisterForDrag then f:RegisterForDrag("LeftButton") end
    f:SetScript("OnDragStart", function(self) P.dragged = true; self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
      self:StopMovingOrSizing()
      local p, _, _, x, y = self:GetPoint(1)
      local st = store()
      if st and p then st.hud.pos = { p, floor((x or 0) + 0.5), floor((y or 0) + 0.5) } end
    end)
    f:SetScript("OnMouseUp", function(self, btn)
      if P.dragged then P.dragged = false return end
      if btn == "RightButton" then F.ShowHud(false, true)
      else P.big = not P.big; F.dirty = true; P.Redraw() end
    end)
    P.lines = {}
    for i = 1, 30 do
      local t = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      t:SetFontObject(S.Font(i == 1 and "name" or "body"))
      t:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -6 - (i - 1) * 16 - (i > 1 and 2 or 0))
      t:SetJustifyH("LEFT")
      P.lines[i] = t
    end
    local acc = 0
    f:SetScript("OnUpdate", function(_, el)
      acc = acc + (el or 0)
      if acc < 1 then return end
      acc = 0
      if busy() then return end
      if F.cur then
        local map, x, y = position()
        if x then navUpdate(x, y, map, false) end
      end
      P.Redraw()
    end)
    f:Hide()
    return f
  end

  function P.Redraw()
    local f = P.frame
    if not (f and f:IsShown()) then return end
    local L = hudLines()
    if P.big then
      local d = detailLines()
      L[#L + 1] = " "
      for _, l in ipairs(d) do L[#L + 1] = l end
    end
    local wmax = 360
    for i, t in ipairs(P.lines) do
      local txt = L[i]
      if txt then t:SetText(txt); t:Show(); local w = t.GetStringWidth and t:GetStringWidth() or 0; if w > wmax then wmax = w end
      else t:SetText(""); t:Hide() end
    end
    local sc = F.cur and SC.ready or SC.ash
    P.stripe:SetColorTexture(sc[1], sc[2], sc[3], 1)
    f:SetSize(min(760, wmax + 24), 14 + min(#L, #P.lines) * 16)
  end
  F.Redraw = function() pcall(P.Redraw) end

  function F.HudShown() return P.frame and P.frame:IsShown() and true or false end
  function F.ShowHud(on, byHand)
    local s = store()
    if not s then return end
    local f = makeHud()
    if byHand then s.hud.auto = on and true or false end
    if on then f:Show(); P.Redraw() else f:Hide() end
  end

  ---------------------------------------------------------------- events
  local ev = CreateFrame("Frame")
  local lastTick = 0
  ev:SetScript("OnEvent", function(_, e, a1, a2, a3, a4)
    local ok, err = pcall(function()
      if e == "UNIT_SPELLCAST_SENT" then
        if a1 ~= "player" then return end
        local k = kindOfSpell(a4)
        if k then pend = { kind = k, target = plain(a2), t = GetTime(), spell = a4 } end
      elseif e == "UNIT_SPELLCAST_SUCCEEDED" then
        if a1 ~= "player" then return end
        local k = kindOfSpell(a3)
        F.lastCast = { id = a3, t = GetTime() }
        if k then
          if not pend or pend.spell ~= a3 then pend = { kind = k, t = GetTime(), spell = a3 } end
          pend.ok = GetTime()
          pend.t = GetTime()
          chatItems = nil
          local p = pend
          if C_Timer and C_Timer.After then C_Timer.After(2.5, function() pcall(settleChat, p) end) end
        elseif a3 == 8690 or a3 == 556 then   -- hearthstone, Astral Recall
          if F.cur then closeLap("hearth") end
        end
      elseif e == "UNIT_SPELLCAST_FAILED" or e == "UNIT_SPELLCAST_INTERRUPTED" then
        if a1 == "player" and pend and not pend.ok and pend.spell == a3 then pend = nil end
      elseif e == "LOOT_READY" or e == "LOOT_OPENED" then
        readLoot()
      elseif e == "CHAT_MSG_LOOT" then
        onChatLoot(a1)
      elseif e == "ZONE_CHANGED_NEW_AREA" or e == "PLAYER_ENTERING_WORLD" then
        local z = zoneName()
        if z ~= zoneIn then
          -- after a /reload the arrival time is not known
          zoneIn, zoneInAt = z, (e == "PLAYER_ENTERING_WORLD" and a2) and 0 or now()
          if F.cur and F.cur.zone ~= z then closeLap("left zone") end
        end
        local r = resting()
        if wasResting == nil then wasResting = r end
      elseif e == "PLAYER_UPDATE_RESTING" then
        local r = resting()
        if wasResting and not r then restOffAt = now() end
        if r and not wasResting then
          if F.cur then closeLap("back in town") end
          -- the way home: the last lap that ended in the last 30 min gets its arrival time (door to door)
          local s = store()
          local l = s and s.laps[#s.laps]
          if l and not l.tb and l.t1 and now() - l.t1 <= 1800 and not l.seed then l.tb = now(); F.statsDirty = true end
        end
        wasResting = r
      end
    end)
    if not ok and ns.recordError then ns.recordError("farm " .. tostring(e), err) end
  end)
  for _, e in ipairs({ "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
    "LOOT_READY", "LOOT_OPENED", "CHAT_MSG_LOOT", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "PLAYER_UPDATE_RESTING" }) do
    pcall(ev.RegisterEvent, ev, e)
  end
  F._Event = function(e, ...) local h = ev:GetScript("OnEvent"); h(ev, e, ...) end

  -- one cheap check every 30 s: an idle lap ends
  if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(30, function()
      local lap = F.cur
      if lap and lap.last and now() - lap.last > CFG.idleEnd then pcall(closeLap, "idle", lap.last + 60) end
    end)
  end
  F.CheckIdle = function() local lap = F.cur; if lap and lap.last and now() - lap.last > CFG.idleEnd then closeLap("idle", lap.last + 60) end end

  -- a lap left open by a /reload carries on; one left by a logout long ago is closed
  local function restore()
    local s = store()
    if not s then return end
    local c = s.cur
    if type(c) == "table" and c.t0 and c.zone then
      c.items = type(c.items) == "table" and c.items or {}
      c.picks, c.v, c.lotus = tonumber(c.picks) or 0, tonumber(c.v) or 0, tonumber(c.lotus) or 0
      F.cur = c
      if not c.last or now() - c.last > CFG.idleEnd then closeLap("idle", (c.last or c.t0) + 60)
      elseif s.hud.auto ~= false then F.ShowHud(true) end
    end
  end
  F._Restore = restore
  local lf = CreateFrame("Frame")
  lf:SetScript("OnEvent", function() if C_Timer and C_Timer.After then C_Timer.After(3, function() pcall(restore) end) else pcall(restore) end end)
  pcall(lf.RegisterEvent, lf, "PLAYER_LOGIN")

  ---------------------------------------------------------------- /farm
  SLASH_CLAUDEFARM1 = "/farm"
  SLASH_CLAUDEFARM2 = "/ccfarm"
  SlashCmdList.CLAUDEFARM = function(msg)
    local ok, err = pcall(function()
      msg = (msg or ""):lower():match("^%s*(.-)%s*$")
      local P0 = "|cffd97757Farm|r: "
      if msg == "" then
        F.ShowHud(not (P.frame and P.frame:IsShown()), true)
      elseif msg == "stats" or msg == "book" then
        F.ShowHud(true, true); P.big = true; P.Redraw()
      elseif msg == "end" or msg == "stop" then
        if F.cur then closeLap("by hand") else print(P0 .. "no lap is running.") end
      elseif msg == "loop" then
        local z = F.cur and F.cur.zone or zoneName()
        local rec = F.BuildLoop(z)
        if rec then
          print(P0 .. ("your loop for %s: %d stops, %d yd, worth about %s a lap at today's prices (lotus not counted)."):format(z, #rec.pts, rec.yards, gold1(rec.v)))
          local t = {}
          for i, p in ipairs(rec.pts) do t[#t + 1] = floor(p[1] + 0.5) .. "," .. floor(p[2] + 0.5) end
          print("  " .. table.concat(t, " > "))
          for _, p in ipairs(rec.dropped) do print(("  skipped %d,%d (%s): %s a lap, not worth the detour"):format(floor(p[1] + 0.5), floor(p[2] + 0.5), tostring(p[4]), gold1(p[3]))) end
        else
          print(P0 .. "fewer than 3 laps logged in " .. z .. ", so the guide's loop stays.")
        end
      elseif msg == "arrow on" or msg == "arrow off" then
        store().hud.arrow = (msg == "arrow on")
        print(P0 .. "arrow " .. (msg == "arrow on" and "on (needs TomTom)." or "off."))
      elseif msg == "auto on" or msg == "auto off" then
        store().hud.auto = (msg == "auto on")
        print(P0 .. "the panel " .. (msg == "auto on" and "opens by itself when a lap starts." or "opens only with /farm."))
      elseif msg == "reset" then
        store().hud.pos = nil
        if P.frame then P.frame:ClearAllPoints(); P.frame:SetPoint("TOP", UIParent, "TOP", 0, -140) end
      else
        print(P0 .. "/farm panel on or off, /farm stats the book, /farm end ends the lap, /farm loop your loop, /farm arrow on|off, /farm auto on|off, /farm reset.")
      end
    end)
    if not ok and ns.recordError then ns.recordError("farm slash", err) end
  end
end

do
  local ok, err = pcall(initFarm)
  if not ok then
    if ns.recordError then ns.recordError("farm load", err) end
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffd97757Farm:|r did not load: " .. tostring(err)) end
  end
end
