-- ClockUI.lua: shows a daily market plan and its scorecard, if you or your assistant keep one (data in Plan.lua).
-- With no plan nothing of it is drawn anywhere: no button, no chat line.
-- /plan toggles the card. At login one short summary prints in chat. No timers run after that, nothing redraws on its own.
local ADDON, ns = ...
local max, min, floor = math.max, math.min, math.floor
local N = ClaudeCompanionNotes and ClaudeCompanionNotes.desk
local C = N and N.clock

local function today() return date("%Y-%m-%d") end

-- A plan from an earlier day must not keep buying: strip yesterday's buy limits before the Desk reads the playbook.
local stale = C and C.day and C.day ~= today()
if stale and type(N.set) == "table" then
  for _, e in pairs(N.set) do
    if type(e) == "table" and e.buy and e.buy ~= 0 then e.buy = 0 end
  end
  N.asof = "STALE: " .. tostring(C.day)
end

local COL = { BUY = "|cff52d84f", SELL = "|cfff2c14e", HOLD = "|cff6fb7ff", PRICE = "|cffe6c27a", SKIP = "|cff8c8c94", WATCH = "|cffb48cff",
  RIGHT = "|cff52d84f", WRONG = "|cffef5b5b", MISSED = "|cffff9a3c", CLOSE = "|cffffc94d", OPEN = "|cff6fb7ff",
  ["NO FILL"] = "|cff8c8c94", ["NO DATA"] = "|cff8c8c94" }
local function col(k) return COL[k] or "|cffe6e6e6" end

local S = ns.Skin
local W, BW = 500, 452                 -- the window, and the width of its rows
local frame, body, K, win
-- the word a line starts with, as a chip
local CHIP = { BUY = "buy", SELL = "sell", HOLD = "hold", PRICE = "gold", WATCH = "snipe", OPEN = "hold", CLOSE = "wait", RIGHT = "ready", WRONG = "urgent", MISSED = "wait" }

-- "1.60g" and "47.4s" as the game writes them: 1g 60s, 47s 40c
local function coins(s)
  s = tostring(s or "")
  s = s:gsub("(%d+)%.(%d+)g", function(g, f) local n = floor(tonumber("0." .. f) * 100 + 0.5); return g .. "g" .. (n > 0 and (" " .. n .. "s") or "") end)
  return (s:gsub("(%d+)%.(%d+)s", function(g, f) local n = floor(tonumber("0." .. f) * 100 + 0.5); return g .. "s" .. (n > 0 and (" " .. n .. "c") or "") end))
end
ns.PlanCoins = coins

