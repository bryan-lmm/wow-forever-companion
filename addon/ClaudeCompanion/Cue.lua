-- The combat cues. A cue says "press this now" and is gone the rest of the time.
--   bolt   Lightning Bolt: 5 stacks of Maelstrom Weapon          big bolt, thunder
--   free   Clearcasting: the next Fire Nova or shock costs no mana   gold ring, chime
--   flame  Flame Shock is off your target, or about to drop       red flame, no sound
-- /cue opens the settings, /cue test shows all three, /cue move places them.
--
-- How it can work in combat, where the game hides buffs from addons:
--   picture   the game's own aura frame watches the buff or debuff and shows, hides or moves our picture. We never read it.
--             (Ideas learned from the MIT-licensed addon Stormwatch by Ere; this is our own code, art and sound.)
--             Such frames can only be built out of combat, everything on them must be made inside initializeFrame,
--             and they may not carry scripts. So pulse, opacity and "not now" live on OUR frames around them.
--   sound     read from the spells, which are not hidden. Lightning Bolt at 5 stacks is instant AND free. Clearcasting makes
--             Fire Nova free but leaves Lightning Bolt its cast time, so one can never set off the other.
--             A debuff on the target cannot be read at all, so Flame Shock has no sound.
--   ready     cooldowns are hidden too, but your own casts are not: Fire Nova 6 s, the three shocks share 6 s.
-- CLASSES: the shaman cues are the only ones so far, and other classes are told so. To make one for your class see "Combat cues"
--             in AGENTS.md: set CLASS, replace the rows of CUES, and keep a big picture and a clear word per row.
local ADDON, ns = ...
local S = ns.Skin
local Q = {}
ns.Cue = Q
ns.OpenCue = function() Q.Open() end

local ART = "Interface\\AddOns\\" .. ADDON .. "\\cue\\"
local RING = "Interface\\Buttons\\UI-ActionButton-Border"
local W8 = "Interface\\Buttons\\WHITE8X8"
local CLASS = "SHAMAN"
local SHOCKS = { 8042, 8050, 8056 }                      -- Earth, Flame, Frost (rank 1; matched by name)

-- What to watch. Everything about a cue is in its row.
local CUES = {
  { key = "bolt", tab = "Lightning Bolt", title = "Lightning Bolt at 5 stacks", spell = 403, auras = { 408505 }, stacks = 5, proc = 408501,
    file = "bolt", w = 170, h = 256, wordY = -132, word = "LIGHTNING BOLT", font = 28, color = { 0.80, 0.95, 1 }, glowc = { 0.35, 0.85, 1 }, arcs = true,
    def = { on = true, look = "bolt", word = true, edge = false, size = 1, alpha = 1, x = 0, y = 170, sound = "thunder", again = 4, glow = true } },
  { key = "free", tab = "Clearcasting", title = "Clearcasting: a free spell", spell = 408345, skip = { [408428] = true, [20203] = true }, auras = { 16246 }, overlay = 16246, cd = 6,
    file = "nova", w = 150, h = 150, wordY = -90, word = "FREE FIRE NOVA", font = 22, color = { 1, 0.88, 0.45 }, glowc = { 1, 0.80, 0.25 },
    alt = { spell = 8042, word = "FREE EARTH SHOCK" },
    def = { on = true, look = "nova", word = true, size = 1, alpha = 1, x = 250, y = 40, sound = "chime", again = 0, glow = true, use = "nova" } },
  { key = "flame", tab = "Flame Shock", title = "Flame Shock on your target", spell = 8050, auras = { 8050, 8052, 8053, 10447, 10448, 29228 }, missing = true, cd = 6, lead = 2, lasts = 21,
    file = "flame", w = 110, h = 150, wordY = -88, word = "FLAME SHOCK", font = 22, color = { 1, 0.62, 0.45 },
    def = { on = true, look = "flame", word = true, size = 1, alpha = 1, x = -250, y = 40, who = "all" } },
}
local BY = {}
for _, q in ipairs(CUES) do BY[q.key] = q end
Q.CUES, Q.BY = CUES, BY
Q.SOUNDS = { { "thunder", "Thunder", file = "thunder.ogg" }, { "zap", "Zap", file = "zap.ogg" }, { "chime", "Chime", file = "chime.ogg" },
  { "horn", "Raid horn", kit = 8959 }, { "none", "Silent" } }

local cfg, active
local fighting = false

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
-- first result of fn(...), or nil when it fails or is hidden by the game
local function get(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, ...)
  if ok and not secret(v) then return v end
end
local function say(m) print("|cffd97757Claude Companion|r: " .. m) end
local function locked() return InCombatLockdown and InCombatLockdown() and true or false end
local function spellName(id)
  if type(id) ~= "number" or secret(id) then return nil end
  return get(C_Spell and C_Spell.GetSpellName or GetSpellInfo, id)
