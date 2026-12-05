-- Shingle: headings for the Discord listing. Each posted recipe is sorted
-- under a heading worked out from what it does (its tooltip), which you can
-- change in game with a right-click on its row.
local ADDON, ns = ...
ns = ns or _G.ShingleNS

ns.GROUPS = {
  { key = "tank",      label = "Tanking & survival" },
  { key = "phys",      label = "Physical damage" },
  { key = "caster",    label = "Spellcasting" },
  { key = "heal",      label = "Healing & mana" },
  { key = "resist",    label = "Resistances" },
  { key = "utility",   label = "Utility" },
  { key = "offense",   label = "Offensive" },
  { key = "food",      label = "Food & drink" },
  { key = "bandage",   label = "Bandages" },
  { key = "transmute", label = "Transmutes" },
  { key = "reagent",   label = "Crafting reagents" },
  { key = "other",     label = "Other" },
}
ns.GROUP_LABEL = {}
for i, g in ipairs(ns.GROUPS) do ns.GROUP_LABEL[g.key] = g.label; g.order = i end

local function any(text, words)
  for _, w in ipairs(words) do
    if text:find(w, 1, true) then return true end
  end
  return false
end

-- The heading a recipe goes under, from its name, profession and tooltip.
function ns.AutoGroup(prof, id, e)
  local name = (e and e.n or ns.RecipeName(id, e) or ""):lower()
  local cat = (e and e.cat or ""):lower()
  if name:find("^transmute") then return "transmute" end
  if prof == "First Aid" or name:find("bandage") then return "bandage" end
  if prof == "Cooking" then return "food" end

  local fx
  local db = ns.db
  if e and e.item then
    fx = db and db.items and db.items[e.item] and db.items[e.item].fx
  else
    fx = db and db.spells and db.spells[id] and db.spells[id].fx
  end
  local lines = {}
  for _, l in ipairs(fx or {}) do lines[#lines + 1] = l:lower() end
  local text = table.concat(lines, " ")
  local hasUse = text:find("use:", 1, true) or text:find("equip:", 1, true) or text:find("chance on hit:", 1, true)

  if cat:find("reagent") or cat:find("dye") then return "reagent" end
  if cat:find("curative") then return "utility" end
  if fx and not hasUse and (e and e.item) then return "reagent" end -- bars, oils, dyes, vials
  if text == "" then return "other" end

  if (text:find("restores") or text:find("heals")) and (text:find("health") or text:find("mana")) then return "heal" end
  if text:find("health") and text:find("mana") then return "heal" end
  if any(text, { "resistance", "absorbs", "protection" }) then return "resist" end
  if text:find("spell %a+ damage") or text:find("%a+ spell damage") then return "caster" end -- "+10 spell fire damage"
  if any(text, { "spell damage", "intellect", "spirit", "healing done", "healing spells", "mana every", "mana per",
    "spell critical", "magical damage" }) then return "caster" end
  if any(text, { "agility", "strength", "attack power", "rage", "critical hit", "chance to hit", "energy" }) then return "phys" end
  if any(text, { "armor", "maximum health", "stamina", "defense", "health every", "health per", "block" }) then return "tank" end
  if any(text, { "breathe", "water", "swim", "stealth", "invisib", "detect", "speed", "free action", "immune",
    "levitat", "sleep", "slow fall", "disguise", "transform" }) then return "utility" end
  if any(text, { "damage", "inflicts", "weapon" }) then return "offense" end
  return "other"
end

-- A recipe's heading: your choice if you made one, else the automatic one.
function ns.GroupOf(c, prof, id, e)
  local o = c and c.offers and c.offers[id]
  if o and o.grp and ns.GROUP_LABEL[o.grp] then return o.grp end
  return ns.AutoGroup(prof, id, e)
end

-- Saved with each posted recipe so the companion app files it the same way.
function ns.StampGroups(c)
  for prof, p in pairs(c.profs or {}) do
    for id, e in pairs(p.recipes or {}) do
      local o = c.offers and c.offers[id]
      if o and o.star then e.grp = ns.AutoGroup(prof, id, e) end
    end
  end
end

function ns.StampAllGroups()
  for _, c in pairs(ns.db and ns.db.chars or {}) do pcall(ns.StampGroups, c) end
end

-- The heading a posted recipe is listed under on Discord, by the chosen style:
-- the profession window's own categories (default), or by what it does.
-- Returns a sort key and a label.
function ns.HeadingOf(c, prof, id, e)
  if ns.db and ns.db.opts.headings == "role" then
    local g = ns.GroupOf(c, prof, id, e)
    local order = 0
    for i, def in ipairs(ns.GROUPS) do if def.key == g then order = i end end
    return string.format("%03d", order), ns.GROUP_LABEL[g]
  end
  local cat = e and e.cat or "Other"
  return string.format("%s|%05d|%s", prof or "", e and e.co or 99999, cat), cat
end
