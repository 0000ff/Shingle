-- Shingle: answering "!craft <item>" in whispers and guild chat.
--
-- Forever doesn't let addons send chat by themselves, so Shingle writes the
-- answer and shows it on a small card; one click on Send posts it (the click
-- runs a /r or /g macro, which is the game's own send).
local ADDON, ns = ...
ns = ns or _G.ShingleNS

local Chat = { queue = {}, lastWhisper = nil, recent = {} }
ns.Chat = Chat

-- Macros split lines on newlines and ';', and '|' starts an escape code.
local function Clean(s)
  s = tostring(s or ""):gsub("|", "/"):gsub(";", ","):gsub("[\r\n]+", " ")
  return s
end
Chat.Clean = Clean

------------------------------------------------------------------------------
-- Is the asker in my guild? (guild price or public price)
------------------------------------------------------------------------------
function Chat.IsGuildie(sender, guid)
  if not (IsInGuild and IsInGuild()) then return false end
  guid = ns.Str(guid)
  if guid and IsGuildMember then
    local ok, r = pcall(IsGuildMember, guid)
    if ok and r == true then return true end
  end
  if C_GuildInfo and C_GuildInfo.MemberExistsByName then
    local ok, r = pcall(C_GuildInfo.MemberExistsByName, sender)
    if ok and r == true then return true end
  end
  local n = GetNumGuildMembers and GetNumGuildMembers() or 0
  if ns.IsSecret(n) then return false end
  for i = 1, n do
    local name = GetGuildRosterInfo(i)
    if ns.SameName(name, sender) then return true end
  end
  return false
end

------------------------------------------------------------------------------
-- The reply card
------------------------------------------------------------------------------
local card

local function Macro(req)
  if req.post then return "/g " .. req.text end
  if req.channel == "GUILD" and ns.db.opts.replyInGuild then return "/g " .. req.text end
  if req.channel == "WHISPER" and Chat.lastWhisper and ns.SameName(Chat.lastWhisper, req.sender) then
    return "/r " .. req.text
  end
  return nil -- someone else whispered since: fall back to opening chat
end

local function OpenInChat(req)
  if req.post or (req.channel == "GUILD" and ns.db.opts.replyInGuild) then
    if ChatFrame_OpenChat then ChatFrame_OpenChat("/g " .. req.text) end
    return
  end
  local tell = ChatFrame_SendTell or (ChatFrameUtil and ChatFrameUtil.SendTell)
  if tell then
    pcall(tell, req.sender)
    local getActive = ChatEdit_GetActiveWindow or (ChatFrameUtil and ChatFrameUtil.GetActiveWindow)
    local box = getActive and getActive()
    if box and box.Insert then box:Insert(req.text); return end
  end
  if ChatFrame_OpenChat then ChatFrame_OpenChat("/r " .. req.text) end
end

local function Arm()
  if not card or InCombatLockdown() then return end
  local req = Chat.queue[1]
  local macro = req and Macro(req)
  if macro then
    card.send:SetAttribute("type", "macro")
    card.send:SetAttribute("macrotext", macro:sub(1, 255))
    card.send:SetText((req.post or (req.channel == "GUILD" and ns.db.opts.replyInGuild)) and "Send to guild" or "Send reply")
  else
    card.send:SetAttribute("type", nil)
    card.send:SetAttribute("macrotext", nil)
    card.send:SetText("Open in chat")
  end
end

local function Next()
  table.remove(Chat.queue, 1)
  Chat.Show()
end

local function Build()
  card = CreateFrame("Frame", "ShingleReplyCard", UIParent, "BackdropTemplate")
  card:SetSize(360, 128)
  card:SetFrameStrata("DIALOG")
  card:SetClampedToScreen(true)
  card:SetMovable(true)
  card:EnableMouse(true)
  card:RegisterForDrag("LeftButton")
  card:SetScript("OnDragStart", card.StartMoving)
  card:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    ns.db.opts.cardPos = { p, rp, x, y }
  end)
  local pos = ns.db.opts.cardPos
  if pos then card:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else card:SetPoint("TOP", UIParent, "TOP", 0, -180) end
  if card.SetBackdrop then
    card:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    card:SetBackdropColor(0.09, 0.07, 0.04, 0.95)
    card:SetBackdropBorderColor(0.85, 0.64, 0.25, 1)
  end
  card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  card.title:SetPoint("TOPLEFT", 12, -10)
  card.title:SetPoint("RIGHT", -30, 0)
  card.title:SetJustifyH("LEFT")
  card.count = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  card.count:SetPoint("TOPRIGHT", -30, -12)
  card.body = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.body:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -6)
  card.body:SetPoint("RIGHT", -12, 0)
  card.body:SetJustifyH("LEFT")
  card.body:SetJustifyV("TOP")
  card.body:SetHeight(52)
  card.body:SetWordWrap(true)

  local close = CreateFrame("Button", nil, card, "UIPanelCloseButton")
  close:SetSize(22, 22)
  close:SetPoint("TOPRIGHT", 0, 0)
  close:SetScript("OnClick", function()
    if InCombatLockdown() then return end
    wipe(Chat.queue); card:Hide()
  end)

  -- The click is the hardware event; the macro is the game's own send.
  local send = CreateFrame("Button", "ShingleReplySend", card, "SecureActionButtonTemplate,UIPanelButtonTemplate")
  send:SetSize(120, 22)
  send:SetPoint("BOTTOMLEFT", 10, 10)
  send:RegisterForClicks("AnyUp", "AnyDown")
  send:SetScript("PreClick", function() Arm() end)
  send:SetScript("PostClick", function(self, button, down)
    if down ~= (GetCVarBool and GetCVarBool("ActionButtonUseKeyDown") or false) then return end
    if InCombatLockdown() then return end -- disarmed in combat; nothing was sent
    local req = Chat.queue[1]
    if not req then return end
    if self:GetAttribute("type") ~= "macro" then OpenInChat(req) end
    C_Timer.After(0, Next)
  end)
  card.send = send

  local edit = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
  edit:SetSize(80, 22)
  edit:SetPoint("LEFT", send, "RIGHT", 6, 0)
  edit:SetText("Edit")
  edit:SetScript("OnClick", function()
    local req = Chat.queue[1]
    if req then OpenInChat(req); Next() end
  end)
  edit:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Put the reply in your chat box to change it before sending")
    GameTooltip:Show()
  end)
  edit:SetScript("OnLeave", GameTooltip_Hide)

  local skip = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
  skip:SetSize(70, 22)
  skip:SetPoint("LEFT", edit, "RIGHT", 6, 0)
  skip:SetText("Skip")
  skip:SetScript("OnClick", Next)

  card.combat = card:CreateFontString(nil, "OVERLAY", "GameFontRedSmall")
  card.combat:SetPoint("BOTTOMRIGHT", -12, 14)
  card.combat:SetText("after combat")
  card:Hide()
