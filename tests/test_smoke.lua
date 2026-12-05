-- Loads the whole addon against stubs and drives the UI and events once, to
-- catch runtime errors in code paths the logic tests don't reach.
--   lua5.1 tests/test_smoke.lua
dofile("tests/wow_stub.lua")

local FrameMT = {}
local function Mock() return setmetatable({}, FrameMT) end
local RET = {
  GetFontString = function() return Mock() end, CreateFontString = function() return Mock() end,
  CreateTexture = function() return Mock() end,
  GetStringWidth = function() return 40 end, GetWidth = function() return 80 end, GetStringHeight = function() return 30 end,
  GetFrameLevel = function() return 5 end, GetText = function(self) return rawget(self, "_text") or "" end,
  SetText = function(self, t) rawset(self, "_text", t) end,
  HasFocus = function() return false end, GetChecked = function() return false end,
  GetPoint = function() return "CENTER", nil, "CENTER", 0, 0 end,
  IsShown = function(self) return rawget(self, "_shown") end,
  Show = function(self) rawset(self, "_shown", true) end, Hide = function(self) rawset(self, "_shown", false) end,
  SetShown = function(self, v) rawset(self, "_shown", v and true or false) end,
  SetScript = function(self, name, fn) rawset(self, "_s_" .. name, fn) end,
  GetScript = function(self, name) return rawget(self, "_s_" .. name) end,
  HookScript = function(self, name, fn) rawset(self, "_h_" .. name, fn) end,
  SetAttribute = function(self, k, v) rawset(self, "_a_" .. k, v) end,
  GetAttribute = function(self, k) return rawget(self, "_a_" .. k) end,
  SetDataProvider = function(self, dp) rawset(self, "_dp", dp) end,
}
RET.Instructions = Mock()
RET.CloseButton = Mock()
FrameMT.__index = function(t, k)
  if RET[k] then return RET[k] end
  if type(k) == "string" and k:match("^[a-z_]") then return nil end -- fields
  return function() end
end
function CreateFrame(kind, name) local f = Mock(); if name then _G[name] = f end; return f end
UIParent = Mock()
GameTooltip = Mock()
GameTooltip_Hide = function() end
UISpecialFrames = {}
StaticPopupDialogs = {}
StaticPopup_Show = function() end
RAID_CLASS_COLORS = { MAGE = { colorStr = "ff3fc7eb" } }
ScrollBoxConstants = { RetainScrollPosition = 1 }
ROWS = {}
function CreateScrollBoxListLinearView()
  local v = {}
  function v:SetElementExtent() end
  function v:SetElementInitializer(kind, fn) self.init = fn end
  function v:SetElementResetter(fn) self.reset = fn end
  return v
end
ScrollUtil = { InitScrollBoxListWithScrollBar = function(box, bar, view) rawset(box, "_view", view) end }
function CreateDataProvider(list) return list end
Enum = { TooltipDataType = { Item = 0 } }
TOOLTIP_HOOK = nil
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) TOOLTIP_HOOK = fn end }
C_TradeSkillUI = {
  GetBaseProfessionInfo = function() return { professionName = "Alchemy", skillLevel = 300, maxSkillLevel = 300 } end,
  GetAllRecipeIDs = function() return { 17635, 17187, 2330, 999 } end,
  GetRecipeInfo = function(id)
    local names = { [17635] = "Flask of the Titans", [17187] = "Transmute: Arcanite", [2330] = "Minor Healing Potion", [999] = "Unlearned" }
    return { name = names[id], learned = id ~= 999, icon = 1, relativeDifficulty = id == 2330 and 3 or 0, categoryID = 5 }
  end,
  GetCategoryInfo = function() return { name = "Flasks" } end,
  GetRecipeSchematic = function(id) return { outputItemID = id + 1, reagentSlotSchematics = {
    { reagents = { { itemID = 8846 } }, quantityRequired = 30, required = true },
    { reagents = { { itemID = 13468 } }, quantityRequired = 1 } } } end,
  GetRecipeCooldown = function(id) if id == 17187 then return 7200 end end,
  IsTradeSkillLinked = function() return false end, IsTradeSkillGuild = function() return false end,
  IsNPCCrafting = function() return false end, IsTradeSkillReady = function() return true end,
}
Professions = { GetProfessionInfo = function() return { skillLevel = 300, maxSkillLevel = 300 } end }
function GetProfessions() return 1, 2, nil, 4, 5 end
function GetProfessionInfo(i)
  local t = { [1] = { "Alchemy", 1, 300, 300 }, [2] = { "Herbalism", 2, 280, 300 }, [4] = { "Fishing", 3, 150, 300 }, [5] = { "Cooking", 4, 200, 300 } }
  return unpack(t[i])
end
function ReloadUI() RELOADED = true end
SlashCmdList = {}
local printed = {}
local realPrint = print
print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end

local ns = {}
for f in io.lines("Shingle.toc") do
  if f:match("%.lua$") then assert(loadfile(f))("Shingle", ns) end
