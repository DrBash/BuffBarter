local ADDON, ns = ...

------------------------------------------------------------------------
-- Raid planner data. Everything the raid window knows about buffs,
-- auras, totems and shouts lives here, so a change in Forever (reach,
-- new talent) is a data change, not a code change.
--
-- reach:  RAID   one cast or aura reaches the whole raid (in range)
--         PARTY  only the caster's own group
--         SINGLE one target
-- ids:    spell IDs (classic IDs as a start, the probe reports Forever IDs)
-- names:  extra aura names (English) for detection; localized names come
--         from the client via the IDs
-- icon:   fallback texture when the spell info is not cached yet
------------------------------------------------------------------------
local R = {}
ns.R = R

local I = "Interface\\Icons\\"

R.CLASSES = { "WARRIOR", "ROGUE", "HUNTER", "MAGE", "WARLOCK", "PRIEST", "DRUID", "SHAMAN", "PALADIN" }
R.CLASS_COLORS = {
  WARRIOR = { 0.78, 0.61, 0.43 }, ROGUE = { 1.00, 0.96, 0.41 }, HUNTER = { 0.67, 0.83, 0.45 },
  MAGE = { 0.25, 0.78, 0.92 }, WARLOCK = { 0.53, 0.53, 0.93 }, PRIEST = { 1.00, 1.00, 1.00 },
  DRUID = { 1.00, 0.49, 0.04 }, SHAMAN = { 0.00, 0.44, 0.87 }, PALADIN = { 0.96, 0.55, 0.73 },
}
R.CLASS_ICON = {
  WARRIOR = I .. "ClassIcon_Warrior", ROGUE = I .. "ClassIcon_Rogue", HUNTER = I .. "ClassIcon_Hunter",
  MAGE = I .. "ClassIcon_Mage", WARLOCK = I .. "ClassIcon_Warlock", PRIEST = I .. "ClassIcon_Priest",
  DRUID = I .. "ClassIcon_Druid", SHAMAN = I .. "ClassIcon_Shaman", PALADIN = I .. "ClassIcon_Paladin",
}

R.ROLES = { "TANK", "HEALER", "MELEE", "RANGED", "CASTER" }
-- Starting guess per class; the role in the group, observed forms and manual choice win.
R.DEFAULT_ROLE = {
  WARRIOR = "MELEE", ROGUE = "MELEE", HUNTER = "RANGED", MAGE = "CASTER", WARLOCK = "CASTER",
  PRIEST = "HEALER", DRUID = "HEALER", SHAMAN = "HEALER", PALADIN = "HEALER",
}
-- Kind of damage dealer per class, for players whose role in the group is
-- "damage". A form seen on the player wins (Moonkin Form makes a druid a caster).
R.DAMAGE_ROLE = {
  WARRIOR = "MELEE", ROGUE = "MELEE", PALADIN = "MELEE", DRUID = "MELEE",
  HUNTER = "RANGED", MAGE = "CASTER", WARLOCK = "CASTER", PRIEST = "CASTER", SHAMAN = "CASTER",
}
-- Auras on a player that reveal the role (English names, localized via ids).
R.ROLE_HINTS = {
  { ids = { 25780 }, names = { "Righteous Fury" }, class = "PALADIN", role = "TANK" },
  { ids = { 5487, 9634 }, names = { "Bear Form", "Dire Bear Form" }, class = "DRUID", role = "TANK" },
  { ids = { 768 }, names = { "Cat Form" }, class = "DRUID", role = "MELEE" },
  { ids = { 24858 }, names = { "Moonkin Form" }, class = "DRUID", role = "CASTER" },
  { ids = { 15473 }, names = { "Shadowform" }, class = "PRIEST", role = "CASTER" },
  { ids = { 71 }, names = { "Defensive Stance" }, class = "WARRIOR", role = "TANK" },
}

