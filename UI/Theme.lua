local addonName, ns = ...

-- The one place that knows about looks. Windows are built from the game's own templates and handed to Theme.Add, which
-- paints them the way the player's UI does: EllesmereUI, then ElvUI, then the addon's own "Bottle smoke".
-- No other file sets a font on anything, or a color or texture on a native part.
local Theme = {}
ns.Theme = Theme

local OWN = {
  frame = { 0x24 / 255, 0x31 / 255, 0x2b / 255 }, -- one step lighter than the wells that hold the data
  well = { 0x10 / 255, 0x16 / 255, 0x13 / 255 },
  edge = { 0x5d / 255, 0x7a / 255, 0x66 / 255 },
  text = { 0xe8 / 255, 0xe9 / 255, 0xda / 255 },
  dim = { 0x9d / 255, 0xac / 255, 0x9f / 255 },
  faint = { 0x6b / 255, 0x78 / 255, 0x6e / 255 }, -- switched off
  accent = { 0xdd / 255, 0xc0 / 255, 0x7a / 255 },
  button = { 0x33 / 255, 0x45 / 255, 0x3c / 255 },
}
local SIZES = { title = 16, body = 12, small = 10 }
local ALPHABETS = { "roman", "russian", "korean", "simplifiedchinese", "traditionalchinese" }

local provider                                 -- nil until decided, then "ellesmere", "elvui" or "own"
local skin                                     -- EllesmereUI's skinning calls, once it has handed them over
local elv, elvSkins                            -- ElvUI's engine and its Skins module
local queue = {}                               -- widgets added before the provider is known
local listeners = {}
local texts = setmetatable({}, { __mode = "k" })  -- font string -> { role =, color =, set = the color last put on it }
local labels = setmetatable({}, { __mode = "k" }) -- button -> { role =, color =, hover =, disabled = }

