local ADDON, ns = ...
local R = ns.R
local L = ns.L

------------------------------------------------------------------------
-- Raid planner model: roster, aura scan, assignments, raid cast
-- rotation, group suggestions and the in-game probe. The window
-- (RaidUI.lua) only reads R.model and calls the functions below.
------------------------------------------------------------------------
local function Print(msg) print("|cff33ccffBuffBarter|r: " .. tostring(msg)) end
R.Print = Print

-- Hidden ("secret") values become nil, errors become nil.
local function Plain(v)
  if v == nil then return nil end
  if issecretvalue then
    local ok, secret = pcall(issecretvalue, v)
    if not ok or secret then return nil end
  end
  return v
end
R.Plain = Plain

local function Pack(...) return { n = select("#", ...), ... } end
local function Call(f, ...)
  if not f then return end
  local res = Pack(pcall(f, ...))
  if not res[1] then return end
  for i = 2, res.n do res[i] = Plain(res[i]) end
  return unpack(res, 2, res.n)
end
R.Call = Call

local function Now() return GetTime and GetTime() or 0 end

------------------------------------------------------------------------
-- Saved data (BuffBarterDB.raid); the demo uses its own table
------------------------------------------------------------------------
local RAID_DEFAULTS = {
  pal = {}, aura = {}, rot = {}, rotCur = {}, lastCast = {}, duty = {}, totem = {},
  roles = {}, seenRoles = {}, locked = {}, howl = {},
  rotMode = "WIPE", wipePct = 80, sound = true, tab = 1, pos = nil, scale = 1,
}
local function Fill(t)
  for k, v in pairs(RAID_DEFAULTS) do
    if t[k] == nil then t[k] = type(v) == "table" and {} or v end
  end
  return t
end
function R.NewDB() return Fill({}) end

function R.DB()
  if R.demo then return R.demo.db end
  BuffBarterDB = BuffBarterDB or {}
  BuffBarterDB.raid = Fill(BuffBarterDB.raid or {})
  return BuffBarterDB.raid
end

------------------------------------------------------------------------
-- Spell lookup: id or name of an aura -> what it means for the planner
------------------------------------------------------------------------
local byId, byName = {}, {}
local spellCache = {}

function R.SpellName(id)
  if not id then return end
  local c = spellCache[id]
  if c == nil then
    c = false
    if C_Spell and C_Spell.GetSpellInfo then
      local ok, i = pcall(C_Spell.GetSpellInfo, id)
      if ok and i and Plain(i.name) then c = { name = i.name, icon = Plain(i.iconID) } end
    elseif GetSpellInfo then
      local name, _, icon = GetSpellInfo(id)
      if name then c = { name = name, icon = icon } end
    end
    if c then spellCache[id] = c end -- not cached yet: try again later
  end
  return c and c.name, c and c.icon
end

-- Icon for a list of ids, else the fallback path.
function R.Icon(ids, fallback)
  for _, id in ipairs(ids or {}) do
    local _, icon = R.SpellName(id)
    if icon then return icon end
    if C_Spell and C_Spell.GetSpellTexture then
      local t = Call(C_Spell.GetSpellTexture, id)
      if t then return t end
    end
  end
  return fallback or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Localized display name for a planner key.
function R.Label(key)
  local e = R.Entry(key)
  if e then
    local ids = e.ids
    if e.fam and ns.BUFFS[e.fam] then ids = ns.BUFFS[e.fam].ids end
    for _, id in ipairs(ids or {}) do
      local n = R.SpellName(id)
      if n then return n end
    end
    if e.names and e.names[1] then return e.names[1] end
  end
  return L["RK_" .. key] ~= ("RK_" .. key) and L["RK_" .. key] or key
end

function R.Entry(key)
  if not key then return end
  if R.PARTY[key] then return R.PARTY[key] end
  for _, e in ipairs(R.RAIDWIDE) do if e.key == key then return e end end
  for _, e in ipairs(R.CORE) do if e.key == key then return e end end
  if R.GROUP_FAM[key] then return R.GROUP_FAM[key] end
end

function R.KeyIcon(key)
  local e = R.Entry(key)
  if not e then return "Interface\\Icons\\INV_Misc_QuestionMark" end
  local ids = e.ids
  if e.fam and ns.BUFFS[e.fam] then ids = ns.BUFFS[e.fam].ids end
  return R.Icon(ids, e.icon)
end

local function Map(kind, key, ids, names, extra)
  for _, id in ipairs(ids or {}) do
    byId[id] = { kind = kind, key = key, raid = extra }
    local n = R.SpellName(id)
    if n and not byName[n] then byName[n] = byId[id] end
  end
  for _, n in ipairs(names or {}) do
    if not byName[n] then byName[n] = { kind = kind, key = key, raid = extra } end
  end
end

function R.BuildLookup()
  wipe(byId); wipe(byName)
  for _, c in ipairs(R.CORE) do
    local b = ns.BUFFS[c.fam]
    if b then
      Map("CORE", c.key, b.ids)
      Map("CORE", c.key, b.greater, nil, true)
    end
  end
  local sp = ns.BUFFS.SHADOWPROT
  if sp then Map("CORE", "SHADOWPROT", sp.ids); Map("CORE", "SHADOWPROT", sp.greater, nil, true) end
  for _, e in ipairs(R.RAIDWIDE) do Map("RW", e.key, e.ids, e.names) end
  for key, e in pairs(R.PARTY) do Map("PARTY", key, e.ids, e.names) end
  for _, h in ipairs(R.ROLE_HINTS) do
    for _, id in ipairs(h.ids) do byId[id] = byId[id] or { kind = "ROLE", key = h.role, class = h.class } end
    for _, n in ipairs(h.names) do byName[n] = byName[n] or { kind = "ROLE", key = h.role, class = h.class } end
  end
  for id in pairs(ns.CAMP_BENEFITS_IDS or {}) do byId[id] = { kind = "CAMP" } end
  for n in pairs(ns.CAMP_BENEFITS_NAMES or {}) do byName[n] = { kind = "CAMP" } end
  R.lookupBuilt = Now()
