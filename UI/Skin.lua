-- Adapted from ForeverSettings/Skin.lua (MIT, (c) 2026 Darth-Pie).
-- The flat look of NeedSense's windows (design spec section 5.9): widgets are drawn from colour textures and four small corner
-- pictures (the Media folder), with no backdrops and no stock templates, so they look the same in every client.
-- Differences from the ForeverSettings original:
--   * namespace: `local _, ns = ...` and the media path is spelled out (Interface/AddOns/NeedSense/Media/);
--   * dropped: the header icon (skin.window puts the title 12 px from the left), the profile* colours, and the builders no
--     NeedSense page uses (skin.rocker, skin.slider);
--   * Escape-to-close uses UISpecialFrames only when it exists, with table.insert instead of the global tinsert;
--   * added: skin.menu (a popup list below an owner button).
local _, ns = ...

local skin = {}
ns.skin = skin

-- Palette A (design section 5.9). The last three are the button states derived from it.
local HEX = {
    fill = "14161b", border = "3a3f4b", divider = "262a33", control = "2f3440", selected = "232850",
    accent = "9a9cff", accentLight = "c9caff", accentDim = "6f72c8", text = "d8dbe3", bright = "eef0f6", dim = "8b90a0",
    warning = "ff9933", danger = "e06060",
    hover = "1b1e28", pressed = "2c3266", textDisabled = "5d6170",
}
local ALPHA = { fill = 0.96 }

skin.COLORS = {}
for name, hex in pairs(HEX) do
    skin.COLORS[name] = { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255,
        ALPHA[name] or 1 }
end

-- r, g, b, a of a palette colour, or nothing for a name the palette does not have.
function skin.color(name)
    local c = skin.COLORS[name]
    if not c then return nil end
    return c[1], c[2], c[3], c[4]
end

local HEADER_HEIGHT = 36
local FONTS = { small = "GameFontHighlightSmall", normal = "GameFontNormal", large = "GameFontNormalLarge" }

-- A line of text in a palette colour, left-aligned; `width` (optional) is where it wraps.
function skin.text(parent, size, colorName, width)
    local fs = parent:CreateFontString(nil, "OVERLAY", FONTS[size] or FONTS.normal)
    fs:SetTextColor(skin.color(colorName or "text"))
    fs:SetJustifyH("LEFT")
    if width then fs:SetWidth(width) end
    return fs
end

-- A one-pixel line across the parent in the divider colour.
function skin.divider(parent, width)
    local line = parent:CreateTexture(nil, "BORDER")
    line:SetColorTexture(skin.color("divider"))
    line:SetHeight(1)
    if width then line:SetWidth(width) end
    return line
end

-- Rounded boxes (owner request 2026-11-02). The straight parts are colour strips; each corner is a small picture from the
-- addon's Media folder (the top-left corner, flipped by texture coordinates for the other three) tinted to the same colour.
-- There are pictures for two radii only, in pixels: the one for controls and the one for windows.
local MEDIA = "Interface/AddOns/NeedSense/Media/"
skin.RADIUS = { control = 4, window = 8 }
local CORNERS = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }
local FLIP = { TOPLEFT = { 0, 1, 0, 1 }, TOPRIGHT = { 1, 0, 0, 1 }, BOTTOMLEFT = { 0, 1, 1, 0 }, BOTTOMRIGHT = { 1, 0, 1, 0 } }

-- A colour strip stretched between two anchors of the frame ({point, x, y} each), with an optional width or height.
local function strip(frame, layer, from, to, width, height)
    local tex = frame:CreateTexture(nil, layer)
    tex:SetPoint(from[1], frame, from[1], from[2], from[3])
    tex:SetPoint(to[1], frame, to[1], to[2], to[3])
    if width then tex:SetWidth(width) end
    if height then tex:SetHeight(height) end
    return tex
end

local function cornerPicture(frame, layer, which, file, radius)
    local tex = frame:CreateTexture(nil, layer)
    tex:SetTexture(file)
    local flip = FLIP[which]
    tex:SetTexCoord(flip[1], flip[2], flip[3], flip[4])
    tex:SetSize(radius, radius)
    tex:SetPoint(which, frame, which, 0, 0)
    return tex
end

