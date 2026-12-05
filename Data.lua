-- Shingle: saved data, profession scanning and cooldown tracking.
--
-- ShingleDB (account-wide, read by the Discord companion too):
--   opts   = settings
--   chars  = { ["Shadow Cabinet"] = Char }   your characters
--   guild  = { ["Other Person"]  = Char }    signs received from guildmates
-- Char = {
--   name, class, classFile, level, race, guild, faction, updated,
--   sign   = { show, note, rule = { guild, public } },
--   profs  = { [prof] = { skill, max, icon, scanned, hide, recipes = { [recipeID] = { n, icon, d, cat, item, rg = { {itemID, count}, ... } } } } },
--   cds    = { [recipeID] = { n, prof, icon, ready, len } },
--   offers = { [recipeID] = { star (= listed on Discord), g, p, mats, gonly } },
-- }
-- items / spells: details of listed recipes, see Items.lua.
local ADDON, ns = ...
ns = ns or _G.ShingleNS

local TS = C_TradeSkillUI
local function has(f) return type(f) == "function" end

local DEFAULTS = {
  respond = true,        -- notice "!craft" whispers
  respondGuild = true,   -- notice "!craft" in guild chat
  replyInGuild = true,   -- answer guild questions in guild chat (else whisper)
  trigger = "!craft",
  alts = true,           -- answers include your alts' recipes
  share = true,          -- share your sign with guildmates running Shingle
  tooltips = true,       -- "crafted by" lines on item tooltips
  sound = true,
  profButton = true,     -- Shingle button on the profession window
  headings = "game",     -- Discord headings: "game" = the profession window's categories, "role" = by what recipes do
}
ns.DEFAULTS = DEFAULTS
ns.DEFAULT_RULE = "Free with your mats unless specified. Guild sourced recipes will always be free."
local OLD_DEFAULT_RULE = "Free with your mats unless specified"

-- Recipes on a cooldown that the scan won't always see as "on cooldown".
local COOLDOWN_NAMES = { ["Mooncloth"] = true, ["Refined Deeprock Salt"] = true }

function ns.NewChar(name)
  return {
    name = name, profs = {}, cds = {}, offers = {},
    sign = { show = true, note = "", rule = { guild = "", public = ns.DEFAULT_RULE }, ruleSet = true },
  }
end

local function Fill(c)
  c.profs = c.profs or {}
  c.cds = c.cds or {}
  c.offers = c.offers or {}
  c.sign = c.sign or {}
  if c.sign.show == nil then c.sign.show = true end
  c.sign.note = c.sign.note or ""
  c.sign.title = c.sign.title or "" -- shop name; empty = "<name>'s Apothecary" / "Workshop"
  c.sign.rule = c.sign.rule or {}
  c.sign.rule.guild = c.sign.rule.guild or ""
  c.sign.rule.public = c.sign.rule.public or ""
end

function ns.InitDB()
  ShingleDB = type(ShingleDB) == "table" and ShingleDB or {}
  local db = ShingleDB
  db.v = 1
  db.opts = db.opts or {}
  for k, v in pairs(DEFAULTS) do if db.opts[k] == nil then db.opts[k] = v end end
  db.chars = db.chars or {}
  db.guild = db.guild or {}
  db.items = db.items or {}
  db.spells = db.spells or {}
  for _, c in pairs(db.chars) do
    Fill(c)
    -- a sign starts with the usual house rule (change or clear it in game)
    if not c.sign.ruleSet then
      if c.sign.rule.guild == "" and c.sign.rule.public == "" then c.sign.rule.public = ns.DEFAULT_RULE end
      c.sign.ruleSet = true
    end
    -- the house rule's wording grew: signs still on the old default get the new one
    if c.sign.rule.public == OLD_DEFAULT_RULE then c.sign.rule.public = ns.DEFAULT_RULE end
    if c.sign.rule.guild == OLD_DEFAULT_RULE then c.sign.rule.guild = ns.DEFAULT_RULE end
  end
  -- forget guildmates' signs not refreshed in 45 days
  local cutoff = time() - 45 * 86400
  for key, c in pairs(db.guild) do
    if (c.seen or 0) < cutoff then db.guild[key] = nil end
  end
  ns.db = db
end

-- This character's record, created on first use.
function ns.Me()
  if not ns.db then return nil end
  local key = ns.myKey or ns.UnitKey("player")
  if not key then return nil end
  ns.myKey = key
  local c = ns.db.chars[key]
  if not c then
    c = ns.NewChar(key)
    ns.db.chars[key] = c
  end
  Fill(c)
  return c, key
