-- Shingle: what gets saved, and reading your professions.
--
-- ShingleDB is account-wide. The Shingle companion reads it after WoW saves
-- and publishes your web shop from it.
--
--   chars[name] = {
--     name, class, classFile, guild, updated,
--     shop   = { show, title, rule, note, link },             -- link: your shop page, for !r replies
--     profs  = { [profession] = { skill, max, hide, scanned,
--                  recipes = { [recipeID] = { n, icon, d, cat, co, item, cd, rg = { {itemID, qty}, ... } } } } },
--              cd: the recipe's cooldown in seconds (true: it has one, length unknown)
--     prices = { [recipeID] = { price = "15", incl = true } },   -- incl: materials included
--   }
--   items[itemID]   = { n, q, fx }   item name, quality, tooltip lines   (see Items.lua)
--   spells[spellID] = { fx }         description, for recipes that make no item
--   pos             = window position
local ADDON, ns = ...
ns = ns or _G.ShingleNS

local TS = C_TradeSkillUI
local function has(f) return type(f) == "function" end

ns.DEFAULT_RULE = "Free with your mats unless specified."
-- earlier default wordings, brought up to date when the addon loads
local OLD_RULES = { ["Free with your mats unless specified. Guild sourced recipes will always be free."] = true }

-- Professions with nothing to craft: never shown in the shop.
ns.GATHERING = { Mining = true, Herbalism = true, Skinning = true, Fishing = true }

local function Fill(c)
  c.profs = c.profs or {}
  c.prices = c.prices or {}
  c.shop = c.shop or {}
  local s = c.shop
  if s.show == nil then s.show = true end
  s.title = s.title or ""
  s.note = s.note or ""
  s.link = s.link or ""
  s.rule = s.rule or ns.DEFAULT_RULE
end

-- Saved data from Shingle 1.x: one house rule instead of two, one price
-- instead of two, and no cooldowns, featured ticks or guild-only marks.
local function Migrate(c)
  if type(c.sign) == "table" then
    local old = c.sign
    local rule = type(old.rule) == "table" and old.rule or {}
    local text = ns.Trim(rule.guild) ~= "" and ns.Trim(rule.guild) or ns.Trim(rule.public)
    if old.ruleSet == nil and text == "" then text = ns.DEFAULT_RULE end
    c.shop = { show = old.show ~= false, title = old.title or "", note = old.note or "", rule = text }
    c.sign = nil
  end
  if type(c.offers) == "table" then
    c.prices = c.prices or {}
    for id, o in pairs(c.offers) do
      local price = ns.Trim(o.g) ~= "" and ns.Trim(o.g) or ns.Trim(o.p)
      if price ~= "" then c.prices[id] = { price = price, incl = (o.mats == "incl") or nil } end
    end
    c.offers = nil
  end
  if c.shop and OLD_RULES[c.shop.rule] then c.shop.rule = ns.DEFAULT_RULE end
  c.cds, c.level, c.race, c.faction = nil, nil, nil, nil
  for _, p in pairs(c.profs or {}) do
    p.icon, p.count = nil, nil
    for _, e in pairs(p.recipes or {}) do e.o, e.grp = nil, nil end
  end
end

function ns.InitDB()
  local db = type(ShingleDB) == "table" and ShingleDB or {}
  ShingleDB = db
  if (db.v or 1) < 2 then
    for _, c in pairs(db.chars or {}) do Migrate(c) end
    db.pos = db.opts and db.opts.pos
    db.opts, db.guild = nil, nil
    for _, it in pairs(db.items or {}) do it.icon = nil end
  end
  db.v = 2
  db.chars = db.chars or {}
  db.items = db.items or {}
  db.spells = db.spells or {}
  for _, c in pairs(db.chars) do
    Fill(c)
    if OLD_RULES[c.shop.rule] then c.shop.rule = ns.DEFAULT_RULE end
  end
  ns.db = db
end

-- This character's record, made on first use.
function ns.Me()
  if not ns.db then return nil end
  ns.myKey = ns.myKey or ns.UnitKey("player")
  local key = ns.myKey
  if not key then return nil end
  local c = ns.db.chars[key]
  if not c then
    c = { name = key }
    ns.db.chars[key] = c
  end
  Fill(c)
  return c, key
end

-- Something about the shop changed: stamp it, and redraw the window unless
-- the change came from the window itself (quiet).
function ns.Changed(c, quiet)
  c = c or ns.Me()
  if not c then return end
  c.updated = time()
  if ns.UI and not quiet then ns.UI.Refresh() end
end

-- The guild is only ever recorded, never cleared on a blank reading: WoW says "not in a guild"
-- while it is still loading the guild at login, and again once it has unloaded it at logout.
-- canClear: this is a real guild change (you left), not one of those moments.
function ns.UpdateIdentity(canClear)
  local c = ns.Me()
  if not c then return end
  local className, classFile = UnitClass("player")
  c.class = ns.Str(className) or c.class
  c.classFile = ns.Str(classFile) or c.classFile
  if not IsInGuild then return end
  local ok, inGuild = pcall(IsInGuild)
  if ok and inGuild == true then
    local g = ns.Str((GetGuildInfo("player")))
    if g and g ~= "" then c.guild = g end
  elseif ok and inGuild == false and canClear then
    c.guild = nil
  end