-- Textures painted as one: SetColorTexture colours the strips and tints the corner pictures, and remembers the colour.
local function paintSet(strips, pictures)
    local set = {}
    function set:SetColorTexture(r, g, b, a)
        self._color = { r, g, b, a }
        for _, tex in ipairs(strips) do tex:SetColorTexture(r, g, b, a) end
        for _, tex in ipairs(pictures) do tex:SetVertexColor(r, g, b, a) end
    end
    return set
end

-- A rounded fill (under the frame's other textures) and, when `edgeName` is given, a one-pixel rounded edge on top of it, in
-- palette colours.
-- Returns {fill, edge}; each answers SetColorTexture and paints all its pieces, so a widget repaints it like a single texture.
function skin.box(frame, radius, fillName, edgeName)
    local r = radius
    local box = {}
    local fillStrips = {
        strip(frame, "BACKGROUND", { "TOPLEFT", 0, -r }, { "BOTTOMRIGHT", 0, r }),
        strip(frame, "BACKGROUND", { "TOPLEFT", r, 0 }, { "TOPRIGHT", -r, 0 }, nil, r),
        strip(frame, "BACKGROUND", { "BOTTOMLEFT", r, 0 }, { "BOTTOMRIGHT", -r, 0 }, nil, r),
    }
    local fillPictures = {}
    for _, which in ipairs(CORNERS) do
        fillPictures[#fillPictures + 1] = cornerPicture(frame, "BACKGROUND", which, MEDIA .. "fill" .. r .. ".tga", r)
    end
    box.fill = paintSet(fillStrips, fillPictures)
    box.fill:SetColorTexture(skin.color(fillName))
    if edgeName then
        local strips = {
            strip(frame, "BORDER", { "TOPLEFT", r, 0 }, { "TOPRIGHT", -r, 0 }, nil, 1),
            strip(frame, "BORDER", { "BOTTOMLEFT", r, 0 }, { "BOTTOMRIGHT", -r, 0 }, nil, 1),
            strip(frame, "BORDER", { "TOPLEFT", 0, -r }, { "BOTTOMLEFT", 0, r }, 1, nil),
            strip(frame, "BORDER", { "TOPRIGHT", 0, -r }, { "BOTTOMRIGHT", 0, r }, 1, nil),
        }
        local pictures = {}
        for _, which in ipairs(CORNERS) do
            pictures[#pictures + 1] = cornerPicture(frame, "BORDER", which, MEDIA .. "ring" .. r .. ".tga", r)
        end
        box.edge = paintSet(strips, pictures)
        box.edge:SetColorTexture(skin.color(edgeName))
    end
    return box
end

-- A coloured dot: an 8 pixel circle (the rounded box of radius 4 on an 8 pixel frame is four quarter discs). dot:SetColorName(name) repaints it.
function skin.dot(parent, colorName)
    local dot = CreateFrame("Frame", nil, parent)
    dot:SetSize(8, 8)
    dot.box = skin.box(dot, skin.RADIUS.control, colorName or "dim")
    function dot:SetColorName(name) self.box.fill:SetColorTexture(skin.color(name)) end
    return dot
end

-- A button: a flat fill and a one-pixel edge, its label centred both ways on one line. States are painted by colour:
-- normal, hover, pressed, selected, disabled.
local function paint(b)
    local state = b.skinState
    local fill, edge, text = "fill", "control", "text"
    if not b:IsEnabled() then
        text = "textDisabled"
        if state.selected then fill, text = "selected", "dim" end      -- a read-only page still shows what the game has
    elseif state.pressed then
        fill, edge = "pressed", "accent"
    elseif state.selected then
        fill, edge, text = "selected", "accent", "bright"
    elseif state.hover then
        fill = "hover"
    end
    b.bg:SetColorTexture(skin.color(fill))
    for _, tex in ipairs(b.edges) do tex:SetColorTexture(skin.color(edge)) end
    b.label:SetTextColor(skin.color(text))
end

function skin.button(parent, text, width, height)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height or 24)
    b.skinState = { hover = false, pressed = false, selected = false }
    local box = skin.box(b, skin.RADIUS.control, "fill", "control")
    b.bg, b.edges = box.fill, { box.edge }
    local label = b:CreateFontString(nil, "OVERLAY", FONTS.small)
    label:SetPoint("CENTER", b, "CENTER", 0, 0)
    label:SetWidth(width - 8)
    label:SetJustifyH("CENTER")
    label:SetJustifyV("MIDDLE")
    label:SetWordWrap(false)
    b.label = label
    b:SetFontString(label)
    b:SetText(text)
    b:SetScript("OnEnter", function(self) self.skinState.hover = true paint(self) end)
    b:SetScript("OnLeave", function(self) self.skinState.hover = false paint(self) end)
    b:SetScript("OnMouseDown", function(self) self.skinState.pressed = true paint(self) end)
    b:SetScript("OnMouseUp", function(self) self.skinState.pressed = false paint(self) end)
    local setEnabled = b.SetEnabled
    function b:SetEnabled(on)
        setEnabled(self, on)
        paint(self)
    end
    function b:SetSelected(on)
        self.skinState.selected = on and true or false
        paint(self)
    end
    function b:SetLabel(label2) self:SetText(label2) end
    paint(b)
    return b
end

-- A row of the page list: no edge, its label at the left; the selected row has the selected fill and a two pixel accent bar; a
-- disabled row (a test running) shows its label in the disabled colour and does not light up.
local function paintRow(row)
    local state = row.skinState
    local fillName, alpha, text = "fill", 0, "text"
    if row.IsEnabled and not row:IsEnabled() then
        if state.selected then fillName, alpha = "selected", 1 end
        text = "textDisabled"
    elseif state.pressed then
        fillName, alpha = "pressed", 1
    elseif state.selected then
        fillName, alpha, text = "selected", 1, "accentLight"
    elseif state.hover then
        fillName, alpha = "hover", 1
    end
    local r, g, b = skin.color(fillName)
    row.bg:SetColorTexture(r, g, b, alpha)
    if state.selected then row.bar:Show() else row.bar:Hide() end
    row.label:SetTextColor(skin.color(text))
end

local BAR_INSET = skin.RADIUS.control + 1

function skin.navItem(parent, text, width, height)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(width, height)
    row.navItem = true
    row.skinState = { hover = false, pressed = false, selected = false }
    row.bg = skin.box(row, skin.RADIUS.control, "fill").fill
    row.bar = row:CreateTexture(nil, "ARTWORK")
    row.bar:SetColorTexture(skin.color("accent"))
    row.bar:SetWidth(2)
    row.bar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -BAR_INSET)           -- clear of the rounded corners
    row.bar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, BAR_INSET)
    local label = row:CreateFontString(nil, "OVERLAY", FONTS.normal)
    label:SetPoint("LEFT", row, "LEFT", 14, 0)
    label:SetWidth(width - 20)
    label:SetJustifyH("LEFT")
    label:SetJustifyV("MIDDLE")
    label:SetWordWrap(false)
    row.label = label
    row:SetFontString(label)
    row:SetText(text)
    row:SetScript("OnEnter", function(self) self.skinState.hover = true paintRow(self) end)
    row:SetScript("OnLeave", function(self) self.skinState.hover = false paintRow(self) end)
    row:SetScript("OnMouseDown", function(self) self.skinState.pressed = true paintRow(self) end)
    row:SetScript("OnMouseUp", function(self) self.skinState.pressed = false paintRow(self) end)
    function row:SetSelected(on)
        self.skinState.selected = on and true or false
        paintRow(self)
    end
    local setEnabled = row.SetEnabled
    function row:SetEnabled(on)
        setEnabled(self, on)
        paintRow(self)
    end
    function row:SetLabel(text2) self:SetText(text2) end
    paintRow(row)
    return row