end

-- Something on a sign changed: stamp it and tell everyone listening.
function ns.Changed(c, why)
  c = c or ns.Me()
  if not c then return end
  c.updated = time()
  ns.Fire("changed", c, why)
end

------------------------------------------------------------------------------
-- Who you are
------------------------------------------------------------------------------
function ns.UpdateIdentity()
  local c = ns.Me()
  if not c then return end
  local className, classFile = UnitClass("player")
  c.class = ns.Str(className) or c.class
  c.classFile = ns.Str(classFile) or c.classFile
  c.level = ns.Num(UnitLevel("player")) or c.level
  c.race = ns.Str((UnitRace("player"))) or c.race
  c.faction = ns.Str((UnitFactionGroup("player"))) or c.faction
  if IsInGuild and IsInGuild() then
    local g = ns.Str((GetGuildInfo("player")))
    if g and g ~= "" then c.guild = g end
  elseif IsInGuild then
    local ok, inGuild = pcall(IsInGuild)
    if ok and inGuild == false then c.guild = nil end
  end
end

-- Professions and skill levels, without opening any window.
function ns.UpdateProfessions()
  local c = ns.Me()
  if not c or not GetProfessions then return end
  local seen, any = {}, false
  local idx = { GetProfessions() }
  for i = 1, select("#", GetProfessions()) do
    local index = idx[i]
    if index then
      local name, icon, rank, maxRank = GetProfessionInfo(index)
      name = ns.Str(name)
      if name and name ~= "" then
        any = true
        seen[name] = true
        local p = c.profs[name] or {}
        c.profs[name] = p
        p.skill, p.max, p.icon = ns.Num(rank) or p.skill, ns.Num(maxRank) or p.max, icon or p.icon
      end
    end
  end
  -- An unlearned profession takes its recipes and cooldowns with it. Skill
  -- lines can come back empty at login, which is not "everything unlearned".
  if any then
    for name in pairs(c.profs) do
      if not seen[name] then
        c.profs[name] = nil
        for id, t in pairs(c.cds) do if t.prof == name then c.cds[id] = nil end end
      end
    end
  end
end

------------------------------------------------------------------------------
-- Reading the open profession window
------------------------------------------------------------------------------
local function OwnWindow()
  if not (TS and has(TS.GetAllRecipeIDs) and has(TS.GetBaseProfessionInfo)) then return false end
  if has(TS.IsTradeSkillLinked) and TS.IsTradeSkillLinked() then return false end
  if has(TS.IsTradeSkillGuild) and TS.IsTradeSkillGuild() then return false end
  if has(TS.IsNPCCrafting) and TS.IsNPCCrafting() then return false end
  if has(TS.IsTradeSkillReady) and not TS.IsTradeSkillReady() then return false end
  return true
end

function ns.OpenProfessionName()
  if not (TS and has(TS.GetBaseProfessionInfo)) then return nil end
  local base = TS.GetBaseProfessionInfo()
  local name = base and ns.Str(base.professionName or base.parentProfessionName)
  return (name and name ~= "") and name or nil, base
end

-- A recipe's category as the profession window shows it, and where that
-- category sits in the window's list (so Discord can use the same order).
local function CategoryInfo(id)
  if not (id and has(TS.GetCategoryInfo)) then return nil end
  local ok, info = pcall(TS.GetCategoryInfo, id)
  if ok and type(info) == "table" then return ns.Str(info.name), ns.Num(info.uiOrder) end
end

local function TrackCooldown(c, prof, id, name, icon, cd)
  local t = c.cds[id]
  cd = ns.Num(cd)
  if t or (cd and cd > 0) or name:find("^Transmute") or COOLDOWN_NAMES[name] then
    if not t then t = {}; c.cds[id] = t end
    t.n, t.prof, t.icon = name, prof, icon
    t.ready = math.floor(time() + (cd or 0))
    if cd and cd > (t.len or 0) then t.len = math.floor(cd + 0.5) end
  end
end