end

function Chat.Show()
  if not card then Build() end
  -- drop stale questions (5 minutes)
  while Chat.queue[1] and time() - Chat.queue[1].t > 300 do table.remove(Chat.queue, 1) end
  local req = Chat.queue[1]
  if not req then
    if not InCombatLockdown() then card:Hide() end
    return
  end
  if req.post then
    card.title:SetText("Post your sign to guild chat?")
  else
    local where = req.channel == "GUILD" and " in guild" or ""
    card.title:SetText(string.format("|cffffd100%s|r asked%s: |cffffffff%s|r", req.sender, where, Clean(req.raw):sub(1, 60)))
  end
  card.body:SetText(req.text)
  card.count:SetText(#Chat.queue > 1 and string.format("1 of %d", #Chat.queue) or "")
  card.combat:SetShown(InCombatLockdown())
  Arm()
  if not card:IsShown() and not InCombatLockdown() then card:Show() end
end

------------------------------------------------------------------------------
-- Listening
------------------------------------------------------------------------------
local function Ask(text, sender, channel, guid)
  text, sender = ns.Str(text), ns.Str(sender)
  if not (text and sender and ns.db and ns.db.opts.respond) then return end
  if channel == "GUILD" and not ns.db.opts.respondGuild then return end
  local trigger = ns.Trim(ns.db.opts.trigger or "!craft"):lower()
  if trigger == "" then return end
  local lower = ns.Trim(text):lower()
  if lower:sub(1, #trigger) ~= trigger then return end
  local rest = lower:sub(#trigger + 1)
  if rest ~= "" and not rest:find("^%s") then return end -- "!crafty" isn't us
  if ns.SameName(sender, ns.myKey) then return end
  local me = ns.Me()
  if not (me and next(me.profs)) and not ns.db.opts.alts then return end

  -- the same question twice in a row only counts once
  local tag = sender .. "|" .. lower
  if Chat.recent[tag] and time() - Chat.recent[tag] < 15 then return end
  Chat.recent[tag] = time()

  local audience = (channel == "GUILD" or Chat.IsGuildie(sender, guid)) and "guild" or "public"
  local reply = Clean(ns.BuildReply(rest, audience))
  if #Chat.queue >= 6 then table.remove(Chat.queue, 1) end
  table.insert(Chat.queue, { sender = sender, channel = channel, raw = text, text = reply, audience = audience, t = time() })
  if ns.db.opts.sound and PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856, "Master") end
  Chat.Show()
end

function Chat.OnEvent(event, text, sender, ...)
  if event == "CHAT_MSG_WHISPER" then
    local s = ns.Str(sender)
    if s then Chat.lastWhisper = s end
    local guid = select(10, ...)
    Ask(text, sender, "WHISPER", guid)
    if card and card:IsShown() then Arm() end
  elseif event == "CHAT_MSG_BN_WHISPER" then
    Chat.lastWhisper = "\001bnet" -- /r would now go to a friend, not the asker
    if card and card:IsShown() then Arm() end
  elseif event == "CHAT_MSG_GUILD" then
    Ask(text, sender, "GUILD")
  elseif event == "PLAYER_REGEN_DISABLED" then
    -- last chance to touch the secure button: disarm it so a click in combat
    -- can never resend an old answer
    if card then
      card.send:SetAttribute("type", nil)
      card.send:SetAttribute("macrotext", nil)
      card.combat:Show()
    end
  elseif event == "PLAYER_REGEN_ENABLED" then
    if card then card.combat:Hide() end
    if #Chat.queue > 0 then Chat.Show() end
  end
end

Chat.EVENTS = { "CHAT_MSG_WHISPER", "CHAT_MSG_BN_WHISPER", "CHAT_MSG_GUILD", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED" }

-- "Post to guild chat" from the Shingle window: same card, same one-click send.
function Chat.Post(text)
  if not text then return end
  for i = #Chat.queue, 1, -1 do if Chat.queue[i].post then table.remove(Chat.queue, i) end end
  table.insert(Chat.queue, 1, { post = true, channel = "GUILD", sender = "", raw = "", text = Clean(text), t = time() })
  Chat.Show()
end

-- for testing from chat: /shingle test !craft flask
function Chat.Test(text)
  Ask(text, "Test Customer", "WHISPER")
end