end

-- A check box: a 16 pixel rounded square with an accent mark when ticked, a dim mark when ticked but disabled, and no hover
-- while disabled.
function skin.check(parent)
    local box = CreateFrame("CheckButton", nil, parent)
    box:SetSize(16, 16)
    local shape = skin.box(box, skin.RADIUS.control, "fill", "control")
    local edges = { shape.edge }
    local function newMark(colorName)
        local mark = box:CreateTexture(nil, "OVERLAY")
        mark:SetColorTexture(skin.color(colorName))
        mark:SetSize(8, 8)
        mark:SetPoint("CENTER", box, "CENTER", 0, 0)
        return mark
    end
    box:SetCheckedTexture(newMark("accent"))
    box:SetDisabledCheckedTexture(newMark("dim"))
    box:SetScript("OnEnter", function(self)
        if self:IsEnabled() then for _, tex in ipairs(edges) do tex:SetColorTexture(skin.color("border")) end end
    end)
    box:SetScript("OnLeave", function() for _, tex in ipairs(edges) do tex:SetColorTexture(skin.color("control")) end end)
    return box
end

-- A scroll area filling `parent`: a plain scroll frame (no stock template) and, at its right, a thin flat bar (`.bar`, with
-- `.bar.track` and `.bar.thumb`). The mouse wheel moves SCROLL_STEP pixels; the bar follows the scroll range the client reports
-- and hides when there is nothing to scroll. Give it a child with SetScrollChild.
local SCROLL_STEP = 40
function skin.scroll(parent)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    scroll:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, -10)
    scroll:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -22, 10)
    local bar = CreateFrame("Slider", nil, parent)
    bar:SetOrientation("VERTICAL")
    bar:SetWidth(6)
    bar:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -8, -10)
    bar:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -8, 10)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    bar.track = bar:CreateTexture(nil, "BACKGROUND")
    bar.track:SetColorTexture(skin.color("control"))
    bar.track:SetWidth(2)
    bar.track:SetPoint("TOP", bar, "TOP", 0, 0)
    bar.track:SetPoint("BOTTOM", bar, "BOTTOM", 0, 0)
    bar.thumb = bar:CreateTexture(nil, "OVERLAY")
    bar.thumb:SetColorTexture(skin.color("accent"))
    bar.thumb:SetSize(6, 40)
    bar:SetThumbTexture(bar.thumb)
    bar:SetScript("OnValueChanged", function(_, value) scroll:SetVerticalScroll(value) end)
    bar:Hide()
    scroll.bar = bar

    local top = 0           -- the scroll range: how far down the text can go
    -- The client clamps a slider's value to its range; it is clamped here too, so the bar and the text never disagree.
    local function moveTo(value)
        value = math.max(0, math.min(top, value))
        bar:SetValue(value)
        scroll:SetVerticalScroll(value)
    end
    scroll.moveTo = moveTo
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta) moveTo((tonumber(bar:GetValue()) or 0) - delta * SCROLL_STEP) end)
    scroll:SetScript("OnScrollRangeChanged", function(self, _, yrange)
        top = math.max(0, tonumber(yrange) or tonumber(self:GetVerticalScrollRange()) or 0)
        bar:SetMinMaxValues(0, top)
        if top > 0 then bar:Show() else bar:Hide() end
        moveTo(tonumber(bar:GetValue()) or 0)
    end)
    bar:SetValue(0)
    return scroll
