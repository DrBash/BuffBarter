local ADDON, ns = ...
local L = ns.L

------------------------------------------------------------------------
-- Buff one player by name. Two parts:
--   1. entries in the right-click menu of player names (chat, target,
--      party, raid), one per buff of your class, each with its icon
--   2. a small window with one secure button per buff
-- Addon code inside a Blizzard menu is not allowed to cast. So a secure
-- button of our own is laid exactly over each menu row (it is no part of
-- the menu): the click on the row hits that button and casts at once
-- (/tar First Last, cast, previous target back). The rows also tell what
-- the player already carries and for how long. Out of range or dead: one
-- grey line says so and there is nothing to click. The window is only
-- for PvP flagged players (second click), for /barter give, and as a
-- safety net when a button could not be placed on its row.
------------------------------------------------------------------------
local Give = {}
ns.Give = Give

local function Print(msg) print("|cff33ccffBuffBarter|r: " .. tostring(msg)) end
local function DB() return BuffBarterDB or {} end
local function Plain(v) return ns.Plain(v) end
local function Combat() return InCombatLockdown and InCombatLockdown() end

local ORDER = { "KINGS", "MIGHT", "WISDOM", "LIGHT", "FORTITUDE", "SPIRIT", "SHADOWPROT", "INTELLECT", "WILD", "THORNS" }
local DEMO_NAME, DEMO_LINK = "Mira Dawnfeather", "Mira-Dawnfeather"
local MENU_TAGS = { "MENU_UNIT_FRIEND", "MENU_UNIT_PLAYER", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER" }
local OPEN_TIME = 30      -- the window closes by itself after this many seconds without a click
local BTN, GAP, PAD, TOP = 36, 6, 10, 26

------------------------------------------------------------------------
-- Names, units, buffs
------------------------------------------------------------------------
-- "First Last" of a unit, nil when hidden or unknown.
local function UnitFull(unit)
  local ok, first, last = pcall(UnitName, unit)
  if not ok then return nil end
  first, last = Plain(first), Plain(last)
  if type(first) ~= "string" or first == "" then return nil end
  if type(last) == "string" and last ~= "" then return first .. " " .. last end
  return first
end

local function Is(f, ...)
  if not f then return false end
  local ok, v = pcall(f, ...)
  return ok and Plain(v) and true or false
end

local function SameName(a, b)
  return type(a) == "string" and type(b) == "string" and a:lower() == b:lower()
end

local tokens
local function Tokens()
  if tokens then return tokens end
  tokens = { "target", "mouseover", "focus" }
  for i = 1, 4 do tokens[#tokens + 1] = "party" .. i end
  for i = 1, 40 do tokens[#tokens + 1] = "raid" .. i end
  for i = 1, 40 do tokens[#tokens + 1] = "nameplate" .. i end
  return tokens
end

-- A unit token for the player with that name, if the client shows one
-- (target, mouseover, group member or nameplate). Only used for reading
-- level, class and buffs; the cast itself targets by name.
local function FindUnit(name)
  if type(name) ~= "string" then return nil end
  if SameName(UnitFull("player"), name) then return "player" end
  for _, u in ipairs(Tokens()) do
    if Is(UnitExists, u) and Is(UnitIsPlayer, u) and SameName(UnitFull(u), name) then return u end
  end
  return nil
end
Give.FindUnit = FindUnit

local function FamInfo(fam)
  local k = ns.known[fam]
  if k then return k.name, k.icon end
  local d = ns.BUFFS[fam]
  local id = d and d.ids[1]
  local name, icon
  if id and C_Spell and C_Spell.GetSpellInfo then
    local ok, i = pcall(C_Spell.GetSpellInfo, id)
    if ok and i then name, icon = Plain(i.name), Plain(i.iconID) end
  end
  if not icon and id and C_Spell and C_Spell.GetSpellTexture then
    local ok, t = pcall(C_Spell.GetSpellTexture, id)
    if ok then icon = Plain(t) end
  end
  return name or fam, icon or 134400
end

-- My buffs for a target of that class: the usual order for the class
-- first (paladins: the blessing priority), then everything else I know.
local function MyFams(targetClass, demo)
  local _, myClass = UnitClass("player")
  local out, seen = {}, {}
  local function add(f)
    local d = ns.BUFFS[f]
    if d and d.class == myClass and ns.known[f] and not seen[f] then seen[f] = true; out[#out + 1] = f end
  end
  for _, f in ipairs(ns.CLASS_ORDER[myClass] or (targetClass and ns.PRIO[targetClass]) or {}) do add(f) end
  for _, f in ipairs(ORDER) do add(f) end
  if #out == 0 and demo then return { "KINGS", "MIGHT", "WISDOM" } end
  return out
end
Give.MyFams = MyFams

-- What the target carries, per buff: { kind = "own" | "other" | "camp", left = seconds or nil },
-- and the buff BuffBarter would give next.
local function ReadState(unit)
  local out, best = {}, nil
  if not unit or unit == "player" or not ns.ReadUnit then return out, best end
  local ok, st = pcall(ns.ReadUnit, unit)
  if ok and type(st) == "table" then
    for fam, s in pairs(st) do
      if s.own then out[fam] = { kind = "own", left = type(s.own) == "number" and s.own or nil }
      elseif s.other then out[fam] = { kind = "other", left = type(s.otherLeft) == "number" and s.otherLeft or nil }
      elseif s.camp then out[fam] = { kind = "camp" } end
    end
  end
  local okd, fam = pcall(ns.Decide, unit)
  if okd and type(fam) == "string" then best = fam end
  return out, best
end

-- "12 min", "40 s"
local function TimeLeft(sec)
  if type(sec) ~= "number" or sec <= 0 then return nil end
  if sec >= 60 then return L.GIVE_MIN:format(math.floor(sec / 60 + 0.5)) end
  return L.GIVE_SEC:format(math.floor(sec))
end

-- "(active, 12 min)" in grey, "(yours, 4 min)", "(Camp)" in orange, or "".
local function StateText(s)
  if not s then return "" end
  if s.kind == "camp" then return "  |cffff8000(" .. L.CAMP .. ")|r" end
  local t = TimeLeft(s.left)
  local word = (s.kind == "own") and L.GIVE_OWN or L.GIVE_HAS
  return "  |cff8a8a8a(" .. word .. (t and (", " .. t) or "") .. ")|r"
end

-- Only a clear "no" of the client counts as out of range.
local function OutOfRange(unit, fam)
  local k = ns.known[fam]
  local f = (C_Spell and C_Spell.IsSpellInRange) or IsSpellInRange
  if not k or not f then return false end
  local ok, r = pcall(f, k.name, unit)
  if not ok then return false end
  r = Plain(r)
  return r == false or r == 0
end

------------------------------------------------------------------------
-- The window
------------------------------------------------------------------------
local W, esc
local buttons = {}
local cur          -- { name, short, class, level, unit, fams, picked, demo, t, missed, cast }

local function SetMacro(b, text)
  if b.macro == text then return end
  b.macro = text
  b:SetAttribute("macrotext", text)
end

local function ClassColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c and c.r then return c.r, c.g, c.b end
  return 1, 1, 1
end

local function ButtonTip(self)
  if not cur or not self.fam then return end
  local name = FamInfo(self.fam)
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:AddLine(name, 1, 1, 1)
  if self.state == "own" or self.state == "other" then
    local t = TimeLeft(self.left)
    GameTooltip:AddLine(L.GIVE_HAS_TIP .. (t and (" (" .. t .. ")") or ""), 0.6, 0.6, 0.6, true)
  elseif self.state == "camp" then
    GameTooltip:AddLine(L.STATE_CAMP, 1, 0.5, 0, true)
  end
  if self.mode == "low" then
    GameTooltip:AddLine(L.GIVE_LOW, 1, 0.3, 0.3, true)
  elseif self.mode == "blocked" then
    GameTooltip:AddLine(L.GIVE_PVP_BLOCK, 1, 0.3, 0.3, true)
  elseif self.mode == "arm" then
    GameTooltip:AddLine(L.GIVE_PVP_WARN, 1, 0.3, 0.3, true)
  elseif self.mode == "target" then
    GameTooltip:AddLine(L.GIVE_TIP_TARGET:format(cur.short), 0.6, 0.8, 1, true)
  else
    GameTooltip:AddLine(L.GIVE_TIP_CAST:format(cur.short), 0.6, 0.8, 1, true)
  end
  GameTooltip:Show()
end

local Refresh

local function AfterTarget()
  if not cur or cur.demo or Combat() then return end
  cur.missed = not FindUnit(cur.name)
  Refresh()
end

local function NewButton(i)
  local b = CreateFrame("Button", "BuffBarterGive" .. i, W, "SecureActionButtonTemplate")
  b:SetSize(BTN, BTN)
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetAttribute("type", "macro")
  b.border = b:CreateTexture(nil, "BACKGROUND")
  b.border:SetPoint("TOPLEFT", -2, 2)
  b.border:SetPoint("BOTTOMRIGHT", 2, -2)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints()
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.check = b:CreateTexture(nil, "OVERLAY")
  b.check:SetSize(16, 16)
  b.check:SetPoint("BOTTOMRIGHT", 3, -3)
  b.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
  b.hl = b:CreateTexture(nil, "HIGHLIGHT")
  b.hl:SetAllPoints()
  b.hl:SetColorTexture(1, 1, 1, 0.18)
  b:SetScript("OnEnter", ButtonTip)
  b:SetScript("OnLeave", GameTooltip_Hide)
  -- The macro may change the target, and with it the button, before
  -- PostClick runs: remember what this click was set up to do.
  b:SetScript("PreClick", function(self) self.clicked = self.mode end)
  b:HookScript("PostClick", function(self, mouse, down)
    local mode = self.clicked
    if not cur or cur.demo or not self.fam then return end
    if ns.ActionEdge and not ns.ActionEdge(down) then return end
    cur.t = GetTime()
    if mode == "arm" then
      if cur.unit and ns.Arm then ns.Arm(cur.unit) end
      Refresh()
    elseif mode == "target" then
      C_Timer.After(0.3, AfterTarget)
    elseif mode == "cast" then
      Give.last = { fam = self.fam, t = GetTime() }
      if cur.unit and cur.unit ~= "player" and ns.Remember then pcall(ns.Remember, cur.unit, self.fam) end
    end
  end)
  b:EnableMouse(true)   -- after the scripts, else the icon swallows clicks
  b:Hide()
  buttons[i] = b
  return b
end

local function Build()
  if W then return W end
  W = CreateFrame("Frame", "BuffBarterGive", ns.holder or UIParent)
  W:SetFrameStrata("DIALOG")
  W:SetClampedToScreen(true)
  W:EnableMouse(true)
  W:Hide()
  W.bg = W:CreateTexture(nil, "BACKGROUND")
  W.bg:SetAllPoints()
  W.bg:SetColorTexture(0.05, 0.07, 0.1, 0.94)
  W.edge = W:CreateTexture(nil, "BORDER")
  W.edge:SetPoint("TOPLEFT"); W.edge:SetPoint("TOPRIGHT"); W.edge:SetHeight(2)
  W.edge:SetColorTexture(0.3, 0.75, 1, 0.9)
  W.title = W:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  W.title:SetPoint("TOPLEFT", PAD, -8)
  W.title:SetJustifyH("LEFT")
  W.hint = W:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  W.hint:SetPoint("TOPLEFT", PAD, -(TOP + BTN + 8))
  W.hint:SetJustifyH("LEFT"); W.hint:SetJustifyV("TOP")
  W.close = CreateFrame("Button", nil, W)
  W.close:SetSize(16, 16)
  W.close:SetPoint("TOPRIGHT", -4, -5)
  W.close.x = W.close:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  W.close.x:SetPoint("CENTER")
  W.close.x:SetText("x")
  W.close:SetScript("OnClick", function() Give.Close() end)
  W.close:EnableMouse(true)
  -- Escape: a plain helper frame is on the list of windows Escape closes.
  -- The window itself has secure buttons and must stay off that list.
  esc = CreateFrame("Frame", "BuffBarterGiveEsc", UIParent)
  esc:Hide()
  esc:SetScript("OnHide", function() if W:IsShown() then Give.Close() end end)
  if UISpecialFrames then table.insert(UISpecialFrames, "BuffBarterGiveEsc") end
  return W
end

Refresh = function()
  if not W or not cur or not W:IsShown() or Combat() then return end
  local demo = cur.demo
  if not demo then
    cur.unit = FindUnit(cur.name)
    if cur.unit then
      cur.missed = nil
      local lvl = Plain(UnitLevel(cur.unit))
      if type(lvl) == "number" and lvl > 0 then cur.level = lvl end
      local _, class = UnitClass(cur.unit)
      class = Plain(class)
      if type(class) == "string" then cur.class = class end
      local full = UnitFull(cur.unit)
      if full then cur.name = full end
    end
  end
  local unit = cur.unit
  local state, best = {}, nil
  if unit then state, best = ReadState(unit) end
  if demo then
    best = cur.fams[1]
    if cur.fams[2] then state[cur.fams[2]] = { kind = "other", left = 12 * 60 } end
  end
  local r, g, b = ClassColor(cur.class)
  W.title:SetText(("|cff4dbfffBuffBarter|r  |cff%02x%02x%02x%s|r%s"):format(
    math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5), cur.name,
    cur.level and ("  |cff8a8a8a" .. cur.level .. "|r") or ""))

  local pvp = unit and unit ~= "player" and ns.WouldFlag and ns.WouldFlag(unit)
  local blocked = pvp and DB().pvpMode == "block"
  local needsArm = pvp and not blocked and not (ns.IsArmed and ns.IsArmed(unit))
  local isTarget = unit and unit ~= "player" and Is(UnitIsUnit, "target", unit)
  local allHave = true
  for i, bt in ipairs(buttons) do
    local fam = cur.fams[i]
    if fam then
      local name, icon = FamInfo(fam)
      local s = state[fam]
      local kind = s and s.kind
      local has = (kind == "own" or kind == "other")
      if not has then allHave = false end
      bt.fam, bt.state, bt.left = fam, kind, s and s.left
      bt.icon:SetTexture(icon)
      bt.icon:SetDesaturated(has and true or false)
      bt.check:SetShown(has and true or false)
      local mode, macro = "cast", nil
      if demo then
        mode = "demo"
      elseif not unit then
        mode, macro = "target", "/tar " .. cur.name
      elseif unit ~= "player" and ns.CanReceive and not ns.CanReceive(unit, fam) then
        mode = "low"
      elseif blocked then
        mode = "blocked"
      elseif needsArm then
        mode = "arm"
      else
        local spell = ns.CastName(fam, cur.level)
        if not spell then
          mode = "low"
        elseif unit == "player" then
          macro = "/cast [@player] " .. spell
        elseif isTarget then
          macro = "/cast [@target,help,nodead] " .. spell
        else
          macro = "/tar " .. cur.name .. "\n/cast [@target,help,nodead] " .. spell .. "\n/targetlasttarget"
        end
      end
      bt.mode = mode
      SetMacro(bt, macro)
      local off = (mode == "low" or mode == "blocked")
      bt:SetAlpha(off and 0.35 or 1)
      if pvp and not off then bt.border:SetColorTexture(1, 0.1, 0.1, 0.9)
      elseif fam == cur.picked then bt.border:SetColorTexture(0.3, 0.75, 1, 1)
      elseif fam == best then bt.border:SetColorTexture(0.95, 0.75, 0.25, 1)
      else bt.border:SetColorTexture(0, 0, 0, 0.9) end
      bt:Show()
    else
      bt.fam = nil
      SetMacro(bt, nil)
      bt:Hide()
    end
  end

  local hint, hr, hg, hb = L.GIVE_HINT:format(cur.short), 0.8, 0.8, 0.8
  if not demo then
    if not unit then
      if cur.missed then hint, hr, hg, hb = L.GIVE_NOT_NEAR:format(cur.short), 1, 0.3, 0.3
      else hint = L.GIVE_TARGET_FIRST:format(cur.short) end
    elseif blocked then hint, hr, hg, hb = L.GIVE_PVP_BLOCK, 1, 0.3, 0.3
    elseif needsArm then hint, hr, hg, hb = L.GIVE_PVP_WARN, 1, 0.3, 0.3 end
  end
  W.hint:SetText(hint); W.hint:SetTextColor(hr, hg, hb)

  -- everything landed: nothing left to do here
  if not demo and cur.cast and unit and allHave then Give.Close() end
end

local function Place(index)
  local n = #cur.fams
  local width = math.max(PAD * 2 + n * BTN + (n - 1) * GAP, 230)
  local height = TOP + BTN + 8 + 30 + 6
  W:SetSize(width, height)
  W.hint:SetWidth(width - PAD * 2)
  for i = 1, n do
    local b = buttons[i] or NewButton(i)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", W, "TOPLEFT", PAD + (i - 1) * (BTN + GAP), -TOP)
  end
  W:ClearAllPoints()
  if index and GetCursorPosition then
    -- the chosen buff lands under the mouse: the next click casts it
    local scale = UIParent:GetEffectiveScale() or 1
    if scale <= 0 then scale = 1 end
    local x, y = GetCursorPosition()
    x, y = (x or 0) / scale, (y or 0) / scale
    local left = x - (PAD + (index - 1) * (BTN + GAP) + BTN / 2)
    local top = y + TOP + BTN / 2
    local sw, sh = UIParent:GetWidth() or 0, UIParent:GetHeight() or 0
    if sw > width then left = math.max(0, math.min(left, sw - width)) end
    if sh > height then top = math.max(height, math.min(top, sh)) end
    W:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
  else
    W:SetPoint("CENTER", UIParent, "CENTER", 0, 140)
  end
end

-- info: { name = "First Last", class = CLASS or nil, level = n or nil, demo = true or nil }
-- fam: the buff chosen in the menu (its icon goes under the mouse), or nil.
function Give.Open(info, fam)
  if type(info) ~= "table" or type(info.name) ~= "string" or info.name == "" then return false end
  if Combat() then Print(L.COMBAT_WAIT) return false end
  local unit = (not info.demo) and FindUnit(info.name) or nil
  local class = info.class
  if unit then
    local _, c = UnitClass(unit)
    class = Plain(c) or class
  end
  local fams = MyFams(class, info.demo)
  if #fams == 0 then Print(L.GIVE_NONE) return false end
  Build()
  cur = {
    name = info.name, short = info.name:match("^(%S+)") or info.name, class = class, level = info.level,
    fams = fams, picked = fam, demo = info.demo and true or nil, t = GetTime(),
  }
  local index
  for i, f in ipairs(fams) do if f == fam then index = i end end
  Place(index)
  W:Show()
  esc:Show()
  Refresh()
  return true
end

function Give.Close()
  if not W or Combat() then return end
  for _, b in ipairs(buttons) do SetMacro(b, nil) end
  cur = nil
  W:Hide()
  if esc:IsShown() then esc:Hide() end
end

function Give.IsShown() return W and W:IsShown() and cur ~= nil or false end
function Give.Current() return cur end
function Give.Buttons() return buttons end

------------------------------------------------------------------------
-- Right-click menu of player names
------------------------------------------------------------------------
-- Who the menu is about, or nil when it is nobody I could buff.
local function MenuInfo(ctx)
  if type(ctx) ~= "table" then return nil end
  local unit = Plain(ctx.unit)
  if type(unit) == "string" then
    if not Is(UnitIsPlayer, unit) or Is(UnitIsUnit, unit, "player") then return nil end
    if not Is(UnitCanAssist, "player", unit) then return nil end
    local full = UnitFull(unit)
    if not full then return nil end
    local _, class = UnitClass(unit)
    return { name = full, class = Plain(class) }
  end
  if ctx.bnetIDAccount then return nil end
  local name, sur = Plain(ctx.name), Plain(ctx.surname)
  if type(name) ~= "string" or name == "" then return nil end
  if type(sur) == "string" and sur ~= "" then name = name .. " " .. sur end
  name = name:gsub("%-", " ")
  if SameName(UnitFull("player"), name) then return nil end
  if Give.demoOn and SameName(name, DEMO_NAME) then
    return { name = DEMO_NAME, class = "PRIEST", level = 60, demo = true }
  end
  -- the class of a chat sender, when the client tells it
  local class
  local guid = Plain(ctx.guid)
  local line = Plain(ctx.lineID)
  if type(guid) ~= "string" and line and C_ChatInfo and C_ChatInfo.GetChatLineSenderGUID then
    local ok, g = pcall(C_ChatInfo.GetChatLineSenderGUID, line)
    if ok then guid = Plain(g) end
  end
  if type(guid) == "string" and guid ~= "" and GetPlayerInfoByGUID then
    local ok, _, cls = pcall(GetPlayerInfoByGUID, guid)
    if ok then class = Plain(cls) end
  end
  return { name = name, class = type(class) == "string" and class or nil }
end
Give.MenuInfo = MenuInfo

-- The macro a click on the row runs. Without one the second value says
-- why: "pvp" (the window asks first), "off" (nothing to click) plus a
-- short reason for the row, or "window".
local function DirectMacro(info, fam, unit)
  if info.demo or not ns.known[fam] then return nil, "window" end
  if unit == "player" then return nil, "window" end
  if unit then
    if ns.CanReceive and not ns.CanReceive(unit, fam) then return nil, "off", L.GIVE_LOW_SHORT end
    if ns.WouldFlag and ns.WouldFlag(unit) then
      if DB().pvpMode == "block" then return nil, "off", L.PVP_LABEL end
      return nil, "pvp", L.PVP_LABEL
    end
    local lvl = Plain(UnitLevel(unit))
    if type(lvl) ~= "number" or lvl <= 0 then lvl = nil end
    local spell = ns.CastName(fam, lvl)
    if not spell then return nil, "off", L.GIVE_LOW_SHORT end
    if Is(UnitIsUnit, "target", unit) then return "/cast [@target,help,nodead] " .. spell end
    return "/tar " .. info.name .. "\n/cast [@target,help,nodead] " .. spell .. "\n/targetlasttarget"
  end
  -- Not in view: level and PvP flag are unknown. Highest rank, and the
  -- target is cleared first so a failed /tar can never buff my old target.
  if DB().pvpMode == "block" then return nil, "window" end
  return "/cleartarget\n/tar " .. info.name .. "\n/cast [@target,help,nodead] " .. ns.known[fam].name
    .. "\n/targetlasttarget"
end
Give.DirectMacro = DirectMacro

-- What the menu shows for one player:
--   { note = "Ann is out of range." }                      one grey line, nothing to click
--   { entries = { { fam, text, mode, macro, unit } ... } } suggested buff first
-- mode: "direct" (the click casts), "pvp" and "window" (the row opens the
-- window), "off" (greyed out).
local function MenuModel(info)
  local unit = (not info.demo) and FindUnit(info.name) or nil
  if unit then
    local _, c = UnitClass(unit)
    info.class = Plain(c) or info.class
  end
  local fams = MyFams(info.class, info.demo)
  if #fams == 0 then return nil end
  local short = info.name:match("^(%S+)") or info.name
  if unit and unit ~= "player" then
    if Is(UnitIsDeadOrGhost, unit) then return { note = L.GIVE_DEAD:format(short) } end
    if OutOfRange(unit, fams[1]) then return { note = L.GIVE_OUT_OF_RANGE:format(short) } end
  end
  local state, best = {}, nil
  if unit then state, best = ReadState(unit) end
  if info.demo then
    best = fams[1]
    if fams[2] then state[fams[2]] = { kind = "other", left = 12 * 60 } end
  end
  local list = {}
  local function add(fam)
    local name, icon = FamInfo(fam)
    local macro, why, reason = DirectMacro(info, fam, unit)
    local mode = macro and "direct" or why
    local text = ("|T%s:16:16:0:0:64:64:5:59:5:59|t %s"):format(tostring(icon), name) .. StateText(state[fam])
    if mode == "off" then
      text = ("|T%s:16:16:0:0:64:64:5:59:5:59|t |cff8a8a8a%s  (%s)|r"):format(tostring(icon), name, reason or "")
    elseif mode == "pvp" then
      text = text .. "  |cffff4040(" .. (reason or "PvP") .. ")|r"
    end
    list[#list + 1] = { fam = fam, text = text, mode = mode, macro = macro, unit = unit }
  end
  if best then for _, f in ipairs(fams) do if f == best then add(f) end end end
  for _, f in ipairs(fams) do if f ~= best then add(f) end end
  return { entries = list }
end
Give.MenuModel = MenuModel

------------------------------------------------------------------------
-- One click: secure buttons over the menu rows
------------------------------------------------------------------------
local overlays = {}      -- secure buttons, children of our own holder
local rows = {}          -- rows of the menu that is open: { frame, text, info, fam, macro, unit }
local menuTime = 0       -- when the last of our menus was filled
local tracker = CreateFrame("Frame")


local function CloseMenus()
  pcall(function() Menu.GetManager():CloseMenus() end)
end

local function NewOverlay(i)
  local o = CreateFrame("Button", "BuffBarterGiveRow" .. i, ns.holder or UIParent, "SecureActionButtonTemplate")
  o:SetFrameStrata("TOOLTIP")          -- above the menu (FULLSCREEN_DIALOG)
  o:RegisterForClicks("AnyUp", "AnyDown")
  o:SetAttribute("type", "macro")
  o.hl = o:CreateTexture(nil, "HIGHLIGHT")
  o.hl:SetAllPoints()
  o.hl:SetColorTexture(1, 1, 1, 0.12)
  o:SetScript("PreClick", function(self) self.clicked = self.row end)
  o:HookScript("PostClick", function(self, mouse, down)
    local r = self.clicked
    if not r or (ns.ActionEdge and not ns.ActionEdge(down)) then return end
    if r.unit then
      if ns.Remember then pcall(ns.Remember, r.unit, r.fam) end
    else
      if ns.RememberName then pcall(ns.RememberName, r.info.name, r.fam, r.info.class) end
      -- Out of view nobody can tell beforehand whether the buff can land
      -- (not nearby, range, rank too high for a low player): say so in
      -- the chat if no cast follows. No window.
      local try = { info = r.info, fam = r.fam, t = GetTime() }
      Give.direct = try
      C_Timer.After(1.5, function()
        if Give.direct ~= try then return end
        Give.direct = nil
        Print(L.GIVE_MISSED:format(try.info.name:match("^(%S+)") or try.info.name))
      end)
    end
    if not Combat() then CloseMenus() end
  end)
  o:EnableMouse(true)
  o:Hide()
  overlays[i] = o
  return o
end

local function RowText(frame)
  local fs = frame.fontString
  if type(fs) ~= "table" or not fs.GetText then return nil end
  local ok, t = pcall(fs.GetText, fs)
  return ok and Plain(t) or nil
end

local function DropOverlays()
  if Combat() then return end
  for _, o in ipairs(overlays) do
    SetMacro(o, nil)
    o.row = nil
    o:Hide()
  end
end

-- Runs every frame while one of our menus is open: keeps each button on
-- its row and takes it away as soon as the row is gone or reused.
local function PlaceOverlays()
  if Combat() then return end
  local alive = false
  for i, r in ipairs(rows) do
    local o = overlays[i]
    local f = r.frame
    local ok, vis = pcall(f.IsVisible, f)
    local l, b, w, h
    if ok and Plain(vis) and RowText(f) == r.text then
      local okr, rl, rb, rw, rh = pcall(f.GetRect, f)
      if okr then l, b, w, h = Plain(rl), Plain(rb), Plain(rw), Plain(rh) end
    end
    if type(l) == "number" and type(b) == "number" and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then
      local s = 1
      local oks, fs = pcall(f.GetEffectiveScale, f)
      local us = UIParent:GetEffectiveScale()
      if oks and type(Plain(fs)) == "number" and type(us) == "number" and us > 0 then s = fs / us end
      l, b, w, h = l * s, b * s, w * s, h * s
      o = o or NewOverlay(i)
      if o.l ~= l or o.b ~= b or o.w ~= w or o.h ~= h or not o:IsShown() then
        o.l, o.b, o.w, o.h = l, b, w, h
        o:ClearAllPoints()
        o:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, b)
        o:SetSize(w, h)
        o:Show()
      end
      o.row = r
      SetMacro(o, r.macro)
      r.seen = true
      alive = true
    else
      if o and (o:IsShown() or o.macro) then SetMacro(o, nil); o.row = nil; o:Hide() end
      -- a row that never showed up may still be on its way for a moment
      if not r.seen and GetTime() - r.t < 1 then alive = true end
    end
  end
  for i = #rows + 1, #overlays do
    local o = overlays[i]
    if o:IsShown() or o.macro then SetMacro(o, nil); o.row = nil; o:Hide() end
  end
  -- the rows of a menu that was just filled get their frames a moment later
  if not alive and GetTime() - menuTime >= 1 then
    tracker:SetScript("OnUpdate", nil)
  end
end
Give.PlaceOverlays = PlaceOverlays
Give.tracker = tracker
function Give.Overlays() return overlays end

local function Nothing() end

local function OnMenu(owner, root, ctx)
  if DB().playerMenu == false or Combat() then return end
  if type(root) ~= "table" or not root.CreateButton then return end
  local info = MenuInfo(ctx)
  if not info then return end
  local model = MenuModel(info)
  if not model then return end
  local fresh = {}
  -- nothing above touches the menu; from here on only plain additions
  if root.CreateDivider then root:CreateDivider() end
  if root.CreateTitle then root:CreateTitle("BuffBarter") end
  local function GreyRow(text)
    local el = root:CreateButton(text, Nothing)
    if type(el) == "table" and el.SetEnabled then el:SetEnabled(false) end
  end
  if model.note then
    GreyRow("|cff8a8a8a" .. model.note .. "|r")
  else
    for _, e in ipairs(model.entries) do
      local fam = e.fam
      if e.mode == "off" then
        GreyRow(e.text)
      else
        local el = root:CreateButton(e.text, function() Give.Open(info, fam) end)
        if e.mode == "direct" and type(el) == "table" and el.AddInitializer then
          local row = { text = e.text, info = info, fam = fam, macro = e.macro, unit = e.unit, t = GetTime() }
          -- the initializer hands over the row's frame: that is where our button goes
          el:AddInitializer(function(frame)
            if type(frame) ~= "table" or not frame.GetRect then return end
            row.frame = frame
            row.t = GetTime()
            fresh[#fresh + 1] = row
          end)
        end
      end
    end
  end
  rows = fresh
  menuTime = GetTime()
  tracker:SetScript("OnUpdate", PlaceOverlays)
end
Give.OnMenu = OnMenu

local function SafeMenu(owner, root, ctx)
  local ok, err = pcall(OnMenu, owner, root, ctx)
  if not ok and DB().debug then Print("menu: " .. tostring(err)) end
end

local function HookMenus()
  if Give.hooked or not (Menu and Menu.ModifyMenu) then return end
  Give.hooked = true
  for _, tag in ipairs(MENU_TAGS) do pcall(Menu.ModifyMenu, tag, SafeMenu) end
end

------------------------------------------------------------------------
-- Slash commands and demo
------------------------------------------------------------------------
-- /barter give First Last   (no name: your target)
function Give.Slash(msg)
  if Combat() then Print(L.COMBAT_WAIT) return end
  local name = type(msg) == "string" and msg:match("^%s*%S+%s+(.-)%s*$") or ""
  if name == "" then
    if Is(UnitExists, "target") and Is(UnitIsPlayer, "target") then name = UnitFull("target") or "" end
  end
  if name == "" then Print(L.GIVE_USAGE) return end
  name = name:gsub("%-", " ")
  local unit = FindUnit(name)
  Give.Open({ name = unit and UnitFull(unit) or name })
end

function Give.ToggleMenu()
  local db = DB()
  db.playerMenu = (db.playerMenu == false)
  Print(db.playerMenu and L.MENU_ON or L.MENU_OFF)
  if db.playerMenu and not (Menu and Menu.ModifyMenu) then Print(L.MENU_MISSING) end
end

-- /barter demo menu: a whisper from an invented player whose name can be
-- right-clicked, and the window for that player. Nothing is cast.
function Give.Demo(on)
  if not on then
    Give.demoOn = nil
    if cur and cur.demo then Give.Close() end
    return
  end
  if Combat() then return end
  Give.demoOn = true
  local c = ChatTypeInfo and ChatTypeInfo.WHISPER or { r = 1, g = 0.5, b = 1 }
  local link = "|Hplayer:" .. DEMO_LINK .. "|h[" .. DEMO_NAME .. "]|h"
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    DEFAULT_CHAT_FRAME:AddMessage((CHAT_WHISPER_GET or "%s whispers: "):format(link) .. L.GIVE_DEMO_WHISPER, c.r, c.g, c.b)
  end
  Give.Open({ name = DEMO_NAME, class = "PRIEST", level = 60, demo = true })
  Print(L.GIVE_DEMO_HINT)
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event, arg1, arg2, arg3)
  if event == "PLAYER_LOGIN" then
    HookMenus()
    self:RegisterEvent("PLAYER_REGEN_DISABLED")
    self:RegisterEvent("PLAYER_TARGET_CHANGED")
    self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    C_Timer.NewTicker(0.3, function()
      if not W or not cur or not W:IsShown() or Combat() then return end
      if not cur.demo and GetTime() - cur.t > OPEN_TIME then Give.Close() return end
      Refresh()
    end)
  elseif event == "PLAYER_REGEN_DISABLED" then
    -- fires just before the lockdown: the last moment the window may be hidden
    if W and W:IsShown() then Give.Close() end
    DropOverlays()
    rows = {}
    tracker:SetScript("OnUpdate", nil)
    Give.direct = nil
  elseif event == "PLAYER_TARGET_CHANGED" then
    if cur then Refresh() end
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    -- a click on a menu row landed: no window needed
    local try = Give.direct
    if try and GetTime() - try.t <= 3 then
      local tk = ns.known[try.fam]
      local tid, tname = Plain(arg3), nil
      if tid and C_Spell and C_Spell.GetSpellInfo then
        local ok, i = pcall(C_Spell.GetSpellInfo, tid)
        if ok and i then tname = Plain(i.name) end
      end
      if tk and tname and tname == tk.name then Give.direct = nil end
    end
    local last = Give.last
    if not (cur and last) or cur.demo or GetTime() - last.t > 3 then return end
    local id = Plain(arg3)
    local k = ns.known[last.fam]
    local name
    if id and C_Spell and C_Spell.GetSpellInfo then
      local ok, i = pcall(C_Spell.GetSpellInfo, id)
      if ok and i then name = Plain(i.name) end
    end
    if not (k and name and name == k.name) then return end
    Give.last = nil
    cur.cast = true
    cur.t = GetTime()
    -- one blessing per paladin and target, a single buff: done
    local d = ns.BUFFS[last.fam]
    if (d and d.blessing) or #cur.fams <= 1 then
      C_Timer.After(0.6, function() if cur and cur.cast and not Combat() then Give.Close() end end)
    end
  end
end)
