-- Shingle: "Crafted by" lines on item tooltips, from your characters and
-- guildmates' signs.
local ADDON, ns = ...
ns = ns or _G.ShingleNS

local Tip = { index = nil }
ns.Tooltip = Tip

local function Add(index, item, key, c, id, mine)
  local list = index[item]
  if not list then list = {}; index[item] = list end
  local _, price = ns.OfferFor(c.offers and c.offers[id], "guild")
  list[#list + 1] = { key = key, mine = mine, price = price, classFile = c.classFile }
end

function Tip.Rebuild()
  Tip.index = nil
end

local function Index()
  if Tip.index then return Tip.index end
  local index = {}
  if ns.db then
    for key, c in pairs(ns.db.chars) do
      for _, p in pairs(c.profs or {}) do
        for id, e in pairs(p.recipes or {}) do
          if e.item then Add(index, e.item, key, c, id, true) end
        end
      end
    end
    if ns.Comm then
      for _, s in ipairs(ns.Comm.GuildSigns()) do
        for _, p in pairs(s.c.profs or {}) do
          for id, e in pairs(p.recipes or {}) do
            if e.item then Add(index, e.item, s.key, s.c, id, false) end
          end
        end
      end
    end
  end
  for _, list in pairs(index) do
    table.sort(list, function(a, b)
      if a.mine ~= b.mine then return a.mine end
      return a.key < b.key
    end)
  end
  Tip.index = index
  return index
end

local function ClassColor(classFile)
  local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
  return c and c.colorStr and ("|c" .. c.colorStr) or "|cffffffff"
end

local function OnItem(tooltip, itemID)
  if not (ns.db and ns.db.opts.tooltips) then return end
  itemID = ns.Num(itemID)
  if not itemID then return end
  local list = Index()[itemID]
  if not list then return end
  local names = {}
  for i, e in ipairs(list) do
    if i > 4 then names[#names + 1] = string.format("+%d more", #list - 4); break end
    names[#names + 1] = ClassColor(e.classFile) .. e.key .. "|r" .. (e.price and (" |cffffd100" .. e.price .. "|r") or "")
  end
  tooltip:AddLine("|c" .. ns.COLOR .. "Shingle:|r " .. table.concat(names, ", "), 0.8, 0.8, 0.8, true)
end

function Tip.Init()
  ns.On("changed", Tip.Rebuild)
  ns.On("guild", Tip.Rebuild)
  if TooltipDataProcessor and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
      if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
      local ok, id = pcall(function() return data and data.id end)
      if ok then OnItem(tooltip, id) end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", function(self)
      local _, link = self:GetItem()
      local id = link and tonumber(link:match("item:(%d+)"))
      OnItem(self, id)
    end)
  end
end
