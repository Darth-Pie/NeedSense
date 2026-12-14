local lu = require("luaunit")

TestTheme = {}

local KINDS = { button = "UIPanelButtonTemplate", editbox = "InputBoxTemplate", checkbox = "UICheckButtonTemplate",
  scrollbar = "MinimalScrollBar", inset = "InsetFrameTemplate" }

local function widgets(ns)
  local made = { window = CreateFrame("Frame", nil, UIParent, "ButtonFrameTemplate") }
  ns.Theme.Add("window", made.window)
  for kind, template in pairs(KINDS) do
    made[kind] = CreateFrame(kind == "checkbox" and "CheckButton" or "Button", nil, made.window, template)
    ns.Theme.Add(kind, made[kind])
  end
  made.panel = CreateFrame("Frame", nil, UIParent)
  ns.Theme.Add("panel", made.panel)
  return made
end

local function called(host, name, object)
  local n = 0
  for _, c in ipairs(host.calls) do if c[1] == name and c[2] == object then n = n + 1 end end
  return n
end

local function near(color, hex)
  for i = 1, 3 do
    lu.assertAlmostEquals(color[i], tonumber(hex:sub(i * 2 - 1, i * 2), 16) / 255, 0.001)
  end
end

local function rgbOf(fs)
  local r, g, b = fs:GetTextColor()
  return { r, g, b }
end

function TestTheme:test_own_look_without_a_host_ui()
  local ns = WOW.boot()
  WOW.login()
  local made = widgets(ns)
  lu.assertEquals(ns.Theme.Provider(), "own")
  lu.assertEquals(made.button.Left:GetAlpha(), 0) -- stock art faded, never hidden
  for role, hex in pairs({ frame = "24312b", well = "101613", edge = "5d7a66", text = "e8e9da", dim = "9dac9f",
    accent = "ddc07a", button = "33453c" }) do
    near({ ns.Theme.Color(role) }, hex)
  end
end

function TestTheme:test_ellesmere_paints_each_kind_once()
  local host
  local ns = WOW.boot(function() host = WOW.installEllesmere() end)
  WOW.login()
  local textures = WOW.textures
  local made = widgets(ns)
  lu.assertEquals(ns.Theme.Provider(), "ellesmere")
  for kind, name in pairs({ window = "Shell", panel = "Panel", inset = "Inset", button = "Button", editbox = "EditBox",
    checkbox = "Checkbox", scrollbar = "ScrollBar" }) do
    lu.assertEquals(called(host, name, made[kind]), 1, kind)
  end
  lu.assertEquals(called(host, "CloseButton", made.window.CloseButton), 1)
  lu.assertEquals(WOW.textures, textures) -- none of our own art under the host's
end

function TestTheme:test_elvui_paints_each_kind_once()
  local host
  local ns = WOW.boot(function() host = WOW.installElvUI() end)
  WOW.login()
  local made = widgets(ns)
  lu.assertEquals(ns.Theme.Provider(), "elvui")
  for kind, name in pairs({ window = "HandlePortraitFrame", panel = "HandleFrame", button = "HandleButton",
    editbox = "HandleEditBox", checkbox = "HandleCheckBox", scrollbar = "HandleTrimScrollBar" }) do
    lu.assertEquals(called(host, name, made[kind]), 1, kind)
  end
  lu.assertEquals(called(host, "HandleCloseButton", made.window.CloseButton), 1)
end