------------------------------------------------------------------------
-- Core buffs: counted per player (x of y have it). fam = BuffBarter
-- family from Data.lua, so ranks and group versions are shared.
------------------------------------------------------------------------
R.CORE = {
  { key = "FORTITUDE", fam = "FORTITUDE", class = "PRIEST",  icon = I .. "Spell_Holy_WordFortitude",  group = true },
  { key = "INTELLECT", fam = "INTELLECT", class = "MAGE",    icon = I .. "Spell_Holy_MagicalSentry",  group = true },
  { key = "SPIRIT",    fam = "SPIRIT",    class = "PRIEST",  icon = I .. "Spell_Holy_DivineSpirit",   group = true },
  { key = "WILD",      fam = "WILD",      class = "DRUID",   icon = I .. "Spell_Nature_Regeneration", group = true },
  { key = "KINGS",     fam = "KINGS",     class = "PALADIN", icon = I .. "Spell_Magic_MageArmor",     blessing = true },
  { key = "MIGHT",     fam = "MIGHT",     class = "PALADIN", icon = I .. "Spell_Holy_FistOfJustice",  blessing = true },
  { key = "WISDOM",    fam = "WISDOM",    class = "PALADIN", icon = I .. "Spell_Holy_SealOfWisdom",   blessing = true },
}
-- Group buff families that get a raid-cast rotation and group duty.
R.GROUP_FAMS = { "INTELLECT", "FORTITUDE", "SPIRIT", "WILD", "SHADOWPROT" }
R.GROUP_FAM = {
  INTELLECT  = { class = "MAGE",   raidIds = { 23028 },        icon = I .. "Spell_Holy_ArcaneIntellect",   minLevel = 56 },
  FORTITUDE  = { class = "PRIEST", raidIds = { 21564, 21562 }, icon = I .. "Spell_Holy_PrayerOfFortitude", minLevel = 48 },
  SPIRIT     = { class = "PRIEST", raidIds = { 27681 },        icon = I .. "Spell_Holy_PrayerofSpirit",    minLevel = 60 },
  WILD       = { class = "DRUID",  raidIds = { 21850, 21849 }, icon = I .. "Spell_Nature_Regeneration",    minLevel = 50 },
  SHADOWPROT = { class = "PRIEST", raidIds = { 27683 },        icon = I .. "Spell_Holy_PrayerofShadowProtection", minLevel = 56, optional = true },
}

------------------------------------------------------------------------
-- Raid wide effects that work by range, not by group: shown as present
-- or missing. cat merges sources that do not stack (3% crit).
------------------------------------------------------------------------
R.RAIDWIDE = {
  { key = "BATTLESHOUT", class = "WARRIOR", ids = { 25289, 11551, 11550, 6192, 5242, 6673 }, names = { "Battle Shout" }, icon = I .. "Ability_Warrior_BattleShout" },
  { key = "CRIT3", class = "DRUID", ids = { 24932, 17007, 24907 }, names = { "Leader of the Pack", "Moonkin Aura" }, icon = I .. "Spell_Nature_UnyeildingStamina", talent = true },
  { key = "TRUESHOT", class = "HUNTER", ids = { 20906, 20905, 19506 }, names = { "Trueshot Aura" }, icon = I .. "Ability_TrueShot", talent = true },
  -- hunter wolf pet; probe 1.60.1.71346: "all party or raid members within 15 yards", 1 min
  { key = "HOWL", class = "HUNTER", pet = true, ids = { 24597, 24604, 24605, 24603 }, names = { "Furious Howl" }, icon = I .. "Ability_Hunter_Pet_Wolf" },
  { key = "SOE", class = "SHAMAN", ids = { 25361, 10442, 8161, 8160, 8076, 8075 }, names = { "Strength of Earth" }, icon = I .. "Spell_Nature_EarthBindTotem", totem = "EARTH" },
  { key = "GOA", class = "SHAMAN", ids = { 25359, 10627, 8835 }, names = { "Grace of Air" }, icon = I .. "Spell_Nature_InvisibilityTotem", totem = "AIR" },
  { key = "WINDFURY", class = "SHAMAN", ids = { 10614, 10613, 8512 }, names = { "Windfury Totem" }, icon = I .. "Spell_Nature_Windfury", totem = "AIR" },
  { key = "FLAMETONGUE", class = "SHAMAN", ids = { 16387, 10526, 8249, 8227 }, names = { "Flametongue Totem" }, icon = I .. "Spell_Nature_GuardianWard", totem = "FIRE" },
  { key = "FIRERES", class = "ANY", ids = { 19900, 19899, 19891, 10538, 10537, 8184 }, names = { "Fire Resistance Aura", "Fire Resistance" }, icon = I .. "Spell_Fire_SealOfFire", resist = true },
  { key = "FROSTRES", class = "ANY", ids = { 19898, 19897, 19888, 10479, 10478, 8181 }, names = { "Frost Resistance Aura", "Frost Resistance" }, icon = I .. "Spell_Frost_WizardMark", resist = true },
  { key = "NATURERES", class = "ANY", ids = { 20190, 20043, 10601, 10600, 10595 }, names = { "Aspect of the Wild", "Nature Resistance" }, icon = I .. "Spell_Nature_ProtectionformNature", resist = true },
  { key = "SHADOWRES", class = "ANY", ids = { 19896, 19895, 19876 }, names = { "Shadow Resistance Aura" }, icon = I .. "Spell_Shadow_SealOfKings", resist = true },
}

