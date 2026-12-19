local ADDON, ns = ...
local R = ns.R
local L = ns.L

------------------------------------------------------------------------
-- Raid planner window. Flat dark style like the buff list, real spell
-- icons for buffs, drawn pixel icons for roles and tools.
------------------------------------------------------------------------
local U = {}   -- shared helpers of this file
R.UI = U

local C = {
  bg = { 0.035, 0.05, 0.075, 1 }, bar = { 0.06, 0.085, 0.12, 1 }, panel = { 1, 1, 1, 0.035 },
  line = { 0.2, 0.25, 0.33, 1 }, accent = { 1, 0.78, 0.25 }, dim = { 0.6, 0.64, 0.7 },
  good = { 0.3, 0.85, 0.4 }, warn = { 1, 0.68, 0.2 }, bad = { 0.95, 0.3, 0.3 }, camp = { 1, 0.5, 0.1 },
  idle = { 0.3, 0.34, 0.4 },
}
U.C = C
local W, H = 884, 600
local PAD = 14
local CW = W - 2 * PAD          -- content width
local BOX_W = math.floor((CW - 3 * 10) / 4)
local ROW_H = 19

------------------------------------------------------------------------
-- Pixel icons (16 x 16, same system as the buff list title bar)
------------------------------------------------------------------------
local P = ns.PIXEL_ICONS
P.TANK = { acc = { 0.35, 0.62, 1 },
  { "A", 3, 2, 10, 7 }, { "A", 4, 9, 8, 2 }, { "A", 5, 11, 6, 2 }, { "A", 7, 13, 2, 1 }, { "W", 7, 3, 2, 8 }, { "W", 4, 5, 8, 2 } }
P.HEALER = { acc = { 0.3, 0.88, 0.42 },
  { "A", 6, 2, 4, 12 }, { "A", 2, 6, 12, 4 }, { "W", 7, 3, 2, 2 } }
P.MELEE = { acc = { 0.95, 0.38, 0.32 },
  { "W", 11, 2, 3, 2 }, { "W", 10, 3, 3, 2 }, { "W", 9, 4, 3, 2 }, { "W", 8, 5, 3, 2 }, { "W", 7, 6, 3, 2 },
  { "W", 6, 7, 3, 2 }, { "A", 3, 8, 6, 2 }, { "A", 5, 6, 2, 6 }, { "A", 3, 11, 2, 2 }, { "A", 2, 12, 2, 2 } }
P.RANGED = { acc = { 0.72, 0.88, 0.3 },
  { "A", 4, 2, 3, 2 }, { "A", 3, 3, 2, 10 }, { "A", 4, 12, 3, 2 }, { "W", 6, 3, 1, 10 },
  { "W", 6, 8, 8, 1 }, { "W", 12, 7, 2, 3 }, { "A", 7, 7, 2, 3 } }
P.CASTER = { acc = { 0.72, 0.5, 1 },
  { "A", 5, 3, 6, 9 }, { "A", 4, 5, 8, 6 }, { "A", 6, 2, 4, 1 }, { "W", 6, 5, 2, 2 }, { "A", 7, 12, 2, 2 } }
P.CROWN = { acc = { 1, 0.8, 0.2 },
  { "A", 2, 10, 12, 3 }, { "A", 2, 5, 2, 5 }, { "A", 7, 3, 2, 7 }, { "A", 12, 5, 2, 5 }, { "A", 4, 8, 8, 2 }, { "W", 7, 11, 2, 1 } }
P.LOCK = { acc = { 0.95, 0.8, 0.35 },
  { "W", 5, 2, 6, 2 }, { "W", 4, 3, 2, 5 }, { "W", 10, 3, 2, 5 }, { "A", 3, 7, 10, 7 }, { "K", 7, 9, 2, 3 } }
P.WAND = { acc = { 0.55, 0.8, 1 },
  { "W", 2, 12, 2, 2 }, { "W", 3, 11, 2, 2 }, { "W", 4, 10, 2, 2 }, { "W", 5, 9, 2, 2 }, { "W", 6, 8, 2, 2 },
  { "A", 10, 2, 2, 7 }, { "A", 7, 4, 8, 2 }, { "A", 8, 3, 2, 1 }, { "A", 12, 7, 2, 1 } }
P.RAID = { acc = { 1, 0.78, 0.25 },
  { "A", 2, 4, 3, 3 }, { "A", 6, 2, 4, 4 }, { "A", 11, 4, 3, 3 }, { "A", 1, 8, 5, 5 }, { "A", 5, 7, 6, 7 }, { "A", 10, 8, 5, 5 } }