end
local names = {}
local function nameOf(id) names[id] = names[id] or spellName(id); return names[id] end
-- the spell a cue wants pressed now (Clearcasting can point at Fire Nova or Earth Shock)
local function aim(q)
  if q.alt and q.c.use == "earth" then return q.alt.spell, q.alt.word end
  return q.spell, q.word
end

------------------------------------------------------------------------
-- The picture. draw() is used for the live cue and for the sample, so both look the same.
------------------------------------------------------------------------
local function edges(f)
  for _, e in ipairs({ { "edge_x", "TOPLEFT", "BOTTOMLEFT" }, { "edge_x", "TOPRIGHT", "BOTTOMRIGHT", true }, { "edge_y", "TOPLEFT", "TOPRIGHT" }, { "edge_y", "BOTTOMLEFT", "BOTTOMRIGHT", nil, true } }) do
    local t = f:CreateTexture(nil, "BACKGROUND")
    t:SetTexture(ART .. e[1])
    t:SetPoint(e[2], UIParent, e[2]); t:SetPoint(e[3], UIParent, e[3])
    if e[1] == "edge_x" then t:SetWidth(150) else t:SetHeight(110) end
    t:SetTexCoord(e[4] and 1 or 0, e[4] and 0 or 1, e[5] and 1 or 0, e[5] and 0 or 1)
    t:SetBlendMode("ADD")
  end
end
local function draw(q, f, box)
  local c = q.c
  if c.look == "arcs" then
    local t = f:CreateTexture(nil, "ARTWORK")
    t:SetTexture(450927)                                 -- the game's own Maelstrom Weapon art
    t:SetSize(340, 170); t:SetPoint("CENTER", box, "CENTER")
  elseif c.look == "icon" then
    local s = q.key == "bolt" and 132 or 84
    local b = f:CreateTexture(nil, "BORDER")
    b:SetTexture(W8); b:SetVertexColor(q.color[1], q.color[2], q.color[3], 1); b:SetSize(s + 8, s + 8); b:SetPoint("CENTER", box, "CENTER")
    local t = f:CreateTexture(nil, "ARTWORK")
    t:SetTexture(get(C_Spell and C_Spell.GetSpellTexture or GetSpellTexture, (aim(q))) or 136048)
    t:SetTexCoord(0.07, 0.93, 0.07, 0.93); t:SetSize(s, s); t:SetPoint("CENTER", box, "CENTER")
  elseif c.look ~= "none" then
    local t = f:CreateTexture(nil, "ARTWORK")
    t:SetTexture(ART .. q.file); t:SetSize(q.w, q.h); t:SetPoint("CENTER", box, "CENTER")
  end
  if c.word then
    local w = f:CreateFontString(nil, "OVERLAY")
    w:SetFontObject(S.Font("title"))
    if not pcall(w.SetFont, w, "Interface\\AddOns\\" .. ADDON .. "\\fonts\\Cinzel-Bold.ttf", q.font, "THICKOUTLINE") or not w:GetFont() then
      pcall(w.SetFont, w, "Fonts\\FRIZQT__.TTF", q.font - 2, "THICKOUTLINE")
    end
    w:SetTextColor(q.color[1], q.color[2], q.color[3])
    local y = q.wordY
    if c.look == "none" then y = 0 elseif c.look == "arcs" then y = -96 elseif c.look == "icon" then y = q.key == "bolt" and -96 or -62 end
    w:SetPoint("CENTER", box, "CENTER", 0, y)
    w:SetText((select(2, aim(q))))
  end
  if c.edge then edges(f) end
end

-- a frame of ours that breathes for ever; what hangs in it breathes along
local function breathe(f, slow)
  if f.ag or not f.CreateAnimationGroup then return end
  pcall(function()
    local ag = f:CreateAnimationGroup()
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1); a:SetToAlpha(0.55); a:SetDuration(slow and 0.6 or 0.35)
    if a.SetSmoothing then a:SetSmoothing("IN_OUT") end
    ag:SetLooping("BOUNCE")
    ag:Play()
    f.ag = ag
  end)
end

local function place(q, f)
  local s = q.c.size
  f:SetScale(s)
  f:ClearAllPoints()
  f:SetPoint("CENTER", UIParent, "CENTER", q.c.x / s, q.c.y / s)
end
local BW, BH = 260, 256
local function box(q)
  local f = CreateFrame("Frame", nil, UIParent)
  f:SetSize(BW, BH)
  f:SetFrameStrata(q.key == "bolt" and "HIGH" or "MEDIUM")
  place(q, f)
  local wrap = CreateFrame("Frame", nil, f)              -- opacity on the outside, the pulse on the inside
  wrap:SetAllPoints(f)
  return f, wrap
end

