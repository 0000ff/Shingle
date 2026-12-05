-- Shingle: details for recipes you list on Discord. Names, quality and icons
-- of their items and reagents, and the item's tooltip text (its effects).
-- Read from the game itself, so they're right for Forever's changed recipes.
--
--   ShingleDB.items[itemID]   = { n = name, q = quality, icon = fileID, fx = { tooltip lines } }
--   ShingleDB.spells[spellID] = { fx = { description } }   (enchants and other recipes with no item)
local ADDON, ns = ...
ns = ns or _G.ShingleNS

local Items = { pending = {}, pendingSpell = {}, tries = {} }
local MAX_TRIES = 3
ns.Items = Items

local CI = C_Item or {}
local function has(f) return type(f) == "function" end

-- Plain text: no colour codes, textures or links.
local function Clean(s)
  -- grammar codes: "1 |4hour:hours;" -> "1 hour", "30 |4min:mins;" -> "30 mins"
  s = s:gsub("(%d[%d,]*)(%s*)|4([^:;|]*):([^;|]*);", function(n, sp, one, many)
    return n .. sp .. (n == "1" and one or many)
  end)
  s = s:gsub("|4([^:;|]*):([^;|]*);", "%2")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
  s = s:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|H.-|h(.-)|h", "%1")
  return ns.Trim(s)
end
Items.Clean = Clean

-- Tooltip lines that say nothing to a buyer.
local SKIP = {
  "^Binds ", "^Soulbound", "^Unique", "^Sell Price", "^Max Stack", "^Item Level", "^Durability",
  "^Retrieving item information", "^<Right Click", "^Shift%-click", "^Alt%-click", "^Account",
  "^Battle%.net", "^Warbound", "^Crafting Reagent", "^Requires .+ %(%d+%)$", -- profession requirement
}
local function Skip(text)
  for _, p in ipairs(SKIP) do if text:find(p) then return true end end
  return false
end
Items.Skip = Skip

local function Combine(l, r)
  l, r = l and Clean(l) or "", r and Clean(r) or ""
  if l ~= "" and r ~= "" then return l .. "  ·  " .. r end
  return l ~= "" and l or r
end