-- Runs a call into another addon. An error in it is reported and never breaks our window.
local function guarded(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then geterrorhandler()(err) end
end

local reported = {}

-- Asks another addon for a value. An error in it is reported once, and then there is no answer.
local function ask(fn)
  if type(fn) ~= "function" then return end
  local ok, a, b, c = pcall(fn)
  if ok then return a, b, c end
  if not reported[fn] then
    reported[fn] = true
    geterrorhandler()(a)
  end
end

-- ---------------------------------------------------------------- colors

-- A color table from another addon, written { r, g, b } or { r =, g =, b = }.
local function rgb(c, fallback)
  if type(c) ~= "table" then return fallback[1], fallback[2], fallback[3] end
  return c.r or c[1] or fallback[1], c.g or c[2] or fallback[2], c.b or c[3] or fallback[3]
end

-- EllesmereUI hands out its accent and panel colors only, so its edge is a plain gray.
local ELLESMERE_COLORS = { text = { 1, 1, 1 }, dim = { 0.65, 0.65, 0.65 }, faint = { 0.45, 0.45, 0.45 },
  edge = { 0.25, 0.25, 0.25 } }
local ELV_COLORS = { text = { 1, 1, 1 }, dim = { 0.65, 0.65, 0.65 }, faint = { 0.45, 0.45, 0.45 } }
local ELV_MEDIA = { accent = "rgbvaluecolor", frame = "backdropfadecolor", well = "backdropcolor",
  button = "backdropcolor", edge = "bordercolor" }

-- Color(color) -> r, g, b. A color is a role (frame well edge text dim faint accent button) or a fixed { r, g, b }. Ask
-- each time: the player can change a role.
function Theme.Color(color)
  if type(color) == "table" then return color[1], color[2], color[3] end
  local own = assert(OWN[color], color)
  if provider == "ellesmere" then
    local fixed = ELLESMERE_COLORS[color]
    if fixed then return fixed[1], fixed[2], fixed[3] end
    local r, g, b = ask(skin[color == "accent" and "GetAccentColor" or "GetPanelColor"])
    if type(r) == "number" and type(g) == "number" and type(b) == "number" then return r, g, b end
  elseif provider == "elvui" then
    local fixed = ELV_COLORS[color]
    if fixed then return fixed[1], fixed[2], fixed[3] end
    return rgb(elv.media and elv.media[ELV_MEDIA[color]], own)
  end
  return own[1], own[2], own[3]
end

-- ---------------------------------------------------------------- fonts

-- The player's global font in their UI: file, outline. nil means the game's own.
local function hostFont()
  local file, flags
  if provider == "ellesmere" then
    file, flags = ask(skin.GetFont)
  elseif provider == "elvui" then
    file = elv.media and elv.media.normFont
  end
  if type(file) == "string" then return file, type(flags) == "string" and flags or "" end
end

-- Other alphabets keep the game's own files: a Latin font would draw a Korean player's name as empty boxes.
local function makeFamily(role, file, flags)
  local members = {}
  local _, latinHeight = GameFontHighlight:GetFontObjectForAlphabet("roman"):GetFont()
  for i, alphabet in ipairs(ALPHABETS) do
    local gameFile, height, gameFlags = GameFontHighlight:GetFontObjectForAlphabet(alphabet):GetFont()
    local useHost = file and alphabet == "roman"
    members[i] = { alphabet = alphabet, file = useHost and file or gameFile,
      height = SIZES[role] * height / latinHeight, flags = useHost and flags or gameFlags or "" }
  end
  return members
end

local families = {} -- "role|color|file|flags" -> font object, or false when the client refused it
local made = 0

local function family(role, color, file, flags)
  local name = type(color) == "table" and table.concat(color, ",") or color
  local key = table.concat({ role, name, file or "", flags or "" }, "|")
  if families[key] == nil then
    made = made + 1
    local ok, object = pcall(function()
      return CreateFontFamily(addonName .. "Font" .. made, makeFamily(role, file, flags))
    end)
    families[key] = ok and object or false
  end
  return families[key]
end

local GAME_FONTS = { title = "GameFontHighlightLarge", body = "GameFontHighlight", small = "GameFontHighlightSmall" }
local probe
local loadable = {} -- font file -> can the client load it

local function loads(file)
  if loadable[file] == nil then
    probe = probe or UIParent:CreateFontString()
    local ok, loaded = pcall(probe.SetFont, probe, file, 12, "")
    loadable[file] = ok and loaded and true or false
  end
  return loadable[file]
end

-- Font(role, color) -> font object. Roles: title body small. Falls back to the game's font when the player's font
-- cannot load, and to a stock font object when the client cannot build a family at all.
function Theme.Font(role, color)
  color = color or "text"
  local file, flags = hostFont()
  if file and not loads(file) then file, flags = nil, nil end
  local object = family(role, color, file, flags) or (file and family(role, color)) or nil
  if not object then return _G[GAME_FONTS[role]] end
  object:SetTextColor(Theme.Color(color))
  return object
end

-- A color somebody else has put on the string since (a class color, say) is kept: only ours follows the theme.
local function applyText(fs, t)
  local r, g, b, a = fs:GetTextColor()
  local set = t.set
  local kept = set and not (r == set[1] and g == set[2] and b == set[3])
  local side = fs:GetJustifyH() -- a font object has a side of its own
  fs:SetFontObject(Theme.Font(t.role, t.color))
  fs:SetJustifyH(side)
  if kept then
    fs:SetTextColor(r, g, b, a)
  else
    fs:SetTextColor(Theme.Color(t.color))
    t.set = { fs:GetTextColor() }
  end
end

-- Text(fontString, role, color): the player's font and our color, kept up to date. Never call SetFont on a string
-- that has been through here: that pins the font and later changes no longer reach it.
function Theme.Text(fs, role, color)
  texts[fs] = { role = role, color = color or "text" }
  applyText(fs, texts[fs])
end

-- Recolor(fontString, color): another color for a string that has been through Text. Cheap enough for a list's rows.
function Theme.Recolor(fs, color)
  local t = texts[fs]
  t.color = color
  fs:SetTextColor(Theme.Color(color))
  t.set = { fs:GetTextColor() }
end

-- A button changes its label's font with its state, so it is told all three.
local function applyLabel(button, t)
  button:SetNormalFontObject(Theme.Font(t.role, t.color))
  button:SetHighlightFontObject(Theme.Font(t.role, t.hover))
  button:SetDisabledFontObject(Theme.Font(t.role, t.disabled))
end

-- Label(button, role, color, hover, disabled): the label's size and colors. Left out, they are text, accent and dim.
function Theme.Label(button, role, color, hover, disabled)
  labels[button] = { role = role, color = color or "text", hover = hover or "accent", disabled = disabled or "dim" }
  applyLabel(button, labels[button])
end

-- ---------------------------------------------------------------- our own look

local function fade(...)
  for i = 1, select("#", ...) do
    local region = select(i, ...)
    if region then region:SetAlpha(0) end -- faded, not hidden: the game shows and hides these parts itself
  end
end

local function tint(texture, color)
  if not texture then return end
  texture:SetDesaturated(true)
  texture:SetVertexColor(Theme.Color(color))
end

-- A window and its inset share one frame level, so the sublevel keeps the inset's fill on top of the window's.
local function fill(frame, color, sublevel)
  local t = frame:CreateTexture(nil, "BACKGROUND", nil, sublevel or 0)
  t:SetAllPoints(frame)
  t:SetColorTexture(Theme.Color(color))
  return t
end

local thin = setmetatable({}, { __mode = "k" }) -- texture -> { side =, size = }

local function fit(texture, line)
  texture[line.side](texture, PixelUtil.GetNearestPixelSize(line.size, texture:GetEffectiveScale(), 1))
end

-- Thin(texture, side, size): gives a line its thickness in whole screen pixels. side is "SetHeight" or "SetWidth". One
-- unit is rarely one pixel, and a line of 1.2 pixels is drawn one thick in some places and two in others.
function Theme.Thin(texture, side, size)
  thin[texture] = { side = side, size = size }
  fit(texture, thin[texture])
end

-- Run when a window opens: the player can have changed the scale of their UI since its lines were made.
function Theme.FitLines()
  for texture, line in pairs(thin) do fit(texture, line) end
end

local SIDES = { { "TOPLEFT", "TOPRIGHT", "SetHeight" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "SetHeight" },
  { "TOPLEFT", "BOTTOMLEFT", "SetWidth" }, { "TOPRIGHT", "BOTTOMRIGHT", "SetWidth" } }

-- Outline(frame) -> four textures, one pixel wide, along the frame's edges. They have no color yet.
function Theme.Outline(frame)
  local lines = {}
  for i, side in ipairs(SIDES) do
    local t = frame:CreateTexture(nil, "BORDER")
    t:SetPoint(side[1], frame, side[1], 0, 0)
    t:SetPoint(side[2], frame, side[2], 0, 0)
    Theme.Thin(t, side[3], 1)
    lines[i] = t
  end
  return lines
end

local function outline(frame, color)
  for _, t in ipairs(Theme.Outline(frame)) do t:SetColorTexture(Theme.Color(color)) end
end

local OwnPaint = {}

function OwnPaint.window(f)
  fade(f.NineSlice, f.Bg, f.TopTileStreaks, f.PortraitContainer)
  fill(f, "frame", -8)
  outline(f, "edge")
end

function OwnPaint.inset(f)
  fade(f.NineSlice, f.Bg)
  fill(f, "well", -7)
end

function OwnPaint.panel(f)
  fill(f, "frame", -8)
  outline(f, "edge")
end

function OwnPaint.button(b)
  fade(b.Left, b.Middle, b.Right)
  fill(b, "button")
end

function OwnPaint.close(b)
  tint(b:GetNormalTexture(), "text")
end

function OwnPaint.editbox(e)
  fade(e.Left, e.Middle, e.Right)
  fill(e, "well")
  outline(e, "edge")
end

function OwnPaint.checkbox(c)
  tint(c:GetNormalTexture(), "dim")
  tint(c:GetCheckedTexture(), "accent")
end

function OwnPaint.scrollbar(s)
  local track = s.Track
  if not track then return end
  tint(track.Begin, "button") tint(track.Middle, "button") tint(track.End, "button")
  local thumb = track.Thumb
  if thumb then tint(thumb.Begin, "dim") tint(thumb.Middle, "dim") tint(thumb.End, "dim") end
end

-- ---------------------------------------------------------------- the host UIs

-- EllesmereUI's published Skinning API: its documentation is docs/SKINNING_API.md in its repository.
local ELLESMERE = { window = "Shell", panel = "Panel", inset = "Inset", button = "Button", close = "CloseButton",
  editbox = "EditBox", checkbox = "Checkbox", scrollbar = "ScrollBar" }

-- ElvUI has no published API. These names come from openly licensed addons; each is used only if it is there.
local ELVUI = { window = { "HandlePortraitFrame", "HandleFrame" }, panel = { "HandleFrame" },
  button = { "HandleButton" }, close = { "HandleCloseButton" }, editbox = { "HandleEditBox" },
  checkbox = { "HandleCheckBox" }, scrollbar = { "HandleTrimScrollBar", "HandleScrollBar" } }

local function paint(kind, object)
  if provider == "ellesmere" then
    local fn = skin[ELLESMERE[kind]]
    if type(fn) == "function" then guarded(fn, object) end
  elseif provider == "elvui" then
    if kind == "inset" then return fade(object.NineSlice, object.Bg) end
    for _, name in ipairs(ELVUI[kind]) do
      if type(elvSkins[name]) == "function" then return guarded(elvSkins[name], elvSkins, object) end
    end
  else
    OwnPaint[kind](object)
  end
end

local function dress(kind, object)
  paint(kind, object)
  if kind == "window" and object.CloseButton then paint("close", object.CloseButton) end
end

-- Add(kind, object): paint a widget the addon made from a native template. Once per widget, at any time.
-- Kinds: window panel inset button close editbox checkbox scrollbar. A window brings its close button along; its Inset is
-- added on its own. Text is separate: Theme.Text for a string, Theme.Label for a button.
function Theme.Add(kind, object)
  assert(OwnPaint[kind], kind)
  if provider then dress(kind, object) else queue[#queue + 1] = { kind, object } end
end

-- OnChange(fn): runs when the look has been decided, and after the player changes their UI's font or colors. For art
-- drawn by hand.
function Theme.OnChange(fn) listeners[#listeners + 1] = fn end

local function refresh()
  for fs, t in pairs(texts) do guarded(applyText, fs, t) end
  for button, t in pairs(labels) do guarded(applyLabel, button, t) end
  for _, fn in ipairs(listeners) do guarded(fn) end
end

-- Provider() -> "ellesmere", "elvui", "own", or nil before the first frame after login.
function Theme.Provider() return provider end

local function findElvUI()
  if type(ElvUI) ~= "table" then return end
  local E = unpack(ElvUI)
  if type(E) ~= "table" or type(E.GetModule) ~= "function" then return end
  local ok, S = pcall(E.GetModule, E, "Skins")
  if ok and type(S) == "table" then return E, S end
end

local function decide(choice)
  if choice ~= "own" then
    if skin then
      provider = "ellesmere"
      if skin.OnLooksChanged then guarded(skin.OnLooksChanged, refresh) end
      -- A changed font arrives when EllesmereUI's options close.
      if EllesmereUI.RegisterOnHide then guarded(EllesmereUI.RegisterOnHide, EllesmereUI, refresh) end
    else
      elv, elvSkins = findElvUI()
      if elv then
        provider = "elvui"
        if elv.UpdateMedia then guarded(hooksecurefunc, elv, "UpdateMedia", refresh) end
      end
    end
  end
  provider = provider or "own"
  local waiting = queue
  queue = {}
  for _, w in ipairs(waiting) do dress(w[1], w[2]) end
  refresh() -- what was drawn before the decision has our own colors
end

-- Start(choice): call once at PLAYER_LOGIN. choice is the saved setting: "auto" or "own". The decision waits one frame,
-- so EllesmereUI has had its own PLAYER_LOGIN whichever addon the game called first. A new choice needs a reload.
function Theme.Start(choice)
  C_Timer.After(0, function() decide(choice) end)
end

-- EllesmereUI answers only if the player lets it skin this addon. Registering costs nothing.
if type(EllesmereUI) == "table" and type(EllesmereUI.RegisterSkin) == "function" then
  EllesmereUI.RegisterSkin(addonName, function(S) skin = S end)
end