------------------------------------------------------------------------
-- Party bound effects: only the provider's own group benefits. These
-- drive the group view and the group suggestions.
-- w: benefit per member role (the suggestion scores with these)
------------------------------------------------------------------------
R.PARTY = {
  DEVOTION = { class = "PALADIN", aura = true, ids = { 10293, 10292, 1032, 10291, 643, 10290, 465 }, names = { "Devotion Aura" },
    icon = I .. "Spell_Holy_DevotionAura", w = { TANK = 3, MELEE = 1, RANGED = 0.5, CASTER = 0.5, HEALER = 0.5 } },
  RETRIBUTION = { class = "PALADIN", aura = true, ids = { 10301, 10300, 10299, 10298, 7294 }, names = { "Retribution Aura" },
    icon = I .. "Spell_Holy_AuraOfLight", w = { TANK = 1.5, MELEE = 0.5 } },
  CONCENTRATION = { class = "PALADIN", aura = true, ids = { 19746 }, names = { "Concentration Aura" },
    icon = I .. "Spell_Holy_MindSooth", w = { HEALER = 3, CASTER = 1 } },
  MANASPRING = { class = "SHAMAN", totem = "WATER", ids = { 10497, 10496, 10495, 5675 }, names = { "Mana Spring" },
    icon = I .. "Spell_Nature_ManaRegenTotem", w = { HEALER = 3, CASTER = 2, RANGED = 1, TANK = 0.3 } },
  HEALINGSTREAM = { class = "SHAMAN", totem = "WATER", ids = { 10463, 10462, 6377, 6375, 5394 }, names = { "Healing Stream" },
    icon = I .. "INV_Spear_04", w = { TANK = 2, MELEE = 1.5, RANGED = 1, CASTER = 1, HEALER = 1 } },
  MANATIDE = { class = "SHAMAN", totem = "WATER", talent = true, ids = { 17359, 17354, 16190 }, names = { "Mana Tide" },
    icon = I .. "Spell_Frost_SummonWaterElemental", w = { HEALER = 3, CASTER = 1 } },
  POISONCLEANSE = { class = "SHAMAN", totem = "WATER", ids = { 8166 }, names = { "Poison Cleansing Totem" },
    icon = I .. "Spell_Nature_PoisonCleansingTotem", w = {} },
  DISEASECLEANSE = { class = "SHAMAN", totem = "WATER", ids = { 8170 }, names = { "Disease Cleansing Totem" },
    icon = I .. "Spell_Nature_DiseaseCleansingTotem", w = {} },
  STONESKIN = { class = "SHAMAN", totem = "EARTH", ids = { 10408, 10407, 10406, 8155, 8154, 8071 }, names = { "Stoneskin" },
    icon = I .. "Spell_Nature_StoneSkinTotem", w = { TANK = 2, MELEE = 1 } },
  TREMOR = { class = "SHAMAN", totem = "EARTH", ids = { 8143 }, names = { "Tremor Totem" },
    icon = I .. "Spell_Nature_TremorTotem", w = {} },
  WINDWALL = { class = "SHAMAN", totem = "AIR", ids = { 15112, 15111, 15107 }, names = { "Windwall" },
    icon = I .. "Spell_Nature_EarthBind", w = { CASTER = 0.3, HEALER = 0.3, RANGED = 0.3 } },
  BLOODPACT = { class = "WARLOCK", ids = { 11767, 11766, 7805, 7804, 6307 }, names = { "Blood Pact" },
    icon = I .. "Spell_Shadow_BloodBoil", w = { TANK = 1.5, MELEE = 1, RANGED = 1, CASTER = 1, HEALER = 1 } },
  VAMPEMBRACE = { class = "PRIEST", talent = true, ids = { 15286 }, names = { "Vampiric Embrace" },
    icon = I .. "Spell_Shadow_UnsummonBuilding", w = { TANK = 1, MELEE = 1, RANGED = 1, CASTER = 1, HEALER = 0.5 } },
  DARKINSP = { class = "PRIEST", talent = true, ids = {}, names = { "Dark Inspiration" },
    icon = I .. "Spell_Warlock_DemonSoul", w = { HEALER = 2, CASTER = 1.5, RANGED = 0.5 } },
  -- Retribution talent, confirmed by the probe on 1.60.1.71346: "party members within 30 yards"
  SANCTITY = { class = "PALADIN", aura = true, talent = true, ids = { 20218 }, names = { "Sanctity Aura" },
    icon = I .. "Spell_Holy_MindVision", w = { MELEE = 0.5, TANK = 0.5 } },
}
-- Display order in the group footer.
R.PARTY_ORDER = { "DEVOTION", "CONCENTRATION", "RETRIBUTION", "SANCTITY", "MANASPRING", "MANATIDE", "HEALINGSTREAM",
  "STONESKIN", "WINDWALL", "TREMOR", "POISONCLEANSE", "DISEASECLEANSE", "BLOODPACT", "VAMPEMBRACE", "DARKINSP" }

