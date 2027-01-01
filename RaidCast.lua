local ADDON, ns = ...
local R = ns.R
local L = ns.L

------------------------------------------------------------------------
-- Buffing from the raid planner: buttons that cast the next missing buff
-- of your own job, one cast per click (the game wants a click or key
-- press for every cast).
--
--   SMALL  single target blessings / buffs on every player
--   GREAT  Greater Blessing per class, raid cast (Prayer, Brilliance, Gift)
--   ALL    aura, then per class the greater version if known, otherwise
--          single buffs; group buffers use the raid cast when several
--          players miss the buff, otherwise single buffs
--
-- The macro of a button is worked out in PreClick, right before the
-- secure click, from a fresh scan. Outside of that it stays empty, so a
-- stale macro can never cast on a wrong player. Everything is hidden in
-- combat.
------------------------------------------------------------------------
local Cast = {}
R.Cast = Cast
local Call, Plain = R.Call, R.Plain
local U  -- RaidUI helpers, set on first use

local function Now() return GetTime and GetTime() or 0 end
local function Print(msg) print("|cff33ccffBuffBarter|r: " .. tostring(msg)) end

-- Greater and raid versions, highest rank first: { id, learn level }
local GREATER = {
  MIGHT = { { 25916, 60 }, { 25782, 52 } },
  WISDOM = { { 25918, 60 }, { 25894, 54 } },
  KINGS = { { 25898, 60 } },
  FORTITUDE = { { 21564, 60 }, { 21562, 48 } },
  INTELLECT = { { 23028, 56 } },
  SPIRIT = { { 27681, 60 } },
  WILD = { { 21850, 60 }, { 21849, 50 } },
}
Cast.GREATER = GREATER

local function IsKnown(id)
  if IsPlayerSpell and Call(IsPlayerSpell, id) then return true end
  if C_SpellBook and C_SpellBook.IsSpellKnown and Call(C_SpellBook.IsSpellKnown, id) then return true end
  if IsSpellKnown and Call(IsSpellKnown, id) then return true end
  return false
end

local function SpellName(id)
  if C_Spell and C_Spell.GetSpellInfo then
    local i = Call(C_Spell.GetSpellInfo, id)
    return i and Plain(i.name)
  end
  if GetSpellInfo then return (Call(GetSpellInfo, id)) end
end

local function SubText(id)
  local f = (C_Spell and C_Spell.GetSpellSubtext) or GetSpellSubtext
  local s = f and Call(f, id)
  if s and s ~= "" then return s end
end