function TestTheme:test_with_both_only_ellesmere_paints()
  local eui, elv
  local ns = WOW.boot(function() eui, elv = WOW.installEllesmere(), WOW.installElvUI() end)
  WOW.login()
  widgets(ns)
  lu.assertEquals(ns.Theme.Provider(), "ellesmere")
  lu.assertTrue(#eui.calls > 0)
  lu.assertEquals(#elv.calls, 0)
end

function TestTheme:test_ellesmere_skinning_turned_off_falls_to_the_next()
  local ns = WOW.boot(function() WOW.installEllesmere({ off = true }) WOW.installElvUI() end)
  WOW.login()
  lu.assertEquals(ns.Theme.Provider(), "elvui")
  ns = WOW.boot(function() WOW.installEllesmere({ off = true }) end)
  WOW.login()
  lu.assertEquals(ns.Theme.Provider(), "own")
end

function TestTheme:test_the_players_choice_of_own_ignores_both()
  local eui, elv
  local ns = WOW.boot(function()
    eui, elv = WOW.installEllesmere(), WOW.installElvUI()
    NeedSenseDB = { settings = { theme = "own" } }
  end)
  WOW.login()
  widgets(ns)
  lu.assertEquals(ns.Theme.Provider(), "own")
  lu.assertEquals(#eui.calls + #elv.calls, 0)
  lu.assertEquals(NeedSenseDB.settings.theme, "own")
end

function TestTheme:test_what_was_made_before_the_look_is_decided_is_painted_then()
  local host
  local ns = WOW.boot(function() host = WOW.installEllesmere() end)
  local button = CreateFrame("Button", nil, UIParent, "UIPanelButtonTemplate")
  local fs = UIParent:CreateFontString()
  ns.Theme.Add("button", button)
  ns.Theme.Text(fs, "body", "accent")
  lu.assertNil(ns.Theme.Provider())
  lu.assertEquals(#host.calls, 0)
  WOW.login()
  lu.assertEquals(called(host, "Button", button), 1)
  lu.assertEquals(rgbOf(fs), { 0, 0.8, 0.6 })
  lu.assertEquals(WOW.state(fs).fontObject.members.roman.file, host.font)
end

function TestTheme:test_calls_a_host_lacks_are_skipped_without_an_error()
  local ns = WOW.boot(function() WOW.installEllesmere({ without = { Panel = true, ScrollBar = true } }) end)
  WOW.login()
  widgets(ns)
  local host
  ns = WOW.boot(function() host = WOW.installElvUI({ without = { HandleCheckBox = true, HandlePortraitFrame = true } }) end)
  WOW.login()
  local made = widgets(ns)
  lu.assertEquals(called(host, "HandleFrame", made.window), 1)
  lu.assertEquals(#WOW.errors, 0)
end

function TestTheme:test_elvui_without_its_skins_module_means_our_own_look()
  local ns = WOW.boot(function() WOW.installElvUI({ noSkins = true }) end)
  WOW.login()
  lu.assertEquals(ns.Theme.Provider(), "own")
end

function TestTheme:test_an_error_inside_a_host_is_reported_and_the_rest_is_painted()
  local host
  local ns = WOW.boot(function()
    host = WOW.installEllesmere()
    host.S.Shell = function() error("host bug") end
  end)
  WOW.login()
  local made = widgets(ns)
  lu.assertEquals(#WOW.errors, 1)
  lu.assertEquals(called(host, "Button", made.button), 1)
  lu.assertEquals(called(host, "CloseButton", made.window.CloseButton), 1)
end

function TestTheme:test_an_error_while_signing_up_for_changes_leaves_the_window_painted()
  local host
  local ns = WOW.boot(function()
    host = WOW.installEllesmere()
    host.S.OnLooksChanged = function() error("host bug") end
    EllesmereUI.RegisterOnHide = function() error("host bug") end
  end)
  local made = widgets(ns)
  WOW.login()
  lu.assertEquals(called(host, "Shell", made.window), 1)
  lu.assertEquals(called(host, "Button", made.button), 1)
  lu.assertEquals(#WOW.errors, 2)
end

-- ---------------------------------------------------------------- text

local function fileOf(fs, alphabet) return WOW.state(fs).fontObject.members[alphabet or "roman"].file end

function TestTheme:test_text_uses_the_host_uis_global_font()
  for _, case in ipairs({
    { function() WOW.installEllesmere() end, "Interface\\EUI\\Expressway.ttf", "OUTLINE, SLUG" },
    { function() WOW.installElvUI() end, "Interface\\ElvUI\\PTSansNarrow.ttf", "" },
    { function() end, "Fonts\\FRIZQT__.TTF", "" },
  }) do
    local ns = WOW.boot(case[1])
    WOW.login()
    local fs = UIParent:CreateFontString()
    for role, height in pairs({ title = 16, body = 12, small = 10 }) do
      ns.Theme.Text(fs, role)
      local roman = WOW.state(fs).fontObject.members.roman
      lu.assertEquals({ roman.file, roman.height, roman.flags }, { case[2], height, case[3] })
    end
  end
end

function TestTheme:test_names_in_other_alphabets_keep_the_games_files()
  local ns = WOW.boot(function() WOW.installEllesmere() end)
  WOW.login()
  local fs = UIParent:CreateFontString()
  ns.Theme.Text(fs, "body")
  lu.assertEquals(fileOf(fs, "korean"), "Fonts\\2002.TTF")
  lu.assertEquals(fileOf(fs, "simplifiedchinese"), "Fonts\\ARKai_T.ttf")
  lu.assertEquals(WOW.state(fs).fontObject.members.simplifiedchinese.height, 15) -- the game draws it larger
  lu.assertEquals(fileOf(fs, "russian"), "Fonts\\FRIZQT___CYR.TTF")
end

function TestTheme:test_a_font_that_cannot_load_falls_back_to_the_games()
  local ns = WOW.boot(function()
    local host = WOW.installEllesmere()
    WOW.badFonts[host.font] = true
  end)
  WOW.login()
  local fs = UIParent:CreateFontString()
  ns.Theme.Text(fs, "body")
  lu.assertEquals(fileOf(fs), "Fonts\\FRIZQT__.TTF")
  lu.assertEquals(#WOW.errors, 0)
end

function TestTheme:test_a_host_that_raises_or_has_no_answer_leaves_our_colors_and_the_games_font()
  for errors, answer in pairs({ [1] = function() error("host bug") end, [0] = function() end }) do
    local host
    local ns = WOW.boot(function()
      host = WOW.installEllesmere()
      host.S.GetAccentColor, host.S.GetPanelColor, host.S.GetFont = answer, answer, answer
    end)
    WOW.login()
    local made = widgets(ns)
    local fs = UIParent:CreateFontString()
    ns.Theme.Text(fs, "body", "accent")
    near(rgbOf(fs), "ddc07a")
    near({ ns.Theme.Color("well") }, "101613")
    lu.assertEquals(fileOf(fs), "Fonts\\FRIZQT__.TTF")
    lu.assertEquals(called(host, "Shell", made.window), 1)
    lu.assertEquals(#WOW.errors, errors) -- said once, however often it is asked
  end
end

function TestTheme:test_a_button_label_has_a_color_and_the_font_in_each_state()
  local host
  local ns = WOW.boot(function() host = WOW.installEllesmere() end)
  WOW.login()
  local button = widgets(ns).button
  ns.Theme.Label(button, "small")
  local st = WOW.state(button)
  for key, color in pairs({ normalFont = { 1, 1, 1 }, highlightFont = host.accent, disabledFont = { 0.65, 0.65, 0.65 } }) do
    lu.assertEquals(st[key].members.roman.file, host.font, key)
    lu.assertEquals(st[key].color, color, key)
  end
  ns.Theme.Label(button, "small", { 0.1, 0.9, 0.1 }, { 0.2, 1, 0.2 })
  host.looksChanged()
  lu.assertEquals(st.normalFont.color, { 0.1, 0.9, 0.1 })
  lu.assertEquals(st.highlightFont.color, { 0.2, 1, 0.2 })
end

-- ---------------------------------------------------------------- live changes

function TestTheme:test_changes_in_ellesmere_reach_text_already_on_screen()
  local host
  local ns = WOW.boot(function() host = WOW.installEllesmere() end)
  WOW.login()
  local fs, heard = UIParent:CreateFontString(), 0
  ns.Theme.Text(fs, "body", "accent")
  ns.Theme.OnChange(function() heard = heard + 1 end)
  host.accent = { 1, 0, 0 }
  host.looksChanged()
  lu.assertEquals(rgbOf(fs), { 1, 0, 0 })
  host.font = "Interface\\EUI\\Other.ttf"
  host.closeOptions() -- EllesmereUI's documented moment for a changed font
  lu.assertEquals(fileOf(fs), "Interface\\EUI\\Other.ttf")
  lu.assertEquals(heard, 2)
end

function TestTheme:test_changes_in_elvui_reach_text_already_on_screen()
  local host
  local ns = WOW.boot(function() host = WOW.installElvUI() end)
  WOW.login()
  local fs = UIParent:CreateFontString()
  ns.Theme.Text(fs, "body", "accent")
  host.E.media.rgbvaluecolor = { r = 1, g = 0, b = 0 }
  host.E.media.normFont = "Interface\\ElvUI\\Other.ttf"
  host.E:UpdateMedia()
  lu.assertEquals(rgbOf(fs), { 1, 0, 0 })
  lu.assertEquals(fileOf(fs), "Interface\\ElvUI\\Other.ttf")
end

function TestTheme:test_a_color_put_on_a_string_by_hand_survives_a_change()
  local host
  local ns = WOW.boot(function() host = WOW.installEllesmere() end)
  WOW.login()
  local class, role = UIParent:CreateFontString(), UIParent:CreateFontString()
  ns.Theme.Text(class, "body")
  class:SetTextColor(0.2, 0.4, 0.6)
  ns.Theme.Text(role, "body")
  ns.Theme.Recolor(role, "accent")
  host.accent = { 1, 0, 0 }
  host.font = "Interface\\EUI\\Other.ttf"
  host.looksChanged()
  lu.assertEquals(rgbOf(class), { 0.2, 0.4, 0.6 })
  lu.assertEquals(fileOf(class), "Interface\\EUI\\Other.ttf")
  lu.assertEquals(rgbOf(role), { 1, 0, 0 })
end

function TestTheme:test_text_keeps_its_side_through_a_change()
  local host
  local ns = WOW.boot(function() host = WOW.installEllesmere() end)
  WOW.login()
  local fs = UIParent:CreateFontString()
  ns.Theme.Text(fs, "body")
  fs:SetJustifyH("LEFT")
  host.looksChanged()
  lu.assertEquals(fs:GetJustifyH(), "LEFT")
end

function TestTheme:test_a_listener_that_raises_does_not_stop_the_others()
  local host
  local ns = WOW.boot(function() host = WOW.installEllesmere() end)
  WOW.login()
  local heard = 0
  ns.Theme.OnChange(function() error("ours") end)
  ns.Theme.OnChange(function() heard = heard + 1 end)
  host.looksChanged()
  lu.assertEquals(heard, 1)
  lu.assertEquals(#WOW.errors, 1)
end

function TestTheme:test_recoloring_again_and_again_makes_no_new_textures_or_fonts()
  local host
  local ns = WOW.boot(function() host = WOW.installEllesmere() end)
  WOW.login()
  widgets(ns)
  ns.Theme.Text(UIParent:CreateFontString(), "body", "accent")
  host.looksChanged()
  local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
  local textures, fonts = WOW.textures, count(WOW.fontNames)
  for i = 1, 50 do
    host.accent = { i / 50, 0, 0 }
    host.looksChanged()
  end
  lu.assertEquals(WOW.textures, textures)
  lu.assertEquals(count(WOW.fontNames), fonts)
end
