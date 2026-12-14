-- The parts NeedSense's windows are made of. Windows, buttons, text boxes, scroll bars and menus are the game's own templates,
-- painted by UI/Theme.lua the way the player's UI paints its own. What has no template here (the page list and the dividers)
-- is drawn flat in the theme's colours, and follows them when they change.
-- The page list is adapted from ForeverSettings/Skin.lua (MIT, (c) 2026 Darth-Pie).
local _, ns = ...

local Theme = ns.Theme
local skin = {}
ns.skin = skin

-- A colour by name: one of the theme's roles and how strongly it shows, or a fixed colour whose meaning no theme changes.
-- Hover, pressed and selected are see-through, so they work on whatever ground the player's UI has.
local PALETTE = {
    divider = { "faint", 0.5 }, -- not "edge": ElvUI's is black on near black
    accent = { "accent" }, selected = { "accent", 0.18 }, pressed = { "accent", 0.3 },
    text = { "text" }, hover = { "text", 0.08 }, dim = { "dim" }, textDisabled = { "faint" },
    warning = { { 1, 0.6, 0.2 } },
}

-- r, g, b, a of a colour, or nothing for a name there is none for. Ask each time: the theme can change it.
function skin.color(name)
    local c = PALETTE[name]
    if not c then return nil end
    local r, g, b = Theme.Color(c[1])
    return r, g, b, c[2] or 1
end

local painted = setmetatable({}, { __mode = "k" })  -- texture -> colour name
local tinted = setmetatable({}, { __mode = "k" })   -- picture -> colour name

-- Colours a texture by name, and again whenever the theme changes.
function skin.paint(texture, name)
    painted[texture] = name
    texture:SetColorTexture(skin.color(name))
end

-- The same for a white picture, which keeps its shape.
function skin.tint(picture, name)
    tinted[picture] = name
    picture:SetVertexColor(skin.color(name))
end

local SIZES = { small = "small", normal = "body", large = "title" }

-- A line of text in a named colour, left-aligned; `width` (optional) is where it wraps.
function skin.text(parent, size, colorName, width)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    Theme.Text(fs, SIZES[size], PALETTE[colorName or "text"][1])
    fs:SetJustifyH("LEFT")
    if width then fs:SetWidth(width) end
    return fs
end

-- Gives a skin.text another named colour. A colour set with SetTextColor instead (a class colour) is left alone by the theme.
function skin.setColor(fs, name) Theme.Recolor(fs, PALETTE[name][1]) end

-- A one-pixel line in the divider colour, across the parent or, with `upright`, down it.
function skin.divider(parent, length, upright)
    local line = parent:CreateTexture(nil, "BORDER")
    skin.paint(line, "divider")
    Theme.Thin(line, upright and "SetWidth" or "SetHeight", 1)
    if length then line[upright and "SetHeight" or "SetWidth"](line, length) end
    return line
end

-- The game's button with a small label on one line. Theme.Label gives the label another colour.
function skin.button(parent, text, width, height)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, height or 24)
    b.label = b.Text
    b.label:SetWidth(width - 8)
    b.label:SetWordWrap(false)
    b:SetText(text)
    Theme.Add("button", b)
    Theme.Label(b, "small")
    return b
end

-- A row of the page list: no edge, its label at the left; the selected row is filled and has a two pixel accent bar.
local function paintRow(row)
    local fill, text
    if not row:IsEnabled() then
        fill, text = row.selected and "selected" or nil, "textDisabled"
    elseif row.pressed then
        fill, text = "pressed", "text"
    elseif row.selected then
        fill, text = "selected", "accent"
    else
        fill, text = row.hover and "hover" or nil, "text"
    end
    if fill then
        skin.paint(row.bg, fill)
        row.bg:Show()
    else
        row.bg:Hide()
    end
    if row.selected then row.bar:Show() else row.bar:Hide() end
    skin.setColor(row.label, text)
end

function skin.navItem(parent, text, width, height)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(width, height)
    row.hover, row.pressed, row.selected = false, false, false
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints(row)
    row.bar = row:CreateTexture(nil, "ARTWORK")
    skin.paint(row.bar, "accent")
    Theme.Thin(row.bar, "SetWidth", 2)
    row.bar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    row.bar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    local label = skin.text(row, "normal", "text", width - 20)
    label:SetPoint("LEFT", row, "LEFT", 14, 0)
    label:SetJustifyV("MIDDLE")
    label:SetWordWrap(false)
    row.label = label
    row:SetFontString(label)
    row:SetText(text)
    local function set(key, on)
        return function(self)
            self[key] = on
            paintRow(self)
        end
    end
    row:SetScript("OnEnter", set("hover", true))
    row:SetScript("OnLeave", set("hover", false))
    row:SetScript("OnMouseDown", set("pressed", true))
    row:SetScript("OnMouseUp", set("pressed", false))
    function row:SetSelected(on)
        self.selected = on and true or false
        paintRow(self)
    end
    paintRow(row)
    return row
end

