local ADDON, ns = ...
local R = ns.R
local L = ns.L

------------------------------------------------------------------------
-- Demo raid for screenshots: /barter demo raid | raid40 | raidpal |
-- raidbuffs | raidgroups | raidmini [paladin|priest|mage|druid]. Invented players, nothing is cast, sent or
-- saved; your real assignments stay untouched.
------------------------------------------------------------------------
local ROSTER20 = {
  -- name, class, group, role seen in game (or nil)
  { "Brannoc Steelheart", "WARRIOR", 1, "TANK" },
  { "Kaelen Duskmantle", "ROGUE", 1 },
  { "Mirela Ashgrove", "MAGE", 1 },
  { "Torvin Emberfist", "PALADIN", 1, "TANK", me = true },
  { "Ysolde Brightwater", "PRIEST", 1 },
  { "Garrick Ironvale", "WARRIOR", 2 },
  { "Sera Nightbloom", "DRUID", 2 },
  { "Dalen Frostweave", "MAGE", 2 },
  { "Vexa Shadowmere", "WARLOCK", 2 },
  { "Orin Stormcaller", "SHAMAN", 2 },
  { "Lyra Sunfeather", "HUNTER", 3 },
  { "Thane Blackwood", "ROGUE", 3 },
  { "Elowen Dawnsong", "PRIEST", 3, "CASTER" },
  { "Cassia Lightbringer", "PALADIN", 3 },
  { "Rurik Stonehelm", "WARRIOR", 3 },
  { "Fenna Quickstep", "ROGUE", 4 },
  { "Morwen Grimshade", "WARLOCK", 4 },
  { "Jorund Wildclaw", "DRUID", 4, "MELEE" },
  { "Ilse Starwhisper", "MAGE", 4, dead = true },
  { "Hadrik Flintbeard", "HUNTER", 4 },
}
local ROSTER40 = {
  { "Aedric Valemont", "WARRIOR", 5 }, { "Brisa Wavecrest", "SHAMAN", 5 }, { "Corin Ashvale", "ROGUE", 5 },
  { "Delia Moonhollow", "PRIEST", 5 }, { "Edrin Coldbrook", "MAGE", 5 },
  { "Faelan Thornfield", "PALADIN", 6 }, { "Gwyn Hollowell", "WARLOCK", 6 }, { "Halvar Greystone", "WARRIOR", 6, "TANK" },
  { "Isra Duskwind", "HUNTER", 6 }, { "Joren Mistvale", "DRUID", 6 },
  { "Kyra Embervale", "MAGE", 7 }, { "Loras Brightshield", "PALADIN", 7 }, { "Maelis Fernwood", "PRIEST", 7 },
  { "Nerys Blackthorn", "ROGUE", 7 }, { "Osric Hammerfall", "WARRIOR", 7 },
  { "Pella Rainsong", "SHAMAN", 8 }, { "Quill Darkmoor", "WARLOCK", 8, offline = true }, { "Rhea Silverleaf", "DRUID", 8, "CASTER" },
  { "Sten Ironhide", "WARRIOR", 8 }, { "Tamsin Goldleaf", "HUNTER", 8 },
}

-- which groups had which party effect "seen", per scene
local PARTY_SEEN = {
  [1] = { DEVOTION = "Torvin Emberfist" },
  [2] = { MANASPRING = "Orin Stormcaller", BLOODPACT = "Vexa Shadowmere" },
  [3] = { CONCENTRATION = "Cassia Lightbringer", VAMPEMBRACE = "Elowen Dawnsong" },
  [4] = { BLOODPACT = "Morwen Grimshade" },
  [5] = { MANASPRING = "Brisa Wavecrest" },
  [6] = { BLOODPACT = "Gwyn Hollowell", DEVOTION = "Faelan Thornfield" },
  [7] = { RETRIBUTION = "Loras Brightshield" },
}
local MISSING = { -- key -> core buffs a player lacks
  ["Fenna Quickstep"] = { FORTITUDE = true }, ["Hadrik Flintbeard"] = { FORTITUDE = true, INTELLECT = true },
  ["Lyra Sunfeather"] = { INTELLECT = true }, ["Morwen Grimshade"] = { KINGS = true },
  ["Ilse Starwhisper"] = { FORTITUDE = true, INTELLECT = true, SPIRIT = true, WILD = true, KINGS = true, WISDOM = true },
  ["Thane Blackwood"] = { MIGHT = true }, ["Quill Darkmoor"] = { FORTITUDE = true, SPIRIT = true },
  ["Tamsin Goldleaf"] = { WISDOM = true },
}
local CAMP = { ["Rurik Stonehelm"] = { WILD = true }, ["Kyra Embervale"] = { INTELLECT = true } }