-- Greater version for a target level: name for /cast or nil.
local function GreaterSpell(fam, targetLevel)
  local list = GREATER[fam]
  if not list then return end
  local knownRanks = {}
  for _, r in ipairs(list) do
    if IsKnown(r[1]) then knownRanks[#knownRanks + 1] = r end
  end
  if #knownRanks == 0 then return end
  local name = SpellName(knownRanks[1][1])
  if not name then return end
  local lvl = (type(targetLevel) == "number" and targetLevel > 0) and targetLevel or 60
  for i, r in ipairs(knownRanks) do
    if r[2] - 10 <= lvl then
      if i == 1 then return name end
      local sub = SubText(r[1])
      return sub and (name .. "(" .. sub .. ")") or name
    end
  end
  return nil  -- target too low for every known rank
end
Cast.GreaterSpell = GreaterSpell

local function KnowsSingle(fam) return ns.known and ns.known[fam] ~= nil end
local function SingleSpell(fam, level) return ns.CastName and ns.CastName(fam, level) end
local function SingleName(fam) return ns.known and ns.known[fam] and ns.known[fam].name end

-- Assigned aura: name to cast, or nil when not known.
local function AuraSpell(key)
  local e = R.Entry(key)
  if not e or not e.ids then return end
  for _, id in ipairs(e.ids) do
    if IsKnown(id) then return SpellName(id) end
  end
end

local function InRange(spell, unit)
  if not spell or not unit or unit == "player" then return true end
  local f = (C_Spell and C_Spell.IsSpellInRange) or IsSpellInRange
  if not f then return true end
  local ok, r = pcall(f, spell, unit)
  if not ok then return true end
  r = Plain(r)
  return r == nil or r == true or r == 1
end

local function WouldFlag(unit)
  if not unit or unit == "player" then return false end
  local them = Call(UnitIsPVP, unit) or Call(UnitIsPVPFreeForAll, unit)
  return them and not Call(UnitIsPVP, "player") and true or false
end

-- Seconds left of the global cooldown, 0 when ready or unknown.
local function GCDLeft()
  if not (C_Spell and C_Spell.GetSpellCooldown) then return 0 end
  local cd = Call(C_Spell.GetSpellCooldown, 61304)
  if type(cd) ~= "table" then return 0 end
  local start, dur = Plain(cd.startTime), Plain(cd.duration)
  if type(start) ~= "number" or type(dur) ~= "number" or start <= 0 then return 0 end
  return math.max(0, start + dur - Now())
end
ns.GCDLeft = GCDLeft
-- Still running, more than the spell queue window?
local function OnGCD() return GCDLeft() > 0.4 end

------------------------------------------------------------------------
-- Pending casts: a clicked target counts as buffed for a few seconds,
-- until the aura shows up (or the cast fails).
------------------------------------------------------------------------
local pending = {}
local lastPending
local PENDING_TIME = 4
local function IsPending(key) return pending[key] and pending[key] > Now() end
local function MarkPending(key)
  pending[key] = Now() + PENDING_TIME
  lastPending = { key = key, t = Now() }
end
Cast.pending = pending

------------------------------------------------------------------------
-- Who needs what
------------------------------------------------------------------------
local function SoonSecs()
  local m = BuffBarterDB and tonumber(BuffBarterDB.expireMins)
  return (m or 5) * 60
end

-- 1 missing, 2 running out, 3 camp buff only, nil fine or unknown
local function Need(m, fam)
  if m.unreadable and not (m.have and next(m.have)) then return nil end
  local h = m.have and m.have[fam]
  if not h then return 1 end
  if h.camp then return 3 end
  if type(h.exp) == "number" and h.exp > 0 and h.exp - Now() < SoonSecs() then return 2 end
  return nil
end
Cast.Need = Need

local function Reachable(m)
  if not m or m.online == false or m.dead then return false end
  if R.demo then return true end
  if not m.unit then return false end
  if m.unit ~= "player" then
    if Call(UnitIsConnected, m.unit) == false then return false end
    if Call(UnitIsDeadOrGhost, m.unit) then return false end
  end
  if BuffBarterDB and BuffBarterDB.pvpMode == "block" and WouldFlag(m.unit) then return false end
  return true
end

local function MacroFor(m, spell)
  if m.isMe or m.unit == "player" then return "/cast [@player] " .. spell end
  return "/tar " .. m.key .. "\n/cast [@target,help,nodead] " .. spell .. "\n/targetlasttarget"
end

-- My jobs. Paladin: { kind = "class", class, fam } per assigned class
-- plus { kind = "aura", key }. Group buffer: { kind = "fam", fam }.
function Cast.Jobs()
  local model = R.model
  local me = model.me
  local jobs = {}
  if not me then return jobs end
  local db = R.DB()
  if me.class == "PALADIN" then
    local plan = db.pal[me.key]
    if not R.demo and not (plan and next(plan)) and not R.userCleared then
      local any = false
      for _, p in ipairs(R.ByClass("PALADIN")) do
        if db.pal[p.key] and next(db.pal[p.key]) then any = true end
      end
      if not any then
        R.AutoBless(); R.AutoAura(true); R.ComputeCoverage()
        plan = db.pal[me.key]
      end
    end
    for _, class in ipairs(R.CLASSES) do
      local fam = plan and plan[class]
      if fam and (KnowsSingle(fam) or R.demo) and R.CountClass(class) > 0 then
        jobs[#jobs + 1] = { kind = "class", class = class, fam = fam }
      end
    end
    local a = db.aura[me.key]
    if a and (R.demo or AuraSpell(a)) then jobs[#jobs + 1] = { kind = "aura", key = a } end
  end
  for _, c in ipairs(R.CORE) do
    if c.group and c.class == me.class and (KnowsSingle(c.fam) or R.demo) then
      jobs[#jobs + 1] = { kind = "fam", fam = c.fam }
    end
  end
  return jobs
end

local function MyDutyGroups(fam)
  local me = R.model.me
  local duty = R.DB().duty[fam]
  if not me or not duty or not (IsInRaid and IsInRaid()) then return nil end
  local g = {}
  local any = false
  for grp, k in pairs(duty) do if k == me.key then g[grp] = true; any = true end end
  return any and g or nil
end

-- Members a job is about.
local function JobMembers(job)
  local out = {}
  for _, m in ipairs(R.model.members) do
    if job.kind == "class" then
      if m.class == job.class then out[#out + 1] = m end
    elseif job.kind == "fam" then
      if R.Wants(m, job.fam) then out[#out + 1] = m end
    end
  end
  return out
end

------------------------------------------------------------------------
-- Several paladins: only my own blessing counts as my work done. When
-- another paladin already gives my planned blessing to a class (and I do
-- not), I give the next free blessing of the class priority instead.
------------------------------------------------------------------------
local BLESS = { MIGHT = true, WISDOM = true, KINGS = true }

local function Soon(exp)
  return type(exp) == "number" and exp > 0 and exp - Now() < SoonSecs()
end

-- Key of the other paladin who gave this blessing (source readable, not me).
local function Foreign(h)
  if h and not h.camp and not h.mine and type(h.src) == "string" then return h.src end
end

-- Blessing I really give a class job: fam (nil: nothing left for me) and
-- the key of the other paladin who already gives the planned one.
function Cast.EffFam(job)
  if job.kind ~= "class" or R.demo then return job.fam end
  local members = JobMembers(job)
  local mineOnAny, other = false, nil
  for _, m in ipairs(members) do
    local h = m.have and m.have[job.fam]
    if h and h.mine then mineOnAny = true end
    other = other or Foreign(h)
  end
  if mineOnAny or not other then return job.fam end
  local taken = {}
  for _, m in ipairs(members) do
    for f in pairs(BLESS) do
      if Foreign(m.have and m.have[f]) then taken[f] = true end
    end
  end
  for _, f in ipairs(ns.PRIO[job.class] or R.BLESSINGS) do
    if BLESS[f] and not taken[f] and (KnowsSingle(f) or GreaterSpell(f, 60)) then return f, other end
  end
  return nil, other
end

-- Need of one member for a job; fam is the blessing I give (EffFam).
local function MemberNeed(job, m, fam)
  if job.kind ~= "class" or R.demo then return Need(m, job.fam) end
  if not fam then return nil end
  if m.unreadable and not (m.have and next(m.have)) then return nil end
  local my = m.myBless
  if my and my.fam == fam then return Soon(my.exp) and 2 or nil end
  local h = m.have and m.have[fam]
  if Foreign(h) then return nil end  -- another paladin covers this one
  if not h then return 1 end         -- missing, or my slot holds something else
  if h.camp then return 3 end
  return Soon(h.exp) and 2 or nil    -- source hidden by the client: as before
end
Cast.MemberNeed = MemberNeed

local function JobFam(job)
  if job.kind == "class" then return Cast.EffFam(job) end
  return job.fam
end

-- Counts for display: done, total, open (reachable and needing),
-- far (needing but out of range or not reachable).
function Cast.JobState(job)
  local st = { done = 0, total = 0, open = 0 }
  if job.kind == "aura" then
    st.total = 1
    st.done = Cast.AuraInfo(job.key).on and 1 or 0
    st.open = 1 - st.done
    return st
  end
  local fam = JobFam(job)
  for _, m in ipairs(JobMembers(job)) do
    st.total = st.total + 1
    local n = MemberNeed(job, m, fam)
    if n ~= 1 then st.done = st.done + 1 end
    if n and Reachable(m) and not IsPending("S:" .. m.key .. ":" .. job.fam) then st.open = st.open + 1 end
  end
  return st
end

-- Paladin aura I run myself: the active stance bar slot (auras are forms),
-- otherwise my own aura on me with a readable source.
local auraById
local function MyAura(me)
  if not auraById then
    auraById = {}
    for _, k in ipairs(R.PAL_AURAS) do
      local e = R.Entry(k)
      for _, id in ipairs(e and e.ids or {}) do auraById[id] = k end
    end
  end
  if GetNumShapeshiftForms and GetShapeshiftFormInfo then
    local n = Call(GetNumShapeshiftForms)
    if type(n) == "number" then
      for i = 1, n do
        local _, active, _, id = Call(GetShapeshiftFormInfo, i)
        if active and id and auraById[id] then return auraById[id] end
      end
    end
  end
  for _, k in ipairs(R.PAL_AURAS) do
    local v = (me.party and me.party[k]) or (me.rw and me.rw[k])
    if v == me.key then return k end
  end
end

-- State of my aura job: want (aura to run, nil if none left), on, mine,
-- other (key of another paladin who runs the planned aura).
function Cast.AuraInfo(key)
  local me = R.model.me
  local info = { want = key, on = false }
  if not me then return info end
  if R.demo then info.on = (me.party and me.party[key]) and true or false return info end
  local mine = MyAura(me)
  -- auras of other paladins: party ones in my group, raid wide ones anywhere
  local taken = {}
  for _, k in ipairs(R.PAL_AURAS) do
    local list = R.PARTY[k] and (R.model.groups[me.group or 1] or {}) or R.model.members
    for _, m in ipairs(list) do
      local v = (m.party and m.party[k]) or (m.rw and m.rw[k])
      if type(v) == "string" and v ~= me.key then taken[k] = v break end
    end
  end
  info.mine, info.other = mine, taken[key]
  if taken[key] then
    local alt
    if mine and mine ~= key and not taken[mine] then alt = mine
    else
      for _, k in ipairs(R.PAL_AURAS) do
        if k ~= key and not taken[k] and AuraSpell(k) then alt = k break end
      end
    end
    info.want = alt
  end
  local w = info.want
  if not w then info.on = true return info end  -- every aura I know already runs
  if IsPending("A:" .. w) then info.on = true
  elseif mine then info.on = (mine == w)
  else
    local v = (me.party and me.party[w]) or (me.rw and me.rw[w])
    info.on = (v == true or v == me.key) and true or false
  end
  return info
end
function Cast.AuraActive(key) return Cast.AuraInfo(key).on end

------------------------------------------------------------------------
-- Next action. scope: { mode = "SMALL" | "GREAT" | "ALL", job = job or nil }
-- Returns an action { macro, icon, label, target, fam, kind, pend } or
-- nil plus a reason ("done", "range", "none").
------------------------------------------------------------------------
local function FamIcon(fam)
  local k = ns.known and ns.known[fam]
  return (k and k.icon) or R.KeyIcon(fam)
end

-- One try each (ns.TryRank in Core.lua): Cast.Next first looks only at
-- players without a failed try. When nobody is left, tryLimit is raised to
-- the longest waiting one, so the failed ones come again in turn.
local tryLimit, trySkipped = 0, nil
local function MyTurn(m)
  local rank = ns.TryRank(m.key)
  if rank <= tryLimit then return true end
  if not trySkipped or rank < trySkipped then trySkipped = rank end
  return false
end

local function SingleAction(m, fam, pendFam)
  local spell = SingleSpell(fam, Plain(m.level))
  if not spell and R.demo then spell = R.Label(fam) end
  if not spell then return end
  return { macro = MacroFor(m, spell), icon = FamIcon(fam), label = R.Label(fam), target = m.short or m.key,
    fam = fam, spell = spell, kind = "single", pend = { "S:" .. m.key .. ":" .. (pendFam or fam) }, unit = m.unit, member = m }
end

-- Single buff on the neediest reachable member of a job.
local function NextSingle(job, maxNeed, scopeGroups)
  local far = 0
  local best, bestNeed
  local fam = JobFam(job)
  if not fam then return nil, nil, 0 end
  for _, m in ipairs(JobMembers(job)) do
    local n = MemberNeed(job, m, fam)
    if n and n <= maxNeed and Reachable(m) and not IsPending("S:" .. m.key .. ":" .. job.fam)
      and (not scopeGroups or scopeGroups[m.group]) then
      if R.demo or InRange(SingleName(fam), m.unit) then
        if MyTurn(m) and (not best or n < bestNeed) then best, bestNeed = m, n end
      else
        far = far + 1
      end
    end
  end
  if best then return SingleAction(best, fam, job.fam), bestNeed end
  return nil, nil, far
end

-- Greater Blessing for a class job: the needy member in range with the
-- highest level is the target (highest rank).
local function NextGreater(job, maxNeed)
  local members = JobMembers(job)
  local best, bestN, bestLvl, far = nil, nil, -1, 0
  local fam = JobFam(job)
  if not fam then return nil, nil, 0 end
  for _, m in ipairs(members) do
    local n = MemberNeed(job, m, fam)
    if n and n <= maxNeed and Reachable(m) and not IsPending("S:" .. m.key .. ":" .. job.fam) then
      local lvl = Plain(m.level) or 0
      local spell = GreaterSpell(fam, lvl) or (R.demo and R.Label(fam))
      if spell then
        if R.demo or InRange(spell, m.unit) then
          if MyTurn(m) and (not best or n < bestN or (n == bestN and lvl > bestLvl)) then
            best, bestN, bestLvl = m, n, lvl
          end
        else
          far = far + 1
        end
      end
    end
  end
  if not best then return nil, nil, far end
  local spell = GreaterSpell(fam, bestLvl) or R.Label(fam)
  local pend = {}
  for _, m in ipairs(members) do pend[#pend + 1] = "S:" .. m.key .. ":" .. job.fam end
  return { macro = MacroFor(best, spell), icon = FamIcon(fam), label = spell,
    target = (U and U.ClassName(job.class) or job.class) .. " (" .. (best.short or best.key) .. ")",
    fam = fam, spell = spell, kind = "greater", pend = pend, unit = best.unit, member = best }, bestN
end

-- Raid cast of a group buffer (Prayer, Brilliance, Gift): cast on yourself,
-- reaches the whole raid in Forever.
local function NextRaidCast(job, maxNeed, minNeedy)
  local spell = GreaterSpell(job.fam, 60) or (R.demo and R.Label(job.fam))
  if not spell then return end
  if not R.demo and not R.HasReagent(job.fam) then return nil, nil, 0, "reagent" end
  local members = JobMembers(job)
  local needy, worst = 0, nil
  for _, m in ipairs(members) do
    local n = Need(m, job.fam)
    if n and n <= maxNeed and Reachable(m) and not IsPending("S:" .. m.key .. ":" .. job.fam) then
      needy = needy + 1
      if not worst or n < worst then worst = n end
    end
  end
  if needy == 0 or needy < (minNeedy or 1) then return end
  local pend = {}
  for _, m in ipairs(members) do pend[#pend + 1] = "S:" .. m.key .. ":" .. job.fam end
  return { macro = "/cast [@player] " .. spell, icon = R.GROUP_FAM[job.fam] and R.GROUP_FAM[job.fam].icon or FamIcon(job.fam),
    label = spell, target = L.R_CAST_RAID_TGT, fam = job.fam, kind = "raid", pend = pend, needy = needy }, worst
end

local function AuraAction(job)
  local info = Cast.AuraInfo(job.key)
  local key = info.want
  if info.on or not key then return end
  local spell = AuraSpell(key) or (R.demo and R.Label(key))
  if not spell then return end
  return { macro = "/cast " .. spell, icon = R.KeyIcon(key), label = R.Label(key), target = L.R_CAST_SELF,
    kind = "aura", pend = { "A:" .. key } }
end

-- One job, one mode.
local function JobAction(job, mode, maxNeed)
  if job.kind == "aura" then
    if mode == "SMALL" or mode == "GREAT" then return end
    return AuraAction(job), 1
  end
  if job.kind == "class" then
    if mode == "SMALL" then return NextSingle(job, maxNeed) end
    local eff = JobFam(job)
    if not eff then return end
    local knowsGreater = GreaterSpell(eff, 60) or R.demo
    if mode == "GREAT" then
      if not knowsGreater then return NextSingle(job, maxNeed) end
      return NextGreater(job, maxNeed)
    end
    -- ALL: greater when known, single as fallback (no rank for a low target)
    if knowsGreater then
      local a, n, far = NextGreater(job, maxNeed)
      if a then return a, n end
      local s, sn = NextSingle(job, maxNeed)
      if s then return s, sn end
      return nil, nil, far
    end
    return NextSingle(job, maxNeed)
  end
  if job.kind == "fam" then
    local groups = MyDutyGroups(job.fam)
    if mode == "SMALL" then return NextSingle(job, maxNeed, groups) end
    if mode == "GREAT" then
      local a, n, far, why = NextRaidCast(job, maxNeed, 1)
      if a then return a, n end
      return NextSingle(job, maxNeed, groups)
    end
    -- ALL: raid cast when it is my turn (or no rotation) and 3 or more need it
    local me = R.model.me
    local inRaid = IsInRaid and IsInRaid()
    local cur = inRaid and R.Current(job.fam)
    local mine = (not inRaid) or (R.DB().rotMode == "OFF") or (not cur) or (me and cur == me.key)
    if mine then
      local a, n = NextRaidCast(job, maxNeed, 3)
      if a then return a, n end
    end
    return NextSingle(job, maxNeed, groups)
  end
end

local function FindNext(jobs, mode)
  local far = 0
  for maxNeed = 1, 3 do
    local f3 = 0
    for _, job in ipairs(jobs) do
      local a, n, f = JobAction(job, mode, maxNeed)
      if a and (not n or n <= maxNeed) then return a end
      f3 = f3 + (f or 0)
    end
    far = math.max(far, f3)
  end
  return nil, far
end

-- Next action over all my jobs (or one job): missing first, then running
-- out, then camp only. Players whose last try failed come after everybody
-- else, the one waiting longest first.
function Cast.Next(mode, onlyJob)
  local jobs = onlyJob and { onlyJob } or Cast.Jobs()
  if #jobs == 0 then return nil, "none" end
  tryLimit, trySkipped = 0, nil
  local act, far = FindNext(jobs, mode)
  if not act and trySkipped then
    tryLimit = trySkipped
    act, far = FindNext(jobs, mode)
    tryLimit = 0
  end
  if act then return act end
  if far > 0 then return nil, "range", far end
  return nil, "done"
end

-- Number of casts still open for a mode (for the button labels).
function Cast.OpenCount(mode, onlyJob)
  local jobs = onlyJob and { onlyJob } or Cast.Jobs()
  local n = 0
  for _, job in ipairs(jobs) do
    if job.kind == "aura" then
      if mode == "ALL" and not Cast.AuraInfo(job.key).on then n = n + 1 end
    else
      local st = Cast.JobState(job)
      if st.open > 0 then
        if job.kind == "class" and mode ~= "SMALL" and (GreaterSpell(JobFam(job) or job.fam, 60) or R.demo) then n = n + 1
        elseif job.kind == "fam" and mode == "GREAT" and (GreaterSpell(job.fam, 60) or R.demo) then n = n + 1
        else n = n + st.open end
      end
    end
  end
  return n
end

------------------------------------------------------------------------
-- Secure buttons
------------------------------------------------------------------------
local function ActionEdge(down)
  local cv = (C_CVar and C_CVar.GetCVarBool and C_CVar.GetCVarBool("ActionButtonUseKeyDown"))
    or (GetCVarBool and GetCVarBool("ActionButtonUseKeyDown"))
  return (down and true or false) == (cv and true or false)
end

local quietUntil = 0
local function Explain(why, far)
  if Now() < quietUntil then return end
  quietUntil = Now() + 2
  if why == "range" then Print(L.R_CAST_FAR:format(far or 0))
  elseif why == "none" then Print(L.R_CAST_NOJOB)
  elseif why == "gcd" then return
  else Print(L.R_CAST_DONE) end
end

local buttons = {}
Cast.buttons = buttons

-- query(self, mouseButton) -> mode, job
local function MakeSecure(name, parent, query)
  local b = CreateFrame("Button", name, parent, "SecureActionButtonTemplate")
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetAttribute("type", "macro")
  b.query = query
  b:SetScript("PreClick", function(self, mouse, down)
    if not ActionEdge(down) then return end
    if InCombatLockdown and InCombatLockdown() then return end
    self.act = nil
    self:SetAttribute("macrotext", nil)
    if R.demo then Print(L.R_DEMO_NOTE) return end
    if Now() - (R.model.time or 0) > 0.3 then R.Scan() end
    local mode, job = self.query(self, mouse)
    if not mode then return end
    if OnGCD() then return end
    local act, why, far = Cast.Next(mode, job)
    if not act then Explain(why, far) return end
    self.act = act
    act.gcd = GCDLeft()
    self:SetAttribute("macrotext", act.macro)
  end)
  b:SetScript("PostClick", function(self, mouse, down)
    if not ActionEdge(down) then return end
    local act = self.act
    self.act = nil
    if not (InCombatLockdown and InCombatLockdown()) then self:SetAttribute("macrotext", nil) end
    if not act then return end
    for _, k in ipairs(act.pend or {}) do MarkPending(k) end
    lastPending.all = act.pend
    if act.member then ns.TryStart(act.member.key, act.spell, act.gcd) end
    if ns.Remember and act.unit and act.unit ~= "player" and act.fam then ns.Remember(act.unit, act.fam) end
    if C_Timer then C_Timer.After(0.1, function() Cast.Update() end) end
  end)
  buttons[#buttons + 1] = b
  return b
end
Cast.MakeSecure = MakeSecure

-- A failed cast frees its targets again.
local cev = CreateFrame("Frame")
cev:RegisterEvent("PLAYER_LOGIN")
cev:RegisterEvent("PLAYER_REGEN_DISABLED")
cev:RegisterEvent("PLAYER_REGEN_ENABLED")
pcall(cev.RegisterUnitEvent, cev, "UNIT_SPELLCAST_FAILED", "player")
pcall(cev.RegisterUnitEvent, cev, "UNIT_SPELLCAST_INTERRUPTED", "player")
cev:SetScript("OnEvent", function(self, event)
  if event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED" then
    if lastPending and Now() - lastPending.t < 2 then
      for _, k in ipairs(lastPending.all or { lastPending.key }) do pending[k] = nil end
      lastPending = nil
      Cast.Update()
    end
  elseif event == "PLAYER_REGEN_DISABLED" then
    for _, b in ipairs(buttons) do b:SetAttribute("macrotext", nil) end
  elseif event == "PLAYER_REGEN_ENABLED" then
    if Cast.AfterCombat then Cast.AfterCombat() end
  elseif event == "PLAYER_LOGIN" then
    if Cast.Login then Cast.Login() end
  end
end)

------------------------------------------------------------------------
-- Display helpers (shared by the raid window footer and the mini window)
------------------------------------------------------------------------
local MODE_LABEL = {
  PALADIN = { SMALL = "R_CAST_SMALL_PAL", GREAT = "R_CAST_GREAT_PAL", ALL = "R_CAST_ALL" },
  OTHER = { SMALL = "R_CAST_SMALL", GREAT = "R_CAST_GREAT", ALL = "R_CAST_ALL" },
}
function Cast.ModeLabel(mode)
  local me = R.model.me
  local t = (me and me.class == "PALADIN") and MODE_LABEL.PALADIN or MODE_LABEL.OTHER
  return L[t[mode]]
end

function Cast.ActionTip(tip, mode, job)
  local act, why, far = Cast.Next(mode, job)
  if act then
    tip:AddLine(L.R_CAST_NEXT, 0.6, 0.8, 1)
    tip:AddLine(act.label .. "  |cff9aa3ae" .. L.R_CAST_ON:format(act.target or "?") .. "|r", 1, 1, 1)
  elseif why == "range" then
    tip:AddLine(L.R_CAST_FAR:format(far or 0), 1, 0.68, 0.2, true)
  elseif why == "none" then
    tip:AddLine(L.R_CAST_NOJOB, 0.7, 0.7, 0.7, true)
  else
    tip:AddLine(L.R_CAST_DONE, 0.3, 0.85, 0.4, true)
  end
  return act
end

function Cast.HasJobs() return #Cast.Jobs() > 0 end

------------------------------------------------------------------------
-- Footer buttons in the raid window
------------------------------------------------------------------------
local bar
local MODES = { "SMALL", "GREAT", "ALL" }

local function StyleButton(b, w)
  b:SetSize(w, 22)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints(); b.bg:SetColorTexture(0.12, 0.16, 0.22, 1)
  b.edge = {}
  for i, p in ipairs({ { "TOPLEFT", "TOPRIGHT", 0, 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", 0, 1 },
                      { "TOPLEFT", "BOTTOMLEFT", 1, 0 }, { "TOPRIGHT", "BOTTOMRIGHT", 1, 0 } }) do
    local t = b:CreateTexture(nil, "BORDER")
    t:SetPoint(p[1]); t:SetPoint(p[2])
    if p[3] == 1 then t:SetWidth(1) else t:SetHeight(1) end
    t:SetColorTexture(0.2, 0.25, 0.33, 1)
    b.edge[i] = t
  end
  b.hl = b:CreateTexture(nil, "HIGHLIGHT")
  b.hl:SetAllPoints(); b.hl:SetColorTexture(1, 1, 1, 0.08)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(16, 16); b.icon:SetPoint("LEFT", 4, 0)
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.text:SetPoint("LEFT", b.icon, "RIGHT", 5, 0); b.text:SetPoint("RIGHT", -5, 0)
  b.text:SetJustifyH("LEFT"); b.text:SetWordWrap(false)
end

local function SetEdge(b, r, g, bl)
  for _, t in ipairs(b.edge) do t:SetColorTexture(r, g, bl, 1) end
end

local function Tip(b, fn)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    fn(self, GameTooltip)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function CombatHider(f)
  -- hides itself when combat starts; shown again by our code afterwards
  f:SetAttribute("_onstate-combat", [[ if newstate == "1" then self:Hide() end ]])
  RegisterStateDriver(f, "combat", "[combat] 1; 0")
end

local function BuildBar(F, anchor)
  bar = CreateFrame("Frame", "BuffBarterRaidCastBar", UIParent, "SecureHandlerStateTemplate")
  bar:SetSize(3 * 100 + 2 * 6, 24)
  bar:SetFrameStrata("DIALOG")
  bar:Hide()
  CombatHider(bar)
  bar.btn = {}
  for i, mode in ipairs(MODES) do
    local b = MakeSecure("BuffBarterRaidCast" .. mode, bar, function() return mode end)
    StyleButton(b, 100)
    b:SetPoint("LEFT", (i - 1) * 106, 0)
    b.mode = mode
    Tip(b, function(self, tip)
      tip:AddLine(Cast.ModeLabel(mode))
      tip:AddLine(L["R_CAST_TIP_" .. mode], 1, 1, 1, true)
      Cast.ActionTip(tip, mode)
      tip:AddLine(L.R_CAST_CLICKS, 0.6, 0.6, 0.6, true)
    end)
    b:EnableMouse(true)
    bar.btn[i] = b
  end
  bar.anchor = anchor
end

-- The bar hangs on UIParent, never on the planner window: a protected frame
-- anchored to the window would make the window protected too, and closing
-- it with Escape in combat would be blocked. So it copies the position of
-- its anchor (left of the "Mini" button) while out of combat.
local lastPlace
function Cast.PlaceBar()
  if not bar or (InCombatLockdown and InCombatLockdown()) then return end
  local a = bar.anchor
  local left, top, bottom = a:GetLeft(), a:GetTop(), a:GetBottom()
  if not left or not top or not bottom then return end
  local s = (a:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
  local key = left .. ":" .. top .. ":" .. s
  if key == lastPlace and bar:GetPoint(1) then return end
  lastPlace = key
  bar:SetScale(s)
  bar:ClearAllPoints()
  bar:SetPoint("RIGHT", UIParent, "BOTTOMLEFT", left - 8, (top + bottom) / 2)
end

function Cast.UpdateBar()
  if not bar then return end
  local F = BuffBarterRaidFrame
  local want = F and F:IsShown() and Cast.HasJobs()
  if InCombatLockdown and InCombatLockdown() then return end
  if want then
    Cast.PlaceBar()
    bar:Show()
  else
    bar:Hide()
  end
  if not want then return end
  for _, b in ipairs(bar.btn) do
    local act = Cast.Next(b.mode)
    local n = Cast.OpenCount(b.mode)
    b.icon:SetTexture(act and act.icon or (U and U.ICON_DONE) or "Interface\\RaidFrame\\ReadyCheck-Ready")
    b.text:SetText(Cast.ModeLabel(b.mode) .. (n > 0 and ("  |cffffc840" .. n .. "|r") or ""))
    if act then SetEdge(b, 1, 0.78, 0.25) else SetEdge(b, 0.2, 0.25, 0.33) end
    b.text:SetTextColor(act and 1 or 0.6, act and 1 or 0.6, act and 1 or 0.6)
  end
end

------------------------------------------------------------------------
-- Mini window: like PallyPower's buff bar, for every buff class.
-- Top: "Buff all". Below: one row per job. Paladin class rows: left click
-- Greater Blessing, right click single blessing. Group buffer rows: left
-- click raid cast, right click single buff.
------------------------------------------------------------------------
local mini
local MINI_W, ROW = 176, 24

local function MiniDB()
  BuffBarterDB = BuffBarterDB or {}
  BuffBarterDB.mini = BuffBarterDB.mini or { shown = false }
  return BuffBarterDB.mini
end
Cast.MiniDB = MiniDB

local function SaveMiniPos()
  local d = MiniDB()
  local left, top = mini:GetLeft(), mini:GetTop()
  if left and top then d.pos = { left, top } end
end

local function BuildMini()
  if mini then return end
  mini = CreateFrame("Frame", "BuffBarterMini", UIParent, "SecureHandlerStateTemplate")
  mini:SetSize(MINI_W, 60)
  mini:SetFrameStrata("MEDIUM")
  mini:SetClampedToScreen(true)
  mini:SetMovable(true)
  mini:Hide()
  CombatHider(mini)
  local d = MiniDB()
  if d.pos then mini:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", d.pos[1], d.pos[2])
  else mini:SetPoint("CENTER", UIParent, "CENTER", 300, 100) end
  if d.scale then mini:SetScale(d.scale) end
  mini.bg = mini:CreateTexture(nil, "BACKGROUND")
  mini.bg:SetAllPoints(); mini.bg:SetColorTexture(0.035, 0.05, 0.075, 0.92)

  -- title strip: drag to move, right click locks
  local head = CreateFrame("Frame", nil, mini)
  head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT"); head:SetHeight(18)
  head.bg = head:CreateTexture(nil, "BACKGROUND")
  head.bg:SetAllPoints(); head.bg:SetColorTexture(0.06, 0.085, 0.12, 1)
  local logo = head:CreateTexture(nil, "ARTWORK")
  logo:SetSize(14, 14); logo:SetPoint("LEFT", 3, 0)
  logo:SetTexture("Interface\\AddOns\\BuffBarter\\Media\\icon")
  head.text = head:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  head.text:SetPoint("LEFT", logo, "RIGHT", 4, 0); head.text:SetText("BuffBarter")
  head.lock = head:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  head.lock:SetPoint("RIGHT", -22, 0)
  head:SetScript("OnMouseDown", function(self, button)
    if button == "LeftButton" and not MiniDB().locked and not InCombatLockdown() then mini:StartMoving() end
  end)
  head:SetScript("OnMouseUp", function(self, button)
    mini:StopMovingOrSizing(); SaveMiniPos()
    if button == "RightButton" then MiniDB().locked = not MiniDB().locked; Cast.UpdateMini() end
  end)
  Tip(head, function(_, tip)
    tip:AddLine("BuffBarter")
    tip:AddLine(L.R_MINI_HEAD_TIP, 1, 1, 1, true)
  end)
  head:EnableMouse(true)
  mini.head = head
  local close = CreateFrame("Button", nil, head)
  close:SetSize(16, 16); close:SetPoint("RIGHT", -2, 0)
  close.t = close:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  close.t:SetPoint("CENTER"); close.t:SetText("x")
  close:SetScript("OnClick", function() Cast.ShowMini(false) end)
  Tip(close, function(_, tip) tip:AddLine(L.R_MINI_CLOSE) end)
  close:EnableMouse(true)

  -- "Buff all"
  local all = MakeSecure("BuffBarterMiniAll", mini, function(_, mouse)
    if mouse == "RightButton" then return "SMALL" end
    return "ALL"
  end)
  StyleButton(all, MINI_W - 8)
  all:SetHeight(26)
  all.icon:SetSize(20, 20)
  all:SetPoint("TOPLEFT", 4, -22)
  Tip(all, function(self, tip)
    tip:AddLine(L.R_CAST_ALL)
    tip:AddLine(L.R_MINI_ALL_TIP, 1, 1, 1, true)
    Cast.ActionTip(tip, "ALL")
  end)
  all:EnableMouse(true)
  mini.all = all

  mini.rows = {}
  mini.empty = mini:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  mini.empty:SetPoint("TOPLEFT", 8, -54); mini.empty:SetWidth(MINI_W - 16)
  mini.empty:SetJustifyH("LEFT")
  mini.empty:SetText(L.R_CAST_NOJOB)
end

local function MiniRow(i)
  local r = mini.rows[i]
  if r then return r end
  r = MakeSecure("BuffBarterMiniRow" .. i, mini, function(self, mouse)
    local job = self.job
    if not job then return end
    if job.kind == "aura" then return "ALL", job end
    return (mouse == "RightButton") and "SMALL" or "GREAT", job
  end)
  StyleButton(r, MINI_W - 8)
  r.cls = r:CreateTexture(nil, "ARTWORK")
  r.cls:SetSize(16, 16); r.cls:SetPoint("LEFT", 4, 0)
  r.icon:ClearAllPoints(); r.icon:SetPoint("LEFT", r.cls, "RIGHT", 3, 0)
  r.count = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.count:SetPoint("RIGHT", -5, 0)
  r.text:ClearAllPoints()
  r.text:SetPoint("LEFT", r.icon, "RIGHT", 5, 0); r.text:SetPoint("RIGHT", r.count, "LEFT", -4, 0)
  Tip(r, function(self, tip)
    local job = self.job
    if not job then return end
    local function Who(key)
      local m = key and R.model.byKey and R.model.byKey[key]
      return (m and m.key) or key or "?"
    end
    if job.kind == "class" then
      local eff, other = Cast.EffFam(job)
      tip:AddLine((U and U.ClassHex(job.class) or "") .. (U and U.ClassName(job.class) or job.class) .. "|r:  " .. R.Label(eff or job.fam))
      if other then
        tip:AddLine(L.R_CAST_TAKEN:format(R.Label(job.fam), Who(other)), 1, 0.82, 0, true)
        tip:AddLine(eff and L.R_CAST_INSTEAD:format(R.Label(eff)) or L.R_CAST_NOFREE, 1, 0.82, 0, true)
      end
    elseif job.kind == "fam" then
      tip:AddLine(R.Label(job.fam))
    else
      local info = Cast.AuraInfo(job.key)
      tip:AddLine(R.Label(info.want or job.key))
      if info.other then
        tip:AddLine(L.R_CAST_TAKEN:format(R.Label(job.key), Who(info.other)), 1, 0.82, 0, true)
        tip:AddLine(info.want and L.R_CAST_AURA_INSTEAD:format(R.Label(info.want)) or L.R_CAST_NOFREE, 1, 0.82, 0, true)
      end
    end
    if job.kind ~= "aura" then
      local st = Cast.JobState(job)
      tip:AddLine(L.R_HAVE:format(st.done, st.total), 1, 1, 1)
      local miss = {}
      local fam = JobFam(job)
      for _, m in ipairs(JobMembers(job)) do
        local n = MemberNeed(job, m, fam)
        if n then miss[#miss + 1] = (m.short or m.key) .. (n == 2 and " |cffffd100(" .. L.R_CAST_SOON .. ")|r" or (n == 3 and " |cffff8000(Camp)|r" or "")) end
      end
      if #miss > 0 then tip:AddLine(table.concat(miss, ", "), 0.8, 0.8, 0.8, true) end
      tip:AddLine(job.kind == "class" and L.R_MINI_ROW_PAL or L.R_MINI_ROW_FAM, 0.6, 0.8, 1, true)
      tip:AddLine(" ")
      Cast.ActionTip(tip, "GREAT", job)
    else
      tip:AddLine(Cast.AuraInfo(job.key).on and L.R_ACTIVE or L.R_CAST_AURA_OFF, 1, 1, 1)
    end
  end)
  r:EnableMouse(true)
  mini.rows[i] = r
  return r
end

function Cast.UpdateMini()
  if not mini or not MiniDB().shown then return end
  if InCombatLockdown and InCombatLockdown() then return end
  if not U then U = R.UI end
  mini.head.lock:SetText(MiniDB().locked and "|cffffc840L|r" or "")
  local act = Cast.Next("ALL")
  local n = Cast.OpenCount("ALL")
  mini.all.icon:SetTexture(act and act.icon or "Interface\\RaidFrame\\ReadyCheck-Ready")
  mini.all.text:SetText(L.R_CAST_ALL .. (n > 0 and ("  |cffffc840" .. n .. "|r") or ""))
  if act then SetEdge(mini.all, 1, 0.78, 0.25) else SetEdge(mini.all, 0.2, 0.25, 0.33) end
  local combat = false
  local jobs = Cast.Jobs()
  local y = -52
  for i, job in ipairs(jobs) do
    local r = MiniRow(i)
    r.job = job
    if job.kind == "class" then
      r.cls:SetTexture(R.CLASS_ICON[job.class]); r.cls:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      if U and U.ClassTex then U.ClassTex(r.cls, job.class) end
      r.icon:SetTexture(FamIcon(JobFam(job) or job.fam))
      r.text:SetText((U and U.ClassHex(job.class) or "") .. (U and U.ClassName(job.class) or job.class) .. "|r")
    elseif job.kind == "fam" then
      r.cls:SetTexture(nil)
      r.icon:SetTexture(R.GROUP_FAM[job.fam] and R.GROUP_FAM[job.fam].icon or FamIcon(job.fam))
      r.text:SetText(R.Label(job.fam))
    else
      local want = Cast.AuraInfo(job.key).want or job.key
      r.cls:SetTexture(nil)
      r.icon:SetTexture(R.KeyIcon(want))
      r.text:SetText(R.Label(want))
    end
    if job.kind == "aura" then
      local on = Cast.AuraInfo(job.key).on
      r.count:SetText(on and "|cff4dd966" .. L.R_CAST_ON_SHORT .. "|r" or "|cfff24d4d" .. L.R_CAST_OFF_SHORT .. "|r")
      if on then SetEdge(r, 0.3, 0.85, 0.4) else SetEdge(r, 0.95, 0.3, 0.3) end
    else
      local st = Cast.JobState(job)
      local col = (st.done == st.total) and "|cff4dd966" or (st.done == 0 and "|cfff24d4d" or "|cffffc840")
      r.count:SetText(col .. st.done .. "/" .. st.total .. "|r")
      if st.done == st.total then SetEdge(r, 0.3, 0.85, 0.4)
      elseif st.open > 0 then SetEdge(r, 1, 0.78, 0.25)
      else SetEdge(r, 0.2, 0.25, 0.33) end
    end
    if not combat then
      r:ClearAllPoints(); r:SetPoint("TOPLEFT", 4, y)
      r:Show()
    end
    y = y - ROW
  end
  if not combat then
    for i = #jobs + 1, #mini.rows do mini.rows[i].job = nil; mini.rows[i]:Hide() end
    mini.empty:SetShown(#jobs == 0)
    mini:SetHeight(-y + (#jobs == 0 and 24 or 4))
  end
end

function Cast.MiniShown() return mini and mini:IsShown() or false end

function Cast.ShowMini(on)
  if InCombatLockdown and InCombatLockdown() then Print(L.R_CAST_COMBAT) return end
  BuildMini()
  if on == nil then on = not MiniDB().shown end
  MiniDB().shown = on and true or false
  if on then
    U = U or R.UI
    if not R.demo then R.Scan() end
    mini:Show()
    Cast.UpdateMini()
  else
    mini:Hide()
  end
  if R.Refresh then R.Refresh() end
end

------------------------------------------------------------------------
-- Key binding for "Buff all": a hidden button that works with every
-- window closed. /barter bindall KEY
------------------------------------------------------------------------
local allBtn = MakeSecure("BuffBarterAllButton", UIParent, function(_, mouse) return "ALL" end)
allBtn:Hide()
local bindOwner = CreateFrame("Frame", "BuffBarterAllBindOwner", UIParent)

function Cast.ApplyBinding()
  if InCombatLockdown and InCombatLockdown() then return end
  ClearOverrideBindings(bindOwner)
  local key = BuffBarterDB and BuffBarterDB.allKey
  if key then SetOverrideBindingClick(bindOwner, true, key, "BuffBarterAllButton", "LeftButton") end
end

function Cast.Bind(key)
  if InCombatLockdown and InCombatLockdown() then Print(L.R_CAST_COMBAT) return end
  BuffBarterDB = BuffBarterDB or {}
  if not key or key == "" then
    BuffBarterDB.allKey = nil
    Cast.ApplyBinding()
    Print(L.R_CAST_UNBOUND)
    return
  end
  BuffBarterDB.allKey = key:upper()
  Cast.ApplyBinding()
  Print(L.R_CAST_BOUND:format(BuffBarterDB.allKey))
end

------------------------------------------------------------------------
-- Hooks
------------------------------------------------------------------------
function Cast.Update()
  if not U then U = R.UI end
  Cast.UpdateBar()
  Cast.UpdateMini()
end

function Cast.AttachFooter(F, anchor)
  U = R.UI
  BuildBar(F, anchor)
  F:HookScript("OnShow", function() Cast.UpdateBar() end)
  F:HookScript("OnHide", function() if not InCombatLockdown() then bar:Hide() end end)
  -- follow the window while it is dragged
  local follow = CreateFrame("Frame", nil, F)
  local acc = 0
  follow:SetScript("OnUpdate", function(_, el)
    acc = acc + (el or 0)
    if acc < 0.05 then return end
    acc = 0
    if bar:IsShown() then Cast.PlaceBar() end
  end)
end

function Cast.AfterCombat()
  for _, b in ipairs(buttons) do b:SetAttribute("macrotext", nil) end
  if mini and MiniDB().shown then mini:Show() end
  Cast.Update()
end

function Cast.Login()
  Cast.ApplyBinding()
  if MiniDB().shown then
    BuildMini()
    C_Timer.After(2, function()
      if InCombatLockdown and InCombatLockdown() then return end
      U = U or R.UI
      R.Scan()
      mini:Show()
      Cast.UpdateMini()
    end)
  end
end