local function fill()
  K:reset()
  local y = 2
  if not C then
    win:Page({ title = "No plan yet" })
    K:empty(0, y, BW, "No market plan is kept in Plan.lua", "The Auction Desk works without one. AGENTS.md has the format.", "hourglass", 60)
    y = y + 70
  else
    win:Page({ title = C.title or "Plan" })
    if stale then
      K:rect(0, y, BW, 36, S.STATE.urgent, "BORDER", 2, 0.16)
      K:rect(0, y, 3, 36, S.STATE.urgent, "ARTWORK", 1)
      K:para(12, y + 3, BW - 20, "This plan is from " .. C.day .. ". Buy limits are off until a new plan loads.", "body", { lines = 2, c = S.c.cream })
      y = y + 42
    end
    if C.head then
      K:card(0, y, BW, 28)
      local at = tonumber(C.made) and date("%I:%M %p", C.made):gsub("^0", "") or nil
      K:t(12, y + 14, (coins(C.head):gsub("^(Gold [^.]+)%.", function(g) return g .. (at and (" at " .. at) or "") .. "." end)), "name", { w = BW - 24 })
      y = y + 34
    end
    local first = not stale
    -- herbs you farm all say the same thing: one row, their floors in its tooltip
    local lines, farmed = {}, {}
    for _, l in ipairs(C.lines or {}) do
      if l.k == "PRICE" and tostring(l.t):find("farmed", 1, true) then farmed[#farmed + 1] = coins(l.t) else lines[#lines + 1] = l end
    end
    if #farmed == 1 then lines[#lines + 1] = { k = "PRICE", t = farmed[1] }
    elseif #farmed > 1 then lines[#lines + 1] = { k = "PRICE", t = #farmed .. " farmed herbs: follow the Desk's live price. Hover for the floors.", tip = farmed } end
    for i, l in ipairs(lines) do
      local name, rest = coins(l.t):match("^([^:]+):%s*(.*)$")
      if l.tip then name, rest = nil, coins(l.t) end
      if name then rest = rest:gsub("^" .. tostring(l.k):lower() .. " ", "") end      -- the chip says it
      local hero = first and l.k == "BUY"
      if hero then first = false; y = y + 2; K:hero(0, y, BW, 30, { gold = true }) elseif i % 2 == 0 then K:rect(0, y, BW, 24, S.c.white, "BORDER", 1, 0.025) end
      local mid = y + (hero and 15 or 12)
      K:chip(8, mid - 8, l.k, CHIP[l.k], { w = 50 })
      local x = 66
      if name then
        local _, q, tex = S.Item(nil, name)
        K:icon(x, mid - 9, 18, tex, { q = q })
        x = x + 25
        x = x + S.Width(K:t(x, mid, name, hero and "name" or "nameS")) + 8
      end
      K:t(x, mid, rest or l.t or "", "body", { w = BW - x - 6, c = hero and S.c.cream or nil })
      local full, tip = coins(l.t), l.tip
      K:hit(0, y, BW, hero and 30 or 24, nil, function(tt) if tip then for _, s in ipairs(tip) do tt:AddLine(s, 1, 1, 1, true) end else tt:AddLine(full, 1, 1, 1, true) end end)
      y = y + (hero and 34 or 24)
    end
    local sc = C.score
    if sc then
      y = y + 8
      K:bar(0, y, BW, sc.title or "Scorecard", { right = "buys " .. (sc.pnl and coins(("%.2fg"):format(sc.pnl / 10000)) or "-"), rstyle = "num" })
      y = y + 30
      local right, n = tonumber(sc.right) or 0, tonumber(sc.n) or 0
      K:t(2, y + 8, ("%s of %d right"):format(tostring(sc.right), n), "name")
      K:progress(110, y + 3, BW - 112, 10, n > 0 and right / n or 0, S.c.ready)
      y = y + 22
      for i, l in ipairs(sc.lines or {}) do
        local _, h = K:para(66, y + 4, BW - 74, coins(l.t), "body", { lines = 2 })
        h = max(22, h + 8)
        if i % 2 == 1 then K:rect(0, y, BW, h, S.c.white, "BORDER", 1, 0.025) end
        K:chip(8, y + 3, l.k, CHIP[l.k], { w = 50, h = 15 })
        y = y + h
      end
    end
    if C.record or C.backtest then
      y = y + 10
      K:caps(0, y, BW, "Track record")
      y = y + 18
      for _, t in ipairs({ C.record or false, C.backtest or false }) do
        if t then local _, h = K:para(2, y, BW - 6, coins(t), "foot"); y = y + h + 5 end
      end
    end
  end
  K:done()
  body:SetHeight(y)
  frame:SetHeight(min(y + 82, 660))
  win:Fit()
end

local function build()
  frame = CreateFrame("Frame", "ClaudeClockFrame", UIParent)
  frame:SetSize(W, 300)
  frame:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
  frame:SetFrameStrata("DIALOG")
  frame:SetMovable(true); frame:EnableMouse(true); frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetClampedToScreen(true)
  win = S.Window(frame, { tb = 62, med = 64, titleStyle = "titleS", oy = 23, ty = 41, medallion = "med_trades", painting = "trades", over = "THE MARKET PLAN", title = "Plan", close = function() frame:Hide() end })
  local sf = CreateFrame("ScrollFrame", nil, frame)
  sf:SetPoint("TOPLEFT", 18, -70); sf:SetPoint("BOTTOMRIGHT", -24, 14)
  body = CreateFrame("Frame", nil, sf)
  body:SetSize(BW, 10)
  sf:SetScrollChild(body)
  sf:EnableMouseWheel(true)
  local thumb = frame:CreateTexture(nil, "OVERLAY")
  thumb:SetTexture(S.W8); thumb:SetVertexColor(S.c.bronze[1], S.c.bronze[2], S.c.bronze[3], 1); thumb:SetWidth(4)
  local function sync()
    local view, all, at = sf:GetHeight() or 0, body:GetHeight() or 0, sf:GetVerticalScroll() or 0
    if all <= view + 1 or view < 20 then thumb:Hide() return end
    local th = max(20, view * view / all)
    thumb:SetHeight(th); thumb:ClearAllPoints(); thumb:SetPoint("TOPRIGHT", sf, "TOPRIGHT", 8, -(view - th) * at / (all - view)); thumb:Show()
  end
  sf:SetScript("OnMouseWheel", function(self, d)
    local most = max(0, (body:GetHeight() or 0) - (self:GetHeight() or 0))
    self:SetVerticalScroll(max(0, min(most, (self:GetVerticalScroll() or 0) - d * 48)))
    sync()
  end)
  frame:SetScript("OnShow", function() sf:SetVerticalScroll(0); sync() end)
  K = S.Kit(body)
  tinsert(UISpecialFrames, "ClaudeClockFrame")
  frame:Hide()
end
local function toggle()
  if not frame then build() end
  if frame:IsShown() then frame:Hide() else fill(); frame:Show() end
end

ns.OpenPlan = toggle
ns.HasPlan = C ~= nil
SLASH_CLAUDECLOCK1 = "/plan"
SlashCmdList.CLAUDECLOCK = toggle

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
  ev:UnregisterAllEvents()
  if not C then return end
  local function say()
    local P = "|cfff2c14eMarket plan|r "
    if stale then
      print(P .. "plan is from " .. C.day .. ". /plan")
    else
      local n = 0
      for _, l in ipairs(C.lines or {}) do
        if (l.k == "BUY" or l.k == "SELL" or l.k == "HOLD") and n < 4 then print(P .. col(l.k) .. l.k .. "|r " .. coins(l.t)); n = n + 1 end
      end
      if n == 0 then print(P .. (C.title or "plan") .. ": no trades today. /plan") end
    end
    if C.score then
      print(P .. ("%s: %s of %d right, buys %.2fg. /plan for every call."):format(C.score.title or "Scorecard",
        tostring(C.score.right), C.score.n or 0, (C.score.pnl or 0) / 10000))
    end
  end
  if C_Timer and C_Timer.After then C_Timer.After(6, say) else say() end
end)