end

-- Professions and skill levels, read without opening any window.
function ns.UpdateProfessions()
  local c = ns.Me()
  if not (c and GetProfessions) then return end
  local seen, any = {}, false
  local idx = { GetProfessions() }
  for i = 1, select("#", GetProfessions()) do
    local index = idx[i]
    if index then
      local name, _, rank, maxRank = GetProfessionInfo(index)
      name = ns.Str(name)
      if name and name ~= "" then
        any = true
        seen[name] = true
        local p = c.profs[name] or {}
        c.profs[name] = p
        p.skill, p.max = ns.Num(rank) or p.skill, ns.Num(maxRank) or p.max
      end
    end
  end
  -- an unlearned profession leaves the shop (skill lines can come back empty
  -- at login, which isn't "everything unlearned")
  if any then
    for name in pairs(c.profs) do
      if not seen[name] then c.profs[name] = nil end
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

-- A recipe's category as the profession window shows it, and its place in the list.
local function CategoryInfo(id)
  if not (id and has(TS.GetCategoryInfo)) then return nil end
  local ok, info = pcall(TS.GetCategoryInfo, id)
  if ok and type(info) == "table" then return ns.Str(info.name), ns.Num(info.uiOrder) end
end

-- How long a recipe's cooldown is, in seconds; true when it has one but the
-- game won't say how long; nil for none.
local function CooldownOf(id, name)
  if has(GetSpellBaseCooldown) then
    local ok, ms = pcall(GetSpellBaseCooldown, id)
    ms = ok and ns.Num(ms)
    if ms and ms >= 60000 then return math.floor(ms / 1000 + 0.5) end
  end
  -- on cooldown right now: the spell's cooldown says how long it is in full
  if C_Spell and has(C_Spell.GetSpellCooldown) then
    local ok, info = pcall(C_Spell.GetSpellCooldown, id)
    local d = ok and type(info) == "table" and ns.Num(info.duration)
    if d and d >= 60 then return math.floor(d + 0.5) end
  end
  if has(TS.GetRecipeCooldown) then
    local ok, left, isDay = pcall(TS.GetRecipeCooldown, id)
    if ok and ((ns.Num(left) or 0) > 0 or isDay == true) then return true end
  end
  if name:find("^Transmute") then return true end
end

-- Read every recipe you know in the open profession.
function ns.ScanOpenProfession()
  if not OwnWindow() then return false end
  local prof, base = ns.OpenProfessionName()
  local c = ns.Me()
  if not (prof and c) then return false end

  local before = c.profs[prof] and c.profs[prof].recipes or {}
  local recipes, n = {}, 0
  for _, id in ipairs(TS.GetAllRecipeIDs() or {}) do
    local r = TS.GetRecipeInfo(id)
    if r and r.learned and ns.Str(r.name) and not r.isRecraft and not r.isSalvageRecipe and not r.isDummyRecipe then
      local cat, catOrder = CategoryInfo(r.categoryID)
      local e = { n = r.name, icon = r.icon, d = r.relativeDifficulty, cat = cat, co = catOrder }
      e.cd = CooldownOf(id, r.name)
      local old = before[id] and before[id].cd
      if e.cd == true and type(old) == "number" then e.cd = old end -- keep a length learned earlier
      if has(TS.GetRecipeSchematic) then
        local ok, sch = pcall(TS.GetRecipeSchematic, id, false)
        if ok and sch then
          if sch.outputItemID and sch.outputItemID > 0 then e.item = sch.outputItemID end
          -- every reagent slot counts: Forever's "required" flag is false even for basic reagents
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
    end
  end
  if n == 0 then return false end -- the list isn't filled in yet

  local p = c.profs[prof] or {}
  c.profs[prof] = p
  p.recipes, p.scanned = recipes, time()
  local info = Professions and has(Professions.GetProfessionInfo) and Professions.GetProfessionInfo()
  p.skill = ns.Num(info and info.skillLevel) or ns.Num(base and base.skillLevel) or p.skill
  p.max = ns.Num(info and info.maxSkillLevel) or ns.Num(base and base.maxSkillLevel) or p.max
  ns.Items.EnsureChar(c)
  ns.Changed(c)
  return true
end

------------------------------------------------------------------------------
-- Prices
------------------------------------------------------------------------------
function ns.Price(c, id)
  return c and c.prices[id]
end

-- price: text ("" clears it); incl: materials included
function ns.SetPrice(c, id, price, incl)
  local cur = c.prices[id] or {}
  if price ~= nil then cur.price = ns.Trim(price) end
  if incl ~= nil then cur.incl = incl or nil end
  if ns.Trim(cur.price) == "" then c.prices[id] = nil else c.prices[id] = cur end
  ns.Changed(c, true)
end