end

-- A window: a flat fill, a one-pixel border, a header (title, version, close button) that drags it, and `.page`, the area
-- under the header. Escape closes it. Hidden until shown.
function skin.window(name, width, height, title)
    local f = CreateFrame("Frame", name, UIParent)
    f:SetSize(width, height)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f.box = skin.box(f, skin.RADIUS.window, "fill", "border")

    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    header:SetHeight(HEADER_HEIGHT - 1)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() f:StartMoving() end)
    header:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    f.header = header
    f.titleText = skin.text(header, "large", "accent")
    f.titleText:SetPoint("LEFT", header, "LEFT", 12, 0)
    f.titleText:SetText(title or "")
    f.versionText = skin.text(header, "small", "dim")
    f.versionText:SetPoint("BOTTOMLEFT", f.titleText, "BOTTOMRIGHT", 8, 1)
    local line = skin.divider(f)
    line:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -HEADER_HEIGHT)
    line:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -HEADER_HEIGHT)

    f.close = skin.button(header, "x", 24, 24)
    f.close:SetPoint("RIGHT", header, "RIGHT", -8, 0)
    f.close:SetScript("OnClick", function() f:Hide() end)

    f.page = CreateFrame("Frame", nil, f)
    f.page:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -(HEADER_HEIGHT + 1))
    f.page:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)

    if name and UISpecialFrames then
        local listed = false
        for _, listedName in ipairs(UISpecialFrames) do
            if listedName == name then listed = true end
        end
        if not listed then table.insert(UISpecialFrames, name) end
    end
    f:Hide()
    return f
end