-- Paladin auras (one per paladin). Party ones come from R.PARTY.
R.PAL_AURAS = { "DEVOTION", "CONCENTRATION", "RETRIBUTION", "SANCTITY", "FIRERES", "FROSTRES", "SHADOWRES" }

-- Shaman totems per element. Party and raid ones by key.
R.ELEMENTS = { "EARTH", "FIRE", "WATER", "AIR" }
R.ELEMENT_COLOR = { EARTH = { 0.65, 0.45, 0.2 }, FIRE = { 0.95, 0.35, 0.1 }, WATER = { 0.2, 0.55, 1 }, AIR = { 0.75, 0.85, 1 } }
R.TOTEMS = {
  EARTH = { "SOE", "STONESKIN", "TREMOR" },
  FIRE  = { "FLAMETONGUE", "FROSTRES" },
  WATER = { "MANASPRING", "HEALINGSTREAM", "MANATIDE", "FIRERES", "POISONCLEANSE", "DISEASECLEANSE" },
  AIR   = { "WINDFURY", "GOA", "NATURERES", "WINDWALL" },
}
-- Default totem sets for the 1st, 2nd, 3rd shaman.
R.TOTEM_DEFAULTS = {
  { EARTH = "SOE", WATER = "MANASPRING", AIR = "WINDFURY" },
  { EARTH = "STONESKIN", WATER = "MANASPRING", AIR = "GOA" },
  { EARTH = "TREMOR", WATER = "HEALINGSTREAM", AIR = "NATURERES" },
}