------------------------------------------------------------------------
-- The game's aura frames
------------------------------------------------------------------------
local live = {}                                          -- container -> unit, asked for a fresh look on every aura change
local function idset(q)
  local set = {}
  for _, id in ipairs(q.auras) do set[id] = true end
  -- plus the rank you know, should the client use another id for it
  if q.missing then
    local n = nameOf(q.spell)
    local info = n and get(C_Spell and C_Spell.GetSpellInfo, n)
    if type(info) == "table" and type(info.spellID) == "number" and not secret(info.spellID) then set[info.spellID] = true end
  end
  return set
end
local function container(q, parent)
  local c = CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")
  local unit = q.missing and "target" or "player"
  c:SetUnit(unit)
  return c, unit, q.missing and "HARMFUL|PLAYER" or "HELPFUL"
end
local function hush(f) pcall(f.SetMouseClickEnabled, f, false); pcall(f.EnableMouseMotion, f, false) end
-- the game swallows errors inside initializeFrame: catch them there, raise them here
local function slot(c, key, filter, ids, parent, init)
  local bad
  local f = c:AddAuraSlot(key, filter, { candidateFilters = { includeSpellIDs = ids }, initializeFrame = function(f)
    local ok, err = pcall(function() hush(f); f:ClearAllPoints(); f:SetAllPoints(parent); init(f) end)
    if not ok then bad = tostring(err) end
  end })
  if bad or not f then c:Hide(); error(bad or "the game gave no aura slot", 0) end
end
-- shows what fill() draws while the buff is up (with q.stacks: only from that many stacks on)
local function whileUp(q, parent, fill)
  local c, unit, filter = container(q, parent)
  c:SetAllPoints(parent)
  slot(c, "cue", filter, idset(q), parent, function(f)
    if not q.stacks then fill(f) return end
    local gate = CreateFrame("StatusBar", nil, f)         -- no scripts on this one, or the game refuses to show it
    gate:SetStatusBarTexture(W8)
    gate:SetStatusBarColor(0, 0, 0, 0)
    gate:SetAllPoints(f)
    fill(gate)
    f:SetApplicationBar(gate, { minApplications = q.stacks, maxApplications = q.stacks })
  end)
  live[c] = unit
  return { c }
end
-- shows it while the debuff is NOT on the target, and in its last q.lead seconds
local AWAY = 10000
local function whileGone(q, parent, fill)
  local ids = idset(q)
  -- 1. gone. The game sizes a container with an aura GROUP to its content: 1 wide when empty, AWAY wide with the debuff up.
  --    Our picture hangs on its right edge, so the game itself pushes it off the screen while the debuff is there.
  local c, unit, filter = container(q, parent)
  c:SetSize(1, 1)
  c:SetPoint("LEFT", parent, "CENTER")
  local bad
  c:AddAuraGroup("cue", filter, { candidateFilters = { includeSpellIDs = ids }, maxFrameCount = 1, layout = { elementWidth = AWAY, elementHeight = 1 },
    initializeFrame = function(f) local ok, err = pcall(function() f:SetSize(1, 1); hush(f) end); if not ok then bad = tostring(err) end end })
  if bad then c:Hide(); error(bad, 0) end
  local slider = CreateFrame("Frame", nil, parent, "DisableUntrustedLayoutScriptsTemplate")   -- only such frames may hang on it
  slider:SetSize(BW, BH)
  slider:SetPoint("CENTER", c, "RIGHT", -1, 0)
  fill(slider, slider)
  live[c] = unit
  -- 2. about to drop. An invisible bar empties with the time left; a window opens over the picture from its end on.
  local d, unit2 = container(q, parent)
  d:SetAllPoints(parent)
  local ok, err = pcall(slot, d, "late", filter, ids, parent, function(f)
    local L = BW * 60
    local bar = CreateFrame("StatusBar", nil, f)
    bar:SetStatusBarTexture(W8)
    bar:SetStatusBarColor(0, 0, 0, 0)
    bar:SetSize(L, BH)
    bar:SetPoint("LEFT", f, "LEFT", -L * q.lead / q.lasts, 0)
    local win = CreateFrame("Frame", nil, f)
    win:SetClipsChildren(true)
    win:SetPoint("TOPLEFT", bar:GetStatusBarTexture(), "TOPRIGHT")
    win:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT")
    fill(win, parent)
    f:SetDurationBar(bar, { direction = Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime or 1 })
  end)
  if ok then live[d] = unit2 else Q.late = tostring(err); d:Hide() end      -- without it the cue still shows once it is gone
  return { c, ok and d or nil }
end

local function drop(f)
  if not f then return end
  if f.ag then pcall(f.ag.Stop, f.ag) end
  f:Hide()
  for _, c in pairs(f.watch or {}) do live[c] = nil end
end

