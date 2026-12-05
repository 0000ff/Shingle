-- Shingle: start-up, events and slash commands.
local ADDON, ns = ...
ns = ns or _G.ShingleNS

local ev = CreateFrame("Frame")
local H = {}

local scanTimer
local function ScanSoon(delay)
  if scanTimer then scanTimer:Cancel() end
  scanTimer = C_Timer.NewTimer(delay or 0.5, function()
    scanTimer = nil
    ns.ScanOpenProfession()
  end)
end

function H.ADDON_LOADED(name)
  if name == "Blizzard_Professions" and ns.db then ns.UI.HookProfessionFrame() end
  if name ~= ADDON then return end
  ns.InitDB()
  ns.Comm.Init()
  ns.Tooltip.Init()
  if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Blizzard_Professions") then ns.UI.HookProfessionFrame() end
end

function H.PLAYER_LOGIN()
  ns.Me()
  ns.UpdateIdentity()
  ns.UpdateProfessions()
  ns.Fire("changed", ns.Me(), "login")
  C_Timer.After(4, ns.RefreshCooldowns)
  -- refresh details (effects, reagent names) of the recipes you list on Discord
  C_Timer.After(6, function() ns.Items.EnsureAll() end)
  -- say hello to guildmates once things have settled
  C_Timer.After(12 + math.random() * 8, function() ns.Comm.Hello() end)
end

function H.PLAYER_LEVEL_UP() ns.UpdateIdentity() end
function H.PLAYER_GUILD_UPDATE()
  local me = ns.Me()
  local before = me and me.guild
  ns.UpdateIdentity()
  -- guild info often arrives after login: say hello once it does
  if me and me.guild and me.guild ~= before then
    C_Timer.After(5, function() ns.Comm.Hello() end)
  end
end
function H.SKILL_LINES_CHANGED() ns.UpdateProfessions() end

function H.TRADE_SKILL_SHOW()
  ns.UI.HookProfessionFrame()
  ScanSoon(0.5)
end
function H.TRADE_SKILL_LIST_UPDATE() ScanSoon(0.8) end
function H.TRADE_SKILL_DATA_SOURCE_CHANGED() ScanSoon(0.5) end
function H.NEW_RECIPE_LEARNED() ScanSoon(1) end

function H.UNIT_SPELLCAST_SUCCEEDED(unit, _, spellID)
  if unit == "player" then ns.OnSpellCast(spellID) end
end

function H.PLAYER_LOGOUT()
  -- last refresh so the companion app sees current cooldowns and headings
  pcall(ns.UpdateIdentity)
  pcall(ns.RefreshCooldowns)
  ns.StampAllGroups()
end

function H.CHAT_MSG_ADDON(...) ns.Comm.OnMessage(...) end
function H.ITEM_DATA_LOAD_RESULT(itemID, success) ns.Items.OnItemLoaded(itemID, success) end
function H.GET_ITEM_INFO_RECEIVED(itemID, success) ns.Items.OnItemLoaded(itemID, success) end
function H.SPELL_DATA_LOAD_RESULT(spellID, success) ns.Items.OnSpellLoaded(spellID, success) end

for _, e in ipairs(ns.Chat.EVENTS) do
  H[e] = function(...) ns.Chat.OnEvent(e, ...) end
end

ev:SetScript("OnEvent", function(_, event, ...)
  local h = H[event]
  if not h then return end
  local ok, err = pcall(h, ...)
  if not ok then ns.Print("error in " .. event .. ": " .. tostring(err)) end
end)
for e in pairs(H) do
  if e == "UNIT_SPELLCAST_SUCCEEDED" then
    pcall(ev.RegisterUnitEvent, ev, e, "player")
  else
    pcall(ev.RegisterEvent, ev, e)
  end
end

------------------------------------------------------------------------------
-- Slash commands and the addon compartment
------------------------------------------------------------------------------
local function Help()
  ns.Print("commands:")
  print("  /shingle  - open or close the window")
  print("  /shingle guild  - guildmates' signs")
  print("  /shingle post  - post your sign to guild chat (one click to send)")
  print("  /shingle ask <question>  - preview the answer to \"" .. (ns.db.opts.trigger or "!craft") .. " <question>\"")
  print("  /shingle cd  - your cooldowns")
  print("  /shingle save  - save now for the Discord companion (reloads UI)")
end

SLASH_SHINGLE1 = "/shingle"
SlashCmdList.SHINGLE = function(msg)
  if not ns.db then return end
  local cmd, rest = ns.Trim(msg):match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "" then ns.UI.Toggle()
  elseif cmd == "guild" then ns.UI.Toggle("guild")
  elseif cmd == "settings" or cmd == "options" then ns.UI.Toggle("settings")
  elseif cmd == "post" then
    local c, key = ns.Me()
    local line = c and ns.GuildPostLine(c, key)
    if line then ns.Chat.Post(line) else ns.Print("open a profession first so there's something to post.") end
  elseif cmd == "ask" then
    ns.Print("guildmate gets: " .. ns.BuildReply(rest, "guild"))
    ns.Print("anyone else gets: " .. ns.BuildReply(rest, "public"))
  elseif cmd == "cd" or cmd == "cooldowns" then
    ns.Print(ns.CooldownReply(ns.SignChars(true)))
  elseif cmd == "save" or cmd == "publish" then ReloadUI()
  elseif cmd == "test" then ns.Chat.Test(rest ~= "" and rest or ((ns.db.opts.trigger or "!craft") .. " " .. "flask"))
  elseif cmd == "scan" then
    if ns.ScanOpenProfession() then ns.Print("read " .. (ns.OpenProfessionName() or "profession")) else ns.Print("open one of your professions first.") end
  else Help() end
end

function Shingle_OnCompartmentClick() ns.UI.Toggle() end
function Shingle_OnCompartmentEnter(_, button)
  GameTooltip:SetOwner(button or UIParent, "ANCHOR_LEFT")
  GameTooltip:SetText("Shingle")
  GameTooltip:AddLine("Your crafting sign: prices, cooldowns, Discord.", 1, 1, 1)
  GameTooltip:Show()
end
function Shingle_OnCompartmentLeave() GameTooltip_Hide() end
