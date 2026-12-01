--// ExampleAscii
--// Demo of the ASCII login + loading screen with real Luarmor key validation and a Carbon Purple theme.
--//
--// Set your config BEFORE running this file (nothing private is stored in the repo):
--//   getgenv().KyoConfig = {
--//       PaidScriptId = "hash of your paid loader url", FreeScriptId = "hash of your free loader url",
--//       GetKeyUrl = "your luarmor free key link", --// optional, enables the [ GET FREE KEY ] button
--//       Repo = "https://raw.githubusercontent.com/zKiroNany/idk-anymore/ascii-loading/", --// optional
--//   }
--// Never put your Luarmor admin API key in a client script.

local Config = getgenv().KyoConfig or {}
local Repo = Config.Repo or "https://raw.githubusercontent.com/zKiroNany/idk-anymore/ascii-loading/"

local function Fetch(Path)
    return loadstring(game:HttpGet(Repo .. Path))()
end

--// Carbon Purple palette (shared by the menu and the ASCII screen)
local Palette = {
    FontColor = "e9ddff",
    MainColor = "141018",
    AccentColor = "8b4dff",
    AccentColor2 = "5a2bd6",
    BackgroundColor = "0a090c",
    OutlineColor = "2a1f3d",
}

--// Ascii screen + key gate
local AsciiScreen = Fetch("addons/AsciiScreen.lua")
local KeyGate = Fetch("addons/KeyGate.lua")

local Screen = AsciiScreen.new({
    Title = "Kyo Hub",
    DataUrl = Repo .. "assets/ascii/KyoAscii.json",
    CachePath = "KyoHub/KyoAscii.json",
    Theme = AsciiScreen.ThemeFromHex({
        Accent = Palette.AccentColor,
        AccentAlt = Palette.AccentColor2,
        Text = Palette.FontColor,
        Background = Palette.BackgroundColor,
        Panel = "0f0c14",
        Outline = Palette.OutlineColor,
    }),
})

local Gate = KeyGate.new({})
local Login = Screen:RunLogin(Gate:Handlers())
if Login == nil then
    return
end

--// Real loading: every step is actual work, the bar follows it
Screen:StartLoading()
Screen:SetProgress(8, "Key verified")

Screen:SetProgress(12, "Downloading UI library")
local Library = Fetch("Library.lua")

Screen:SetProgress(40, "Loading addons")
local ThemeManager = Fetch("addons/ThemeManager.lua")
local SaveManager = Fetch("addons/SaveManager.lua")
ThemeManager:SetLibrary(Library)
SaveManager:SetLibrary(Library)

Screen:SetProgress(55, "Applying Carbon Purple theme")
ThemeManager:SetDefaultTheme(Palette)

Screen:SetProgress(65, "Building menu")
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

local AccountBox = Tabs.Main:AddGroupbox({ Side = "Left", Name = "Account", IconName = "key" })
AccountBox:AddLabel("Tier: " .. tostring(Login.Tier))
AccountBox:AddLabel(tostring(Login.Summary), true)
AccountBox:AddButton({
    Text = "Run protected script",
    Tooltip = "Asks Luarmor for the script that matches your key",
    Func = function()
        local Success, Reason = Gate:LoadScript()
        Library:Notify(Success and "Script loaded" or ("Failed: " .. tostring(Reason)), 4)
    end,
})

local MenuBox = Tabs.Main:AddGroupbox({ Side = "Right", Name = "Menu", IconName = "layout-dashboard" })
MenuBox:AddLabel("Menu key"):AddKeyPicker("MenuKeybind", { Default = "RightShift", NoUI = true, Text = "Menu keybind" })
Library.ToggleKeybind = Options.MenuKeybind

Screen:SetProgress(82, "Preparing settings")
SaveManager:IgnoreThemeSettings()
SaveManager:SetIgnoreIndexes({ "MenuKeybind" })
ThemeManager:SetFolder("KyoHub")
SaveManager:SetFolder("KyoHub/example")
SaveManager:BuildConfigSection(Tabs.Settings)
ThemeManager:ApplyToTab(Tabs.Settings)

Screen:SetProgress(94, "Loading your config")
SaveManager:LoadAutoloadConfig()

--// Reaches 100%, plays the touch / vortex / logo / title sequence and then opens the real menu
Screen:SetProgress(100, "Ready")
Screen:Finish(function()
    Library:Toggle(true)
end)