-- Scan the open profession: recipes, skill and cooldowns.
function ns.ScanOpenProfession()
  if not OwnWindow() then return false end
  local prof, base = ns.OpenProfessionName()
  local c = ns.Me()
  if not (prof and c) then return false end

  local recipes, n = {}, 0
  local cdSeen = {}
  for _, id in ipairs(TS.GetAllRecipeIDs() or {}) do
    local r = TS.GetRecipeInfo(id)
    if r and r.learned and ns.Str(r.name) and not r.isRecraft and not r.isSalvageRecipe and not r.isDummyRecipe then
      local cat, catOrder = CategoryInfo(r.categoryID)
      local e = { n = r.name, icon = r.icon, d = r.relativeDifficulty, cat = cat, co = catOrder, o = n + 1 }
      if has(TS.GetRecipeSchematic) then
        local ok, sch = pcall(TS.GetRecipeSchematic, id, false)
        if ok and sch then
          if sch.outputItemID and sch.outputItemID > 0 then e.item = sch.outputItemID end
          -- required reagents and how many
          -- (every slot counts: Forever recipes have no optional reagents, and its
          -- "required" flag is false even for basic ones)
          for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
            local first = slot.reagents and slot.reagents[1]
            local qty = slot.quantityRequired
            if first and first.itemID and qty and qty > 0 then
              e.rg = e.rg or {}
              e.rg[#e.rg + 1] = { first.itemID, qty }
            end
          end
        end
      end
      recipes[id] = e
      n = n + 1
      if has(TS.GetRecipeCooldown) then
        local cd = TS.GetRecipeCooldown(id)
        TrackCooldown(c, prof, id, r.name, r.icon, cd)
        if c.cds[id] then cdSeen[id] = true end
      end
    end
  end
  if n == 0 then return false end -- the list isn't filled in yet

  local p = c.profs[prof] or {}
  c.profs[prof] = p
  p.recipes, p.count, p.scanned = recipes, n, time()
  local info = Professions and has(Professions.GetProfessionInfo) and Professions.GetProfessionInfo()
  p.skill = ns.Num(info and info.skillLevel) or ns.Num(base and base.skillLevel) or p.skill
  p.max = ns.Num(info and info.maxSkillLevel) or ns.Num(base and base.maxSkillLevel) or p.max
  -- cooldown recipes of this profession that are gone (unlearned)
  for id, t in pairs(c.cds) do
    if t.prof == prof and not cdSeen[id] then c.cds[id] = nil end
  end
  -- prices on recipes you no longer know stay put (harmless, and come back if relearned)
  if ns.Items then ns.Items.EnsureChar(c) end
  ns.Changed(c, "scan")
  return true
end

------------------------------------------------------------------------------
-- Cooldowns between scans: after a cast, and from the spellbook at login.
------------------------------------------------------------------------------
local function SpellCooldownLeft(id)
  local start, duration
  if C_Spell and has(C_Spell.GetSpellCooldown) then
    local ok, info = pcall(C_Spell.GetSpellCooldown, id)
    if ok and type(info) == "table" then start, duration = info.startTime, info.duration end
  elseif has(GetSpellCooldown) then
    local ok, s, d = pcall(GetSpellCooldown, id)
    if ok then start, duration = s, d end
  end
  start, duration = ns.Num(start), ns.Num(duration)
  if start and duration and duration > 2 and start > 0 then
    return start + duration - GetTime()
  end
end

-- Only ever moves a cooldown later: the spellbook doesn't always report
-- profession cooldowns, and "nothing reported" must not mean "ready".
function ns.RefreshCooldowns()
  local c = ns.Me()
  if not c then return end
  local changed = false
  for id, t in pairs(c.cds) do
    local left = SpellCooldownLeft(id)
    if left and left > 0 then
      local ready = math.floor(time() + left)
      if math.abs(ready - (t.ready or 0)) > 60 then t.ready = ready; changed = true end
      if left > (t.len or 0) then t.len = math.floor(left + 0.5) end
    end
  end
  if changed then ns.Changed(c, "cooldown") end
end

function ns.OnSpellCast(spellID)
  local c = ns.Me()
  spellID = ns.Num(spellID)
  if not (c and spellID) then return end
  local t = c.cds[spellID]
  if not t then return end
  t.ready = math.floor(time() + (t.len or 3600))
  ns.Changed(c, "cast")
  C_Timer.After(1.5, function()
    ns.RefreshCooldowns()
    if OwnWindow() then ns.ScanOpenProfession() end
  end)
end

------------------------------------------------------------------------------
-- Editing offers
------------------------------------------------------------------------------
function ns.Offer(c, id, create)
  local o = c.offers[id]
  if not o and create then o = {}; c.offers[id] = o end
  return o
end

-- drop offers that say nothing
function ns.TidyOffer(c, id)
  local o = c.offers[id]
  if o and not o.star and not o.gonly and not o.mats and not o.grp and ns.Trim(o.g) == "" and ns.Trim(o.p) == "" then
    c.offers[id] = nil
  end
end