P.SOUND = { acc = { 0.55, 0.8, 1 },
  { "W", 2, 6, 3, 4 }, { "W", 5, 4, 2, 8 }, { "A", 9, 5, 1, 6 }, { "A", 11, 3, 1, 10 }, { "A", 13, 6, 1, 4 } }
-- at most 15 rectangles per icon: each one gets its own texture sublevel (-8 .. 7)
P.CLOSE = { acc = { 0.85, 0.85, 0.9 },
  { "A", 3, 3, 3, 3 }, { "A", 4, 4, 3, 3 }, { "A", 5, 5, 3, 3 }, { "A", 6, 6, 3, 3 }, { "A", 7, 7, 3, 3 },
  { "A", 8, 8, 3, 3 }, { "A", 9, 9, 3, 3 },
  { "A", 9, 3, 3, 3 }, { "A", 8, 4, 3, 3 }, { "A", 7, 5, 3, 3 }, { "A", 5, 7, 3, 3 },
  { "A", 4, 8, 3, 3 }, { "A", 3, 9, 3, 3 } }

------------------------------------------------------------------------
-- Small building blocks
------------------------------------------------------------------------
function U.Tex(parent, layer, c, a)
  local t = parent:CreateTexture(nil, layer or "ARTWORK")
  if c then t:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1) end
  return t
end

function U.Border(f, c, a)
  if not f.bd then
    f.bd = {}
    for i = 1, 4 do f.bd[i] = f:CreateTexture(nil, "OVERLAY", nil, 6) end
    f.bd[1]:SetPoint("TOPLEFT"); f.bd[1]:SetPoint("TOPRIGHT"); f.bd[1]:SetHeight(1)
    f.bd[2]:SetPoint("BOTTOMLEFT"); f.bd[2]:SetPoint("BOTTOMRIGHT"); f.bd[2]:SetHeight(1)
    f.bd[3]:SetPoint("TOPLEFT"); f.bd[3]:SetPoint("BOTTOMLEFT"); f.bd[3]:SetWidth(1)
    f.bd[4]:SetPoint("TOPRIGHT"); f.bd[4]:SetPoint("BOTTOMRIGHT"); f.bd[4]:SetWidth(1)
  end
  for i = 1, 4 do f.bd[i]:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1) end
end

function U.Text(parent, template, c)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  if c then fs:SetTextColor(c[1], c[2], c[3]) end
  fs:SetJustifyH("LEFT")
  return fs
end

function U.Tip(f, fn)
  f:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    fn(self, GameTooltip)
    GameTooltip:Show()
    if self.hl then self.hl:Show() end
  end)
  f:SetScript("OnLeave", function(self)
    GameTooltip_Hide()
    if self.hl then self.hl:Hide() end
  end)
end

function U.ClassColor(class)
  local c = R.CLASS_COLORS[class] or { 1, 1, 1 }
  return c[1], c[2], c[3]
end

function U.ClassHex(class)
  local r, g, b = U.ClassColor(class)
  return ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
end

function U.ClassName(class)
  return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or class
end

-- Class crest (atlas on the modern client, else the character creation sheet).
local CLASS_SHEET = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
function U.ClassTex(tex, class)
  tex:SetTexCoord(0, 1, 0, 1)
  local atlas = class and ("classicon-" .. class:lower())
  if atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) and tex.SetAtlas then
    tex:SetAtlas(atlas)
    return
  end
  if class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class] then
    tex:SetTexture(CLASS_SHEET)
    tex:SetTexCoord(unpack(CLASS_ICON_TCOORDS[class]))
    return
  end
  tex:SetTexture(R.CLASS_ICON[class])
  tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end

function U.RoleName(role) return L["R_ROLE_" .. (role or "MELEE")] end

-- Icon tile: real spell texture, 1 px border, optional count text.
function U.Icon(parent, size)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  b.bg = U.Tex(b, "BACKGROUND", { 0, 0, 0, 0.6 })
  b.bg:SetAllPoints()
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 1, -1); b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.hl = U.Tex(b, "HIGHLIGHT", { 1, 1, 1, 0.15 })
  b.hl:SetAllPoints(); b.hl:Hide()
  U.Border(b, C.line)
  function b:Set(tex, state)
    self.icon:SetTexture(tex)
    local desat = (state == "plan" or state == "off" or state == "none")
    if self.icon.SetDesaturated then self.icon:SetDesaturated(desat) end
    self.icon:SetAlpha(state == "none" and 0.25 or (state == "off" and 0.4 or (state == "plan" and 0.6 or 1)))
    local c = (state == "good" or state == "on") and C.good or state == "warn" and C.warn or state == "bad" and C.bad
      or state == "camp" and C.camp or state == "gold" and C.accent or C.line
    U.Border(self, c)
  end
  return b
