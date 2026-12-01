--// ExampleAscii
--// Demo of the ASCII loading screen with the Carbon Purple theme (dark purple + carbon black).
--// The screen takes its colors from the UI lib scheme, so any theme recolors it.
--//
--// Optional config (nothing private is stored in the repo):
--//   getgenv().KyoConfig = { Repo = "https://raw.githubusercontent.com/zKiroNany/idk-anymore/ascii-loading/" }

local Config = getgenv().KyoConfig or {}
local Repo = Config.Repo or "https://raw.githubusercontent.com/zKiroNany/idk-anymore/ascii-loading/"

local function Fetch(Path)
    return loadstring(game:HttpGet(Repo .. Path))()
end

--// Carbon Purple palette
local Palette = {
    FontColor = "e9ddff",
    MainColor = "141018",
    AccentColor = "8b4dff",
    AccentColor2 = "5a2bd6",
    BackgroundColor = "0a090c",
    OutlineColor = "2a1f3d",
}

--// The screen shows up first, the real work below moves the bar
local AsciiScreen = Fetch("addons/AsciiScreen.lua")
local Screen = AsciiScreen.new({
    DataUrl = Repo .. "assets/ascii/KyoAscii.json",
    CachePath = "KyoHub/KyoAscii.json",
    Theme = AsciiScreen.ThemeFromHex({
        Accent = Palette.AccentColor,
        AccentAlt = Palette.AccentColor2,
        Text = Palette.FontColor,
        Background = Palette.BackgroundColor,
    }),
})

Screen:SetProgress(6, "Downloading UI library")
local Library = Fetch("Library.lua")

Screen:SetProgress(34, "Loading addons")
local ThemeManager = Fetch("addons/ThemeManager.lua")
local SaveManager = Fetch("addons/SaveManager.lua")
ThemeManager:SetLibrary(Library)
SaveManager:SetLibrary(Library)

Screen:SetProgress(50, "Applying Carbon Purple theme")
ThemeManager:SetDefaultTheme(Palette)
Screen:SetTheme(AsciiScreen.ThemeFromLibrary(Library))

Screen:SetProgress(62, "Building menu")
local Options = Library.Options
local Window = Library:CreateWindow({
    Title = "Kyo Hub",
    Footer = "discord.gg/kyohub",
    Icon = 95751314522091,
    NotifySide = "Right",
    AutoShow = false,
    Center = true,
})

local Tabs = {
    Main = Window:AddTab({ Name = "Main", Icon = "user", IconColor = Color3.fromRGB(139, 77, 255) }),
    Settings = Window:AddTab({ Name = "UI Settings", Icon = "settings", IconColor = Color3.fromRGB(180, 140, 255) }),
}

--// Replays the loading animation with the current theme, handy to preview a theme change
local function Replay()
    local Preview = AsciiScreen.new({
        DataUrl = Repo .. "assets/ascii/KyoAscii.json",
        CachePath = "KyoHub/KyoAscii.json",
        Theme = AsciiScreen.ThemeFromLibrary(Library),
    })

    local Steps = { 12, 28, 45, 63, 80, 100 }
    for _, Percent in ipairs(Steps) do
        Preview:SetProgress(Percent, "Preview")
        task.wait(0.45)
    end
    Preview:Finish(function() end)
end

local DemoBox = Tabs.Main:AddGroupbox({ Side = "Left", Name = "Loading screen", IconName = "loader" })
DemoBox:AddLabel("The ASCII screen follows the active theme.", true)
DemoBox:AddButton({
    Text = "Replay animation",
    Tooltip = "Plays the loading screen again with the current theme",
    Func = function()
        task.spawn(Replay)
    end,
})

local MenuBox = Tabs.Main:AddGroupbox({ Side = "Right", Name = "Menu", IconName = "layout-dashboard" })
MenuBox:AddLabel("Menu key"):AddKeyPicker("MenuKeybind", { Default = "RightShift", NoUI = true, Text = "Menu keybind" })
Library.ToggleKeybind = Options.MenuKeybind

Screen:SetProgress(80, "Preparing settings")
SaveManager:IgnoreThemeSettings()
SaveManager:SetIgnoreIndexes({ "MenuKeybind" })
ThemeManager:SetFolder("KyoHub")
SaveManager:SetFolder("KyoHub/example")
SaveManager:BuildConfigSection(Tabs.Settings)
ThemeManager:ApplyToTab(Tabs.Settings)

Screen:SetProgress(94, "Loading your config")
SaveManager:LoadAutoloadConfig()

--// A saved theme may have changed the colors, so the screen follows the final scheme
Screen:SetTheme(AsciiScreen.ThemeFromLibrary(Library))

--// Reaches 100%, plays the touch / vortex / logo / title sequence and then opens the real menu
Screen:SetProgress(100, "Ready")
Screen:Finish(function()
    Library:Toggle(true)
end)