-- A popup list: one skin.button per {label=, value=} item, in a box just below `owner`. Picking an item hides the menu and
-- calls onPick(value) (an error in it goes to the error handler). It also closes on Escape (when the client has
-- UISpecialFrames) and on a click anywhere outside: a full-screen invisible button sits behind it. Opening one closes any
-- other skin menu; an empty list opens nothing and returns nil. One menu frame is kept per owner and rebuilt on each call;
-- a reused item button starts without hover or pressed state.
local MENU_ITEM_HEIGHT, MENU_PAD, MENU_MIN_WIDTH = 22, 4, 120
-- Rows that carry an icon, a mark, a hint or a kind (the minimap menu): a divider is short, the text starts after a 14 pixel
-- icon (or a 16 pixel check) slot, and the menu is wide enough for a label and its hint.
local MENU_DIVIDER_HEIGHT, MENU_RICH_WIDTH, MENU_ICON, MENU_TEXT_X, MENU_HINT_WIDTH = 9, 220, 14, 26, 70
local NOT_CLICKABLE = { header = true, label = true, divider = true }
local menus = setmetatable({}, { __mode = "k" })
local openMenu
local menuCount = 0

local function newMenu()
    menuCount = menuCount + 1
    local name = "NeedSenseSkinMenu" .. menuCount
    local catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetFrameLevel(100)
    catcher:SetAllPoints(UIParent)
    catcher:EnableMouse(true)
    local menu = CreateFrame("Frame", name, UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetFrameLevel(101)
    menu:EnableMouse(true)
    menu.box = skin.box(menu, skin.RADIUS.control, "fill", "border")
    menu.catcher = catcher
    menu.buttons = {}       -- pooled clickable rows by slot
    menu.plain = {}         -- pooled header, label and divider rows by slot
    menu.rows = {}          -- the rows of the open menu, top to bottom
    menu.poolSize = 0
    catcher:SetScript("OnClick", function() menu:Hide() end)
    menu:SetScript("OnHide", function(self)
        catcher:Hide()
        if openMenu == self then openMenu = nil end
    end)
    if UISpecialFrames then table.insert(UISpecialFrames, name) end
    menu:Hide()
    catcher:Hide()
    return menu
end

-- The picture, mark and hint of a row (a button or a plain frame). Each is made the first time a row needs it and hidden when
-- the item it now shows has none, so a pooled row never keeps what it showed for another item.
local function setIcon(row, path)
    if not path then
        if row.icon then row.icon:Hide() end
        return
    end
    if not row.icon then
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(MENU_ICON, MENU_ICON)
        row.icon:SetPoint("LEFT", row, "LEFT", 7, 0)
    end
    row.icon:SetTexture(path)
    row.icon:Show()
end

-- A check box (skin.check, never clicked itself) or a dot, in the slot an icon would take; unchecked, nothing shows.
local function setMark(row, kind, checked)
    if row.markCheck then row.markCheck:Hide() end
    if row.markDot then row.markDot:Hide() end
    row.mark = nil
    local mark
    if kind == "check" then
        if not row.markCheck then
            row.markCheck = skin.check(row)
            row.markCheck:EnableMouse(false)
            row.markCheck:SetPoint("LEFT", row, "LEFT", 6, 0)
        end
        mark = row.markCheck
        mark:SetChecked(checked and true or false)
    elseif kind == "radio" then
        if not row.markDot then
            row.markDot = skin.dot(row, "accent")
            row.markDot:SetPoint("LEFT", row, "LEFT", 10, 0)
        end
        mark = row.markDot
    else
        return
    end
    row.mark = mark
    if checked then mark:Show() else mark:Hide() end
end

local function setHint(row, text)
    if not text then
        if row.hint then row.hint:Hide() end
        return
    end
    if not row.hint then
        row.hint = skin.text(row, "small", "dim")
        row.hint:SetJustifyH("RIGHT")
        row.hint:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    end
    row.hint:SetText(text)
    row.hint:Show()
end

-- A button row: today's centred label for a plain item, a left-aligned one after the icon or mark slot for the rest.
local function fillButton(b, item, width, rich)
    b:SetSize(width, MENU_ITEM_HEIGHT)
    b:SetText(item.label)
    b.label:ClearAllPoints()
    if rich then
        b.label:SetPoint("LEFT", b, "LEFT", MENU_TEXT_X, 0)
        b.label:SetWidth(width - MENU_TEXT_X - (item.hint and MENU_HINT_WIDTH or 8))
        b.label:SetJustifyH("LEFT")
    else
        b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
        b.label:SetWidth(width - 8)
        b.label:SetJustifyH("CENTER")
    end
    -- hidden under the mouse last time, it never got OnLeave / OnMouseUp
    b.skinState.hover, b.skinState.pressed = false, false
    b:SetEnabled(not item.disabled)
    paint(b)
    local isMark = item.kind == "check" or item.kind == "radio"
    setIcon(b, not isMark and item.icon or nil)
    setMark(b, item.kind, item.checked)
    setHint(b, item.hint)
end

-- A header, section label or divider: a plain frame with no click script.
local function fillPlain(p, item, width)
    local kind = item.kind
    p:SetSize(width, kind == "divider" and MENU_DIVIDER_HEIGHT or MENU_ITEM_HEIGHT)
    if kind == "divider" then
        if not p.line then
            p.line = skin.divider(p)
            p.line:SetPoint("LEFT", p, "LEFT", 4, 0)
            p.line:SetPoint("RIGHT", p, "RIGHT", -4, 0)
        end
        p.line:Show()
        if p.label then p.label:Hide() end
        setIcon(p, nil)
        setHint(p, nil)
        return
    end
    if p.line then p.line:Hide() end
    if not p.label then p.label = skin.text(p, "small", "dim") end
    p.label:SetTextColor(skin.color(kind == "header" and "bright" or "dim"))
    p.label:ClearAllPoints()
    local x = item.icon and MENU_TEXT_X or 8
    p.label:SetPoint("LEFT", p, "LEFT", x, 0)
    p.label:SetWidth(width - x - (item.hint and MENU_HINT_WIDTH or 8))
    p.label:SetText(item.label or "")
    p.label:Show()
    setIcon(p, item.icon)
    setHint(p, item.hint)
end

-- anchor: "below" (default) puts the menu's top left corner under the owner's bottom left; "left" puts its top right corner
-- there, so a menu opened from a button at the screen's right edge grows leftwards.
function skin.menu(owner, items, onPick, anchor)
    if openMenu then openMenu:Hide() end
    if not items or #items == 0 then return nil end
    local menu = menus[owner]
    if not menu then
        menu = newMenu()
        menus[owner] = menu
    end
    local rich = false
    local total = 0
    for _, item in ipairs(items) do
        if item.icon or item.hint or item.kind then rich = true end
        total = total + (item.kind == "divider" and MENU_DIVIDER_HEIGHT or MENU_ITEM_HEIGHT)
    end
    local width = math.max(owner:GetWidth() or 0, rich and MENU_RICH_WIDTH or MENU_MIN_WIDTH)
    local rowWidth = width - 2 * MENU_PAD
    menu:SetSize(width, total + 2 * MENU_PAD)
    menu:ClearAllPoints()
    if anchor == "left" then
        menu:SetPoint("TOPRIGHT", owner, "BOTTOMLEFT", 0, -2)
    else
        menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
    end
    local top = MENU_PAD
    for i, item in ipairs(items) do
        local row, other
        if NOT_CLICKABLE[item.kind] then
            row, other = menu.plain[i], menu.buttons[i]
            if not row then
                row = CreateFrame("Frame", nil, menu)
                menu.plain[i] = row
            end
            fillPlain(row, item, rowWidth)
        else
            row, other = menu.buttons[i], menu.plain[i]
            if not row then
                row = skin.button(menu, item.label, rowWidth, MENU_ITEM_HEIGHT)
                menu.buttons[i] = row
            end
            fillButton(row, item, rowWidth, rich)
            local value = item.value
            row:SetScript("OnClick", function()
                menu:Hide()
                if onPick then
                    local ok, err = pcall(onPick, value)
                    if not ok then geterrorhandler()(err) end
                end
            end)
        end
        if other then other:Hide() end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", menu, "TOPLEFT", MENU_PAD, -top)
        row:Show()
        menu.rows[i] = row
        top = top + (item.kind == "divider" and MENU_DIVIDER_HEIGHT or MENU_ITEM_HEIGHT)
    end
    for i = #items + 1, menu.poolSize do
        if menu.buttons[i] then menu.buttons[i]:Hide() end
        if menu.plain[i] then menu.plain[i]:Hide() end
        menu.rows[i] = nil
    end
    menu.poolSize = math.max(menu.poolSize, #items)
    menu.catcher:Show()
    menu:Show()
    openMenu = menu
    return menu
end