end

-- Flat text button.
function U.Button(parent, text, w, pixel)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w or 120, 22)
  b.bg = U.Tex(b, "BACKGROUND", { 0.12, 0.16, 0.22, 1 })
  b.bg:SetAllPoints()
  U.Border(b, C.line)
  b.hl = U.Tex(b, "HIGHLIGHT", { 1, 1, 1, 0.08 })
  b.hl:SetAllPoints()
  local x = 8
  if pixel then
    b.px = CreateFrame("Frame", nil, b)
    b.px:SetSize(16, 16); b.px:SetPoint("LEFT", 5, 0)
    ns.PixelIcon(b.px, pixel)
    b.px.iconBg:SetColorTexture(0, 0, 0, 0)
    x = 24
  end
  b.text = U.Text(b, "GameFontHighlightSmall")
  if (w or 120) < 40 and not pixel then
    b.text:SetPoint("CENTER", 0, 0)
  else
    b.text:SetPoint("LEFT", x, 0); b.text:SetPoint("RIGHT", -6, 0)
  end
  b.text:SetJustifyH(pixel and "LEFT" or "CENTER")
  b.text:SetText(text)
  function b:SetEnabledLook(on)
    self.text:SetTextColor(on and 1 or 0.5, on and 1 or 0.5, on and 1 or 0.5)
    self:SetAlpha(on and 1 or 0.7)
    self.enabledLook = on
  end
  b.enabledLook = true
  return b
end

-- Pixel icon button (role, lock, crown ...).
function U.Pixel(parent, kind, size)
  local f = CreateFrame("Button", nil, parent)
  f:SetSize(16, 16)
  ns.PixelIcon(f, kind)
  f.iconBg:SetColorTexture(0, 0, 0, 0)
  if size and size ~= 16 then f:SetScale(size / 16) end
  return f
end