-- The game's one-line text box.
function skin.editbox(parent, width, height)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(width, height)
    box:SetAutoFocus(false)
    box:SetTextInsets(6, 6, 0, 0)
    Theme.Add("editbox", box)
    Theme.Text(box, "small")
    return box
end

-- A scroll area filling `parent`, with the game's slim scroll bar (`.bar`) at its right, which hides itself while everything
-- fits. The mouse wheel moves SCROLL_STEP pixels. Give it a child with SetScrollChild.
local SCROLL_STEP = 40
function skin.scroll(parent)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    scroll:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, -10)
    scroll:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -22, 10)
    scroll:EnableMouseWheel(true)
    local bar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
    bar:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -7, -10)
    bar:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -7, 10)
    bar:SetHideIfUnscrollable(true)
    ScrollUtil.InitScrollFrameWithScrollBar(scroll, bar)
    scroll:SetPanExtent(SCROLL_STEP)
    scroll.bar = bar
    Theme.Add("scrollbar", bar)
    return scroll
end

Theme.OnChange(function()
    for texture, name in pairs(painted) do texture:SetColorTexture(skin.color(name)) end
    for picture, name in pairs(tinted) do
        picture:SetVertexColor(skin.color(name))
        picture:SetAlpha(1) -- one made before the look was decided can have been faded with its button
    end
end)

-- The game's tooltip, empty and placed at `owner`, or nil when the client does not let an addon touch it.
function skin.tooltip(owner, anchor)
    if not GameTooltip or GameTooltip:IsForbidden() then return nil end
    GameTooltip:SetOwner(owner, anchor)
    return GameTooltip
end

function skin.hideTooltip()
    if GameTooltip and not GameTooltip:IsForbidden() then GameTooltip:Hide() end
end

local HEADER_HEIGHT = 36

-- A window: the game's frame with no portrait, a header (title, version, close button) that drags it, and `.page`, the area
-- under the header. Escape closes it. Hidden until shown.
function skin.window(name, width, height, title)
    local f = CreateFrame("Frame", name, UIParent, "ButtonFrameTemplate")
    ButtonFrameTemplate_HidePortrait(f)
    ButtonFrameTemplate_HideButtonBar(f)
    f:SetSize(width, height)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)

    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    header:SetHeight(HEADER_HEIGHT - 1)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() f:StartMoving() end)
    header:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    f.header = header
    f.titleText = f.TitleContainer.TitleText
    f.titleText:ClearAllPoints()
    f.titleText:SetPoint("LEFT", header, "LEFT", 12, 0)
    f.titleText:SetText(title or "")
    Theme.Text(f.titleText, "title", "accent")
    f.versionText = skin.text(header, "small", "dim")
    f.versionText:SetPoint("BOTTOMLEFT", f.titleText, "BOTTOMRIGHT", 8, 1)

    f.close = f.CloseButton
    f.close:ClearAllPoints()
    f.close:SetPoint("RIGHT", header, "RIGHT", -5, 0)
    f.close:SetScript("OnClick", function() f:Hide() end)   -- the template's own goes through the game's panel manager

    f.Inset:ClearAllPoints()
    f.Inset:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -HEADER_HEIGHT)
    f.Inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    f.page = CreateFrame("Frame", nil, f)
    f.page:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -(HEADER_HEIGHT + 1))
    f.page:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    Theme.Add("window", f)
    Theme.Add("inset", f.Inset)

    if name and UISpecialFrames then
        local listed = false
        for _, listedName in ipairs(UISpecialFrames) do
            if listedName == name then listed = true end
        end
        if not listed then table.insert(UISpecialFrames, name) end
    end
    f:HookScript("OnShow", Theme.FitLines)
    f:Hide()
    return f
end

-- A menu row's text: its icon before it, and its hint after it in the dim colour.
local function rowText(item)
    local text = item.label
    if item.icon then text = "|T" .. item.icon .. ":14|t " .. text end
    if item.hint then
        local r, g, b = Theme.Color("dim")
        text = text .. ("  |cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, item.hint)
    end
    return text
end

-- The game's own menu at the mouse: a row per item, and onPick(item.value) for the one picked (an error in it goes to the
-- error handler). Every pick closes the menu, and the game closes it with Escape, a click elsewhere, or when `owner` hides.
-- items[i] = { label =, value =, kind = nil (a button) | "check" | "radio" | "title", checked = bool, icon = path, hint = }.
-- Returns the menu, or nil for an empty list.
function skin.menu(owner, items, onPick)
    if #items == 0 then return nil end
    local function pick(item)
        local ok, err = pcall(onPick, item.value)
        if not ok then geterrorhandler()(err) end
        return MenuResponse.CloseAll
    end
    local function isChecked(item) return item.checked == true end
    return MenuUtil.CreateContextMenu(owner, function(_, root)
        for _, item in ipairs(items) do
            local text = rowText(item)
            if item.kind == "title" then
                root:CreateTitle(text)
            elseif item.kind == "check" then
                root:CreateCheckbox(text, isChecked, pick, item)
            elseif item.kind == "radio" then
                root:CreateRadio(text, isChecked, pick, item)
            else
                root:CreateButton(text, pick, item)
            end
        end
    end)
end
