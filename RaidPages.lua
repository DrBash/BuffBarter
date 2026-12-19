local ADDON, ns = ...
local R = ns.R
local L = ns.L
local U = R.UI
local C = U.C

local PAD = 14
local CW = 884 - 2 * PAD
local BOX_W = math.floor((CW - 3 * 10) / 4)
local BOX_H = 26 + 5 * 19 + 30

local function GridPos(i, top)
  local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
  return col * (BOX_W + 10), top - row * (BOX_H + 10)
end

local function Lines(tip, list, max)
  local names = {}
  for i, m in ipairs(list) do
    if i > (max or 14) then names[#names + 1] = "..."; break end
    names[#names + 1] = U.ClassHex(m.class) .. (m.short or m.key) .. "|r"
  end
  if #names > 0 then tip:AddLine(table.concat(names, ", "), 1, 1, 1, true) end
end

------------------------------------------------------------------------
-- Page 1: overview
------------------------------------------------------------------------
function U.BuildPage1(page)
  local l1 = U.Text(page, "GameFontDisableSmall")
  l1:SetPoint("TOPLEFT", 0, 0); l1:SetText(L.R_RAIDBUFFS)
  page.core = {}
  for i, c in ipairs(R.CORE) do
    local chip = CreateFrame("Button", nil, page)
    chip:SetSize(58, 50)
    chip:SetPoint("TOPLEFT", (i - 1) * 62, -16)
    chip.bg = U.Tex(chip, "BACKGROUND", C.panel); chip.bg:SetAllPoints()
    chip.hl = U.Tex(chip, "HIGHLIGHT", { 1, 1, 1, 0.06 }); chip.hl:SetAllPoints()
    chip.icon = U.Icon(chip, 30)
    chip.icon:SetPoint("TOP", 0, -3)
    chip.icon:EnableMouse(false)
    chip.count = U.Text(chip, "GameFontHighlightSmall")
    chip.count:SetPoint("BOTTOM", 0, 3); chip.count:SetJustifyH("CENTER")
    chip.key = c.key
    page.core[i] = chip
  end
  local x0 = #R.CORE * 62 + 16
  local l2 = U.Text(page, "GameFontDisableSmall")
  l2:SetPoint("TOPLEFT", x0, 0); l2:SetText(L.R_COMBAT)
  page.rw = {}
  local x = x0
  for i, e in ipairs(R.RAIDWIDE) do
    if e.resist and not R.RAIDWIDE[i - 1].resist then x = x + 10 end
    local ic = U.Icon(page, 30)
    ic:SetPoint("TOPLEFT", x, -16)
    ic.key = e.key
    page.rw[i] = ic
    x = x + 33
  end
  page.boxes = {}
  for i = 1, 8 do
    local box = U.NewGroupBox(page, false)
    local bx, by = GridPos(i, -76)
    box:SetPoint("TOPLEFT", bx, by)
    page.boxes[i] = box
  end
  page.legend = U.Text(page, "GameFontDisableSmall")
  page.legend:SetPoint("BOTTOMLEFT", 0, 2)
  page.legend:SetText(L.R_LEGEND)
end

function U.RefreshPage1(page)
  local model = R.model
  for _, chip in ipairs(page.core) do
    local st = model.core and model.core[chip.key]
    local state, text = "none", "-"
    local col = C.dim
    if st and st.providers > 0 and st.want > 0 then
      text = st.have .. "/" .. st.want
      local miss = st.want - st.have
      if miss == 0 then state, col = "good", C.good
      elseif st.have + st.camp == st.want then state, col = "camp", C.camp
      elseif miss <= 2 then state, col = "warn", C.warn
      else state, col = "bad", C.bad end
    elseif st and st.providers > 0 then
      state, text = "off", "0"
    end
    chip.icon:Set(R.KeyIcon(chip.key), state)
    chip.count:SetText(text)
    chip.count:SetTextColor(col[1], col[2], col[3])
    U.Tip(chip, function(_, tip)
      tip:AddLine(R.Label(chip.key))
      if not st or st.providers == 0 then tip:AddLine(L.R_NO_PROVIDER, 0.7, 0.7, 0.7, true) return end
      tip:AddLine(L.R_HAVE:format(st.have, st.want), 1, 1, 1)
      if st.camp > 0 then tip:AddLine(L.R_CAMP_N:format(st.camp), C.camp[1], C.camp[2], C.camp[3]) end
      tip:AddLine(L.R_PROVIDERS:format(st.providers), 0.7, 0.7, 0.7)
      if R.GROUP_FAM[chip.key] then
        local cur = R.Current(chip.key)
        if cur then tip:AddLine(L.R_RAID_CAST_NOW:format(cur), C.accent[1], C.accent[2], C.accent[3]) end
      end
      if #st.missing > 0 then
        tip:AddLine(" "); tip:AddLine(L.R_MISSING, 1, 0.5, 0.5)
        Lines(tip, st.missing)
      end
    end)
    chip:EnableMouse(true)
  end
  for _, ic in ipairs(page.rw) do
    local st = model.rwState and model.rwState[ic.key]
    local state = (st and st.active) and "on" or ((st and st.possible > 0) and "plan" or "none")
    ic:Set(R.KeyIcon(ic.key), state)
    U.Tip(ic, function(_, tip)
      tip:AddLine(R.Label(ic.key))
      tip:AddLine(L.R_REACH_RAID, 0.7, 0.7, 0.7)
      if st and st.active then
        tip:AddLine(L.R_ACTIVE, C.good[1], C.good[2], C.good[3])
        local src = {}
        for k in pairs(st.sources) do src[#src + 1] = k end
        table.sort(src)
        if #src > 0 then tip:AddLine(L.R_FROM:format(table.concat(src, ", ")), 1, 1, 1, true) end
      elseif st and st.possible > 0 then
        tip:AddLine(L.R_POSSIBLE:format(st.possible), 0.8, 0.8, 0.8, true)
      else
        tip:AddLine(L.R_NOT_POSSIBLE, 0.6, 0.6, 0.6)
      end
    end)
    ic:EnableMouse(true)
  end
  for i, box in ipairs(page.boxes) do
    local g = model.used[i]
    if g then
      box:Show()
      U.FillGroupBox(box, g, model.groups[g] or {}, model.partyState and model.partyState[g], { showMissing = true })
    else
      box:Hide()
    end
  end
  local rows = math.max(1, math.ceil(#model.used / 4))
  return 76 + rows * (BOX_H + 10) + 22
end

------------------------------------------------------------------------
-- Page 2: paladins
------------------------------------------------------------------------
local COL_X, COL_W = 214, 46
local AURA_X = COL_X + 9 * COL_W + 14

function U.BuildPage2(page)
  page.head = CreateFrame("Frame", nil, page)
  page.head:SetPoint("TOPLEFT"); page.head:SetSize(CW, 30)
  for i, class in ipairs(R.CLASSES) do
    local b = CreateFrame("Button", nil, page.head)
    b:SetSize(24, 24)
    b:SetPoint("TOPLEFT", COL_X + (i - 1) * COL_W + 4, -2)
    b.t = b:CreateTexture(nil, "ARTWORK"); b.t:SetAllPoints()
    U.ClassTex(b.t, class)
    U.Tip(b, function(_, tip)
      tip:AddLine(U.ClassHex(class) .. U.ClassName(class) .. "|r")
      tip:AddLine(R.CountClass(class) .. "×", 0.8, 0.8, 0.8)
    end)
    b:EnableMouse(true)
  end
  local at = U.Text(page.head, "GameFontNormalSmall")
  at:SetPoint("TOPLEFT", AURA_X + 2, -8); at:SetText(L.R_AURA)
  page.rows = U.Pool(function()
    local r = CreateFrame("Frame", nil, page)
    r:SetSize(CW, 40)
    r.bg = U.Tex(r, "BACKGROUND", C.panel); r.bg:SetAllPoints()
    r.bar = U.Tex(r, "ARTWORK", { 1, 1, 1, 1 })
    r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT"); r.bar:SetWidth(3)
    r.name = U.Text(r, "GameFontHighlight"); r.name:SetPoint("TOPLEFT", 12, -6)
    r.name:SetWidth(COL_X - 20); r.name:SetWordWrap(false)
    r.sub = U.Text(r, "GameFontDisableSmall"); r.sub:SetPoint("TOPLEFT", 12, -22)
    r.cells = {}
    for i = 1, 9 do
      local c = U.Icon(r, 32)
      c:SetPoint("LEFT", COL_X + (i - 1) * COL_W, 0)
      c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      c.plus = U.Text(c, "GameFontDisableLarge"); c.plus:SetPoint("CENTER"); c.plus:SetText("+")
      r.cells[i] = c
    end
    r.aura = U.Icon(r, 32)
    r.aura:SetPoint("LEFT", AURA_X, 0)
    r.aura:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.aura.plus = U.Text(r.aura, "GameFontDisableLarge"); r.aura.plus:SetPoint("CENTER"); r.aura.plus:SetText("+")
    r.auraName = U.Text(r, "GameFontHighlightSmall", C.dim)
    r.auraName:SetPoint("LEFT", r.aura, "RIGHT", 8, 0); r.auraName:SetWidth(CW - AURA_X - 50)
    return r
  end)
  page.result = CreateFrame("Frame", nil, page)
  page.result:SetSize(CW, 46)
  page.result.label = U.Text(page.result, "GameFontNormalSmall")
  page.result.label:SetPoint("LEFT", 12, 0); page.result.label:SetText(L.R_RESULT)
  page.result.cols = {}
  for i = 1, 9 do
    local col = CreateFrame("Button", nil, page.result)
    col:SetSize(40, 42)
    col:SetPoint("LEFT", COL_X + (i - 1) * COL_W - 4, 0)
    col.icons = {}
    for k = 1, 3 do
      local t = col:CreateTexture(nil, "ARTWORK")
      t:SetSize(14, 14); t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      t:SetPoint("TOPLEFT", 4 + (k - 1) * 15, -6)
      col.icons[k] = t
    end
    col.warn = U.Text(col, "GameFontNormalSmall", C.bad)
    col.warn:SetPoint("TOPLEFT", 6, -24)
    page.result.cols[i] = col
  end
  page.auto = U.Button(page, L.R_AUTO_BLESS, 190, "WAND")
  page.auto:SetPoint("BOTTOMLEFT", 0, 2)
  page.auto:SetScript("OnClick", function() R.userCleared = nil; R.AutoBless(); R.AutoAura(); R.ComputeCoverage(); R.Refresh() end)
  page.clear = U.Button(page, L.R_CLEAR, 120)
  page.clear:SetPoint("LEFT", page.auto, "RIGHT", 8, 0)
  page.clear:SetScript("OnClick", function()
    local db = R.DB()
    wipe(db.pal); wipe(db.aura); R.userCleared = not R.demo; R.ComputeCoverage(); R.Refresh()
  end)
  page.rules = U.Text(page, "GameFontDisableSmall")
  page.rules:SetPoint("LEFT", page.clear, "RIGHT", 14, 0); page.rules:SetPoint("RIGHT", page, "RIGHT", 0, 0)
  page.rules:SetText(L.R_PAL_RULES)
  page.empty = CreateFrame("Frame", nil, page)
  page.empty:SetAllPoints()
  local ei = page.empty:CreateTexture(nil, "ARTWORK")
  ei:SetSize(48, 48); ei:SetPoint("TOP", 0, -60); U.ClassTex(ei, "PALADIN")
  ei:SetAlpha(0.5)
  local et = U.Text(page.empty, "GameFontHighlight"); et:SetPoint("TOP", ei, "BOTTOM", 0, -12); et:SetText(L.R_NO_PALS)
  local eh = U.Text(page.empty, "GameFontDisableSmall"); eh:SetPoint("TOP", et, "BOTTOM", 0, -6); eh:SetText(L.R_DEMO_HINT)
end

local function BlessOptions(p, class, cur)
  local opts = {}
  for _, f in ipairs(R.BLESSINGS) do
    local need = R.BLESS_LEVEL[f]
    local low = (p.level or 60) > 0 and (p.level or 60) < need
    local wanted = false
    for _, w in ipairs(ns.PRIO[class] or {}) do if w == f then wanted = true end end
    opts[#opts + 1] = { icon = R.KeyIcon(f), label = R.Label(f), value = f, disabled = low,
      note = low and L.R_NEEDS_LEVEL:format(need) or (not wanted and "|cffffaa33" .. L.R_UNWANTED .. "|r" or (cur == f and "|cffffc840•|r" or nil)) }
  end
  opts[#opts + 1] = { icon = nil, label = L.R_PICK_NONE, value = false }
  return opts
end

function U.RefreshPage2(page)
  local db = R.DB()
  local pals = R.ByClass("PALADIN")
  page.empty:SetShown(#pals == 0)
  page.need = (#pals == 0) and 220 or (34 + #pals * 44 + 56 + 36)
  page.head:SetShown(#pals > 0); page.result:SetShown(#pals > 0)
  page.auto:SetShown(#pals > 0); page.clear:SetShown(#pals > 0); page.rules:SetShown(#pals > 0)
  local conflicts, unwanted, auraDup = R.BlessIssues()
  U.Reset(page.rows)
  local y = -34
  for _, p in ipairs(pals) do
    local r = U.Take(page.rows)
    r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, y)
    y = y - 44
    local cr, cg, cb = U.ClassColor("PALADIN")
    r.bar:SetColorTexture(cr, cg, cb, 1)
    r.name:SetText(U.ClassHex("PALADIN") .. p.key .. "|r" .. (p.isMe and "  |cffffc840•|r" or ""))
    r.sub:SetText(L.R_LEVEL:format(p.level or 0) .. "  ·  " .. U.RoleName(p.role))
    db.pal[p.key] = db.pal[p.key] or {}
    for i, class in ipairs(R.CLASSES) do
      local c = r.cells[i]
      local f = db.pal[p.key][class]
      if f then
        local bad = conflicts[class] and conflicts[class][f]
        local warn = unwanted[p.key] and unwanted[p.key][class]
        c:Set(R.KeyIcon(f), bad and "bad" or (warn and "warn" or "normal"))
        c.plus:Hide()
      else
        c:Set(nil, "normal"); c.plus:Show()
      end
      c:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
          db.pal[p.key][class] = nil; R.ComputeCoverage(); R.Refresh(); return
        end
        U.Flyout(self, BlessOptions(p, class, f), function(v)
          db.pal[p.key][class] = v or nil
          R.ComputeCoverage(); R.Refresh()
        end)
      end)
      U.Tip(c, function(_, tip)
        tip:AddLine(U.ClassHex(class) .. U.ClassName(class) .. "|r:  " .. p.short)
        if f then tip:AddLine(R.Label(f), 1, 1, 1) end
        if f and conflicts[class] and conflicts[class][f] then tip:AddLine(L.R_DUP_BLESS:format(R.Label(f)), C.bad[1], C.bad[2], C.bad[3], true) end
        if f and unwanted[p.key] and unwanted[p.key][class] then tip:AddLine(L.R_UNWANTED, C.warn[1], C.warn[2], C.warn[3], true) end
        tip:AddLine(L.R_CELL_HINT, 0.6, 0.8, 1, true)
      end)
      c:EnableMouse(true)
    end
    local a = db.aura[p.key]
    if a then
      r.aura:Set(R.KeyIcon(a), auraDup[a] and "bad" or "normal"); r.aura.plus:Hide()
      local reach = R.PARTY[a] and L.R_REACH_PARTY or L.R_REACH_RAID
      r.auraName:SetText(R.Label(a) .. "\n|cff6f7782" .. reach .. "|r")
    else
      r.aura:Set(nil, "normal"); r.aura.plus:Show(); r.auraName:SetText("")
    end
    r.aura:SetScript("OnClick", function(self, button)
      if button == "RightButton" then db.aura[p.key] = nil; R.ComputeCoverage(); R.Refresh(); return end
      local opts = {}
      for _, k in ipairs(R.PAL_AURAS) do
        opts[#opts + 1] = { icon = R.KeyIcon(k), label = R.Label(k), value = k,
          note = R.PARTY[k] and L.R_GROUP:format(p.group or 1) or "Raid" }
      end
      opts[#opts + 1] = { label = L.R_PICK_NONE, value = false }
      U.Flyout(self, opts, function(v) db.aura[p.key] = v or nil; R.ComputeCoverage(); R.Refresh() end)
    end)
    U.Tip(r.aura, function(_, tip)
      tip:AddLine(L.R_AURA .. ":  " .. p.short)
      if a then
        tip:AddLine(R.Label(a), 1, 1, 1)
        tip:AddLine(R.PARTY[a] and L.R_REACH_PARTY or L.R_REACH_RAID, 0.7, 0.7, 0.7)
        if auraDup[a] then tip:AddLine(L.R_DUP_AURA, C.bad[1], C.bad[2], C.bad[3], true) end
      end
      tip:AddLine(L.R_CELL_HINT, 0.6, 0.8, 1, true)
    end)
    r.aura:EnableMouse(true)
  end
  U.Finish(page.rows)
  page.result:ClearAllPoints(); page.result:SetPoint("TOPLEFT", 0, y - 4)
  for i, class in ipairs(R.CLASSES) do
    local col = page.result.cols[i]
    local res = R.ClassResult(class)
    for k = 1, 3 do
      if res[k] then col.icons[k]:SetTexture(R.KeyIcon(res[k].fam)); col.icons[k]:Show() else col.icons[k]:Hide() end
    end
    local hasKings, wantsKings = false, false
    for _, x in ipairs(res) do if x.fam == "KINGS" then hasKings = true end end
    for _, w in ipairs(ns.PRIO[class] or {}) do if w == "KINGS" then wantsKings = true end end
    local warn = (#pals > 0 and wantsKings and not hasKings and R.CountClass(class) > 0)
    col.warn:SetText(warn and "!" or "")
    U.Tip(col, function(_, tip)
      tip:AddLine(U.ClassHex(class) .. U.ClassName(class) .. "|r")
      for _, x in ipairs(res) do tip:AddLine(R.Label(x.fam) .. "  |cff8a8a8a" .. L.R_FROM:format(x.pal.short) .. "|r", 1, 1, 1) end
      if warn then tip:AddLine(L.R_NO_KINGS, C.bad[1], C.bad[2], C.bad[3]) end
    end)
    col:EnableMouse(true)
  end
  return page.need
end

------------------------------------------------------------------------
-- Page 3: group buffs (raid cast rotation, group duty, totems)
------------------------------------------------------------------------
local MODE_TIP = { WIPE = "R_ROT_TIP_WIPE", CAST = "R_ROT_TIP_CAST", OFF = "R_ROT_TIP_OFF" }
local MODE_TEXT = { WIPE = "R_ROT_WIPE", CAST = "R_ROT_CAST", OFF = "R_ROT_OFF" }

-- Drag a name (rotation pill or group cell) onto a group cell of the
-- same buff: that player then rebuffs the group.
local drag
local function Ghost()
  if drag then return drag end
  drag = CreateFrame("Frame", nil, UIParent)
  drag:SetFrameStrata("TOOLTIP")
  drag:SetSize(120, 22)
  drag.bg = U.Tex(drag, "BACKGROUND", { 0.05, 0.07, 0.1, 0.95 }); drag.bg:SetAllPoints()
  U.Border(drag, C.accent, 0.9)
  drag.icon = drag:CreateTexture(nil, "ARTWORK")
  drag.icon:SetSize(16, 16); drag.icon:SetPoint("LEFT", 4, 0)
  drag.text = U.Text(drag, "GameFontHighlightSmall")
  drag.text:SetPoint("LEFT", drag.icon, "RIGHT", 5, 0)
  drag:SetScript("OnUpdate", function(self)
    local x, y = GetCursorPosition()
    local s = UIParent:GetEffectiveScale()
    self:ClearAllPoints()
    self:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x / s + 14, y / s - 8)
  end)
  drag:Hide()
  return drag
end

local function MarkTargets(page)
  for i = 1, page.duty.n do
    local d = page.duty.items[i]
    local target = U.dragging and d.fam == U.dragging.fam
    U.Border(d, target and C.accent or C.line, target and 1 or 0.6)
    d:SetAlpha((U.dragging and not target) and 0.35 or 1)
  end
end

local function StartDrag(page, fam, key)
  local m = R.model.byKey[key]
  if not m then return end
  U.CloseFlyout()
  U.dragging = { fam = fam, key = key }
  local g = Ghost()
  U.ClassTex(g.icon, m.class)
  g.text:SetText(U.ClassHex(m.class) .. m.short .. "|r")
  g:SetWidth(g.text:GetStringWidth() + 34)
  g:Show()
  MarkTargets(page)
end

local function StopDrag(page)
  local d0 = U.dragging
  U.dragging = nil
  if drag then drag:Hide() end
  if d0 then
    for i = 1, page.duty.n do
      local d = page.duty.items[i]
      if d.fam == d0.fam and d:IsShown() and d:IsMouseOver() then
        R.SetDuty(d0.fam, d.grp, d0.key)
        break
      end
    end
  end
  R.Refresh()
end

function U.BuildPage3(page)
  local lbl = U.Text(page, "GameFontNormalSmall")
  lbl:SetPoint("TOPLEFT", 0, -5); lbl:SetText(L.R_ROT_LABEL)
  page.modes = {}
  local x = lbl:GetStringWidth() + 10
  for i, mode in ipairs(R.ROT_MODES) do
    local b = U.Button(page, L[MODE_TEXT[mode]], 120)
    b:SetPoint("TOPLEFT", x + (i - 1) * 124, 0)
    b:SetScript("OnClick", function() R.DB().rotMode = mode; R.Refresh() end)
    U.Tip(b, function(_, tip) tip:AddLine(L[MODE_TEXT[mode]]); tip:AddLine(L[MODE_TIP[mode]], 1, 1, 1, true) end)
    b:EnableMouse(true)
    b.mode = mode
    page.modes[i] = b
  end
  x = x + 3 * 124 + 12
  page.wipe = U.Text(page, "GameFontHighlightSmall")
  page.wipe:SetPoint("TOPLEFT", x, -5)
  local minus = U.Button(page, "-", 20); minus:SetPoint("TOPLEFT", x + 84, 0)
  local plus = U.Button(page, "+", 20); plus:SetPoint("LEFT", minus, "RIGHT", 2, 0)
  minus:SetScript("OnClick", function() local db = R.DB(); db.wipePct = math.max(50, (db.wipePct or 80) - 10); R.Refresh() end)
  plus:SetScript("OnClick", function() local db = R.DB(); db.wipePct = math.min(100, (db.wipePct or 80) + 10); R.Refresh() end)
  for _, b in ipairs({ minus, plus }) do
    U.Tip(b, function(_, tip) tip:AddLine(L.R_WIPE_TIP, 1, 1, 1, true) end); b:EnableMouse(true)
  end
  page.sound = U.Pixel(page, "SOUND")
  page.sound:SetPoint("LEFT", plus, "RIGHT", 12, 0)
  page.sound:SetScript("OnClick", function() local db = R.DB(); db.sound = not db.sound; R.Refresh() end)
  U.Tip(page.sound, function(_, tip) tip:AddLine(L.R_SOUND) end)
  page.sound:EnableMouse(true)
  page.autoDuty = U.Button(page, L.R_AUTO_DUTY, 150, "WAND")
  page.autoDuty:SetPoint("TOPRIGHT", 0, 0)
  page.autoDuty:SetScript("OnClick", function()
    for _, fam in ipairs(R.GROUP_FAMS) do R.AutoDuty(fam) end
    R.Refresh()
  end)

  local sc = CreateFrame("ScrollFrame", nil, page, "UIPanelScrollFrameTemplate")
  page.scroll = sc
  sc:SetPoint("TOPLEFT", 0, -32)
  sc:SetPoint("BOTTOMRIGHT", -24, 0)
  local child = CreateFrame("Frame", nil, sc)
  child:SetSize(CW - 26, 10)
  sc:SetScrollChild(child)
  page.child = child
  page.cards = U.Pool(function()
    local c = CreateFrame("Frame", nil, child)
    c:SetSize(CW - 26, 68)
    c.bg = U.Tex(c, "BACKGROUND", C.panel); c.bg:SetAllPoints()
    U.Border(c, C.line, 0.6)
    c.icon = U.Icon(c, 36); c.icon:SetPoint("TOPLEFT", 10, -10); c.icon:EnableMouse(false)
    c.title = U.Text(c, "GameFontHighlight"); c.title:SetPoint("TOPLEFT", 56, -12)
    c.title:SetWidth(150); c.title:SetWordWrap(false)
    c.sub = U.Text(c, "GameFontDisableSmall"); c.sub:SetPoint("TOPLEFT", 56, -30)
    c.l1 = U.Text(c, "GameFontDisableSmall"); c.l1:SetPoint("TOPLEFT", 214, -12); c.l1:SetText(L.R_RAIDCAST)
    c.l2 = U.Text(c, "GameFontDisableSmall"); c.l2:SetPoint("TOPLEFT", 214, -42); c.l2:SetText(L.R_REBUFF)
    c.none = U.Text(c, "GameFontDisableSmall"); c.none:SetPoint("TOPLEFT", 300, -12); c.none:SetText(L.R_NOBODY)
    return c
  end)
  page.pills = U.Pool(function()
    local b = CreateFrame("Button", nil, child)
    b:SetHeight(20)
    b:RegisterForClicks("LeftButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function(self) if self.fam then StartDrag(page, self.fam, self.key) end end)
    b:SetScript("OnDragStop", function() StopDrag(page) end)
    b.bg = U.Tex(b, "BACKGROUND", { 1, 1, 1, 0.05 }); b.bg:SetAllPoints()
    b.hl = U.Tex(b, "HIGHLIGHT", { 1, 1, 1, 0.08 }); b.hl:SetAllPoints()
    b.crown = CreateFrame("Frame", nil, b); b.crown:SetSize(16, 16); b.crown:SetPoint("LEFT", 3, 0)
    ns.PixelIcon(b.crown, "CROWN"); b.crown.iconBg:SetColorTexture(0, 0, 0, 0)
    b.text = U.Text(b, "GameFontHighlightSmall")
    b.num = U.Text(b, "GameFontDisableSmall")
    return b
  end)
  page.duty = U.Pool(function()
    local b = CreateFrame("Button", nil, child)
    b:SetSize(84, 20)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function(self) if self.key then StartDrag(page, self.fam, self.key) end end)
    b:SetScript("OnDragStop", function() StopDrag(page) end)
    b.bg = U.Tex(b, "BACKGROUND", { 1, 1, 1, 0.05 }); b.bg:SetAllPoints()
    b.hl = U.Tex(b, "HIGHLIGHT", { 1, 1, 1, 0.08 }); b.hl:SetAllPoints()
    U.Border(b, C.line, 0.6)
    b.g = U.Text(b, "GameFontDisableSmall"); b.g:SetPoint("LEFT", 5, 0)
    b.text = U.Text(b, "GameFontHighlightSmall"); b.text:SetPoint("LEFT", 25, 0); b.text:SetPoint("RIGHT", -3, 0)
    b.text:SetWordWrap(false)
    return b
  end)
  page.dragHint = U.Text(child, "GameFontDisableSmall")
  page.dragHint:SetText(L.R_DRAG_HINT)
  page.totemHead = U.Text(child, "GameFontNormal")
  page.totemHead:SetText(L.R_TOTEMS)
  page.totemAuto = U.Button(child, L.R_TOTEM_AUTO, 130, "WAND")
  page.totemAuto:SetScript("OnClick", function() wipe(R.DB().totem); R.ComputeCoverage(); R.Refresh() end)
  page.shamans = U.Pool(function()
    local r = CreateFrame("Frame", nil, child)
    r:SetSize(CW - 26, 44)
    r.bg = U.Tex(r, "BACKGROUND", C.panel); r.bg:SetAllPoints()
    r.bar = U.Tex(r, "ARTWORK", { U.ClassColor("SHAMAN") }); r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT"); r.bar:SetWidth(3)
    r.name = U.Text(r, "GameFontHighlight"); r.name:SetPoint("TOPLEFT", 12, -7)
    r.sub = U.Text(r, "GameFontDisableSmall"); r.sub:SetPoint("TOPLEFT", 12, -24)
    r.slots = {}
    for i, el in ipairs(R.ELEMENTS) do
      local s = U.Icon(r, 32)
      s:SetPoint("LEFT", 214 + (i - 1) * 150, 0)
      s:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      s.el = el
      local ec = R.ELEMENT_COLOR[el]
      s.under = U.Tex(s, "OVERLAY", ec); s.under:SetPoint("BOTTOMLEFT", 1, 1); s.under:SetPoint("BOTTOMRIGHT", -1, 1); s.under:SetHeight(3)
      s.label = U.Text(r, "GameFontHighlightSmall"); s.label:SetPoint("LEFT", s, "RIGHT", 6, 5); s.label:SetWidth(104); s.label:SetWordWrap(false)
      s.reach = U.Text(r, "GameFontDisableSmall"); s.reach:SetPoint("LEFT", s, "RIGHT", 6, -8)
      r.slots[i] = s
    end
    return r
  end)
  page.pact = U.Text(child, "GameFontHighlightSmall", C.dim)
end

function U.RefreshPage3(page)
  local db = R.DB()
  for _, b in ipairs(page.modes) do
    local on = (db.rotMode == b.mode)
    b.bg:SetColorTexture(on and 0.32 or 0.12, on and 0.26 or 0.16, on and 0.08 or 0.22, 1)
    U.Border(b, on and C.accent or C.line)
  end
  page.wipe:SetText(L.R_WIPE_AT:format(db.wipePct or 80))
  ns.IconOn(page.sound, db.sound and true or false)

  local child = page.child
  U.Reset(page.cards); U.Reset(page.pills); U.Reset(page.duty); U.Reset(page.shamans)
  local y = 0
  local used = R.model.used
  for _, fam in ipairs(R.GROUP_FAMS) do
    local info = R.GROUP_FAM[fam]
    local provs = R.Providers(fam)
    if not info.optional or #provs > 0 then
      local c = U.Take(page.cards)
      c:ClearAllPoints(); c:SetPoint("TOPLEFT", 0, y)
      c.icon:Set(info.icon, #provs > 0 and "normal" or "none")
      c.title:SetText(U.FamName(fam))
      c.sub:SetText(U.ClassHex(info.class) .. #provs .. "× " .. U.ClassName(info.class) .. "|r")
      c.none:SetShown(#provs == 0)
      c.l2:SetShown(#provs > 0)
      if #provs > 0 then
        local rot = R.Rotation(fam)
        local cur, skipped = R.Current(fam)
        local x = 290
        for i, key in ipairs(rot) do
          local m = R.model.byKey[key]
          local b = U.Take(page.pills)
          local isCur = (key == cur)
          b.crown:SetShown(isCur)
          b.text:ClearAllPoints(); b.text:SetPoint("LEFT", isCur and 22 or 8, 0)
          local usable = m and m.online ~= false and not m.dead
          b.text:SetText((usable and U.ClassHex(m.class) or "|cff666666") .. (m and m.short or key) .. "|r")
          b.num:SetText("");
          local w = b.text:GetStringWidth() + (isCur and 30 or 16)
          b:SetWidth(w)
          b.bg:SetColorTexture(isCur and 1 or 1, isCur and 0.78 or 1, isCur and 0.25 or 1, isCur and 0.18 or 0.05)
          U.Border(b, isCur and C.accent or C.line, isCur and 1 or 0.5)
          b:ClearAllPoints(); b:SetPoint("TOPLEFT", c, "TOPLEFT", x, -8)
          b.fam, b.key = fam, key
          x = x + w + 6
          b:SetScript("OnClick", function()
            if IsShiftKeyDown() then R.MoveEarlier(fam, key) else R.SetCurrent(fam, key) end
            R.Refresh()
          end)
          U.Tip(b, function(_, tip)
            tip:AddLine((m and U.ClassHex(m.class) or "") .. key .. "|r")
            tip:AddLine(i .. ". " .. L.R_RAIDCAST, 0.8, 0.8, 0.8)
            if not usable then tip:AddLine(L.R_PILL_SKIP, 0.7, 0.7, 0.7, true) end
            if isCur and m and m.isMe and not R.HasReagent(fam) then tip:AddLine(L.R_NO_REAGENT, C.warn[1], C.warn[2], C.warn[3], true) end
            tip:AddLine(L.R_PILL_TIP, 0.6, 0.8, 1, true)
          end)
          b:EnableMouse(true)
        end
        db.duty[fam] = db.duty[fam] or {}
        x = 290
        local dw = math.min(84, math.floor((CW - 26 - 290 - 8) / math.max(1, #used)) - 6)
        for _, g in ipairs(used) do
          local key = db.duty[fam][g]
          local m = key and R.model.byKey[key]
          local d = U.Take(page.duty)
          d:SetWidth(dw)
          d:ClearAllPoints(); d:SetPoint("TOPLEFT", c, "TOPLEFT", x, -38)
          d.g:SetText(L.R_GROUP_TAG:format(g))
          d.text:SetText(m and (U.ClassHex(m.class) .. m.short .. "|r") or "|cff666666-|r")
          d.fam, d.grp, d.key = fam, g, m and key or nil
          d:SetScript("OnClick", function(self, button)
            if button == "RightButton" then R.SetDuty(fam, g, nil); R.Refresh(); return end
            local opts = {}
            for _, p in ipairs(provs) do
              local load = {}
              for _, gg in ipairs(used) do
                if db.duty[fam][gg] == p.key then load[#load + 1] = L.R_GROUP_TAG:format(gg) end
              end
              local note = table.concat(load, " ")
              if p.online == false then note = L.R_OFFLINE elseif p.dead then note = L.R_DEAD end
              opts[#opts + 1] = {
                class = p.class, value = p.key, note = note,
                label = U.ClassHex(p.class) .. p.short .. "|r" .. (p.key == key and "  |cffffc840•|r" or ""),
              }
            end
            opts[#opts + 1] = { label = L.R_DUTY_NONE, value = false }
            U.Flyout(self, opts, function(v) R.SetDuty(fam, g, v or nil); R.Refresh() end)
          end)
          U.Tip(d, function(_, tip)
            tip:AddLine(L.R_GROUP:format(g))
            tip:AddLine(L.R_DUTY_TIP:format(m and m.short or "-", g), 1, 1, 1, true)
            tip:AddLine(L.R_DUTY_HINT, 0.6, 0.8, 1, true)
          end)
          d:EnableMouse(true)
          x = x + dw + 6
        end
      end
      y = y - 74
    end
  end
  page.dragHint:ClearAllPoints(); page.dragHint:SetPoint("TOPLEFT", 4, y + 2)
  y = y - 14
  MarkTargets(page)
  -- shamans
  local shamans = R.ByClass("SHAMAN")
  page.totemHead:SetShown(#shamans > 0); page.totemAuto:SetShown(#shamans > 0)
  if #shamans > 0 then
    y = y - 8
    page.totemHead:ClearAllPoints(); page.totemHead:SetPoint("TOPLEFT", 0, y - 4)
    page.totemAuto:ClearAllPoints(); page.totemAuto:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, y)
    y = y - 30
    for _, m in ipairs(shamans) do
      local r = U.Take(page.shamans)
      r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, y)
      r.name:SetText(U.ClassHex("SHAMAN") .. m.short .. "|r" .. (m.isMe and "  |cffffc840•|r" or ""))
      r.sub:SetText(L.R_GROUP:format(m.group or 1) .. "  ·  " .. U.RoleName(m.role))
      local set = R.TotemSet(m)
      for _, s in ipairs(r.slots) do
        local key = set[s.el]
        if key then
          s:Set(R.KeyIcon(key), "normal")
          s.label:SetText(R.Label(key))
          s.reach:SetText(R.PARTY[key] and L.R_GROUP:format(m.group or 1) or "Raid")
        else
          s:Set(nil, "normal")
          local ec = R.ELEMENT_COLOR[s.el]
          s.icon:SetColorTexture(ec[1] * 0.25, ec[2] * 0.25, ec[3] * 0.25, 1)
          s.label:SetText("|cff666666" .. L.R_TOTEM_NONE .. "|r"); s.reach:SetText(L["R_EL_" .. s.el])
        end
        s:SetScript("OnClick", function(self, button)
          if button == "RightButton" then R.SetTotem(m, s.el, nil); R.ComputeCoverage(); R.Refresh(); return end
          local opts = {}
          for _, k in ipairs(R.TOTEMS[s.el]) do
            opts[#opts + 1] = { icon = R.KeyIcon(k), label = R.Label(k), value = k, note = R.PARTY[k] and L.R_GROUP_TAG:format(m.group or 1) or "Raid" }
          end
          opts[#opts + 1] = { label = L.R_TOTEM_NONE, value = false }
          U.Flyout(self, opts, function(v) R.SetTotem(m, s.el, v or nil); R.ComputeCoverage(); R.Refresh() end)
        end)
        U.Tip(s, function(_, tip)
          tip:AddLine(L["R_EL_" .. s.el] .. ":  " .. m.short)
          if key then
            tip:AddLine(R.Label(key), 1, 1, 1)
            tip:AddLine(R.PARTY[key] and L.R_REACH_PARTY or L.R_REACH_RAID, 0.7, 0.7, 0.7)
          end
          tip:AddLine(L.R_CELL_HINT, 0.6, 0.8, 1, true)
        end)
        s:EnableMouse(true)
      end
      y = y - 48
    end
  end
  -- warlocks: blood pact groups
  local pact = {}
  for _, m in ipairs(R.ByClass("WARLOCK")) do pact[#pact + 1] = m.group end
  table.sort(pact)
  page.pact:SetShown(#pact > 0)
  if #pact > 0 then
    page.pact:ClearAllPoints(); page.pact:SetPoint("TOPLEFT", 4, y - 8)
    page.pact:SetText(L.R_BLOODPACT:format(table.concat(pact, ", ")))
    y = y - 30
  end
  U.Finish(page.cards); U.Finish(page.pills); U.Finish(page.duty); U.Finish(page.shamans)
  local contentH = -y + 10
  child:SetHeight(contentH)
  -- the scroll bar only shows up when the content is taller than the window allows
  local avail = (U.pageMax or 600) - 32
  local bar = page.scroll and (page.scroll.ScrollBar or (page.scroll.GetName and page.scroll:GetName() and _G[page.scroll:GetName() .. "ScrollBar"]))
  if type(bar) == "table" and bar.SetShown then bar:SetShown(contentH > avail) end
  if contentH <= avail and page.scroll.SetVerticalScroll then page.scroll:SetVerticalScroll(0) end
  return 32 + math.min(contentH, avail)
end

------------------------------------------------------------------------
-- Page 4: groups and suggestions
------------------------------------------------------------------------
function U.BuildPage4(page)
  page.view = "now"
  page.vNow = U.Button(page, L.R_VIEW_NOW, 110)
  page.vNow:SetPoint("TOPLEFT", 0, 0)
  page.vSug = U.Button(page, L.R_VIEW_SUGGEST, 110)
  page.vSug:SetPoint("LEFT", page.vNow, "RIGHT", 4, 0)
  page.vNow:SetScript("OnClick", function() page.view = "now"; R.Refresh() end)
  page.vSug:SetScript("OnClick", function()
    page.view = "suggest"
    if not R.suggestion then R.Suggest() end
    R.Refresh()
  end)
  page.calc = U.Button(page, L.R_CALC, 170, "WAND")
  page.calc:SetPoint("LEFT", page.vSug, "RIGHT", 16, 0)
  page.calc:SetScript("OnClick", function() R.Suggest(); page.view = "suggest"; R.Refresh() end)
  page.apply = U.Button(page, L.R_APPLY, 110)
  page.apply:SetPoint("LEFT", page.calc, "RIGHT", 6, 0)
  page.apply:SetScript("OnClick", function()
    local ok, why = R.ApplySuggestion(function(done)
      R.Print(done and L.R_APPLY_DONE or L.R_APPLY_FAIL)
      R.suggestion = nil; page.view = "now"; R.Scan(); R.Refresh()
    end)
    if not ok then R.Print(L.R_APPLY_NO[why] or why) end
  end)
  U.Tip(page.apply, function(_, tip)
    local ok, why = R.CanMovePlayers()
    tip:AddLine(L.R_APPLY)
    if not ok then tip:AddLine(L.R_APPLY_NO[why] or why, 1, 0.6, 0.4, true) end
  end)
  page.apply:EnableMouse(true)
  page.score = U.Text(page, "GameFontHighlight")
  page.score:SetPoint("TOPRIGHT", 0, -4); page.score:SetJustifyH("RIGHT")
  page.boxes = {}
  for i = 1, 8 do
    local box = U.NewGroupBox(page, true)
    local bx, by = GridPos(i, -34)
    box:SetPoint("TOPLEFT", bx, by)
    page.boxes[i] = box
  end
  page.reasons = U.Text(page, "GameFontHighlightSmall")
  page.reasons:SetPoint("TOPLEFT", 0, -34 - 2 * (BOX_H + 10) - 2)
  page.reasons:SetWidth(CW); page.reasons:SetJustifyV("TOP")
  page.note = U.Text(page, "GameFontDisableSmall")
  page.note:SetPoint("BOTTOMLEFT", 0, 2)
  page.note:SetText(L.R_SUGGEST_NOTE)
end

local function Resuggest()
  if R.suggestion then R.Suggest() end
end

function U.RefreshPage4(page)
  local db = R.DB()
  local model = R.model
  local sug = (page.view == "suggest") and R.suggestion or nil
  for _, b in ipairs({ page.vNow, page.vSug }) do
    local on = (b == page.vNow and not sug) or (b == page.vSug and sug)
    b.bg:SetColorTexture(on and 0.32 or 0.12, on and 0.26 or 0.16, on and 0.08 or 0.22, 1)
    U.Border(b, on and C.accent or C.line)
  end
  local can = R.CanMovePlayers()
  page.apply:SetEnabledLook(can and R.suggestion and #R.suggestion.moves > 0 or false)
  -- members need their group effects for the footer
  local shamanIndex = {}
  for i, s in ipairs(R.ByClass("SHAMAN")) do shamanIndex[s.key] = i end
  for _, m in ipairs(model.members) do m.provides = R.PartyProvides(m, shamanIndex[m.key]) end
  local groups, movedFrom = {}, {}
  local nGroups
  if sug then
    nGroups = sug.nGroups
    for g = 1, nGroups do groups[g] = sug.layout[g] end
    for _, mv in ipairs(sug.moves) do movedFrom[mv.m.key] = mv.from end
  else
    nGroups = 0
    for g = 1, 8 do if model.groups[g] then nGroups = g end end
    for g = 1, nGroups do groups[g] = model.groups[g] or {} end
  end
  local opts = {
    movedFrom = movedFrom,
    onRole = function(m, button)
      if button == "RightButton" then
        db.roles[m.key] = nil
      else
        local idx = 1
        for i, r in ipairs(R.ROLES) do if r == m.role then idx = i end end
        db.roles[m.key] = R.ROLES[idx % #R.ROLES + 1]
      end
      R.Rebuild(model.members); Resuggest(); R.Refresh()
    end,
    onLock = function(m)
      db.locked[m.key] = (not db.locked[m.key]) or nil
      Resuggest(); R.Refresh()
    end,
  }
  local lines = {}
  for i, box in ipairs(page.boxes) do
    if i <= nGroups then
      box:Show()
      local list = groups[i] or {}
      local _, detail = R.GroupScore(list)
      local fx = {}
      local live = model.partyState and model.partyState[i] or {}
      for _, d in ipairs(detail) do
        local src = {}
        for _, m in ipairs(list) do for _, k in ipairs(m.provides or {}) do if k == d.key then src[m.key] = true end end end
        fx[d.key] = { state = (not sug and live[d.key] and live[d.key].state == "on") and "on" or "plan", src = src, n = d.n }
      end
      U.FillGroupBox(box, i, list, fx, opts)
      if sug and detail[1] then
        local parts = {}
        for k = 1, math.min(2, #detail) do parts[#parts + 1] = R.Label(detail[k].key) end
        local n = 0
        for _, d in ipairs(detail) do n = math.max(n, d.n) end
        lines[#lines + 1] = L.R_REASON:format(L.R_GROUP:format(i), table.concat(parts, " + "), n)
      end
    else
      box:Hide()
    end
  end
  if R.suggestion then
    local s = R.suggestion
    local txt = L.R_SCORE:format(math.floor(s.before + 0.5), math.floor(s.after + 0.5))
    if #s.moves > 0 then txt = txt .. "   |cff40d860" .. L.R_MOVES:format(#s.moves) .. "|r" else txt = txt .. "   |cff9aa3ae" .. L.R_NO_CHANGE .. "|r" end
    page.score:SetText(txt)
  else
    page.score:SetText("")
  end
  local rows = math.max(1, math.ceil(nGroups / 4))
  page.reasons:ClearAllPoints()
  page.reasons:SetPoint("TOPLEFT", 0, -34 - rows * (BOX_H + 10) - 4)
  page.reasons:SetText(sug and table.concat(lines, "\n") or "")
  return 34 + rows * (BOX_H + 10) + (sug and #lines * 14 or 0) + 34
end

------------------------------------------------------------------------
-- "Your turn" toast
------------------------------------------------------------------------
do
  local toast
  function R.OnMyTurn(fam)
    if not toast then
      toast = CreateFrame("Frame", "BuffBarterRaidToast", UIParent)
      toast:SetSize(380, 54)
      toast:SetPoint("TOP", 0, -150)
      toast:SetFrameStrata("HIGH")
      toast.bg = U.Tex(toast, "BACKGROUND", C.bg); toast.bg:SetAllPoints()
      U.Border(toast, C.accent)
      toast.icon = toast:CreateTexture(nil, "ARTWORK"); toast.icon:SetSize(38, 38); toast.icon:SetPoint("LEFT", 8, 0)
      toast.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      toast.crown = CreateFrame("Frame", nil, toast); toast.crown:SetSize(16, 16); toast.crown:SetPoint("TOPLEFT", toast.icon, "TOPRIGHT", 8, -2)
      ns.PixelIcon(toast.crown, "CROWN"); toast.crown.iconBg:SetColorTexture(0, 0, 0, 0)
      toast.title = U.Text(toast, "GameFontNormal"); toast.title:SetPoint("LEFT", toast.crown, "RIGHT", 4, 0)
      toast.sub = U.Text(toast, "GameFontHighlightSmall", C.dim); toast.sub:SetPoint("TOPLEFT", toast.icon, "TOPRIGHT", 8, -22)
      toast:EnableMouse(true)
      toast:SetScript("OnMouseUp", function() toast:Hide(); R.Toggle(3) end)
    end
    toast.icon:SetTexture(R.GROUP_FAM[fam].icon)
    toast.title:SetText(L.R_TURN_TITLE:format(U.FamName(fam)))
    toast.sub:SetText(L.R_TURN_SUB)
    toast:Show()
    toast.until_ = GetTime() + 8
    C_Timer.After(8.2, function() if toast.until_ and GetTime() >= toast.until_ then toast:Hide() end end)
    if R.DB().sound and PlaySound then pcall(PlaySound, 8959) end
  end
end