end

local function Classify(id, name)
  return (id and byId[id]) or (name and byName[name])
end
R.Classify = Classify

------------------------------------------------------------------------
-- Roster
------------------------------------------------------------------------
local function UnitKey(unit)
  local first, second = Call(UnitName, unit)
  if not first then return end
  if second and second ~= "" then return first .. " " .. second, first end
  return first, first
end
R.UnitKey = UnitKey

local function ClassOf(unit)
  local _, c = Call(UnitClass, unit)
  return c
end

-- Role a player has in the group (the icon on the raid frames). The client
-- hides it only for units outside the group, party and raid units are
-- readable. NONE and hidden values count as "not set".
local GROUP_ROLE = { TANK = true, HEALER = true, DAMAGER = true }
local function GroupRole(unit)
  if not UnitGroupRolesAssigned then return nil end
  local role = Call(UnitGroupRolesAssigned, unit)
  if type(role) == "string" and GROUP_ROLE[role] then return role end
  return nil
end

local function LiveRoster()
  local list = {}
  local meKey = UnitKey("player")
  local function add(unit, group, rank, online, dead)
    local key, short = UnitKey(unit)
    if not key then return end
    local m = {
      key = key, short = short, unit = unit, group = group or 1,
      class = ClassOf(unit) or "WARRIOR", level = Call(UnitLevel, unit) or 0,
      rank = rank or 0, online = online ~= false, dead = dead and true or false,
      isMe = (key == meKey), groupRole = GroupRole(unit),
    }
    list[#list + 1] = m
    return m
  end
  if IsInRaid and IsInRaid() then
    for i = 1, (GetNumGroupMembers() or 0) do
      local name, rank, sub, level, _, class, _, online, dead, raidRole = Call(GetRaidRosterInfo, i)
      if name then
        local m = add("raid" .. i, sub, rank, online, dead)
        if m then m.raidIndex = i; m.raidRole = raidRole; if class then m.class = class end end
      end
    end
  else
    local leader = UnitIsGroupLeader and Call(UnitIsGroupLeader, "player")
    add("player", 1, leader and 2 or 0, true, Call(UnitIsDeadOrGhost, "player"))
    if IsInGroup and IsInGroup() then
      for i = 1, 4 do
        if Call(UnitExists, "party" .. i) then
          add("party" .. i, 1, 0, Call(UnitIsConnected, "party" .. i) ~= false, Call(UnitIsDeadOrGhost, "party" .. i))
        end
      end
    end
  end
  return list
end

------------------------------------------------------------------------
-- Aura scan
------------------------------------------------------------------------
local campCache = {}
local function CampFamilies(unit, index)
  local c = campCache[unit]
  if c and Now() - c.t < 30 then return c.fams end
  local fams = {}
  if C_TooltipInfo and C_TooltipInfo.GetUnitAura then
    local data = Call(C_TooltipInfo.GetUnitAura, unit, index, "HELPFUL")
    if data and data.lines then
      for _, line in ipairs(data.lines) do
        local text = Plain(line.leftText)
        if type(text) == "string" then
          for obj, fam in pairs(ns.CAMP_OBJECTS or {}) do
            if text:find(obj, 1, true) then fams[fam] = true end
          end
        end
      end
    end
  end
  campCache[unit] = { t = Now(), fams = fams }
  return fams
end

local BLESSING = { MIGHT = true, WISDOM = true, KINGS = true }

local function ScanMember(m)
  m.have, m.rw, m.party, m.raidCast, m.unreadable, m.myBless = {}, {}, {}, {}, nil, nil
  if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then m.unreadable = true return end
  local seen = 0
  for i = 1, 40 do
    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, m.unit, i, "HELPFUL")
    if not ok or not a then break end
    seen = seen + 1
    local id, name = Plain(a.spellId), Plain(a.name)
    if not id and not name then
      m.unreadable = true
    else
      local c = Classify(id, name)
      if c then
        local src = Plain(a.sourceUnit)
        local srcKey = src and UnitKey(src)
        local mine = src and Call(UnitIsUnit, src, "player") and true or nil
        local exp = Plain(a.expirationTime)
        if c.kind == "CORE" then
          m.have[c.key] = { src = srcKey, exp = exp, mine = mine }
          -- one blessing per paladin and target: remember which one is mine
          if mine and BLESSING[c.key] then m.myBless = { fam = c.key, exp = exp } end
          if c.raid then m.raidCast[c.key] = { src = srcKey, exp = exp } end
        elseif c.kind == "RW" then
          m.rw[c.key] = srcKey or true
        elseif c.kind == "PARTY" then
          m.party[c.key] = srcKey or true
        elseif c.kind == "ROLE" then
          if c.class == m.class then m.seenRole = c.key end
        elseif c.kind == "CAMP" then
          for fam in pairs(CampFamilies(m.unit, i)) do
            if not m.have[fam] then m.have[fam] = { camp = true } end
          end
        end
      end
    end
  end
  m.scanned = seen
end

------------------------------------------------------------------------
-- Model
------------------------------------------------------------------------
R.model = { members = {}, byKey = {}, groups = {}, used = {}, time = 0 }