end
local events = {}
-- find the event frame: the one whose OnEvent script is set by Core.lua
-- (CreateFrame returns mocks; Core keeps its frame local, so drive through the handler table)
local ev
for k, v in pairs(_G) do end
-- Core.lua's first CreateFrame result has _s_OnEvent; walk mocks created via a spy instead
local function Fire(event, ...)
  local handler = ns.__onevent
  handler(nil, event, ...)
end
-- re-load Core with a spy to grab its frame
local realCreate = CreateFrame
CreateFrame = function(...) local f = realCreate(...); LAST = f; return f end
assert(loadfile("Core.lua"))("Shingle", ns)
ns.__onevent = rawget(LAST, "_s_OnEvent")
CreateFrame = realCreate

Fire("ADDON_LOADED", "Shingle")
Fire("PLAYER_LOGIN")
RunTimers()
local me = ns.db.chars["Shadow Cabinet"]
assert(me, "character record")
assert(me.profs.Herbalism and me.profs.Cooking and me.profs.Alchemy.skill == 300, "professions from skill lines")
Fire("TRADE_SKILL_SHOW")
RunTimers()
assert(me.profs.Alchemy.recipes[17635].item == 17636, "scan read recipes")
assert(not me.profs.Alchemy.recipes[999], "unlearned skipped")
assert(#me.profs.Alchemy.recipes[17635].rg == 2 and me.profs.Alchemy.recipes[17635].rg[1][2] == 30, "reagents read")
assert(me.cds[17187] and me.cds[17187].ready == NOW + 7200, "scan read cooldown")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 17187)
RunTimers()
Fire("PLAYER_GUILD_UPDATE")
RunTimers()

-- window, all tabs
SlashCmdList.SHINGLE("")
ns.UI.Refresh()
SlashCmdList.SHINGLE("guild")
SlashCmdList.SHINGLE("settings")
ns.UI.Toggle("sign", "Alchemy")
ns.UI.ShowCopy()
ns.UI.FillCopy()
-- the recipe list initializer runs against rows, and the row buttons work
ns.UI.Toggle("sign", "Alchemy")
local list = ns.UI._sign.list
local view, data = rawget(list, "_view"), rawget(list, "_dp")
assert(data and #data == 3, "three learned alchemy recipes listed, got " .. tostring(data and #data))
local row = Mock()
for _, d in ipairs(data) do view.init(row, d) end
view.init(row, data[1])
row.list.GetChecked = function() return true end
rawget(row.list, "_s_OnClick")(row.list)
assert(me.offers[data[1].id] and me.offers[data[1].id].star, "post tick saves")
Fire("ITEM_DATA_LOAD_RESULT", 17636, true)
Fire("SPELL_DATA_LOAD_RESULT", 17635, true)
rawget(row.mats, "_s_OnClick")(row.mats)
assert(me.offers[data[1].id].mats == "own", "mats click cycles")
row.g:SetText("12")
rawget(row.g, "_s_OnEditFocusGained")(row.g)
rawget(row.g, "_h_OnEditFocusGained")(row.g)
row.g:SetText("14")
rawget(row.g, "_s_OnEditFocusLost")(row.g)
assert(me.offers[data[1].id].g == "14", "guild price saved")
view.reset(row)
ns.UI.Toggle("guild")
ns.UI._guild.search:SetText("flask")
ns.UI.RefreshGuild()
local gv, gd = rawget(ns.UI._guild.list, "_view"), rawget(ns.UI._guild.list, "_dp")
assert(gd and #gd >= 1, "guild search finds own recipes")
for _, d in ipairs(gd) do gv.init(Mock(), d) end
ns.UI.guildKey = "Shadow Cabinet"
ns.UI.RefreshGuildDetail()
SlashCmdList.SHINGLE("post")
SlashCmdList.SHINGLE("ask flask")
SlashCmdList.SHINGLE("cd")
SlashCmdList.SHINGLE("test")
SlashCmdList.SHINGLE("scan")
SlashCmdList.SHINGLE("help")
SlashCmdList.SHINGLE("save")
assert(RELOADED, "save reloads")
-- tooltip line
local tip = Mock()
local added
tip.AddLine = function(_, line) added = line end
GameTooltip = tip
TOOLTIP_HOOK(tip, { id = 17636 })
assert(added and added:find("Shadow Cabinet"), "tooltip line")
-- chat card
Fire("CHAT_MSG_WHISPER", "!craft flask", "Kael Dawn")
assert(#ns.Chat.queue >= 1, "card queued")
Fire("PLAYER_REGEN_DISABLED")
Fire("PLAYER_REGEN_ENABLED")
Fire("PLAYER_LOGOUT")

for _, line in ipairs(printed) do
  if line:find("error") then realPrint("ADDON ERROR: " .. line); os.exit(1) end
end
realPrint("smoke test ok (" .. #printed .. " lines printed)")
for _, l in ipairs(printed) do realPrint("  " .. l) end