------------------------------------------------------------------------
-- The glow on the action buttons
------------------------------------------------------------------------
local BARS = { "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton", "MultiBarRightButton", "MultiBarLeftButton",
  "MultiBar5Button", "MultiBar6Button", "MultiBar7Button" }
local function holds(btn, name)
  local at = btn.action
  if type(at) ~= "number" or secret(at) then at = tonumber(get(btn.GetAttribute, btn, "action")) end
  if not at or at <= 0 then return false end
  local ok, kind, id, sub = pcall(GetActionInfo, at)
  if not ok or secret(kind) or secret(id) then return false end
  if kind == "spell" or (kind == "macro" and sub == "spell") then return spellName(id) == name end
  return false
end
function Q.Buttons(q)
  local out, name = {}, nameOf((aim(q)))
  if not name or not GetActionInfo then return out end
  for _, bar in ipairs(BARS) do
    for i = 1, 12 do
      local b = _G[bar .. i]
      if type(b) == "table" and b.GetWidth and holds(b, name) then out[#out + 1] = b end
    end
  end
  return out
end
local function ring(q, f, h)
  for _, k in ipairs({ 1.75, 2.05 }) do
    local t = f:CreateTexture(nil, "OVERLAY")
    t:SetTexture(RING); t:SetBlendMode("ADD"); t:SetVertexColor(q.glowc[1], q.glowc[2], q.glowc[3], 1)
    t:SetPoint("CENTER", h, "CENTER"); t:SetSize(h.w * k, h.h * k)
  end
end
local function glowFrame(btn)
  local h = CreateFrame("Frame", nil, btn)
  h:SetAllPoints(btn)
  h:SetFrameLevel((btn:GetFrameLevel() or 1) + 8)
  local w, t = btn:GetWidth(), btn:GetHeight()
  h.w, h.h = (type(w) == "number" and w > 10) and w or 36, (type(t) == "number" and t > 10) and t or 36
  h.wrap = CreateFrame("Frame", nil, h)
  h.wrap:SetAllPoints(h)
  h.wrap.w, h.wrap.h = h.w, h.h
  return h
end
local function scanButtons()
  for _, q in ipairs(CUES) do
    q.btn = q.btn or {}
    local seen, n = {}, 0
    if active and q.c.on and q.c.glow then
      for _, b in ipairs(Q.Buttons(q)) do
        seen[b] = true
        if not q.btn[b] then
          local h = glowFrame(b)
          local ok, w = pcall(whileUp, q, h.wrap, function(f) ring(q, f, h.wrap) end)
          if ok then h.watch = w; breathe(h.wrap); h.ag = h.wrap.ag; q.btn[b] = h else h:Hide(); q.err = q.err or tostring(w) end
        end
      end
    end
    for b, h in pairs(q.btn) do if not seen[b] then drop(h); q.btn[b] = nil else n = n + 1 end end
    q.count = n
  end
end

------------------------------------------------------------------------
-- Build. Only out of combat; asked for in combat, it waits for the end of the fight.
------------------------------------------------------------------------
local pending, apply
local function buildOne(q)
  q.err, q.built = nil, false
  drop(q.host); q.host, q.shown = nil, nil
  for b, h in pairs(q.btn or {}) do drop(h); q.btn[b] = nil end
  local c = q.c
  if not c.on or (c.look == "none" and not c.word and not c.edge) then return end
  local host, wrap = box(q)
  q.host = host
  local ok, w = pcall(q.missing and whileGone or whileUp, q, wrap, function(f, at) draw(q, f, at or wrap) end)
  breathe(wrap, q.key ~= "bolt"); host.ag = wrap.ag
  if ok then host.watch = w; q.built = true
  else
    q.err = tostring(w)
    if ns.recordError then ns.recordError("cue " .. q.key, q.err) end
    if q.missing then drop(host); q.host = nil return end
    local plain = CreateFrame("Frame", nil, wrap)         -- no aura frame in this client: our own copy, shown by the sound's trigger
    plain:SetAllPoints(wrap); draw(q, plain, wrap); plain:Hide()
    host.plain = plain
  end
end
function Q.Build()
  if not active then return end
  if locked() then pending = true return end
  pending = nil
  Q.late = nil
  for _, q in ipairs(CUES) do buildOne(q) end
  scanButtons()
  apply()
end
local queued
function Q.Rebuild()          -- several changes in a row build once
  if queued then return end
  queued = true
  C_Timer.After(0.2, function() queued = nil; ns.safe("cue build", Q.Build)() end)
end

------------------------------------------------------------------------
-- When a cue may show at all: our own frames, so we may fade them in combat
------------------------------------------------------------------------
local now = GetTime
local function ready(q) return not q.cd or now() - (q.used or -99) >= q.cd - 0.05 end
local function mayShow(q)
  if q.key == "bolt" then return true end
  if not ready(q) then return false end
  if q.key == "free" then
    -- Fire Nova needs a fire totem: stay away while the game says it cannot be cast
    return get(C_Spell and C_Spell.IsSpellUsable, nameOf((aim(q)))) ~= false
  end
  if not fighting then return false end
  if get(UnitExists, "target") == false or get(UnitCanAttack, "player", "target") == false or get(UnitIsDead, "target") == true then return false end
  if q.c.who == "boss" then
    local lv, cl = get(UnitLevel, "target"), get(UnitClassification, "target")
    return lv == -1 or cl == "worldboss"
  end
  return true
end
apply = function()
  for _, q in ipairs(CUES) do
    local on = mayShow(q)
    if on ~= q.shown then
      q.shown = on
      if q.host then q.host:SetAlpha(on and q.c.alpha or 0) end
      for _, h in pairs(q.btn or {}) do h:SetAlpha(on and 1 or 0) end
    end
  end
end

------------------------------------------------------------------------
-- The sounds, and how long you took to fire
------------------------------------------------------------------------
function Q.Play(q)
  for _, s in ipairs(Q.SOUNDS) do
    if s[1] == q.c.sound then
      if s.file and PlaySoundFile then pcall(PlaySoundFile, ART .. s.file, "Master")
      elseif s.kit and PlaySound then pcall(PlaySound, s.kit, "Master") end
      return
    end
  end
end
-- per cue: at = since when it is up; from = which trigger said so; shot = your last cast of the spell; gone = { at, end } just ended
local boltSound = 0
local function sound(q)
  local t = now()
  q.played, q.last = t, t
  if q.key == "bolt" then boltSound = t; Q.Play(q)
  elseif t - boltSound < 0.7 then                         -- the big one goes first; this one follows if it still stands
    C_Timer.After(0.8, function() if q.at then Q.Play(q) end end)
  else Q.Play(q) end
end
local function up(q, source)
  if q.at then return end
  local t = now()
  if t - (q.shot or 0) < 0.5 then return end              -- the spell can still look free for a moment after the cast
  q.at, q.from, q.gone = t, source, nil
  local seen = q.c.seen or {}; q.c.seen = seen
  seen[source] = (seen[source] or 0) + 1
  if t - (q.last or 0) > 1.5 then sound(q) else q.played = t end
  if q.host and q.host.plain then q.host.plain:Show() end
end
local function down(q)
  if not q.at then return end
  q.gone = { q.at, now() }
  q.at, q.from = nil, nil
  if q.host and q.host.plain then q.host.plain:Hide() end
end
local function fired(q)
  local t = now()
  local since = q.at or (q.gone and t - q.gone[2] < 1 and q.gone[1])
  down(q)
  q.shot, q.last, q.gone = t, 0, nil                      -- the next proc sounds at once, however soon it comes
  if since then
    local w = q.c.waits or {}; q.c.waits = w
    w[#w + 1] = { time(), math.floor((t - since) * 10 + 0.5) / 10 }
    while #w > 300 do table.remove(w, 1) end
  end
end
-- middle value of your last n waits
function Q.Wait(q, n)
  local w, t = q.c and q.c.waits or {}, {}
  for i = math.max(1, #w - (n or 20) + 1), #w do t[#t + 1] = w[i][2] end
  if #t == 0 then return nil, 0 end
  table.sort(t)
  return t[math.ceil(#t / 2)], #t
end

-- true: costs nothing now. false: it costs mana. nil: the game does not say.
local function free(name)
  local costs = name and get(C_Spell and C_Spell.GetSpellPowerCost, name)
  if type(costs) ~= "table" then return nil end
  local any
  for _, c in ipairs(costs) do
    if type(c) ~= "table" or secret(c.cost) or type(c.cost) ~= "number" then return nil end
    any = true
    if c.cost > 0 then return false end
  end
  return any
end
function Q.Ready(q)
  local name = nameOf((aim(q)))
  if not name or not C_Spell then return nil end
  if q.key == "free" then return free(name) end
  local info = get(C_Spell.GetSpellInfo, name)
  local cast = type(info) == "table" and info.castTime
  if secret(cast) or type(cast) ~= "number" then return nil end
  if cast > 0 then return false end
  return free(name) ~= false                              -- instant but not free: Nature's Swiftness
end

local poll = CreateFrame("Frame")
poll:Hide()
poll.t = 0
local function tick()
  local t = now()
  apply()
  for _, q in ipairs(CUES) do
    if q.c.on and not q.missing then
      local r = Q.Ready(q)
      if q.key == "free" then
        if r == nil and q.lit then r = true end           -- the cost is hidden: go by the game's own proc event
        if r and not q.shown then r = false end           -- free, but Fire Nova is still on cooldown: wait with the sound
      end
      if r == true then up(q, "spell")
      elseif r == false and q.at and not (q.from == "proc" and t - q.at < 0.7) then down(q) end   -- the proc event can be a moment early
      local again = q.c.again or 0
      if q.at and again > 0 and t - (q.played or 0) >= again then sound(q) end
    end
  end
end
poll:SetScript("OnUpdate", function(self, el)
  self.t = self.t + el
  if self.t < 0.1 then return end
  self.t = 0
  local ok, err = pcall(tick)
  if not ok then self:Hide(); if ns.recordError then ns.recordError("cue sound", err) end end
end)
local function fight(on)
  fighting = on and true or false
  if on and active then poll.t = 0; poll:Show()
  else
    poll:Hide()
    for _, q in ipairs(CUES) do if q.c then down(q); q.gone = nil end end
  end
  if active then apply() end
end

------------------------------------------------------------------------
-- Test and move: our own copies, so it works any time out of combat
------------------------------------------------------------------------
local token
local samples, sampleGlow = {}, {}
Q.samples = samples
function Q.Sample(list)
  for k, f in pairs(samples) do drop(f); samples[k] = nil end
  for i, h in pairs(sampleGlow) do drop(h); sampleGlow[i] = nil end
  for _, q in ipairs(list or {}) do
    local f, wrap = box(q)
    f:SetAlpha(q.c.alpha)
    draw(q, wrap, wrap); breathe(wrap, q.key ~= "bolt")
    f.ag = wrap.ag
    samples[q.key] = f
    if q.c.glow then
      for _, b in ipairs(Q.Buttons(q)) do
        local h = glowFrame(b)
        ring(q, h.wrap, h.wrap); breathe(h.wrap); h.ag = h.wrap.ag
        sampleGlow[#sampleGlow + 1] = h
      end
    end
  end
end
local function onList()
  local l = {}
  for _, q in ipairs(CUES) do if q.c.on then l[#l + 1] = q end end
  return l
end
function Q.Test(q, secs, quiet)           -- q nil: all of them
  if locked() then say("the test works out of combat.") return end
  if Q.moving then return end
  Q.Sample(q and { q } or onList())
  if not quiet then Q.Play(q or CUES[1]) end
  local mine = {}
  token = mine
  C_Timer.After(secs or 4, function() if token == mine and not Q.moving then Q.Sample() end end)
end
function Q.Move(on)
  if on == nil then on = not Q.moving end
  if on and locked() then say("move them out of combat.") return end
  Q.moving = on
  token = nil
  Q.Sample(on and onList() or nil)
  if on then
    for _, q in ipairs(CUES) do
      local f = samples[q.key]
      if f then
        f:EnableMouse(true); f:SetMovable(true); f:RegisterForDrag("LeftButton"); f:SetClampedToScreen(true)
        f:SetHitRectInsets(20, 20, 20, 20)
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", function()
          f:StopMovingOrSizing()
          local cx, cy = f:GetCenter()
          local ux, uy = UIParent:GetCenter()
          if cx and ux then
            q.c.x, q.c.y = math.floor(cx * q.c.size - ux + 0.5), math.floor(cy * q.c.size - uy + 0.5)
            if math.abs(q.c.x) < 12 then q.c.x = 0 end    -- snaps to the middle of the screen
            place(q, f)
          end
        end)
      end
    end
    say("drag each cue where you want it, then type /cue move again or press Done.")
  else Q.Rebuild() end
  if Q.Redraw then Q.Redraw() end
end

------------------------------------------------------------------------
-- The settings window
------------------------------------------------------------------------
local win, K
local WW, WH = 450, 572
local page = CUES[1]
local function set(k, v)
  page.c[k] = v
  Q.Rebuild()
  if Q.moving then Q.Move(true) elseif page.c.on then Q.Test(page, 3, k ~= "sound") else Q.Sample() end
  Q.Redraw()
end
function Q.Page(key) page = BY[key] or page; Q.Redraw() end
function Q.Set(key, k, v) page = BY[key]; set(k, v) end
function Q.Redraw()
  if not (win and win:IsShown()) then return end
  K:reset()
  local c = page.c
  local x, w, y = 20, WW - 40, 74
  local bw = (w - 12) / 3
  for i, q in ipairs(CUES) do K:button(x + (i - 1) * (bw + 6), y, bw, 28, q.tab, function() page = q; Q.Redraw() end, { primary = page == q }) end
  y = y + 42
  local function row(label, list, key)
    K:caps(x, y, w, label); y = y + 16
    local n = #list
    local b = (w - (n - 1) * 6) / n
    for i, o in ipairs(list) do
      local v = o[1]
      K:button(x + (i - 1) * (b + 6), y, b, 26, o[2], function() set(key, v) end, { primary = c[key] == v })
    end
    y = y + 36
  end
  row(page.title, { { true, "On" }, { false, "Off" } }, "on")
  if page.key == "bolt" then row("Picture", { { "bolt", "Big bolt" }, { "arcs", "Storm arcs" }, { "icon", "Spell icon" }, { "none", "No picture" } }, "look")
  else row("Picture", { { page.file, page.key == "free" and "Gold ring" or "Red flame" }, { "icon", "Spell icon" }, { "none", "No picture" } }, "look") end
  row("Size", { { 0.7, "Small" }, { 1, "Medium" }, { 1.4, "Large" }, { 1.9, "Huge" } }, "size")
  if page.key == "free" then row("Use it on", { { "nova", "Fire Nova (375 mana)" }, { "earth", "Earth Shock (450 mana)" } }, "use") end
  if page.missing then
    row("Show it on", { { "all", "Any enemy" }, { "boss", "Bosses only" } }, "who")
  else
    row("Sound", Q.SOUNDS, "sound")
    row("Repeat the sound until you fire", { { 0, "Never" }, { 6, "Every 6 s" }, { 4, "Every 4 s" }, { 2, "Every 2 s" } }, "again")
  end
  local ex = { { "word", "Words" } }
  if c.edge ~= nil then ex[#ex + 1] = { "edge", "Screen edges" } end
  if c.glow ~= nil then ex[#ex + 1] = { "glow", "Button glow" } end
  K:caps(x, y, w, "Extras"); y = y + 16
  for i, o in ipairs(ex) do
    K:button(x + (i - 1) * (bw + 6), y, bw, 26, o[2] .. (c[o[1]] and ": on" or ": off"), function() set(o[1], not c[o[1]]) end, { primary = c[o[1]] })
  end
  y = y + 38
  K:button(x, y, bw, 28, "Test this one", function() Q.Test(page, 4) end)
  K:button(x + bw + 6, y, bw, 28, "Test all", function() Q.Test(nil, 4) end)
  K:button(x + 2 * (bw + 6), y, bw, 28, Q.moving and "Done moving" or "Move them", function() Q.Move() end, { primary = Q.moving })
  y = y + 38
  local line
  if page.err then line = "This one could not be built. The game said: " .. page.err
  elseif page.missing then line = "Shows when Flame Shock is off your target or in its last 2 seconds, and a shock is ready. It has no sound: the game keeps that from addons."
  else
    local m, n = Q.Wait(page, 20)
    line = (n > 0 and ("Your last %d: fired after %.1f s (middle value)."):format(n, m) or "Your reaction time shows here after the next fight.")
  end
  K:para(x, y, w, line, "foot", { lines = 2 })
  K:done()
end
function Q.Open()
  if not active then say("there are combat cues for shamans only so far. AGENTS.md explains how to add your class.") return end
  if not win then
    win = CreateFrame("Frame", "ClaudeCompanionCue", UIParent)
    win:SetSize(WW, WH)
    win:SetPoint("LEFT", UIParent, "LEFT", 60, 0)
    win:SetFrameStrata("DIALOG")
    win:SetToplevel(true)
    win:EnableMouse(true); win:SetMovable(true); win:RegisterForDrag("LeftButton"); win:SetClampedToScreen(true)
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", win.StopMovingOrSizing)
    S.Window(win, { tb = 62, med = 64, titleStyle = "titleS", oy = 23, ty = 41, medallion = "med_storm", painting = "raid", over = "WHEN TO FIRE", title = "Combat cues", close = function() win:Hide() end })
    K = S.Kit(win)
    win:SetScript("OnHide", function() if Q.moving then Q.Move(false) end end)
    tinsert(UISpecialFrames, "ClaudeCompanionCue")
    win:Hide()
  end
  if win:IsShown() then win:Hide() else win:Show(); Q.Redraw() end
end

function Q.Status()
  if Q.deaf then say("the game refused these events: " .. Q.deaf) end
  for _, q in ipairs(CUES) do
    local m, n = Q.Wait(q, 20)
    local s = q.c.seen or {}
    say(("%s: %s, picture %s%s%s"):format(q.tab, q.c.on and "on" or "off", q.built and "ready" or q.err and ("failed: " .. q.err) or "off",
      q.missing and (Q.late and (", early warning failed: " .. Q.late) or "") or (", %d button(s) glow, sound %s, heard %d by the spell and %d by the proc"):format(q.count or 0, tostring(q.c.sound), s.spell or 0, s.proc or 0),
      n > 0 and (", your last " .. n .. ": " .. m .. " s") or ""))
  end
end
SLASH_CLAUDECUE1 = "/cue"
SlashCmdList.CLAUDECUE = ns.safe("cue slash", function(msg)
  msg = (msg or ""):lower():match("^%s*(.-)%s*$")
  if not active then say("there are combat cues for shamans only so far. AGENTS.md explains how to add your class.") return end
  local which, sw = msg:match("^(%a+)%s+(%a+)$")
  if msg == "test" then Q.Test(nil, 4)
  elseif msg == "move" then Q.Move()
  elseif msg == "on" or msg == "off" then
    for _, q in ipairs(CUES) do q.c.on = msg == "on" end
    Q.Rebuild(); Q.Redraw(); say("all cues " .. msg .. ".")
  elseif which and BY[which] and (sw == "on" or sw == "off") then
    BY[which].c.on = sw == "on"; Q.Rebuild(); Q.Redraw(); say(BY[which].tab .. " cue " .. sw .. ".")
  elseif msg == "status" then Q.Status()
  else Q.Open() end
end)

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
local EV = {}
-- Stormwatch found the game can miss a change in combat: ask for a fresh look
local function refresh(unit) for c, u in pairs(live) do if u == unit then pcall(c.UpdateAllAuras, c) end end end
function EV.UNIT_AURA(unit) if unit == "target" or unit == "player" then refresh(unit) end end
function EV.PLAYER_TARGET_CHANGED() refresh("target"); apply() end
function EV.UNIT_SPELLCAST_SUCCEEDED(_, _, id)
  if secret(id) or type(id) ~= "number" then return end
  if id == BY.bolt.proc then if poll:IsShown() and BY.bolt.c.on then up(BY.bolt, "proc") end return end
  local n = spellName(id)
  if not n then return end
  local shock
  for _, s in ipairs(SHOCKS) do if n == nameOf(s) then shock = true end end
  for _, q in ipairs(CUES) do
    local want = nameOf((aim(q)))
    local hit = n == want and not (q.skip and q.skip[id])   -- skip: the damage part of Fire Nova has the same name
    if hit then fired(q) end
    if q.cd and (hit or (shock and (q.missing or q.c.use == "earth"))) then q.used = now() end
  end
  apply()
end
-- the game's own proc events: only a stand-in, should it ever hide what a spell costs
function EV.SPELL_ACTIVATION_OVERLAY_SHOW(id) if not secret(id) and id == BY.free.overlay then BY.free.lit = true end end
function EV.SPELL_ACTIVATION_OVERLAY_HIDE(id) if not secret(id) and (id == nil or id == BY.free.overlay) then BY.free.lit = nil end end
function EV.PLAYER_REGEN_DISABLED()
  if Q.moving then Q.Move(false) end
  token = nil; Q.Sample()
  fight(true)
end
-- bar events come in bursts: look at the buttons once, 2 s after the first, and never in combat
local barsQueued, barsLate
local function barsSoon()
  if locked() then barsLate = true return end
  if barsQueued then return end
  barsQueued = true
  C_Timer.After(2, ns.safe("cue buttons", function()
    barsQueued = nil
    if locked() then barsLate = true return end
    barsLate = nil
    names = {}
    scanButtons()
    for _, q in ipairs(CUES) do q.shown = nil end
    apply()
  end))
end
EV.SPELLS_CHANGED, EV.PLAYER_ENTERING_WORLD, EV.ACTIONBAR_SLOT_CHANGED = barsSoon, barsSoon, barsSoon
function EV.PLAYER_REGEN_ENABLED()
  fight(false)
  if pending then Q.Rebuild() elseif barsLate then barsSoon() end
  Q.Redraw()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", ns.safe("cue", function(_, e, ...)
  if e == "PLAYER_LOGIN" then
    local _, class = UnitClass("player")
    if class ~= CLASS then ev:UnregisterAllEvents() return end
    ClaudeCompanionDB = ClaudeCompanionDB or {}
    cfg = ClaudeCompanionDB.cue or {}
    ClaudeCompanionDB.cue = cfg
    for _, q in ipairs(CUES) do
      if q.key == "bolt" then q.c = cfg                    -- the bolt's settings sit at the top level
      else q.c = type(cfg[q.key]) == "table" and cfg[q.key] or {}; cfg[q.key] = q.c end
      for k, v in pairs(q.def) do if q.c[k] == nil then q.c[k] = v end end
    end
    Q.cfg = cfg
    active = true
    -- one frame per event, and a refusal is written down: a cue that fails in silence is worse than none
    for name in pairs(EV) do
      local f = CreateFrame("Frame")
      f:SetScript("OnEvent", ns.safe("cue " .. name, function(_, _, ...) EV[name](...) end))
      local ok, err
      if name == "UNIT_AURA" then ok, err = pcall(f.RegisterUnitEvent, f, name, "player", "target")
      elseif name == "UNIT_SPELLCAST_SUCCEEDED" then ok, err = pcall(f.RegisterUnitEvent, f, name, "player")
      else ok, err = pcall(f.RegisterEvent, f, name) end
      if not ok then
        Q.deaf = (Q.deaf and Q.deaf .. ", " or "") .. name
        if ns.recordError then ns.recordError("cue event " .. name, tostring(err)) end
      end
    end
    Q.Build()
    if ns.Busy() then fight(true) end
  end
end))