-- who "you" are in the demo, per class (raidmini scene)
local ME_BY_CLASS = {
  PALADIN = "Torvin Emberfist", PRIEST = "Ysolde Brightwater",
  MAGE = "Dalen Frostweave", DRUID = "Sera Nightbloom",
}

local function Build(size, meKey)
  local list = {}
  local src = {}
  for _, r in ipairs(ROSTER20) do src[#src + 1] = r end
  if size > 20 then for _, r in ipairs(ROSTER40) do src[#src + 1] = r end end
  for _, r in ipairs(src) do
    local key, class, group = r[1], r[2], r[3]
    local me = (meKey and key == meKey) or (not meKey and r.me)
    list[#list + 1] = {
      key = key, short = key:match("^(%S+)"), class = class, group = group, level = 60,
      online = not r.offline, dead = r.dead and true or false, isMe = me and true or false,
      seenRole = r[4], rank = me and 2 or 0,
      have = {}, rw = {}, party = {}, raidCast = {},
    }
  end
  return list
end

local function Paint(members)
  local db = R.DB()
  for _, m in ipairs(members) do
    local miss = MISSING[m.key] or {}
    local camp = CAMP[m.key] or {}
    for _, c in ipairs(R.CORE) do
      if camp[c.key] then
        m.have[c.key] = { camp = true }
      elseif not miss[c.key] and m.online ~= false then
        local wanted = R.Wants(m, c.key)
        if wanted then m.have[c.key] = { src = "demo" } end
      end
    end
    if m.online ~= false and not m.dead then
      m.rw.CRIT3 = "Jorund Wildclaw"
      if m.group <= 3 or m.group == 5 then m.rw.BATTLESHOUT = "Brannoc Steelheart" end
      if m.group == 1 or m.group == 2 then m.rw.SOE = "Orin Stormcaller"; m.rw.WINDFURY = "Orin Stormcaller" end
      if m.group >= 5 then m.rw.GOA = "Brisa Wavecrest" end
      if m.group == 1 then m.rw.HOWL = "Lyra Sunfeather" end
      local seen = PARTY_SEEN[m.group] or {}
      for k, s in pairs(seen) do m.party[k] = s end
    end
  end
end

local TAB = { raid = 1, raid40 = 1, raidpal = 2, raidbuffs = 3, raidgroups = 4, raidmini = 2 }
local CLASS_ARG = { paladin = "PALADIN", pala = "PALADIN", priest = "PRIEST", priester = "PRIEST",
  mage = "MAGE", magier = "MAGE", druid = "DRUID", druide = "DRUID" }

function ns.RaidDemo(scene)
  local arg
  scene, arg = (scene or ""):match("^(%S*)%s*(%S*)")
  if scene == "off" then
    if R.demo then
      local miniWas = R.demo.miniWas
      R.demo = nil
      R.suggestion = nil
      R.Scan()
      if R.IsShown() then R.Refresh() end
      if miniWas ~= nil and R.Cast then R.Cast.ShowMini(miniWas) end
    end
    return
  end
  local tab = TAB[scene]
  if not tab then
    for _, l in ipairs(L.DEMO_HELP) do print(l) end
    return
  end
  local size = (scene == "raid40") and 40 or 20
  local meClass = (scene == "raidmini") and (CLASS_ARG[(arg or ""):lower()] or "PALADIN") or "PALADIN"
  if meClass ~= "PALADIN" then tab = 3 end
  local miniWas = R.demo and R.demo.miniWas
  if miniWas == nil and scene == "raidmini" and R.Cast then miniWas = R.Cast.MiniDB().shown and true or false end
  R.demo = { db = R.NewDB(), miniWas = miniWas }
  local db = R.demo.db
  db.tab = tab
  R.suggestion = nil
  local members = Build(size, ME_BY_CLASS[meClass])
  R.Rebuild(members)            -- roles first, the paint needs them
  R.AutoBless(); R.AutoAura()
  Paint(members)
  R.Rebuild(members)
  for _, fam in ipairs(R.GROUP_FAMS) do R.AutoDuty(fam) end
  db.rotCur.INTELLECT = "Dalen Frostweave"
  db.rotCur.FORTITUDE = "Ysolde Brightwater"
  db.rotCur.SPIRIT = "Elowen Dawnsong"
  db.rotCur.WILD = "Sera Nightbloom"
  R.ComputeCoverage()
  if tab == 4 then R.Suggest() end
  R.Toggle(tab)
  if tab == 4 and R.UI.pages[4] then R.UI.pages[4].view = "suggest"; R.Refresh() end
  if scene == "raidmini" and R.Cast then R.Cast.ShowMini(true) end
  R.Print(L.DEMO_ON:format(scene .. (scene == "raidmini" and (" " .. meClass:lower()) or "")))
end