-- Role button: one pixel icon per role, only the current one is shown.
function U.RoleButton(parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(16, 16)
  b.kinds = {}
  for _, role in ipairs(R.ROLES) do
    local f = CreateFrame("Frame", nil, b)
    f:SetAllPoints()
    ns.PixelIcon(f, role)
    f.iconBg:SetColorTexture(0, 0, 0, 0)
    f:Hide()
    b.kinds[role] = f
  end
  function b:SetRole(role)
    for k, f in pairs(self.kinds) do f:SetShown(k == role) end
  end
  return b
end

-- Widget pools so a refresh does not create new frames.
function U.Pool(create)
  return { items = {}, n = 0, create = create }
end
function U.Reset(p) p.n = 0 end
function U.Take(p)
  p.n = p.n + 1
  local it = p.items[p.n]
  if not it then it = p.create(); p.items[p.n] = it end
  it:Show()
  return it
end
function U.Finish(p) for i = p.n + 1, #p.items do p.items[i]:Hide() end end

------------------------------------------------------------------------
-- Flyout menu (choose a blessing, aura, totem)
------------------------------------------------------------------------
do
  local fly, catcher
  local rows = {}
  function U.Flyout(anchor, options, onPick)
    if not fly then
      catcher = CreateFrame("Button", nil, UIParent)
      catcher:SetAllPoints(UIParent)
      catcher:SetFrameStrata("FULLSCREEN")
      catcher:RegisterForClicks("AnyUp")
      catcher:SetScript("OnClick", function() fly:Hide(); catcher:Hide() end)
      fly = CreateFrame("Frame", "BuffBarterRaidFlyout", UIParent)
      fly:SetFrameStrata("FULLSCREEN_DIALOG")
      fly.bg = U.Tex(fly, "BACKGROUND", { 0.05, 0.07, 0.1, 0.98 })
      fly.bg:SetAllPoints()
      U.Border(fly, C.accent, 0.6)
      fly:SetScript("OnHide", function() catcher:Hide() end)
    end
    for _, r in ipairs(rows) do r:Hide() end
    for i, o in ipairs(options) do
      local r = rows[i]
      if not r then
        r = CreateFrame("Button", nil, fly)
        r:SetSize(200, 26)
        r.hl = U.Tex(r, "HIGHLIGHT", { 1, 1, 1, 0.1 }); r.hl:SetAllPoints()
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(20, 20); r.icon:SetPoint("LEFT", 6, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.text = U.Text(r, "GameFontHighlightSmall")
        r.text:SetPoint("LEFT", r.icon, "RIGHT", 8, 0); r.text:SetPoint("RIGHT", -6, 0)
        r.note = U.Text(r, "GameFontDisableSmall")
        r.note:SetPoint("RIGHT", -6, 0); r.note:SetJustifyH("RIGHT")
        r:RegisterForClicks("AnyUp")
        rows[i] = r
      end
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 26)
      if o.class then
        U.ClassTex(r.icon, o.class)
      else
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.icon:SetTexture(o.icon or "Interface\\Buttons\\UI-GroupLoot-Pass-Up")
      end
      if r.icon.SetDesaturated then r.icon:SetDesaturated(o.disabled and true or false) end
      r.text:SetText(o.label)
      r.text:SetTextColor(o.disabled and 0.5 or 1, o.disabled and 0.5 or 1, o.disabled and 0.5 or 1)
      r.note:SetText(o.note or "")
      r:SetScript("OnClick", function()
        if o.disabled then return end
        fly:Hide()
        onPick(o.value)
      end)
      r:Show()
    end
    fly:SetSize(208, 8 + #options * 26)
    fly:ClearAllPoints()
    fly:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    fly:SetClampedToScreen(true)
    catcher:Show(); fly:Show()
  end
  function U.CloseFlyout() if fly then fly:Hide() end end
end

------------------------------------------------------------------------
-- Main window
------------------------------------------------------------------------
local F
local tabs, pages = {}, {}
U.pages = pages

local function SavePos()
  local db = BuffBarterDB and BuffBarterDB.raid
  if not db or not F then return end
  local left, top = F:GetLeft(), F:GetTop()
  if not left or not top then return end
  db.pos = { "TOPLEFT", "BOTTOMLEFT", left, top }
end

local function SelectTab(i)
  R.DB().tab = i
  for j, t in ipairs(tabs) do
    local on = (j == i)
    t.text:SetTextColor(on and 1 or C.dim[1], on and 1 or C.dim[2], on and 1 or C.dim[3])
    t.line:SetShown(on)
    t.bg:SetShown(on)
    pages[j]:SetShown(on)
  end
  U.CloseFlyout()
  R.Refresh()
end
U.SelectTab = SelectTab

local function Build()
  if F then return end
  F = CreateFrame("Frame", "BuffBarterRaidFrame", UIParent)
  F:SetSize(W, H)
  F:SetFrameStrata("HIGH")
  F:SetToplevel(true)
  F:SetClampedToScreen(true)
  F:SetMovable(true)
  local pos = BuffBarterDB and BuffBarterDB.raid and BuffBarterDB.raid.pos
  if pos then F:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else F:SetPoint("TOP", UIParent, "TOP", 0, -110) end
  table.insert(UISpecialFrames, "BuffBarterRaidFrame")
  F.bg = U.Tex(F, "BACKGROUND", C.bg); F.bg:SetAllPoints()
  U.Border(F, C.line)
  F:SetScript("OnHide", function() U.CloseFlyout() end)

  -- title bar
  local bar = CreateFrame("Frame", nil, F)
  bar:SetPoint("TOPLEFT"); bar:SetPoint("TOPRIGHT"); bar:SetHeight(40)
  bar.bg = U.Tex(bar, "BACKGROUND", C.bar); bar.bg:SetAllPoints()
  bar:SetScript("OnMouseDown", function() F:StartMoving() end)
  bar:SetScript("OnMouseUp", function() F:StopMovingOrSizing(); SavePos() end)
  bar:EnableMouse(true)
  local logo = bar:CreateTexture(nil, "ARTWORK")
  logo:SetSize(26, 26); logo:SetPoint("LEFT", 10, 0)
  logo:SetTexture("Interface\\AddOns\\BuffBarter\\Media\\icon")
  F.title = U.Text(bar, "GameFontNormalLarge")
  F.title:SetPoint("LEFT", logo, "RIGHT", 8, 6)
  F.title:SetText(L.R_TITLE)
  F.sub = U.Text(bar, "GameFontHighlightSmall", C.dim)
  F.sub:SetPoint("LEFT", logo, "RIGHT", 8, -8)
  F.demo = CreateFrame("Frame", nil, bar)
  F.demo:SetSize(46, 16)
  F.demo:SetPoint("LEFT", F.title, "RIGHT", 10, 0)
  F.demo.bg = U.Tex(F.demo, "BACKGROUND", C.camp, 0.9); F.demo.bg:SetAllPoints()
  F.demo.t = U.Text(F.demo, "GameFontNormalSmall", { 0, 0, 0 })
  F.demo.t:SetPoint("CENTER"); F.demo.t:SetText(L.R_DEMO)
  local close = U.Pixel(bar, "CLOSE")
  close:SetPoint("RIGHT", -12, 0)
  close:SetScript("OnClick", function() F:Hide() end)
  close:SetScript("OnEnter", function(self) ns.IconOn(self, true) end)

  -- tabs
  local TAB_ICON = { "RAID", nil, nil, "WAND" }
  local tx = PAD
  for i = 1, 4 do
    local t = CreateFrame("Button", nil, F)
    t:SetHeight(28)
    t.bg = U.Tex(t, "BACKGROUND", { 1, 1, 1, 0.05 }); t.bg:SetAllPoints()
    t.line = U.Tex(t, "ARTWORK", C.accent)
    t.line:SetPoint("BOTTOMLEFT"); t.line:SetPoint("BOTTOMRIGHT"); t.line:SetHeight(2)
    local icon
    if TAB_ICON[i] then
      icon = CreateFrame("Frame", nil, t); icon:SetSize(16, 16)
      ns.PixelIcon(icon, TAB_ICON[i]); icon.iconBg:SetColorTexture(0, 0, 0, 0)
    else
      icon = t:CreateTexture(nil, "ARTWORK"); icon:SetSize(16, 16)
      icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      icon:SetTexture(i == 2 and R.CLASS_ICON.PALADIN or R.GROUP_FAM.INTELLECT.icon)
    end
    icon:SetPoint("LEFT", 10, 0)
    t.text = U.Text(t, "GameFontHighlight")
    t.text:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    t.text:SetText(L["R_TAB" .. i])
    t:SetWidth(math.max(110, t.text:GetStringWidth() + 46))
    t:SetPoint("TOPLEFT", tx, -46)
    tx = tx + t:GetWidth() + 6
    t:SetScript("OnClick", function() SelectTab(i) end)
    tabs[i] = t
    local page = CreateFrame("Frame", nil, F)
    page:SetPoint("TOPLEFT", PAD, -86)
    page:SetPoint("BOTTOMRIGHT", -PAD, 40)
    pages[i] = page
  end
  local sep = U.Tex(F, "ARTWORK", C.line)
  sep:SetPoint("TOPLEFT", 0, -74); sep:SetPoint("TOPRIGHT", 0, -74); sep:SetHeight(1)

  -- footer: my job + status
  local foot = CreateFrame("Frame", nil, F)
  foot:SetPoint("BOTTOMLEFT"); foot:SetPoint("BOTTOMRIGHT"); foot:SetHeight(34)
  foot.bg = U.Tex(foot, "BACKGROUND", C.bar); foot.bg:SetAllPoints()
  F.footLabel = U.Text(foot, "GameFontNormalSmall")
  F.footLabel:SetPoint("LEFT", PAD, 0)
  F.footLabel:SetText(L.R_MY_TASK)
  F.status = U.Text(bar, "GameFontDisableSmall")
  F.status:SetPoint("RIGHT", close, "LEFT", -14, 0); F.status:SetJustifyH("RIGHT")
  -- buff buttons (secure, RaidCast.lua) and the mini window switch
  F.miniBtn = U.Button(foot, L.R_MINI, 58)
  F.miniBtn:SetPoint("RIGHT", -PAD, 0)
  F.miniBtn:SetScript("OnClick", function() if R.Cast then R.Cast.ShowMini() end end)
  U.Tip(F.miniBtn, function(_, tip)
    tip:AddLine(L.R_MINI_TITLE)
    tip:AddLine(L.R_MINI_TIP, 1, 1, 1, true)
  end)
  if R.Cast then R.Cast.AttachFooter(F, F.miniBtn) end
  F.taskPool = U.Pool(function()
    local f = CreateFrame("Frame", nil, foot)
    f:SetSize(10, 20)
    f.icon = f:CreateTexture(nil, "ARTWORK"); f.icon:SetSize(18, 18); f.icon:SetPoint("LEFT")
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.text = U.Text(f, "GameFontHighlightSmall"); f.text:SetPoint("LEFT", f.icon, "RIGHT", 5, 0)
    return f
  end)

  for i = 1, 4 do U["BuildPage" .. i](pages[i]) end
end

function R.IsShown() return F and F:IsShown() end

function R.Toggle(tab)
  Build()
  if F:IsShown() and not tab then F:Hide() return end
  if not R.demo then R.Scan() end
  F:Show()
  SelectTab(tab or R.DB().tab or 1)
end
ns.ToggleRaid = function() R.Toggle() end

------------------------------------------------------------------------
-- Footer
------------------------------------------------------------------------
local function FamName(fam)
  local info = R.GROUP_FAM[fam]
  local n = info and R.SpellName(info.raidIds[1])
  return n or R.Label(fam)
end
U.FamName = FamName

local function RefreshFooter()
  local p = F.taskPool
  U.Reset(p)
  local x = F.footLabel:GetStringWidth() + PAD + 10
  local tasks = R.MyTasks()
  for _, t in ipairs(tasks) do
    local f = U.Take(p)
    local text, icon
    if t.kind == "bless" then
      icon = R.KeyIcon(t.key)
      text = R.Label(t.key) .. " |cff9aa3ae(" .. ((#t.classes >= 9) and L.R_ALL_CLASSES or tostring(#t.classes)) .. ")|r"
    elseif t.kind == "aura" then
      icon = R.KeyIcon(t.key); text = R.Label(t.key)
    elseif t.kind == "group" then
      icon = R.GROUP_FAM[t.key].icon
      text = FamName(t.key)
      if t.myTurn then text = text .. "  |cffffc840" .. L.R_YOUR_TURN .. "|r" end
      if #t.groups > 0 then text = text .. " |cff9aa3ae(" .. L.R_GROUPS_SHORT:format(table.concat(t.groups, ", ")) .. ")|r" end
    elseif t.kind == "totems" then
      local keys = {}
      for _, el in ipairs(R.ELEMENTS) do if t.set[el] then keys[#keys + 1] = R.Label(t.set[el]) end end
      icon = R.KeyIcon(t.set.WATER or t.set.EARTH or "SOE"); text = table.concat(keys, ", ")
    end
    f.icon:SetTexture(icon)
    f.text:SetText(text or "")
    f:SetWidth(24 + f.text:GetStringWidth())
    f:ClearAllPoints(); f:SetPoint("LEFT", x, 0)
    x = x + f:GetWidth() + 14
    if x > W - (R.Cast and R.Cast.HasJobs() and 420 or 90) then f:Hide() end
  end
  if #tasks == 0 then
    local f = U.Take(p)
    f.icon:SetTexture(nil); f.text:SetText("|cff9aa3ae" .. L.R_MY_NONE .. "|r")
    f:ClearAllPoints(); f:SetPoint("LEFT", x - 22, 0); f:SetWidth(300)
  end
  U.Finish(p)
  if R.demo then
    F.status:SetText(L.R_DEMO_NOTE)
  elseif InCombatLockdown and InCombatLockdown() then
    F.status:SetText(L.R_COMBAT_STALE)
  else
    F.status:SetText(L.R_UPDATED:format(math.max(0, math.floor((GetTime() - (R.model.time or 0)) + 0.5))))
  end
end

function R.Refresh()
  if not F or not F:IsShown() then return end
  local model = R.model
  local n = #model.members
  if IsInRaid and IsInRaid() or (R.demo and n > 5) then
    F.sub:SetText(L.R_SUB_RAID:format(n, #model.used))
  elseif n > 1 then
    F.sub:SetText(L.R_SUB_PARTY:format(n))
  else
    F.sub:SetText(L.R_SUB_SOLO)
  end
  F.demo:SetShown(R.demo and true or false)
  local tab = R.DB().tab or 1
  local fn = U["RefreshPage" .. tab]
  if fn and pages[tab] then
    local maxH = math.max(420, math.floor((UIParent:GetHeight() or 900) * 0.92))
    U.pageMax = maxH - 86 - 40 - 8
    local need = fn(pages[tab])
    if type(need) == "number" then
      F:SetHeight(math.max(300, math.min(maxH, 86 + need + 40 + 8)))
    end
  end
  RefreshFooter()
  if R.Cast then
    R.Cast.Update()
    U.Border(F.miniBtn, R.Cast.MiniShown() and C.accent or C.line)
  end
end

------------------------------------------------------------------------
-- Group boxes (overview and groups tab)
------------------------------------------------------------------------
function U.NewGroupBox(parent, withControls)
  local box = CreateFrame("Frame", nil, parent)
  box:SetSize(BOX_W, 26 + 5 * ROW_H + 30)
  box.bg = U.Tex(box, "BACKGROUND", C.panel); box.bg:SetAllPoints()
  U.Border(box, C.line, 0.7)
  box.head = U.Tex(box, "BORDER", { 1, 1, 1, 0.04 })
  box.head:SetPoint("TOPLEFT"); box.head:SetPoint("TOPRIGHT"); box.head:SetHeight(22)
  box.title = U.Text(box, "GameFontNormalSmall")
  box.title:SetPoint("TOPLEFT", 8, -5)
  box.count = U.Text(box, "GameFontDisableSmall")
  box.count:SetPoint("TOPRIGHT", -8, -5); box.count:SetJustifyH("RIGHT")
  box.rows = {}
  for i = 1, 5 do
    local r = CreateFrame("Button", nil, box)
    r:SetSize(BOX_W - 2, ROW_H)
    r:SetPoint("TOPLEFT", 1, -24 - (i - 1) * ROW_H)
    r.moved = U.Tex(r, "BACKGROUND", C.good, 0.14); r.moved:SetAllPoints()
    r.hl = U.Tex(r, "HIGHLIGHT", { 1, 1, 1, 0.06 }); r.hl:SetAllPoints()
    r.bar = U.Tex(r, "ARTWORK", { 1, 1, 1, 1 })
    r.bar:SetPoint("TOPLEFT", 0, -2); r.bar:SetPoint("BOTTOMLEFT", 0, 2); r.bar:SetWidth(3)
    local x = 7
    if withControls then
      r.role = U.RoleButton(r)
      r.role:SetPoint("LEFT", x, 0)
      r.role:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      x = x + 19
    end
    r.cls = r:CreateTexture(nil, "ARTWORK")
    r.cls:SetSize(14, 14); r.cls:SetPoint("LEFT", x, 0)
    r.cls:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.name = U.Text(r, "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", r.cls, "RIGHT", 5, 0)
    r.name:SetWidth(BOX_W - x - 70); r.name:SetWordWrap(false)
    r.miss = {}
    for k = 1, 3 do
      local t = r:CreateTexture(nil, "ARTWORK")
      t:SetSize(12, 12); t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      t:SetPoint("RIGHT", -4 - (k - 1) * 14, 0)
      r.miss[k] = t
    end
    r.note = U.Text(r, "GameFontDisableSmall"); r.note:SetPoint("RIGHT", -6, 0); r.note:SetJustifyH("RIGHT")
    if withControls then
      r.lock = U.Pixel(r, "LOCK")
      r.lock:SetPoint("RIGHT", -4, 0)
      r.note:ClearAllPoints(); r.note:SetPoint("RIGHT", r.lock, "LEFT", -4, 0)
    end
    box.rows[i] = r
  end
  box.fxPool = U.Pool(function()
    local ic = U.Icon(box, 18)
    return ic
  end)
  box.fxNone = U.Text(box, "GameFontDisableSmall")
  box.fxNone:SetPoint("BOTTOMLEFT", 8, 9)
  box.fxNone:SetText(L.R_NO_PARTY_FX)
  return box
end

-- Tooltip for a member row.
function U.MemberTip(m, tip)
  tip:AddLine(U.ClassHex(m.class) .. m.key .. "|r")
  tip:AddLine(L.R_LEVEL:format(m.level or 0) .. "  " .. U.ClassName(m.class), 0.8, 0.8, 0.8)
  tip:AddLine(U.RoleName(m.role) .. "  |cff8a8a8a(" .. (L["R_ROLE_SRC_" .. (m.roleSrc or "class")] or "") .. ")|r", 1, 1, 1)
  if m.online == false then tip:AddLine(L.R_OFFLINE, 0.6, 0.6, 0.6) end
  if m.dead then tip:AddLine(L.R_DEAD, 0.9, 0.3, 0.3) end
  tip:AddLine(" ")
  for _, c in ipairs(R.CORE) do
    if R.Wants(m, c.key) and R.CountClass(c.class) > 0 then
      local h = m.have and m.have[c.key]
      local col = h and (h.camp and "|cffff8020" or "|cff40d860") or "|cffff5050"
      tip:AddLine(col .. R.Label(c.key) .. "|r" .. (h and h.camp and ("  |cff8a8a8a" .. L.CAMP .. "|r") or ""))
    end
  end
end

-- Fill a group box. list: members; fx: { key = { state, src } }
function U.FillGroupBox(box, g, list, fx, opts)
  opts = opts or {}
  box.title:SetText(L.R_GROUP:format(g))
  box.count:SetText(#list .. "/5")
  for i = 1, 5 do
    local r = box.rows[i]
    local m = list[i]
    if m then
      r:Show()
      local cr, cg, cb = U.ClassColor(m.class)
      r.bar:SetColorTexture(cr, cg, cb, 1)
      U.ClassTex(r.cls, m.class)
      r.cls:SetAlpha(1)
      local name = m.short or m.key
      if m.online == false then name = "|cff777777" .. name .. "|r"
      elseif m.dead then name = "|cff996666" .. name .. "|r"
      else name = U.ClassHex(m.class) .. name .. "|r" end
      if m.isMe then name = name .. " |cffffc840•|r" end
      r.name:SetText(name)
      r.moved:SetShown(opts.movedFrom and opts.movedFrom[m.key] and true or false)
      r.note:SetText(opts.movedFrom and opts.movedFrom[m.key] and L.R_FROM_GROUP:format(opts.movedFrom[m.key]) or "")
      local k = 0
      if opts.showMissing then
        for _, c in ipairs(R.CORE) do
          if k < 3 and R.Wants(m, c.key) and R.CountClass(c.class) > 0 then
            local h = m.have and m.have[c.key]
            if not h or h.camp then
              k = k + 1
              r.miss[k]:SetTexture(R.KeyIcon(c.key)); r.miss[k]:Show()
            end
          end
        end
      end
      for j = k + 1, 3 do r.miss[j]:Hide() end
      if r.role then
        r.role:SetRole(m.role or "MELEE")
        r.role:SetScript("OnClick", function(_, button) if opts.onRole then opts.onRole(m, button) end end)
        U.Tip(r.role, function(_, tip)
          tip:AddLine(U.RoleName(m.role))
          tip:AddLine(L["R_ROLE_SRC_" .. (m.roleSrc or "class")], 0.7, 0.7, 0.7)
          tip:AddLine(L.R_ROLE_CLICK, 0.6, 0.8, 1, true)
        end)
        r.role:EnableMouse(true)
      end
      if r.lock then
        local locked = R.DB().locked[m.key] and true or false
        ns.IconOn(r.lock, locked)
        r.lock:SetAlpha(locked and 1 or 0.35)
        r.lock:SetScript("OnClick", function() if opts.onLock then opts.onLock(m) end end)
        U.Tip(r.lock, function(_, tip) tip:AddLine(L.R_LOCK_TIP, 1, 1, 1, true) end)
        r.lock:EnableMouse(true)
      end
      U.Tip(r, function(_, tip) U.MemberTip(m, tip) end)
      r:EnableMouse(true)
    elseif i <= 5 then
      r:Show()
      r.bar:SetColorTexture(0.3, 0.3, 0.3, 0.4)
      r.cls:SetTexture(nil)
      r.name:SetText("|cff555b66" .. L.R_EMPTY_SLOT .. "|r")
      r.moved:Hide(); r.note:SetText("")
      for j = 1, 3 do r.miss[j]:Hide() end
      if r.role then r.role:Hide() end
      if r.lock then r.lock:Hide() end
      r:SetScript("OnEnter", nil); r:SetScript("OnLeave", nil)
    end
    if m and r.role then r.role:Show() end
    if m and r.lock then r.lock:Show() end
  end
  -- party effects in the footer of the box
  U.Reset(box.fxPool)
  local x = 7
  for _, key in ipairs(R.PARTY_ORDER) do
    local e = fx and fx[key]
    if e and x < BOX_W - 20 then
      local ic = U.Take(box.fxPool)
      ic:ClearAllPoints(); ic:SetPoint("BOTTOMLEFT", x, 6)
      ic:Set(R.KeyIcon(key), e.state == "on" and "on" or "plan")
      U.Tip(ic, function(_, tip)
        tip:AddLine(R.Label(key))
        tip:AddLine(L.R_REACH_PARTY, 0.7, 0.7, 0.7)
        local src = {}
        for k in pairs(e.src or {}) do src[#src + 1] = k end
        table.sort(src)
        if #src > 0 then tip:AddLine(L.R_FROM:format(table.concat(src, ", ")), 1, 1, 1, true) end
        tip:AddLine(e.state == "on" and L.R_ACTIVE or L.R_PLANNED, e.state == "on" and 0.3 or 0.7, e.state == "on" and 0.85 or 0.7, e.state == "on" and 0.4 or 0.7)
        if e.n then tip:AddLine(L.R_REASON:format(L.R_GROUP:format(g), R.Label(key), e.n), 0.6, 0.8, 1, true) end
      end)
      ic:EnableMouse(true)
      x = x + 22
    end
  end
  U.Finish(box.fxPool)
  box.fxNone:SetShown(x == 7)
end