-- Everything a class can bring to others, so nothing is forgotten.
-- The simulation checks that every class is listed and every key exists.
R.PROVIDES = {
  WARRIOR = { "BATTLESHOUT" },
  ROGUE   = {},
  HUNTER  = { "TRUESHOT", "NATURERES", "HOWL" },
  MAGE    = { "INTELLECT" },
  WARLOCK = { "BLOODPACT" },
  PRIEST  = { "FORTITUDE", "SPIRIT", "SHADOWPROT", "VAMPEMBRACE", "DARKINSP" },
  DRUID   = { "WILD", "CRIT3" },
  SHAMAN  = { "SOE", "GOA", "WINDFURY", "FLAMETONGUE", "FIRERES", "FROSTRES", "NATURERES",
              "MANASPRING", "HEALINGSTREAM", "MANATIDE", "STONESKIN", "TREMOR", "WINDWALL", "POISONCLEANSE", "DISEASECLEANSE" },
  PALADIN = { "KINGS", "MIGHT", "WISDOM", "DEVOTION", "CONCENTRATION", "RETRIBUTION", "SANCTITY", "FIRERES", "FROSTRES", "SHADOWRES" },
}
-- Deliberately not planned (self only, situational, heals or cooldowns).
-- Kept as data so the probe and the tests can see them.
R.EXCLUDED = {
  PALADIN = { "Blessing of Protection", "Blessing of Freedom", "Blessing of Sacrifice", "Voice of Truth", "Seals", "Righteous Fury" },
  PRIEST  = { "Prayer of Mending", "Penance", "Binding Heal", "Divine Grace", "Divine Aegis", "Renewed Hope", "Inspiration", "Inner Fire" },
  DRUID   = { "Wild Growth", "Tranquility", "Bloom" },
  HUNTER  = { "Aspect of the Beast", "Aspect of the Hawk", "Aspect of the Pack", "Deadly Aspects", "Careful Aim", "Lone Wolf", "Summon Hawk" },
  WARLOCK = { "Demonic Pact (self only in Forever)", "Fire Shield", "Healthstone", "Ritual of Summoning" },
  WARRIOR = { "Booming Voice (range only)", "Vanguard", "Victory Rush", "Demoralizing Shout (debuff)" },
  SHAMAN  = { "Water Shield", "Riptide", "Rage of the Farseer", "Spirit Weapons", "Grounding Totem", "Sentry Totem", "Earthbind Totem", "Stoneclaw Totem", "Searing Totem", "Magma Totem" },
  MAGE    = { "Amplify Magic", "Dampen Magic", "Slow Fall" },
  ROGUE   = {},
}
-- Planned later as single target assignments (Thorns on tanks etc.).
R.SPECIAL = {
  { key = "OATH", class = "PALADIN", ids = { 1328548 }, icon = I .. "Spell_Holy_HolyBolt" },
  { key = "LIGHTSVIGIL", class = "PALADIN", ids = {}, icon = I .. "Spell_Holy_SearingLight", perParty = true },
  { key = "THORNS", class = "DRUID", ids = { 9910, 9756, 8914, 1075, 782, 467 }, icon = I .. "Spell_Nature_Thorns" },
  { key = "FEARWARD", class = "PRIEST", ids = { 6346 }, icon = I .. "Spell_Holy_Excorcism" },
  { key = "CONTINGENCY", class = "PRIEST", ids = {}, icon = I .. "Spell_Holy_PowerWordShield" },
  { key = "INNERVATE", class = "DRUID", ids = { 29166 }, icon = I .. "Spell_Nature_Lightning" },
  { key = "SOULSTONE", class = "WARLOCK", ids = { 20765, 20764, 20763, 20762, 20707 }, icon = I .. "Spell_Shadow_SoulGem" },
}

-- Extra IDs the probe looks at: things that may or may not exist in Forever.
R.PROBE_EXTRA = {
  { label = "Greater Blessing of Kings", ids = { 25898 } },
  { label = "Greater Blessing of Might", ids = { 25916, 25782 } },
  { label = "Greater Blessing of Wisdom", ids = { 25918, 25894 } },
  { label = "Blessing of Salvation", ids = { 1038 } },
  { label = "Greater Blessing of Salvation", ids = { 25895 } },
  { label = "Blessing of Light", ids = { 19977 } },
  { label = "Blessing of Sanctuary", ids = { 20911 } },
  { label = "Sanctity Aura", ids = { 20218 } },
  { label = "Crusader Aura", ids = { 32223 } },
  { label = "Tranquil Air Totem", ids = { 25908 } },
  { label = "Commanding Shout", ids = { 469 } },
  { label = "Paranoia", ids = { 19480 } },
  { label = "Oath of Light", ids = { 1328548 } },
  { label = "Seal of Fury", ids = { 1311656 } },
}

-- Deliberately not planned, so the probe does not report them as unknown:
-- Blessing of Protection, Freedom, Sacrifice, Divine Intervention.
R.PROBE_IGNORE = {
  [1022] = true, [5599] = true, [10278] = true, [1044] = true,
  [6940] = true, [20729] = true, [19752] = true,
}

-- Raid cast rotation modes.
R.ROT_MODES = { "WIPE", "CAST", "OFF" }

-- Reagents (only readable for yourself).
-- Classic item IDs; Forever may differ, so a missing reagent is only a hint.
R.REAGENTS = { INTELLECT = { 17020 }, FORTITUDE = { 17028, 17029 }, SPIRIT = { 17028, 17029 },
  WILD = { 17021, 17026 }, SHADOWPROT = { 17028, 17029 } }