-- Hidden tooltip for clients without C_TooltipInfo.
local scanner
local function ScanLines(itemID)
  if not scanner then
    scanner = CreateFrame("GameTooltip", "ShingleScanTooltip", nil, "GameTooltipTemplate")
    scanner:SetOwner(WorldFrame, "ANCHOR_NONE")
  end
  scanner:ClearLines()
  scanner:SetItemByID(itemID)
  local out = {}
  for i = 2, scanner:NumLines() do
    local l = _G["ShingleScanTooltipTextLeft" .. i]
    local r = _G["ShingleScanTooltipTextRight" .. i]
    out[#out + 1] = Combine(l and ns.Str(l:GetText()), r and r:IsShown() and ns.Str(r:GetText()))
  end
  return out
end

-- Returns the useful lines, and whether the tooltip was really there (so an
-- item whose tooltip has nothing worth keeping isn't asked for again and again).
function Items.TooltipLines(itemID)
  local raw = {}
  if C_TooltipInfo and has(C_TooltipInfo.GetItemByID) then
    local ok, data = pcall(C_TooltipInfo.GetItemByID, itemID)
    if ok and type(data) == "table" and data.lines then
      for i, line in ipairs(data.lines) do
        if i > 1 then raw[#raw + 1] = Combine(ns.Str(line.leftText), ns.Str(line.rightText)) end
      end
    end
  else
    local ok, lines = pcall(ScanLines, itemID)
    if ok then raw = lines end
  end
  local out, ready = {}, #raw > 0
  for _, text in ipairs(raw) do
    if text:find("^Retrieving item information") then ready = false end
    if text ~= "" and not Skip(text) then
      out[#out + 1] = text:sub(1, 240)
      if #out >= 12 then break end
    end
  end
  return out, ready
end

local function Request(itemID)
  if has(CI.RequestLoadItemDataByID) then pcall(CI.RequestLoadItemDataByID, itemID)
  elseif GetItemInfo then pcall(GetItemInfo, itemID) end
end

-- Fill one item. wantFx: also read its tooltip (effects). Returns true when done.
function Items.Fill(itemID, wantFx)
  if not (ns.db and itemID) then return false end
  local name = has(CI.GetItemNameByID) and CI.GetItemNameByID(itemID) or (GetItemInfo and (GetItemInfo(itemID)))
  name = ns.Str(name)
  if not name then
    Items.pending[itemID] = Items.pending[itemID] == true or wantFx == true
    Request(itemID)
    return false
  end
  local it = ns.db.items[itemID] or {}
  it.n = name
  it.q = ns.Num(has(CI.GetItemQualityByID) and CI.GetItemQualityByID(itemID) or nil) or it.q
  it.icon = ns.Num(has(CI.GetItemIconByID) and CI.GetItemIconByID(itemID) or nil) or it.icon
  ns.db.items[itemID] = it
  if wantFx then
    Items.busy = true -- reading a tooltip can fire load events for other items
    local ok, fx, ready = pcall(Items.TooltipLines, itemID)
    Items.busy = false
    if ok and ready then
      it.fx = fx
    else
      -- not there yet: try again when it finishes loading, a few times at most
      local n = (Items.tries[itemID] or 0) + 1
      Items.tries[itemID] = n
      if n <= MAX_TRIES then
        Items.pending[itemID] = true
        Request(itemID)
      end
    end
  end
  return true
end

function Items.FillSpell(spellID)
  if not (ns.db and spellID) then return false end
  local desc
  if C_Spell and has(C_Spell.GetSpellDescription) then
    local ok, d = pcall(C_Spell.GetSpellDescription, spellID)
    if ok then desc = ns.Str(d) end
  elseif GetSpellDescription then
    local ok, d = pcall(GetSpellDescription, spellID)
    if ok then desc = ns.Str(d) end
  end
  if desc and desc ~= "" then
    ns.db.spells[spellID] = { fx = { Clean(desc):sub(1, 400) } }
    return true
  end
  local key = -spellID
  Items.tries[key] = (Items.tries[key] or 0) + 1
  if Items.tries[key] > MAX_TRIES then return false end
  Items.pendingSpell[spellID] = true
  if C_Spell and has(C_Spell.RequestLoadSpellData) then pcall(C_Spell.RequestLoadSpellData, spellID) end
  return false
end

-- Everything a listed recipe needs: its item (with effects) or spell text, and its reagents.
function Items.EnsureRecipe(id, e)
  if not e then return end
  if e.item then Items.Fill(e.item, true) else Items.FillSpell(id) end
  for _, rg in ipairs(e.rg or {}) do Items.Fill(rg[1], false) end
end

-- Every known recipe of the professions on the sign: the web shop lists them
-- all, like the profession window does.
function Items.EnsureChar(c)
  for _, p in pairs(c.profs or {}) do
    if not p.hide then
      for id, e in pairs(p.recipes or {}) do Items.EnsureRecipe(id, e) end
    end
  end
end

function Items.EnsureAll()
  for _, c in pairs(ns.db and ns.db.chars or {}) do Items.EnsureChar(c) end
end

-- Load events can arrive in bursts and from inside other lookups: handle them
-- a moment later, one pass at a time.
local queued
function Items.OnItemLoaded(itemID, success)
  itemID = ns.Num(itemID)
  if not itemID or Items.pending[itemID] == nil or success == false then return end
  queued = queued or {}
  queued[itemID] = true
  if Items.timer then return end
  Items.timer = C_Timer.NewTimer(0.2, function()
    Items.timer = nil
    local batch = queued
    queued = nil
    for id in pairs(batch or {}) do
      local wantFx = Items.pending[id]
      if wantFx ~= nil then
        Items.pending[id] = nil
        Items.Fill(id, wantFx)
      end
    end
  end)
end

function Items.OnSpellLoaded(spellID, success)
  spellID = ns.Num(spellID)
  if not spellID or not Items.pendingSpell[spellID] then return end
  Items.pendingSpell[spellID] = nil
  if success ~= false then C_Timer.After(0.2, function() Items.FillSpell(spellID) end) end
end

-- Display name of an item from the cache (or the game).
function Items.Name(itemID)
  local it = ns.db and ns.db.items[itemID]
  if it and it.n then return it.n end
  local n = has(CI.GetItemNameByID) and CI.GetItemNameByID(itemID) or nil
  return ns.Str(n) or ("item " .. tostring(itemID))
end

-- "30 Gromsblood, 10 Stonescale Oil, Black Lotus"
function Items.ReagentText(e)
  local parts = {}
  for _, rg in ipairs(e and e.rg or {}) do
    local n = Items.Name(rg[1])
    parts[#parts + 1] = (rg[2] and rg[2] > 1) and (rg[2] .. " " .. n) or n
  end
  return table.concat(parts, ", ")
end