-- Order: set by hand, role in the group, form or stance seen, main tank,
-- class. The group role only knows "damage", so the kind of damage dealer
-- comes from a form seen on the player, else from the class.
local function RoleOf(m)
  local db = R.DB()
  if db.roles[m.key] then return db.roles[m.key], "manual" end
  local seen = m.seenRole
  if not seen then
    local s = db.seenRoles[m.key]
    if s and s.class == m.class then seen = s.role end
  end
  local g = m.groupRole
  if g == "TANK" or g == "HEALER" then return g, "group" end
  if g == "DAMAGER" then
    if seen and seen ~= "TANK" and seen ~= "HEALER" then return seen, "group" end
    return R.DAMAGE_ROLE[m.class] or "MELEE", "group"
  end
  if seen then return seen, "seen" end
  if m.raidRole == "MAINTANK" then return "TANK", "raid" end
  if m.unit and GetPartyAssignment and Call(GetPartyAssignment, "MAINTANK", m.unit) then return "TANK", "raid" end
  return R.DEFAULT_ROLE[m.class] or "MELEE", "class"
end

function R.Rebuild(members)
  local model = { members = members, byKey = {}, groups = {}, used = {}, time = Now(), demo = R.demo and true }
  local db = R.DB()
  for _, m in ipairs(members) do
    model.byKey[m.key] = m
    if m.seenRole and not R.demo then db.seenRoles[m.key] = { role = m.seenRole, class = m.class } end
    m.role, m.roleSrc = RoleOf(m)
    local g = m.group or 1
    model.groups[g] = model.groups[g] or {}
    table.insert(model.groups[g], m)
    if m.isMe then model.me = m end
  end
  for g = 1, 8 do if model.groups[g] then model.used[#model.used + 1] = g end end
  for _, g in pairs(model.groups) do table.sort(g, function(a, b) return a.key < b.key end) end
  R.model = model
  R.ComputeCoverage()
  return model
end

function R.Scan()
  if R.demo then return R.model end
  if not R.lookupBuilt or Now() - R.lookupBuilt > 60 then R.BuildLookup() end
  local members = LiveRoster()
  local combat = InCombatLockdown and InCombatLockdown()
  local old = R.model.byKey or {}
  for _, m in ipairs(members) do
    ScanMember(m)
    -- keep the last readable state while values are hidden (combat)
    local o = old[m.key]
    if o and (m.unreadable or combat) and o.have and next(o.have) and not next(m.have) then
      m.have, m.rw, m.party, m.myBless, m.stale = o.have, o.rw, o.party, o.myBless, true
    end
  end
  R.Rebuild(members)
  R.ObserveRaidCasts()
  return R.model
end

------------------------------------------------------------------------
-- Coverage: core buffs per player, raid wide effects, party effects
------------------------------------------------------------------------
local function Wants(m, key)
  if key == "INTELLECT" or key == "SPIRIT" then
    return not (m.class == "WARRIOR" or m.class == "ROGUE")
  end
  if key == "MIGHT" or key == "WISDOM" or key == "KINGS" then
    return R.BlessPlanned(m.class, key)
  end
  return true
end
R.Wants = Wants

-- Does this class get the blessing? The paladin plan decides; without a
-- plan the class priority with as many blessings as there are paladins.
function R.BlessPlanned(class, fam)
  local db = R.DB()
  local pals = R.ByClass("PALADIN")
  local anyPlan = false
  for _, p in ipairs(pals) do
    local t = db.pal[p.key]
    if t and next(t) then anyPlan = true end
    if t and t[class] == fam then return true end
  end
  if anyPlan or #pals == 0 then return false end
  local prio = ns.PRIO[class] or {}
  local order = {}
  if #pals == 1 then order = { prio[1] } else
    order[1] = "KINGS"
    for _, f in ipairs(prio) do if f ~= "KINGS" then order[#order + 1] = f end end
  end
  for i = 1, math.min(#pals, #order) do if order[i] == fam then return true end end
  return false
end

function R.CountClass(class)
  local n = 0
  for _, m in ipairs(R.model.members) do if m.class == class then n = n + 1 end end
  return n
end

function R.ComputeCoverage()
  local model = R.model
  model.core, model.rwState, model.partyState = {}, {}, {}
  for _, c in ipairs(R.CORE) do
    local st = { key = c.key, want = 0, have = 0, camp = 0, missing = {}, providers = R.CountClass(c.class) }
    for _, m in ipairs(model.members) do
      if Wants(m, c.key) then
        st.want = st.want + 1
        local h = m.have and m.have[c.key]
        if h and h.camp then st.camp = st.camp + 1; st.missing[#st.missing + 1] = m
        elseif h then st.have = st.have + 1
        else st.missing[#st.missing + 1] = m end
      end
    end
    model.core[c.key] = st
  end
  for _, e in ipairs(R.RAIDWIDE) do
    local st = { key = e.key, active = false, sources = {}, possible = 0 }
    for _, m in ipairs(model.members) do
      local v = m.rw and m.rw[e.key]
      if v then
        st.active = true
        if type(v) == "string" then st.sources[v] = true end
      end
    end
    if e.class == "ANY" then
      st.possible = R.CountClass("PALADIN") + R.CountClass("SHAMAN") + R.CountClass("HUNTER")
    else
      st.possible = R.CountClass(e.class)
    end
    model.rwState[e.key] = st
  end
  -- party effects per group: seen on members, or planned / possible
  for g, list in pairs(model.groups) do
    local ps = {}
    for _, m in ipairs(list) do
      for key, src in pairs(m.party or {}) do
        ps[key] = ps[key] or { state = "on", src = {} }
        ps[key].state = "on"
        if type(src) == "string" then ps[key].src[src] = true end
      end
    end
    for _, m in ipairs(list) do
      for _, key in ipairs(R.PartyProvides(m)) do
        if not ps[key] then ps[key] = { state = "plan", src = { [m.key] = true } } end
      end
    end
    model.partyState[g] = ps
  end
end

-- Party effects a member brings to its own group (planned or likely).
function R.PartyProvides(m, totemIndex)
  local out = {}
  local db = R.DB()
  if m.class == "PALADIN" then
    local a = db.aura[m.key] or R.DefaultAura(m)
    if a and R.PARTY[a] then out[#out + 1] = a end
  elseif m.class == "SHAMAN" then
    local set = R.TotemSet(m, totemIndex)
    for _, el in ipairs(R.ELEMENTS) do
      local t = set[el]
      if t and R.PARTY[t] then out[#out + 1] = t end
    end
  elseif m.class == "WARLOCK" then
    out[#out + 1] = "BLOODPACT"
  elseif m.class == "PRIEST" and m.role == "CASTER" then
    out[#out + 1] = "VAMPEMBRACE"; out[#out + 1] = "DARKINSP"
  end
  return out
end

------------------------------------------------------------------------
-- Paladins: blessing per class, one aura each
------------------------------------------------------------------------
function R.ByClass(class)
  local out = {}
  for _, m in ipairs(R.model.members) do if m.class == class then out[#out + 1] = m end end
  table.sort(out, function(a, b) return a.key < b.key end)
  return out
end

local BLESS_LEVEL = { MIGHT = 4, WISDOM = 14, KINGS = 20 }
R.BLESS_LEVEL = BLESS_LEVEL
R.BLESSINGS = { "KINGS", "MIGHT", "WISDOM" }

function R.DefaultAura(m)
  if m.role == "TANK" then return "DEVOTION" end
  if m.role == "HEALER" then return "CONCENTRATION" end
  return "RETRIBUTION"
end

function R.AutoBless()
  local db = R.DB()
  local pals = R.ByClass("PALADIN")
  for _, p in ipairs(pals) do db.pal[p.key] = {} end
  if #pals == 0 then return end
  -- the paladin with Kings first (level 20+), others after
  table.sort(pals, function(a, b)
    local ka, kb = (a.level or 0) >= 20, (b.level or 0) >= 20
    if ka ~= kb then return ka end
    return a.key < b.key
  end)
  for _, class in ipairs(R.CLASSES) do
    local prio = ns.PRIO[class] or {}
    local order = {}
    if #pals == 1 then
      for _, f in ipairs(prio) do order[#order + 1] = f end
    else
      order[1] = "KINGS"
      for _, f in ipairs(prio) do if f ~= "KINGS" then order[#order + 1] = f end end
    end
    for i, p in ipairs(pals) do
      local f = order[i]
      if f and (p.level or 60) >= BLESS_LEVEL[f] then db.pal[p.key][class] = f end
    end
  end
  R.AutoAura(true)
end

function R.AutoAura(onlyMissing)
  local db = R.DB()
  local used = {}
  local pals = R.ByClass("PALADIN")
  if onlyMissing then for _, p in ipairs(pals) do if db.aura[p.key] then used[db.aura[p.key]] = true end end end
  for _, p in ipairs(pals) do
    if not (onlyMissing and db.aura[p.key]) then
      local want = R.DefaultAura(p)
      if used[want] then
        want = nil
        for _, a in ipairs(R.PAL_AURAS) do if not used[a] then want = a break end end
      end
      db.aura[p.key] = want
      if want then used[want] = true end
    end
  end
end

-- Problems in the blessing matrix: conflicts[class][fam] = true when two
-- paladins give the same blessing; unwanted[pal][class] = true.
function R.BlessIssues()
  local db = R.DB()
  local conflicts, unwanted, auraDup = {}, {}, {}
  local pals = R.ByClass("PALADIN")
  for _, class in ipairs(R.CLASSES) do
    local count = {}
    for _, p in ipairs(pals) do
      local f = db.pal[p.key] and db.pal[p.key][class]
      if f then
        count[f] = (count[f] or 0) + 1
        local wanted = false
        for _, w in ipairs(ns.PRIO[class] or {}) do if w == f then wanted = true end end
        if not wanted then unwanted[p.key] = unwanted[p.key] or {}; unwanted[p.key][class] = true end
      end
    end
    for f, n in pairs(count) do if n > 1 then conflicts[class] = conflicts[class] or {}; conflicts[class][f] = true end end
  end
  local seen = {}
  for _, p in ipairs(pals) do
    local a = db.aura[p.key]
    if a then
      if seen[a] then auraDup[a] = true end
      seen[a] = true
    end
  end
  return conflicts, unwanted, auraDup
end

-- Blessings one class ends up with: list of { fam, pal }
function R.ClassResult(class)
  local db = R.DB()
  local out = {}
  for _, p in ipairs(R.ByClass("PALADIN")) do
    local f = db.pal[p.key] and db.pal[p.key][class]
    if f then out[#out + 1] = { fam = f, pal = p } end
  end
  return out
end

------------------------------------------------------------------------
-- Group buffers: raid cast rotation and group duty
------------------------------------------------------------------------
function R.Providers(fam)
  local info = R.GROUP_FAM[fam]
  return info and R.ByClass(info.class) or {}
end

-- Saved order, cleaned: present players keep their place, new ones are appended.
function R.Rotation(fam)
  local db = R.DB()
  local order = db.rot[fam] or {}
  local present = {}
  for _, m in ipairs(R.Providers(fam)) do present[m.key] = m end
  local out, inList = {}, {}
  for _, k in ipairs(order) do
    if present[k] and not inList[k] then out[#out + 1] = k; inList[k] = true end
  end
  local new = {}
  for k in pairs(present) do if not inList[k] then new[#new + 1] = k end end
  table.sort(new)
  for _, k in ipairs(new) do out[#out + 1] = k end
  -- keep absent players in the saved list so their place survives a disconnect
  local saved = {}
  for _, k in ipairs(out) do saved[#saved + 1] = k end
  for _, k in ipairs(order) do if not present[k] and not inList[k] then saved[#saved + 1] = k; inList[k] = true end end
  db.rot[fam] = saved
  return out
end

local function Usable(m)
  return m and m.online ~= false and not m.dead
end

function R.Current(fam)
  local db = R.DB()
  local rot = R.Rotation(fam)
  if #rot == 0 then return end
  local cur = db.rotCur[fam]
  local idx
  for i, k in ipairs(rot) do if k == cur then idx = i end end
  if not idx then idx = 1; db.rotCur[fam] = rot[1] end
  -- skip offline or dead players without moving the saved pointer
  for step = 0, #rot - 1 do
    local k = rot[(idx - 1 + step) % #rot + 1]
    if Usable(R.model.byKey[k]) then return k, step > 0 end
  end
  return rot[idx]
end

function R.Advance(fam, after)
  local db = R.DB()
  local rot = R.Rotation(fam)
  if #rot == 0 then return end
  local from = after or db.rotCur[fam] or R.Current(fam)
  local idx = 0
  for i, k in ipairs(rot) do if k == from then idx = i end end
  db.rotCur[fam] = rot[idx % #rot + 1]
end

function R.SetCurrent(fam, key) R.DB().rotCur[fam] = key end

function R.MoveEarlier(fam, key)
  local db = R.DB()
  local rot = R.Rotation(fam)
  for i, k in ipairs(rot) do
    if k == key and i > 1 then rot[i], rot[i - 1] = rot[i - 1], rot[i] end
  end
  db.rot[fam] = rot
end

function R.AutoDuty(fam)
  local db = R.DB()
  local provs = R.Providers(fam)
  db.duty[fam] = {}
  if #provs == 0 then return end
  local used = R.model.used
  local load = {}
  -- first: each provider covers its own group
  for _, g in ipairs(used) do
    for _, p in ipairs(provs) do
      if p.group == g and not db.duty[fam][g] then db.duty[fam][g] = p.key; load[p.key] = (load[p.key] or 0) + 1 end
    end
  end
  -- then: fill the rest with the least loaded provider
  for _, g in ipairs(used) do
    if not db.duty[fam][g] then
      table.sort(provs, function(a, b)
        local la, lb = load[a.key] or 0, load[b.key] or 0
        if la ~= lb then return la < lb end
        return a.key < b.key
      end)
      db.duty[fam][g] = provs[1].key
      load[provs[1].key] = (load[provs[1].key] or 0) + 1
    end
  end
end

function R.CycleDuty(fam, g)
  local db = R.DB()
  local provs = R.Providers(fam)
  if #provs == 0 then return end
  db.duty[fam] = db.duty[fam] or {}
  local cur = db.duty[fam][g]
  local idx = 0
  for i, p in ipairs(provs) do if p.key == cur then idx = i end end
  db.duty[fam][g] = provs[idx % #provs + 1].key
end

-- Set (or with key nil clear) who rebuffs group g for a family.
function R.SetDuty(fam, g, key)
  local db = R.DB()
  db.duty[fam] = db.duty[fam] or {}
  db.duty[fam][g] = key or nil
end

function R.HasReagent(fam)
  local ids = R.REAGENTS[fam]
  if not ids then return true end
  local count = (C_Item and C_Item.GetItemCount) or GetItemCount
  if not count then return true end
  for _, id in ipairs(ids) do
    local n = Call(count, id)
    if n and n > 0 then return true end
  end
  return false
end

-- Somebody you are told about: toast in the UI plus optional sound.
local function NotifyIfMe(fam)
  local cur = R.Current(fam)
  local me = R.model.me
  if me and cur == me.key and R.OnMyTurn then R.OnMyTurn(fam) end
end

function R.OnWipe()
  local db = R.DB()
  if db.rotMode ~= "WIPE" then return end
  for _, fam in ipairs(R.GROUP_FAMS) do
    if #R.Rotation(fam) > 1 then
      local last = db.lastCast[fam]
      R.Advance(fam, (last and not last.used) and last.src or nil)
      if last then last.used = true end
      NotifyIfMe(fam)
    end
  end
  R.lastWipe = Now()
  if R.Refresh then R.Refresh() end
end

-- A raid cast happened when many players got the group version from the
-- same source at about the same time. That source did this round.
function R.ObserveRaidCasts()
  local db = R.DB()
  local n = #R.model.members
  if n < 5 then return end
  for _, fam in ipairs(R.GROUP_FAMS) do
    local buckets = {}
    for _, m in ipairs(R.model.members) do
      local rc = m.raidCast and m.raidCast[fam]
      if rc and rc.src and rc.exp then
        local b = buckets[rc.src] or { n = 0, exp = 0 }
        b.n = b.n + 1
        if rc.exp > b.exp then b.exp = rc.exp end
        buckets[rc.src] = b
      end
    end
    for src, b in pairs(buckets) do
      local last = db.lastCast[fam]
      if b.n >= math.max(5, n * 0.5) and (not last or b.exp > (last.exp or 0) + 30) then
        db.lastCast[fam] = { src = src, exp = b.exp }
        if db.rotMode == "CAST" then
          R.Advance(fam, src)
          NotifyIfMe(fam)
        elseif db.rotMode == "WIPE" then
          db.rotCur[fam] = src
        end
      end
    end
  end
end

------------------------------------------------------------------------
-- Shamans: one totem per element
------------------------------------------------------------------------
function R.TotemSet(m, index)
  local db = R.DB()
  if db.totem[m.key] then return db.totem[m.key] end
  if not index then
    index = 1
    for i, s in ipairs(R.ByClass("SHAMAN")) do if s.key == m.key then index = i end end
  end
  return R.TOTEM_DEFAULTS[((index - 1) % #R.TOTEM_DEFAULTS) + 1]
end

function R.SetTotem(m, element, key)
  local db = R.DB()
  local set = {}
  for k, v in pairs(R.TotemSet(m)) do set[k] = v end
  set[element] = key
  db.totem[m.key] = set
end

------------------------------------------------------------------------
-- Group suggestion: improve party bound effects by moving players
------------------------------------------------------------------------
local function GroupScore(list)
  local provided = {}
  for _, m in ipairs(list) do
    for _, key in ipairs(m.provides or {}) do provided[key] = true end
  end
  local score, detail = 0, {}
  for key in pairs(provided) do
    local w = R.PARTY[key] and R.PARTY[key].w or {}
    local s, n = 0, 0
    for _, m in ipairs(list) do
      local v = w[m.role] or 0
      if v > 0 then s = s + v; n = n + 1 end
    end
    score = score + s
    if n > 0 then detail[#detail + 1] = { key = key, n = n, score = s } end
  end
  table.sort(detail, function(a, b) return a.score > b.score end)
  return score, detail
end
R.GroupScore = GroupScore

function R.Suggest()
  local model = R.model
  local db = R.DB()
  local members = model.members
  local shamanIndex = {}
  for i, s in ipairs(R.ByClass("SHAMAN")) do shamanIndex[s.key] = i end
  for _, m in ipairs(members) do m.provides = R.PartyProvides(m, shamanIndex[m.key]) end
  local nGroups = math.max(math.ceil(#members / 5), #model.used > 0 and model.used[#model.used] or 1)
  nGroups = math.min(8, math.max(1, nGroups))
  local layout = {}
  for g = 1, nGroups do layout[g] = {} end
  for _, m in ipairs(members) do
    local g = math.min(m.group or 1, nGroups)
    if #layout[g] >= 5 then for x = 1, nGroups do if #layout[x] < 5 then g = x break end end end
    table.insert(layout[g], m)
  end
  local scores = {}
  for g = 1, nGroups do scores[g] = GroupScore(layout[g]) end
  local function total()
    local t = 0
    for g = 1, nGroups do t = t + scores[g] end
    return t
  end
  local before = total()
  for _ = 1, 200 do
    local best, bestGain = nil, 0.5 -- small gains are not worth a move
    for g1 = 1, nGroups do
      local L1 = layout[g1]
      for i1 = 1, #L1 do
        local a = L1[i1]
        if not db.locked[a.key] then
          for g2 = g1 + 1, nGroups do
            local L2 = layout[g2]
            for i2 = 1, #L2 do
              local b = L2[i2]
              if not db.locked[b.key] and (a.role ~= b.role or a.class ~= b.class) then
                L1[i1], L2[i2] = b, a
                local gain = GroupScore(L1) + GroupScore(L2) - scores[g1] - scores[g2]
                L1[i1], L2[i2] = a, b
                if gain > bestGain then best, bestGain = { "swap", g1, i1, g2, i2 }, gain end
              end
            end
          end
          for g2 = 1, nGroups do
            local L2 = layout[g2]
            if g2 ~= g1 and #L2 < 5 then
              table.remove(L1, i1); L2[#L2 + 1] = a
              local gain = GroupScore(L1) + GroupScore(L2) - scores[g1] - scores[g2]
              L2[#L2] = nil; table.insert(L1, i1, a)
              if gain > bestGain then best, bestGain = { "move", g1, i1, g2 }, gain end
            end
          end
        end
      end
    end
    if not best then break end
    local g1, g2 = best[2], best[4]
    if best[1] == "swap" then
      local i1, i2 = best[3], best[5]
      layout[g1][i1], layout[g2][i2] = layout[g2][i2], layout[g1][i1]
    else
      local a = table.remove(layout[g1], best[3])
      table.insert(layout[g2], a)
    end
    scores[g1] = GroupScore(layout[g1]); scores[g2] = GroupScore(layout[g2])
  end
  local after = total()
  local target, moves, reasons = {}, {}, {}
  for g = 1, nGroups do
    for _, m in ipairs(layout[g]) do
      target[m.key] = g
      if g ~= m.group then moves[#moves + 1] = { m = m, from = m.group, to = g } end
    end
    local _, detail = GroupScore(layout[g])
    reasons[g] = detail
    table.sort(layout[g], function(a, b) return a.key < b.key end)
  end
  table.sort(moves, function(a, b) return a.m.key < b.m.key end)
  R.suggestion = { layout = layout, target = target, moves = moves, before = before, after = after,
    reasons = reasons, nGroups = nGroups, time = Now() }
  return R.suggestion
end

function R.CanMovePlayers()
  if R.demo then return false, "demo" end
  if not (IsInRaid and IsInRaid()) then return false, "noraid" end
  if InCombatLockdown and InCombatLockdown() then return false, "combat" end
  local me = R.model.me
  if not me or (me.rank or 0) < 1 then return false, "rank" end
  if not (SetRaidSubgroup and SwapRaidSubgroup) then return false, "api" end
  return true
end

-- Applies the suggestion one step every 0.3 s, reading the roster anew each step.
function R.ApplySuggestion(done)
  local ok, why = R.CanMovePlayers()
  if not ok then return false, why end
  local sug = R.suggestion
  if not sug then return false, "none" end
  local steps = 0
  local function step()
    steps = steps + 1
    if steps > 60 or (InCombatLockdown and InCombatLockdown()) then if done then done(false) end return end
    R.Scan()
    local byGroup = {}
    for _, m in ipairs(R.model.members) do
      byGroup[m.group] = byGroup[m.group] or {}
      table.insert(byGroup[m.group], m)
    end
    for _, m in ipairs(R.model.members) do
      local want = sug.target[m.key]
      if want and want ~= m.group and m.raidIndex then
        local there = byGroup[want] or {}
        if #there < 5 then
          Call(SetRaidSubgroup, m.raidIndex, want)
        else
          local partner
          for _, o in ipairs(there) do if sug.target[o.key] == m.group then partner = o end end
          if not partner then for _, o in ipairs(there) do if sug.target[o.key] ~= want then partner = o end end end
          if partner and partner.raidIndex then Call(SwapRaidSubgroup, m.raidIndex, partner.raidIndex) end
        end
        C_Timer.After(0.3, step)
        return
      end
    end
    if done then done(true) end
  end
  step()
  return true
end

------------------------------------------------------------------------
-- My own job, one line for the footer
------------------------------------------------------------------------
function R.MyTasks()
  local me = R.model.me
  if not me then return {} end
  local db = R.DB()
  local out = {}
  if me.class == "PALADIN" then
    local byFam = {}
    for _, class in ipairs(R.CLASSES) do
      local f = db.pal[me.key] and db.pal[me.key][class]
      if f then byFam[f] = byFam[f] or {}; table.insert(byFam[f], class) end
    end
    for _, f in ipairs(R.BLESSINGS) do
      if byFam[f] then out[#out + 1] = { kind = "bless", key = f, classes = byFam[f] } end
    end
    local a = db.aura[me.key]
    if a then out[#out + 1] = { kind = "aura", key = a } end
  end
  for _, fam in ipairs(R.GROUP_FAMS) do
    local info = R.GROUP_FAM[fam]
    if info.class == me.class and not info.optional then
      local cur = R.Current(fam)
      local groups = {}
      for g, k in pairs(db.duty[fam] or {}) do if k == me.key then groups[#groups + 1] = g end end
      table.sort(groups)
      out[#out + 1] = { kind = "group", key = fam, myTurn = (cur == me.key), groups = groups,
        reagent = (cur == me.key) and R.HasReagent(fam) }
    end
  end
  if me.class == "SHAMAN" then out[#out + 1] = { kind = "totems", set = R.TotemSet(me) } end
  return out
end

------------------------------------------------------------------------
-- Events: wipe detection and periodic scan
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local dirty = true
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event, a1, a2, a3, a4, a5)
  if event == "PLAYER_LOGIN" then
    R.DB()
    R.BuildLookup()
    self:RegisterEvent("GROUP_ROSTER_UPDATE")
    self:RegisterEvent("PLAYER_REGEN_ENABLED")
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("UNIT_AURA")
    pcall(self.RegisterEvent, self, "ENCOUNTER_END")
    pcall(self.RegisterEvent, self, "PLAYER_ROLES_ASSIGNED")
    local last = 0
    C_Timer.NewTicker(1, function()
      if R.demo then return end
      local shown = R.IsShown and R.IsShown()
      local inRaid = IsInRaid and IsInRaid()
      local mini = R.Cast and R.Cast.MiniShown()
      local wait = (shown or mini) and 1 or 4
      if (dirty or shown) and (shown or inRaid or mini) and Now() - last >= wait then
        last = Now(); dirty = false
        R.Scan()
        if shown and R.Refresh then R.Refresh()
        elseif mini and R.Cast then R.Cast.Update() end
      end
    end)
  elseif event == "UNIT_AURA" or event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD"
    or event == "PLAYER_ROLES_ASSIGNED" then
    dirty = true
  elseif event == "PLAYER_REGEN_ENABLED" then
    dirty = true
    C_Timer.After(2, function()
      if R.demo or not (IsInRaid and IsInRaid()) then return end
      local n, dead = 0, 0
      for i = 1, (GetNumGroupMembers() or 0) do
        local unit = "raid" .. i
        if Call(UnitExists, unit) then
          n = n + 1
          if Call(UnitIsDeadOrGhost, unit) then dead = dead + 1 end
        end
      end
      local pct = R.DB().wipePct or 80
      if n >= 5 and dead * 100 >= n * pct and Now() - (R.lastWipe or -999) > 60 then R.OnWipe() end
    end)
  elseif event == "ENCOUNTER_END" then
    R.sawEncounterEnd = true
    local success = Plain(a5)
    if success == 0 and Now() - (R.lastWipe or -999) > 60 then R.OnWipe() end
  end
end)

------------------------------------------------------------------------
-- /barter raidprobe: what does this client say about every catalog spell?
------------------------------------------------------------------------
local function Reach(desc)
  if type(desc) ~= "string" then return "?" end
  local d = desc:lower()
  if d:find("party or raid") or d:find("party and raid") or d:find("raid members") or d:find("gruppen%- und schlachtzug")
    or d:find("schlachtzugsmitglieder") then return "RAID" end
  if d:find("party member") or d:find("group member") or d:find("gruppenmitglied") then return "PARTY" end
  return "-"
end

local function SpellRecord(id)
  local rec = { id = id }
  rec.exists = Call(C_Spell and C_Spell.DoesSpellExist, id)
  rec.name = R.SpellName(id)
  rec.desc = Call(C_Spell and C_Spell.GetSpellDescription, id)
  rec.reach = Reach(rec.desc)
  rec.known = (Call(IsPlayerSpell, id) or Call(IsSpellKnown, id)) and true or false
  rec.sub = Call(C_Spell and C_Spell.GetSpellSubtext, id)
  return rec
end

local function SpellbookIds()
  local ids = {}
  local sb = C_SpellBook
  local banks = {}
  if Enum and Enum.SpellBookSpellBank then
    banks = { Enum.SpellBookSpellBank.Player, Enum.SpellBookSpellBank.Pet }
  end
  if sb and sb.GetNumSpellBookSkillLines and sb.GetSpellBookItemInfo then
    for line = 1, (Call(sb.GetNumSpellBookSkillLines) or 0) do
      local info = Call(sb.GetSpellBookSkillLineInfo, line)
      if info then
        for i = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
          local it = Call(sb.GetSpellBookItemInfo, i, banks[1])
          if it and Plain(it.spellID) then ids[#ids + 1] = it.spellID end
        end
      end
    end
    if banks[2] and sb.HasPetSpells then
      local n = Call(sb.HasPetSpells) or 0
      for i = 1, n do
        local it = Call(sb.GetSpellBookItemInfo, i, banks[2])
        if it and Plain(it.spellID) then ids[#ids + 1] = it.spellID end
      end
    end
  end
  return ids
end

-- Spell texts of other classes are only filled in after the client has
-- loaded them, so the probe asks for all of them first and runs 2 s later.
local function ProbeIds()
  local ids = {}
  local function add(list) for _, id in ipairs(list or {}) do ids[#ids + 1] = id end end
  for _, b in pairs(ns.BUFFS) do add(b.ids); add(b.greater) end
  for _, e in ipairs(R.RAIDWIDE) do add(e.ids) end
  for _, e in pairs(R.PARTY) do add(e.ids) end
  for _, e in ipairs(R.SPECIAL) do add(e.ids) end
  for _, x in ipairs(R.PROBE_EXTRA) do add(x.ids) end
  return ids
end

function R.Probe(now)
  if not now and C_Spell and C_Spell.RequestLoadSpellData then
    for _, id in ipairs(ProbeIds()) do pcall(C_Spell.RequestLoadSpellData, id) end
    Print(L.PROBE_WAIT)
    C_Timer.After(2, function() R.Probe(true) end)
    return
  end
  local out = { time = date and date("%Y-%m-%d %H:%M") or "", spells = {}, extra = {}, unknown = {}, env = {} }
  if GetBuildInfo then
    local v, b = GetBuildInfo()
    out.build = tostring(v) .. "." .. tostring(b)
  end
  local _, class = UnitClass("player")
  out.class, out.level = class, UnitLevel("player")
  local catalog = {}
  local function addIds(label, ids)
    for _, id in ipairs(ids or {}) do
      if not catalog[id] then
        catalog[id] = true
        local rec = SpellRecord(id); rec.label = label
        out.spells[#out.spells + 1] = rec
      end
    end
  end
  for fam, b in pairs(ns.BUFFS) do addIds(fam, b.ids); addIds(fam .. "_GROUP", b.greater) end
  for _, e in ipairs(R.RAIDWIDE) do addIds(e.key, e.ids) end
  for key, e in pairs(R.PARTY) do addIds(key, e.ids) end
  for _, e in ipairs(R.SPECIAL) do addIds(e.key, e.ids) end
  for _, x in ipairs(R.PROBE_EXTRA) do
    local recs = {}
    for _, id in ipairs(x.ids) do
      local rec = SpellRecord(id); recs[#recs + 1] = rec
      catalog[id] = true
    end
    out.extra[#out.extra + 1] = { label = x.label, recs = recs }
  end
  -- every own spell that talks about party, raid or group but is not in the catalog
  for _, id in ipairs(SpellbookIds()) do
    if not catalog[id] and not R.PROBE_IGNORE[id] then
      local rec = SpellRecord(id)
      if rec.reach == "RAID" or rec.reach == "PARTY" then out.unknown[#out.unknown + 1] = rec end
    end
  end
  -- environment
  local env = out.env
  env.inInstance = Call(IsInInstance)
  env.inRaid = IsInRaid and IsInRaid() or false
  env.setSubgroup = SetRaidSubgroup and true or false
  env.encounterEnd = R.sawEncounterEnd or false
  R.Scan()
  local readable, hidden, withSource = 0, 0, 0
  for _, m in ipairs(R.model.members) do
    if m.unreadable then hidden = hidden + 1 else readable = readable + 1 end
    for _, v in pairs(m.have or {}) do if v.src then withSource = withSource + 1 end end
  end
  env.membersReadable, env.membersHidden, env.buffsWithSource = readable, hidden, withSource
  env.deadReadable = (Call(UnitIsDeadOrGhost, "player") ~= nil)
  BuffBarterDB.probe = out
  local exists, known, unknownCount = 0, 0, #out.unknown
  for _, r in ipairs(out.spells) do
    if r.exists then exists = exists + 1 end
    if r.known then known = known + 1 end
  end
  Print(L.PROBE_DONE:format(#out.spells, exists, known, unknownCount))
  for _, x in ipairs(out.extra) do
    local any = false
    for _, r in ipairs(x.recs) do if r.exists then any = true end end
    print(("   %s: %s"):format(x.label, any and "|cff40ff40" .. L.PROBE_EXISTS .. "|r" or "|cff888888" .. L.PROBE_MISSING .. "|r"))
  end
  for _, r in ipairs(out.unknown) do
    print(("   |cffffd100%s|r (%d): %s"):format(tostring(r.name), r.id, r.reach))
  end
  Print(L.PROBE_SAVED)
  return out
end
