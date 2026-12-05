-- Shingle: type "!r" in the chat box and shift-click one of your recipes, and
-- the box becomes a rundown of what it takes: materials, your price, any
-- cooldown and a link to it in your shop. You read it, then press Enter to
-- send it yourself (Forever doesn't let addons send chat on their own).
local ADDON, ns = ...
ns = ns or _G.ShingleNS

local MAX = 255 -- the longest a chat message can be
local TRIGGER = "^%s*![rR]"

-- The recipe a link points at: an item it makes, or the recipe itself.
local function FindRecipe(kind, id)
  local c = ns.Me()
  if not (c and id) then return nil end
  for prof, p in pairs(c.profs) do
    for rid, e in pairs(p.recipes or {}) do
      if ((kind == "enchant" or kind == "spell") and rid == id) or (kind == "item" and e.item == id) then
        return rid, e, prof
      end
    end
  end
end

local function ItemName(id)
  local it = ns.db.items[id]
  local name = it and it.n
  if not name and C_Item and C_Item.GetItemNameByID then name = ns.Str(C_Item.GetItemNameByID(id)) end
  return name or ("item " .. id)
end

function ns.CooldownText(cd)
  if type(cd) ~= "number" then return cd and "has a cooldown" or nil end
  local h = math.floor(cd / 3600 + 0.5)
  if h >= 24 and h % 24 == 0 then return (h / 24) .. " day cooldown" end
  if h >= 1 then return h .. " hour cooldown" end
  return math.max(1, math.floor(cd / 60 + 0.5)) .. " min cooldown"
end

-- "[Flask of the Titans]: 30 Gromsblood, 10 Stonescale Oil, 1 Black Lotus
--  (15g, mats included) 0000ff.github.io/Shingle/apothecary/#Alchemy/17635"
function ns.Rundown(link, kind, id)
  local rid, e, prof = FindRecipe(kind, id)
  if not rid then return nil end
  local c = ns.Me()
  local mats = {}
  for _, rg in ipairs(e.rg or {}) do mats[#mats + 1] = rg[2] .. " " .. ItemName(rg[1]) end
  local msg = link .. ": " .. (#mats > 0 and table.concat(mats, ", ") or "materials not read yet")

  local extra = {}
  local o = c.prices[rid]
  if o then
    local price = o.price:match("^%d+%.?%d*$") and (o.price .. "g") or o.price
    extra[#extra + 1] = price .. (o.incl and ", mats included" or "")
  end
  extra[#extra + 1] = ns.CooldownText(e.cd)
  if #extra > 0 then msg = msg .. " (" .. table.concat(extra, "; ") .. ")" end

  local url = ns.Trim(c.shop.link):gsub("/+$", "/")
  if url ~= "" then
    local withLink = msg .. " " .. url .. "#" .. prof:gsub(" ", "%%20") .. "/" .. rid
    if #withLink <= MAX then msg = withLink end
  end
  if #msg > MAX then msg = msg:sub(1, MAX - 3) .. "..." end
  return msg
end

local busy, lastMiss
local function OnTextChanged(box)
  if busy then return end
  local text = box:GetText()
  if type(text) ~= "string" or (issecretvalue and issecretvalue(text)) or not text:find(TRIGGER) then return end
  local kind, id = text:match("|H(%a+):(%d+)")
  if not kind then return end
  local link = text:match("(|c[^|]*|H.-|h.-|h|r)") or text:match("(|H.-|h.-|h)")
  local msg = link and ns.Rundown(link, kind, tonumber(id))
  if not msg then
    if link ~= lastMiss then
      lastMiss = link
      ns.Print("that isn't one of your recipes. (If it is, open the profession once so Shingle can read it.)")
    end
    return
  end
  lastMiss = nil
  busy = true
  box:SetText(msg)
  if box.SetCursorPosition then box:SetCursorPosition(#msg) end
  busy = false
end

local hooked = {}
local function Hook(box)
  if box and box.HookScript and not hooked[box] then
    hooked[box] = true
    box:HookScript("OnTextChanged", OnTextChanged)
  end
end

local function HookAll()
  for i = 1, (NUM_CHAT_WINDOWS or 10) do Hook(_G["ChatFrame" .. i .. "EditBox"]) end
  for _, name in ipairs(CHAT_FRAMES or {}) do
    local f = _G[name]
    Hook(_G[name .. "EditBox"] or (f and f.editBox))
  end
end

function ns.HookChat()
  HookAll()
  -- whisper tabs get chat boxes of their own
  if type(FCF_OpenTemporaryWindow) == "function" then hooksecurefunc("FCF_OpenTemporaryWindow", HookAll) end
end
