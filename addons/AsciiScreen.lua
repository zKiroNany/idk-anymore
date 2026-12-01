--// AsciiScreen
--// ASCII login panel + animated loading screen for the Kyo UI lib.
--// The renderer (pure Lua, no Roblox instances) builds one RichText string per frame, the GUI wrapper shows it
--// inside a modal and handles typing, clicks and fitting. Nothing secret lives here: key checking is done by the
--// Handlers you pass to RunLogin (see addons/KeyGate.lua for the Luarmor one).
--//
--// Flow: RunLogin -> StartLoading -> SetProgress (real work) -> Finish(OnMenu)
--//   * the hands get closer with the real progress, at 100% they touch, swirl into the logo,
--//     the title grows and OnMenu is called so you can show the real menu.

local cloneref = cloneref or clonereference or function(Value)
    return Value
end

local function GetService(Name)
    return cloneref(game:GetService(Name))
end

local AsciiScreen = {}
AsciiScreen.__index = AsciiScreen

local Renderer = {}
Renderer.__index = Renderer
AsciiScreen.Renderer = Renderer

--// Constants
local Ramp = " .:-=+*#%@"
local Tau = math.pi * 2
local HandsY = 3
local ApproachShift = 34
local PanelWidth = 64
local PanelHeight = 10
local FieldWidth = 44
local FingerFps = 12
local MenuDelay = 4.6
local FadeTime = 0.7

local Timing = {
    Vortex = 0.5,
    Hold = 0.2,
    TitleStart = 2.5,
    TitleLength = 1.3,
    Menu = MenuDelay,
}

local Scramble = "01#@$%*+"
local Escape = { ["<"] = "&lt;", [">"] = "&gt;", ["&"] = "&amp;" }
local Hex = "0123456789abcdef"

--// Helpers
local function Clamp(Value, Low, High)
    if Value < Low then
        return Low
    elseif Value > High then
        return High
    end
    return Value
end

local function Lerp(A, B, K)
    return A + (B - A) * K
end

local function Round(Value)
    return math.floor(Value + 0.5)
end

local function Mix(ColorA, ColorB, K)
    return { Lerp(ColorA[1], ColorB[1], K), Lerp(ColorA[2], ColorB[2], K), Lerp(ColorA[3], ColorB[3], K) }
end

local function Scale(Color, Factor)
    return { Color[1] * Factor, Color[2] * Factor, Color[3] * Factor }
end

local function Smooth(K)
    return K * K * (3 - 2 * K)
end

local function EaseOut(K)
    return 1 - (1 - K) ^ 3
end

local function Noise(A, B)
    local Value = math.sin(A * 127.1 + B * 311.7) * 43758.5453
    return Value - math.floor(Value)
end

local function Gradient(Stops, K)
    local Last = #Stops - 1
    local Position = Clamp(K, 0, 1) * Last
    local Index = math.min(Last - 1, math.floor(Position))
    return Mix(Stops[Index + 1], Stops[Index + 2], Position - Index)
end

local function HexToRgb(Text)
    Text = string.gsub(Text, "#", "")
    return {
        tonumber(string.sub(Text, 1, 2), 16) or 0,
        tonumber(string.sub(Text, 3, 4), 16) or 0,
        tonumber(string.sub(Text, 5, 6), 16) or 0,
    }
end

local ColorTags = {}
local function ColorTag(Key)
    local Tag = ColorTags[Key]
    if Tag == nil then
        local R = math.floor(Key / 256) % 16
        local G = math.floor(Key / 16) % 16
        local B = Key % 16
        local function Digit(Value)
            local Char = string.sub(Hex, Value + 1, Value + 1)
            return Char .. Char
        end
        Tag = '<font color="#' .. Digit(R) .. Digit(G) .. Digit(B) .. '">'
        ColorTags[Key] = Tag
    end
    return Tag
end

--// Theme
local Palette = {
    Accent = "8b4dff",
    AccentAlt = "5a2bd6",
    Text = "d6c8f5",
    Good = "78ffbe",
    Bad = "ff6e82",
    Warn = "ffd26e",
    Background = "0b0a0f",
    Panel = "14111c",
    Outline = "2a2038",
}

function AsciiScreen.ThemeFromHex(Input)
    Input = Input or {}
    local function Pick(Name)
        return HexToRgb(Input[Name] or Palette[Name])
    end

    local Accent, AccentAlt = Pick("Accent"), Pick("AccentAlt")
    local White = { 255, 255, 255 }
    return {
        Background = Pick("Background"),
        Panel = Pick("Panel"),
        Outline = Pick("Outline"),
        Accent = Accent,
        Hand = { Scale(Accent, 0.18), AccentAlt, Accent, Mix(Accent, White, 0.55), White },
        Glow = Mix(Accent, White, 0.45),
        Title = { Accent, Mix(Accent, White, 0.6) },
        Bar = { AccentAlt, Mix(Accent, White, 0.5) },
        Dim = Mix({ 40, 32, 56 }, Accent, 0.3),
        Text = Pick("Text"),
        Good = Pick("Good"),
        Bad = Pick("Bad"),
        Warn = Pick("Warn"),
    }
end

--// Data
function AsciiScreen.LoadData(Options)
    local HttpService = GetService("HttpService")
    local Raw = Options.DataJson

    if Raw == nil and Options.CachePath and isfile and isfile(Options.CachePath) then
        local Success, Content = pcall(readfile, Options.CachePath)
        if Success and #Content > 1000 then
            Raw = Content
        end
    end

    if Raw == nil then
        assert(Options.DataUrl, "AsciiScreen: DataUrl is required")
        Raw = game:HttpGet(Options.DataUrl)
        if Options.CachePath and writefile then
            pcall(writefile, Options.CachePath, Raw)
        end
    end

    local Data = HttpService:JSONDecode(Raw)
    assert(Data.cols and Data.rows and Data.k and Data.L and Data.R and Data.logo, "AsciiScreen: invalid data file")
    return Data
end

--// Renderer
function Renderer.new(Data, Theme)
    local Self = setmetatable({}, Renderer)
    Self.Data = Data
    Self.Theme = Theme
    Self.Cols = Data.cols
    Self.HandRows = Data.rows
    Self.FrameCount = Data.k
    Self.BarY = HandsY + Data.rows + 1
    Self.Rows = Self.BarY + 2
    Self.HandShift = Round(Self.Cols / 2 - (Data.tipL[2] + Data.tipR[2] + 1) / 2)

    local Logo = Data.logo
    Self.LogoX = math.floor((Self.Cols - Logo.cols) / 2)
    Self.LogoY = 6
    Self.LogoCenterX = Self.LogoX + Logo.cols / 2
    Self.LogoCenterY = Self.LogoY + Logo.rows / 2

    --// Layout of the login panel (the GUI wrapper puts invisible inputs on top of these cells)
    local PanelX = math.floor((Self.Cols - PanelWidth) / 2)
    local PanelY = 6
    Self.Layout = {
        PanelX = PanelX,
        PanelY = PanelY,
        Field = { Row = PanelY + 4, Col = PanelX + 5, Width = FieldWidth },
        Buttons = {
            Verify = { Row = PanelY + 8, Col = PanelX + 3, Width = 10, Text = "[ VERIFY ]" },
            GetKey = { Row = PanelY + 8, Col = PanelX + 16, Width = 16, Text = "[ GET FREE KEY ]" },
            Remember = { Row = PanelY + 8, Col = PanelX + 35, Width = 17, Text = "[ REMEMBER: ON  ]" },
        },
    }

    --// Compact title (before the logo) and the big one (after the logo)
    Self.CompactTitle = "< K Y O   H U B >"
    local Font = {
        K = { "#...#", "#..#.", "###..", "#..#.", "#...#" },
        Y = { "#...#", ".#.#.", "..#..", "..#..", "..#.." },
        O = { ".###.", "#...#", "#...#", "#...#", ".###." },
        H = { "#...#", "#...#", "#####", "#...#", "#...#" },
        U = { "#...#", "#...#", "#...#", "#...#", ".###." },
        B = { "####.", "#...#", "####.", "#...#", "####." },
    }
    Self.BigCells = {}
    local X = 0
    for Index = 1, #"KYO HUB" do
        local Letter = string.sub("KYO HUB", Index, Index)
        if Letter == " " then
            X = X + 6
        else
            local Glyph = Font[Letter]
            for Row = 1, 5 do
                for Col = 1, 5 do
                    if string.sub(Glyph[Row], Col, Col) == "#" then
                        table.insert(Self.BigCells, { Row - 1, X + (Col - 1) * 2 })
                        table.insert(Self.BigCells, { Row - 1, X + (Col - 1) * 2 + 1 })
                    end
                end
            end
            X = X + 12
        end
    end
    Self.BigWidth = X - 2
    Self.BigX = math.floor((Self.Cols - Self.BigWidth) / 2)

    Self.Chars = {}
    Self.Colors = {}
    for Row = 1, Self.Rows do
        Self.Chars[Row] = {}
        Self.Colors[Row] = {}
    end

    Self.LastChars = 0
    Self.LastRuns = 0
    return Self
end

function Renderer:Clear()
    for Row = 1, self.Rows do
        local Chars, Colors = self.Chars[Row], self.Colors[Row]
        for Col = 1, self.Cols do
            Chars[Col] = " "
            Colors[Col] = false
        end
    end
end

function Renderer:Put(Row, Col, Char, Rgb)
    Row, Col = Round(Row), Round(Col)
    if Row < 0 or Row >= self.Rows or Col < 0 or Col >= self.Cols then
        return
    end

    local Gb = self.Brightness
    local R = Clamp(Round(Rgb[1] * Gb / 17), 0, 15)
    local G = Clamp(Round(Rgb[2] * Gb / 17), 0, 15)
    local B = Clamp(Round(Rgb[3] * Gb / 17), 0, 15)
    self.Chars[Row + 1][Col + 1] = Char
    self.Colors[Row + 1][Col + 1] = R * 256 + G * 16 + B
end

function Renderer:IsEmpty(Row, Col)
    Row, Col = Round(Row), Round(Col)
    return Row >= 0 and Row < self.Rows and Col >= 0 and Col < self.Cols and self.Chars[Row + 1][Col + 1] == " "
end

function Renderer:PutText(Row, Col, Text, Rgb)
    for Index = 1, #Text do
        local Char = string.sub(Text, Index, Index)
        if Char ~= " " then
            self:Put(Row, Col + Index - 1, Char, Rgb)
        end
    end
end

function Renderer:PutCentered(Row, Text, Rgb)
    self:PutText(Row, math.floor((self.Cols - #Text) / 2), Text, Rgb)
end

--// Hands: the frame holds one char per cell, digits = brightness level, letters = outline cells
function Renderer:DrawHand(Rows, Dx, Context)
    local Theme = self.Theme
    for Row = 0, self.HandRows - 1 do
        local Line = Rows[Row + 1]
        for Col = 0, self.Cols - 1 do
            local Code = string.byte(Line, Col + 1)
            if Code ~= 32 then
                local Edge = Code >= 65
                local Level = Edge and (Code - 65) or (Code - 48)
                local Index = 3 + Round(Level / 9 * 6)
                if Edge then
                    Index = math.max(Index, 7)
                end

                local Color = Gradient(Theme.Hand, Level / 9)
                local Shimmer = math.max(0, math.sin(Col * 0.13 - Context.T * 2.4 + Row * 0.3)) ^ 8
                Color = Mix(Color, { 255, 255, 255 }, Shimmer * 0.2)

                local Ddx = (Col + Dx - Context.Cx) / 2
                local Ddy = HandsY + Row - Context.Cy
                local Glow = math.exp(-(Ddx * Ddx + Ddy * Ddy) / 70) * Context.Amt * (0.55 + 0.45 * Context.Pulse)
                Color = Mix(Color, Theme.Glow, Clamp(Glow * 0.8 + Context.Flash * 0.3, 0, 0.92))
                self:Put(HandsY + Row, Col + Dx, string.sub(Ramp, Index + 1, Index + 1), Color)
            end
        end
    end
end

--// Vortex: every character of the (frozen) hands becomes a particle that lands on a cell of the logo
function Renderer:BuildParticles(FrameIndex)
    local Data = self.Data
    local Parts, Cells = {}, {}

    local function AddHand(Rows)
        for Row = 0, self.HandRows - 1 do
            local Line = Rows[Row + 1]
            for Col = 0, self.Cols - 1 do
                local Code = string.byte(Line, Col + 1)
                local Sx = Col + self.HandShift
                if Code ~= 32 and Sx >= 0 and Sx < self.Cols then
                    local Edge = Code >= 65
                    local Level = Edge and (Code - 65) or (Code - 48)
                    local Index = 3 + Round(Level / 9 * 6)
                    if Edge then
                        Index = math.max(Index, 7)
                    end
                    table.insert(
                        Parts,
                        { Sx = Sx, Sy = HandsY + Row, Level = Level, Char = string.sub(Ramp, Index + 1, Index + 1) }
                    )
                end
            end
        end
    end
    AddHand(Data.L[FrameIndex + 1])
    AddHand(Data.R[FrameIndex + 1])

    local function Polar(X, Y)
        local Dx, Dy = (X - self.LogoCenterX) / 2, Y - self.LogoCenterY
        return math.sqrt(Dx * Dx + Dy * Dy), math.atan2(Dy, Dx)
    end

    local MaxRadius = 1
    for _, Part in ipairs(Parts) do
        Part.R0, Part.A0 = Polar(Part.Sx, Part.Sy)
        MaxRadius = math.max(MaxRadius, Part.R0)
    end

    local Logo = Data.logo
    for Row = 0, Logo.rows - 1 do
        for Col = 0, Logo.cols - 1 do
            local Char = string.sub(Logo.ch[Row + 1], Col + 1, Col + 1)
            if Char ~= " " then
                local Hex6 = string.sub(Logo.col[Row + 1], Col * 6 + 1, Col * 6 + 6)
                local X, Y = self.LogoX + Col, self.LogoY + Row
                local Radius, Angle = Polar(X, Y)
                table.insert(
                    Cells,
                    { X = X, Y = Y, Char = Char, Color = HexToRgb(Hex6), Rt = Radius, At = Angle, Arrive = 99 }
                )
            end
        end
    end

    table.sort(Parts, function(A, B)
        return A.A0 < B.A0
    end)
    table.sort(Cells, function(A, B)
        return A.At < B.At
    end)

    local PartCount, CellCount = #Parts, #Cells
    for Index, Cell in ipairs(Cells) do
        local Part = Parts[math.min(PartCount, math.floor((Index - 0.5) * PartCount / CellCount) + 1)]
        Part.Rt, Part.At, Part.Owner = Cell.Rt, Cell.At, Cell
    end
    for Index, Part in ipairs(Parts) do
        if Part.Owner == nil then
            local Cell = Cells[math.floor(Noise(Index, 9) * CellCount) + 1]
            Part.Rt, Part.At, Part.Extra = Cell.Rt, Cell.At, true
        end

        local Delta = Part.At - Part.A0
        while Delta < 0 do
            Delta = Delta + Tau
        end
        while Delta > Tau do
            Delta = Delta - Tau
        end
        Part.Sweep = Delta + Tau * 0.8
        Part.Delay = 0.05 + 0.55 * (Part.R0 / MaxRadius) ^ 0.8 + Noise(Index, 4) * 0.12
        Part.Duration = 1.15
        if Part.Owner then
            Part.Owner.Arrive = Timing.Vortex + Part.Delay + Part.Duration
        end
    end

    self.Particles, self.LogoCells = Parts, Cells
end

--// Login panel
function Renderer:DrawPanel(S, Context)
    local Panel = S.Panel
    if Panel == nil then
        return
    end

    local Theme, Layout = self.Theme, self.Layout
    local Drop = S.PanelOut or 0
    if Drop >= 1 then
        return
    end

    local Shake = 0
    if Panel.ShakeUntil and S.T < Panel.ShakeUntil then
        Shake = Round(math.sin(S.T * 55) * 2)
    end
    local X0, Y0 = Layout.PanelX + Shake, Layout.PanelY

    local Border = Theme.Dim
    if Panel.Accepted then
        Border = Theme.Good
    elseif Panel.Kind == "bad" then
        Border = Mix(Theme.Dim, Theme.Bad, 0.7)
    end

    local function Put(Row, Col, Char, Rgb)
        if Drop > 0 and Noise(Col, Row + 3) < Drop then
            return
        end
        self:Put(Y0 + Row, X0 + Col, Char, Rgb)
    end
    local function Text(Row, Col, Value, Rgb, Solid)
        for Index = 1, #Value do
            local Char = string.sub(Value, Index, Index)
            if Char ~= " " or Solid then
                Put(Row, Col + Index - 1, Char, Rgb)
            end
        end
    end

    --// Clear whatever is behind the panel (hands, title rule)
    for Row = 0, PanelHeight - 1 do
        for Col = 0, PanelWidth - 1 do
            Put(Row, Col, " ", Border)
        end
    end

    --// Box
    for Col = 1, PanelWidth - 2 do
        Put(0, Col, "-", Border)
        Put(PanelHeight - 1, Col, "-", Border)
    end
    Put(0, 0, ".", Border)
    Put(0, PanelWidth - 1, ".", Border)
    Put(PanelHeight - 1, 0, "'", Border)
    Put(PanelHeight - 1, PanelWidth - 1, "'", Border)
    for Row = 1, PanelHeight - 2 do
        Put(Row, 0, "|", Border)
        Put(Row, PanelWidth - 1, "|", Border)
    end
    Text(0, 3, "[ AUTHENTICATION ]", Mix(Theme.Title[1], Theme.Title[2], 0.5 + 0.5 * math.sin(S.T * 2)), true)

    --// Field
    Text(2, 3, "Enter your key to continue", Theme.Dim)
    Text(4, 3, ">", Theme.Title[2])
    local Field = Panel.Field or ""
    Text(4, 5, Field, Panel.Accepted and Theme.Good or Theme.Text)
    if Panel.Focused and not Panel.Accepted and math.floor(S.T * 2) % 2 == 0 then
        Text(4, 5 + #Field, "_", Theme.Title[2])
    end
    for Col = 0, FieldWidth do
        Put(5, 3 + Col, Col == 0 and " " or "'", Theme.Dim)
    end

    --// Status
    local Kind = Panel.Kind or "info"
    local Message = Panel.Message or ""
    local Color = Theme.Dim
    local Icon = " "
    if Kind == "ok" then
        Color, Icon = Theme.Good, "+"
    elseif Kind == "bad" then
        Color, Icon = Theme.Bad, "x"
    elseif Kind == "busy" then
        Color, Icon = Theme.Warn, string.sub("|/-\\", math.floor(S.T * 10) % 4 + 1, math.floor(S.T * 10) % 4 + 1)
    end
    if Message ~= "" then
        Text(6, 3, Icon .. " " .. string.sub(Message, 1, PanelWidth - 8), Color)
    end
    if Panel.Info then
        Text(7, 3, string.sub(Panel.Info, 1, PanelWidth - 8), Theme.Text)
    end

    --// Buttons
    local Buttons = Layout.Buttons
    local Remember = Panel.Remember and "[ REMEMBER: ON  ]" or "[ REMEMBER: OFF ]"
    local Busy = Panel.Busy or Panel.Accepted
    Text(8, Buttons.Verify.Col - Layout.PanelX, Buttons.Verify.Text, Busy and Theme.Dim or Theme.Title[2])
    Text(
        8,
        Buttons.GetKey.Col - Layout.PanelX,
        Buttons.GetKey.Text,
        Panel.GetKeyEnabled == false and Theme.Dim or Theme.Text
    )
    Text(8, Buttons.Remember.Col - Layout.PanelX, Remember, Panel.Remember and Theme.Text or Theme.Dim)
end

--// Frame
function Renderer:Frame(S)
    local Theme = self.Theme
    local Data = self.Data
    local T = S.T
    self:Clear()
    self.Brightness = Clamp(T / 0.5, 0, 1) * (1 - (S.Fade or 0))

    local Progress = S.P or 0
    local Done = S.U ~= nil
    local U = S.U or 0
    local Loading = S.Mode == "Loading"

    local CurrentFrame = math.floor(T * FingerFps) % self.FrameCount
    if Done and U > Timing.Hold then
        if self.FreezeFrame == nil then
            self.FreezeFrame = CurrentFrame
        end
        CurrentFrame = self.FreezeFrame
    else
        self.FreezeFrame = nil
        if not Done then
            self.Particles = nil
        end
    end

    local Intro = (1 - EaseOut(Clamp(T / 1.3, 0, 1))) * 40
    local Shift = Round(ApproachShift * (1 - Progress / 100) + Intro)
    local DxL, DxR = -Shift + self.HandShift, Shift + self.HandShift
    local TipL, TipR = Data.tipL[2] + DxL, Data.tipR[2] + DxR
    local Context = {
        T = T,
        Cx = (TipL + TipR) / 2 + 0.5,
        Cy = HandsY + (Data.tipL[1] + Data.tipR[1]) / 2,
        Amt = Loading and Smooth(Clamp((Progress - 35) / 65, 0, 1)) or 0,
        Pulse = 0.5 + 0.5 * math.sin(T * 5.2),
        Flash = Done and math.exp(-U * 2) or 0,
    }
    local Glow = Theme.Glow
    local Big = Clamp((U - Timing.TitleStart) / Timing.TitleLength, 0, 1)

    --// Compact title
    if Big < 1 then
        local Title = self.CompactTitle
        for Index = 1, #Title do
            local Char = string.sub(Title, Index, Index)
            if Char ~= " " then
                local Dist = math.abs(Index - 1 - #Title / 2) / #Title
                local X = math.floor((self.Cols - #Title) / 2) + Index - 1
                local Reveal = 0.2 + Dist * 1.3
                if T < Reveal then
                    if T > Reveal - 0.4 then
                        self:Put(
                            0,
                            X,
                            string.sub(
                                Scramble,
                                (math.floor(T * 30) + Index * 5) % #Scramble + 1,
                                (math.floor(T * 30) + Index * 5) % #Scramble + 1
                            ),
                            Mix(Theme.Dim, Glow, 0.5)
                        )
                    end
                else
                    local Threshold = (0.5 - Dist) * 0.9
                    if Big > Threshold + 0.15 then
                        --// already dissolved
                    elseif Big > Threshold then
                        self:Put(
                            0,
                            X,
                            string.sub(
                                Scramble,
                                (math.floor(T * 30) + Index * 7) % #Scramble + 1,
                                (math.floor(T * 30) + Index * 7) % #Scramble + 1
                            ),
                            { 255, 255, 255 }
                        )
                    else
                        local Color = Mix(Theme.Title[1], Theme.Title[2], Index / #Title)
                        local Sweep = math.max(0, math.sin(Index * 0.5 - T * 2.6)) ^ 10
                        Color = Mix(Color, { 255, 255, 255 }, Sweep * 0.6 + Context.Flash * 0.4)
                        if Char == "<" or Char == ">" then
                            Color = Mix(Theme.Dim, Theme.Title[2], 0.7)
                        end
                        self:Put(0, X, Char, Color)
                    end
                end
            end
        end

        if Big < 0.35 then
            local Width = 35
            for Index = 0, Width - 1 do
                local Dist = math.abs(Index - (Width - 1) / 2) / ((Width - 1) / 2)
                if T >= 0.5 + Dist * 0.8 then
                    local Char = Dist < 0.2 and "=" or (Dist < 0.7 and "-" or ".")
                    self:Put(
                        1,
                        math.floor((self.Cols - Width) / 2) + Index,
                        Char,
                        Mix(Theme.Title[2], Theme.Dim, Clamp(Dist + Big * 2, 0, 1))
                    )
                end
            end
        end
    end

    --// Hands
    local Vortex = Done and U >= Timing.Vortex
    if not Vortex then
        self:DrawHand(Data.L[CurrentFrame + 1], DxL, Context)
        self:DrawHand(Data.R[CurrentFrame + 1], DxR, Context)

        if Loading and not Done then
            local Closeness = 1 - Clamp((TipR - TipL) / 40, 0, 1)
            for Col = math.ceil(TipL) + 1, math.floor(TipR) - 1 do
                local Chance = Context.Amt * (0.35 + 0.65 * Closeness) * 0.85
                if Noise(Col, math.floor(T * 16)) < Chance and self:IsEmpty(Context.Cy, Col) then
                    local Pick = math.floor(Noise(Col + 3, math.floor(T * 16)) * 5) + 1
                    self:Put(
                        Context.Cy,
                        Col,
                        string.sub("-~=.:", Pick, Pick),
                        Mix(Glow, { 255, 255, 255 }, Noise(Col, 7) * 0.6)
                    )
                end
            end
        end
    end

    --// Spark between the fingertips, bigger as the progress grows
    local SparkOn = math.max(Context.Amt, Done and 1 or 0) * (1 - Smooth(Clamp((U - 1.7) / 0.9, 0, 1)))
    if SparkOn > 0.02 then
        local Sigma = (0.7 + 1.9 * SparkOn) * (0.85 + 0.15 * Context.Pulse) + Context.Flash * 2.2
        for Dy = -6, 6 do
            for Dx = -18, 18 do
                local Row, Col = Round(Context.Cy + Dy), Round(Context.Cx + Dx)
                if self:IsEmpty(Row, Col) then
                    local Dist = math.sqrt((Dx / 2) * (Dx / 2) + Dy * Dy)
                    local Intensity = math.exp(-(Dist * Dist) / (2 * Sigma * Sigma + 0.01)) * (0.35 + 0.65 * SparkOn)
                    local Char = nil
                    if Intensity > 0.72 then
                        Char = "@"
                    elseif Intensity > 0.5 then
                        Char = "#"
                    elseif Intensity > 0.34 then
                        Char = "*"
                    elseif Intensity > 0.2 then
                        Char = "+"
                    elseif Intensity > 0.1 then
                        Char = "."
                    end
                    if Char then
                        self:Put(Row, Col, Char, Mix(Glow, { 255, 255, 255 }, Clamp(Intensity - 0.3, 0, 1)))
                    end
                end
            end
        end

        local Orbit = Round(2 + 4 * SparkOn)
        for Index = 0, Orbit - 1 do
            local Angle = T * 2.4 + Index * Tau / Orbit
            local Rx = 3 + 5 * SparkOn + 1.8 * math.sin(T * 1.3 + Index)
            local Ry = 1.3 + 1.8 * SparkOn
            for Trail = 0, 2 do
                local Back = Angle - Trail * 0.24
                local X, Y = Context.Cx + math.cos(Back) * Rx, Context.Cy + math.sin(Back) * Ry
                if self:IsEmpty(Y, X) then
                    self:Put(Y, X, Trail == 0 and "*" or ".", Mix(Glow, Theme.Dim, Trail * 0.4))
                end
            end
        end
    end

    --// Burst ring on contact
    if Done and U < 1 then
        local RingRadius = U * 23
        for Dy = -self.HandRows / 2, self.HandRows / 2 do
            for Dx = -60, 60 do
                local Dist = math.sqrt((Dx / 2) * (Dx / 2) + Dy * Dy)
                if math.abs(Dist - RingRadius) < 0.9 and Noise(Dx, Dy) < 0.8 * (1 - U) then
                    local Row, Col = Context.Cy + Dy, Context.Cx + Dx
                    if Row >= HandsY and Row < HandsY + self.HandRows and self:IsEmpty(Row, Col) then
                        self:Put(Row, Col, Noise(Dx + 9, Dy) < 0.5 and "*" or "+", Mix(Glow, { 255, 255, 255 }, 1 - U))
                    end
                end
            end
        end
    end

    --// Vortex
    if Vortex then
        if self.Particles == nil then
            self:BuildParticles(self.FreezeFrame or CurrentFrame)
        end

        for _, Part in ipairs(self.Particles) do
            local Step = Clamp((U - Timing.Vortex - Part.Delay) / Part.Duration, 0, 1)
            local HandColor = Gradient(Theme.Hand, Part.Level / 9)
            if Step <= 0 then
                self:Put(Part.Sy, Part.Sx, Part.Char, Mix(HandColor, Glow, 0.25 * Context.Flash))
            elseif Step < 1 then
                local function At(Value)
                    local Eased = Smooth(Value)
                    local Angle = Part.A0 + Part.Sweep * Eased
                    local Radius = Lerp(Part.R0, Part.Rt, Eased)
                    return self.LogoCenterX + 2 * Radius * math.cos(Angle), self.LogoCenterY + Radius * math.sin(Angle)
                end

                local X, Y = At(Step)
                local Color = Mix(HandColor, Glow, Smooth(Clamp(Step * 2.2, 0, 1)))
                Color = Mix(
                    Color,
                    Part.Owner and Part.Owner.Color or { 255, 255, 255 },
                    Smooth(Clamp((Step - 0.65) / 0.35, 0, 1))
                )
                if Part.Extra then
                    Color = Mix(Color, Theme.Dim, Smooth(Step) * 0.8)
                end
                self:Put(Y, X, Part.Char, Color)

                for Trail = 1, 2 do
                    local Tx, Ty = At(math.max(0, Step - 0.05 * Trail))
                    if self:IsEmpty(Ty, Tx) then
                        self:Put(Ty, Tx, ".", Mix(Glow, Theme.Dim, 0.35 * Trail + 0.2))
                    end
                end
            end
        end

        local Core = Smooth(Clamp((U - 0.8) / 1.0, 0, 1)) * (1 - Smooth(Clamp((U - 2.0) / 0.6, 0, 1)))
        if Core > 0.02 then
            for Dy = -3, 3 do
                for Dx = -8, 8 do
                    local Intensity = math.exp(-((Dx / 2) * (Dx / 2) + Dy * Dy) / 3.5) * Core
                    if Intensity > 0.25 and self:IsEmpty(self.LogoCenterY + Dy, self.LogoCenterX + Dx) then
                        self:Put(
                            self.LogoCenterY + Dy,
                            self.LogoCenterX + Dx,
                            Intensity > 0.7 and "@" or (Intensity > 0.45 and "*" or "+"),
                            Mix(Glow, { 255, 255, 255 }, Intensity)
                        )
                    end
                end
            end
        end

        --// Logo cells appear as their particle lands
        for _, Cell in ipairs(self.LogoCells) do
            if U >= Cell.Arrive then
                local Since = U - Cell.Arrive
                local Wave = math.max(
                    0,
                    math.sin(((Cell.X - self.LogoX) + (Cell.Y - self.LogoY) * 0.8) * 0.28 - T * 2.2)
                ) ^ 12
                local Shine = Wave * 0.45 * Smooth(Clamp((U - 3.0) / 0.6, 0, 1))
                self:Put(
                    Cell.Y,
                    Cell.X,
                    Cell.Char,
                    Mix(Cell.Color, { 255, 255, 255 }, Clamp(1 - Since / 0.3, 0, 1) * 0.9 + Shine)
                )
            end
        end

        --// Shockwave once the logo is complete
        local Wave = U - 2.5
        if Wave > 0 and Wave < 1 then
            for Dy = -12, 12 do
                for Dx = -60, 60 do
                    local Dist = math.sqrt((Dx / 2) * (Dx / 2) + Dy * Dy)
                    if math.abs(Dist - Wave * 30) < 0.8 and Noise(Dx + 3, Dy + 1) < 0.7 * (1 - Wave) then
                        local Row, Col = self.LogoCenterY + Dy, self.LogoCenterX + Dx
                        if Row >= 0 and Row < self.BarY - 1 and self:IsEmpty(Row, Col) then
                            self:Put(Row, Col, ".", Mix(Glow, Theme.Dim, Wave))
                        end
                    end
                end
            end
        end
    end

    --// Big title
    if Big > 0 then
        for _, Cell in ipairs(self.BigCells) do
            local Dist = math.abs(Cell[2] - self.BigWidth / 2) / (self.BigWidth / 2)
            local Reveal = Dist * 0.7
            local X = self.BigX + Cell[2]
            if Big >= Reveal then
                if Big < Reveal + 0.15 then
                    local Pick = (math.floor(T * 30) + Cell[2] * 7 + Cell[1] * 3) % #Scramble + 1
                    self:Put(Cell[1], X, string.sub(Scramble, Pick, Pick), { 255, 255, 255 })
                else
                    local Color = Mix(Theme.Title[1], Theme.Title[2], Cell[2] / self.BigWidth)
                    local Sweep = math.max(0, math.sin((Cell[2] / self.BigWidth) * 3.2 - T * 2.4)) ^ 10
                    Color = Mix(Color, { 255, 255, 255 }, Sweep * 0.55 + (U < 4.2 and Context.Flash * 0.2 or 0))
                    self:Put(Cell[1], X, "#", Color)
                end
            end
        end
        if Big > 0.8 then
            local Width = 62
            for Index = 0, Width - 1 do
                local Dist = math.abs(Index - (Width - 1) / 2) / ((Width - 1) / 2)
                self:Put(
                    5,
                    math.floor((self.Cols - Width) / 2) + Index,
                    Dist < 0.25 and "=" or (Dist < 0.75 and "-" or "."),
                    Mix(Theme.Title[2], Theme.Dim, Dist)
                )
            end
        end
    end

    --// Login panel
    if S.Mode == "Login" or (S.PanelOut or 0) < 1 then
        self:DrawPanel(S, Context)
    end

    --// Status and progress bar
    if Loading and T > 0.9 then
        local Failed = S.Error ~= nil
        local StatusText = S.Status or ""
        local StatusColor = Mix(Theme.Text, { 255, 255, 255 }, Context.Flash * 0.6)
        if Failed then
            StatusText, StatusColor = "x " .. S.Error, Theme.Bad
        elseif Done then
            StatusText = U > 3.0 and "Welcome to Kyo Hub" or (U > 0.5 and "Forging the hub..." or "Ready")
            StatusText = "> " .. StatusText
        else
            StatusText = "> " .. StatusText .. (math.floor(T * 2) % 2 == 1 and "_" or " ")
        end
        self:PutCentered(self.BarY, StatusText, StatusColor)

        local Width = 58
        local Inner = Width - 2
        local Filled = Round(Inner * Progress / 100)
        local Start = math.floor((self.Cols - (Width + 6)) / 2)
        self:Put(self.BarY + 1, Start, "[", Theme.Dim)
        for Index = 0, Inner - 1 do
            local Char, Color = "-", Theme.Dim
            if Index < Filled then
                Char = (Index == Filled - 1 and not Done) and ">" or "="
                Color = Mix(Theme.Bar[1], Theme.Bar[2], Index / Inner)
                if Failed then
                    Color = Mix(Theme.Bad, Theme.Dim, Index / Inner)
                else
                    local Pulse = math.max(0, math.sin(Index * 0.25 - T * 5)) ^ 12
                    Color = Mix(Color, { 255, 255, 255 }, Context.Flash * 0.5 + Pulse * 0.3)
                end
            end
            self:Put(self.BarY + 1, Start + 1 + Index, Char, Color)
        end
        self:Put(self.BarY + 1, Start + 1 + Inner, "]", Theme.Dim)
        self:PutText(self.BarY + 1, Start + Inner + 3, string.format("%3d%%", Round(Progress)), Theme.Text)
    end

    return self:ToText()
end

function Renderer:ToText()
    local Lines = {}
    local Chars, Runs = 0, 0
    for Row = 1, self.Rows do
        local Parts, Current = {}, nil
        local RowChars, RowColors = self.Chars[Row], self.Colors[Row]
        for Col = 1, self.Cols do
            local Char = RowChars[Col]
            if Char ~= " " then
                local Key = RowColors[Col]
                if Key ~= Current then
                    if Current then
                        table.insert(Parts, "</font>")
                    end
                    table.insert(Parts, ColorTag(Key))
                    Current = Key
                    Runs = Runs + 1
                end
                table.insert(Parts, Escape[Char] or Char)
                Chars = Chars + 1
            else
                table.insert(Parts, " ")
            end
        end
        if Current then
            table.insert(Parts, "</font>")
        end
        table.insert(Lines, table.concat(Parts))
    end

    self.LastChars, self.LastRuns = Chars, Runs
    return table.concat(Lines, "\n")
end

--// GUI
local function ParentGui(Gui)
    pcall(protectgui or function() end, Gui)
    local Parent = nil
    if gethui then
        local Success, Result = pcall(gethui)
        if Success then
            Parent = Result
        end
    end
    if Parent == nil then
        Parent = GetService("CoreGui")
    end
    Gui.Parent = Parent
end

local function ToColor3(Rgb)
    return Color3.fromRGB(Round(Rgb[1]), Round(Rgb[2]), Round(Rgb[3]))
end

function AsciiScreen.new(Options)
    Options = Options or {}
    local RunService = GetService("RunService")
    local TextService = GetService("TextService")
    local HttpService = GetService("HttpService")

    local Self = setmetatable({}, AsciiScreen)
    Self.Theme = Options.Theme or AsciiScreen.ThemeFromHex({})
    Self.Data = Options.Data or AsciiScreen.LoadData(Options)
    Self.Renderer = Renderer.new(Self.Data, Self.Theme)
    Self.Title = Options.Title or "Kyo Hub"
    Self.Mode = "Login"
    Self.Clock = 0
    Self.Progress = 0
    Self.Target = 0
    Self.Status = "Initializing"
    Self.Connections = {}
    Self.Hits = {}
    Self.Destroyed = false

    --// Metrics of the monospaced font (per 1px of TextSize)
    local Measured = TextService:GetTextSize("M", 20, Enum.Font.Code, Vector2.new(10000, 10000))
    Self.CharWidth = Measured.X / 20
    Self.LineHeight = Measured.Y / 20
    if Self.CharWidth <= 0 or Self.LineHeight <= 0 then
        Self.CharWidth, Self.LineHeight = 0.55, 1
    end

    local Viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
    local Wanted = Options.Size or Vector2.new(560, 340)
    local Width, Height = math.min(Wanted.X, Viewport.X - 24), math.min(Wanted.Y, Viewport.Y - 24)

    local Gui = Instance.new("ScreenGui")
    Gui.Name = HttpService:GenerateGUID(false)
    Gui.DisplayOrder = 1000
    Gui.ResetOnSpawn = false
    Gui.IgnoreGuiInset = true
    Gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    ParentGui(Gui)

    local Window = Instance.new("Frame")
    Window.Name = "Window"
    Window.AnchorPoint = Vector2.new(0.5, 0.5)
    Window.Position = UDim2.fromScale(0.5, 0.5)
    Window.Size = UDim2.fromOffset(Width, Height)
    Window.BackgroundColor3 = ToColor3(Self.Theme.Panel)
    Window.BorderSizePixel = 0
    Window.ClipsDescendants = true
    Window.Parent = Gui

    local Corner = Instance.new("UICorner")
    Corner.CornerRadius = UDim.new(0, 8)
    Corner.Parent = Window

    local Stroke = Instance.new("UIStroke")
    Stroke.Color = ToColor3(Self.Theme.Outline)
    Stroke.Thickness = 1
    Stroke.Parent = Window

    local TitleBar = Instance.new("TextLabel")
    TitleBar.BackgroundTransparency = 1
    TitleBar.Size = UDim2.new(1, -24, 0, 30)
    TitleBar.Position = UDim2.fromOffset(12, 0)
    TitleBar.Font = Enum.Font.GothamBold
    TitleBar.Text = Self.Title
    TitleBar.TextSize = 13
    TitleBar.TextColor3 = ToColor3(Self.Theme.Text)
    TitleBar.TextXAlignment = Enum.TextXAlignment.Left
    TitleBar.Parent = Window

    local Body = Instance.new("Frame")
    Body.Name = "Body"
    Body.Position = UDim2.fromOffset(0, 30)
    Body.Size = UDim2.new(1, 0, 1, -30)
    Body.BackgroundColor3 = ToColor3(Self.Theme.Background)
    Body.BorderSizePixel = 0
    Body.ClipsDescendants = true
    Body.Parent = Window

    local Art = Instance.new("TextLabel")
    Art.Name = "Art"
    Art.AnchorPoint = Vector2.new(0.5, 0.5)
    Art.Position = UDim2.fromScale(0.5, 0.5)
    Art.BackgroundTransparency = 1
    Art.Font = Enum.Font.Code
    Art.RichText = true
    Art.Text = ""
    Art.TextColor3 = Color3.new(1, 1, 1)
    Art.TextXAlignment = Enum.TextXAlignment.Left
    Art.TextYAlignment = Enum.TextYAlignment.Top
    Art.TextWrapped = false
    Art.LineHeight = 1
    Art.Parent = Body

    Self.Gui, Self.Window, Self.Stroke, Self.TitleBar, Self.Body, Self.Art = Gui, Window, Stroke, TitleBar, Body, Art

    --// Hidden text box that captures typing (and pasting) for the key field
    local KeyBox = Instance.new("TextBox")
    KeyBox.Name = "Key"
    KeyBox.BackgroundTransparency = 1
    KeyBox.TextTransparency = 1
    KeyBox.PlaceholderText = ""
    KeyBox.Text = ""
    KeyBox.ClearTextOnFocus = false
    KeyBox.Font = Enum.Font.Code
    KeyBox.TextXAlignment = Enum.TextXAlignment.Left
    KeyBox.Visible = false
    KeyBox.Parent = Art
    Self.KeyBox = KeyBox

    table.insert(
        Self.Connections,
        Body:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
            Self:Fit()
        end)
    )

    table.insert(
        Self.Connections,
        RunService.Heartbeat:Connect(function(Delta)
            Self:Step(Delta)
        end)
    )

    Self:Fit()
    return Self
end

function AsciiScreen:Fit()
    if self.Destroyed then
        return
    end

    local Area = self.Body.AbsoluteSize
    local Rows, Cols = self.Renderer.Rows, self.Renderer.Cols
    local Size = math.floor(math.min((Area.X - 16) / (Cols * self.CharWidth), (Area.Y - 12) / (Rows * self.LineHeight)))
    Size = Clamp(Size, 4, 40)

    self.TextSize = Size
    self.CellWidth, self.CellHeight = Size * self.CharWidth, Size * self.LineHeight
    self.Art.TextSize = Size
    self.Art.Size = UDim2.fromOffset(math.ceil(self.CellWidth * Cols) + 4, math.ceil(self.CellHeight * Rows) + 2)
    self:Place()
end

--// Invisible inputs on top of the ASCII cells of the login panel
function AsciiScreen:Place()
    local Layout = self.Renderer.Layout
    local function Position(Row, Col)
        return UDim2.fromOffset(Col * self.CellWidth, Row * self.CellHeight)
    end

    self.KeyBox.Position = Position(Layout.Field.Row, Layout.Field.Col)
    self.KeyBox.Size = UDim2.fromOffset(Layout.Field.Width * self.CellWidth, self.CellHeight)
    self.KeyBox.TextSize = self.TextSize

    for Name, Hit in pairs(self.Hits) do
        local Button = Layout.Buttons[Name]
        Hit.Position = Position(Button.Row, Button.Col)
        Hit.Size = UDim2.fromOffset(Button.Width * self.CellWidth, self.CellHeight)
    end
end

function AsciiScreen:AddHit(Name, Callback)
    local Hit = Instance.new("TextButton")
    Hit.Name = Name
    Hit.BackgroundTransparency = 1
    Hit.Text = ""
    Hit.AutoButtonColor = false
    Hit.ZIndex = 5
    Hit.Parent = self.Art
    table.insert(
        self.Connections,
        Hit.Activated:Connect(function()
            Callback()
        end)
    )
    self.Hits[Name] = Hit
    self:Place()
end

--// Main loop
function AsciiScreen:Step(Delta)
    if self.Destroyed then
        return
    end

    self.Clock = self.Clock + Delta
    self.Accumulator = (self.Accumulator or 0) + Delta

    --// The shown progress follows the real one, never going backwards
    if self.Mode == "Loading" and self.Error == nil then
        self.Progress = math.min(self.Target, self.Progress + Delta * 38)
        if self.Progress >= 100 and self.DoneAt == nil and self.Finishing then
            self.DoneAt = self.Clock
        end
    end

    local Fade = 0
    if self.MenuAt then
        Fade = Clamp((self.Clock - self.MenuAt) / FadeTime, 0, 1)
        self.Window.BackgroundTransparency = Fade
        self.Stroke.Transparency = Fade
        self.TitleBar.TextTransparency = Fade
        self.Body.BackgroundTransparency = Fade
        if Fade >= 1 then
            self:Destroy()
            return
        end
    end

    if self.Accumulator < 1 / 24 then
        return
    end
    self.Accumulator = 0

    local U = self.DoneAt and (self.Clock - self.DoneAt) or nil
    if U and U >= Timing.Menu and self.MenuAt == nil then
        self.MenuAt = self.Clock
        if self.OnMenu then
            task.spawn(self.OnMenu)
        end
    end

    local State = {
        T = self.Clock,
        Mode = self.Mode,
        P = self.Progress,
        U = U,
        Status = self.Status,
        Error = self.Error,
        Panel = self.Panel,
        PanelOut = self.PanelOut,
        Fade = Fade,
    }

    if self.Panel then
        self.Panel.Field = self:MaskedKey()
        self.Panel.Focused = self.KeyBox:IsFocused()
    end
    if self.PanelOutStart then
        self.PanelOut = Clamp((self.Clock - self.PanelOutStart) / 0.6, 0, 1)
        State.PanelOut = self.PanelOut
        if self.PanelOut >= 1 then
            self.Panel, self.PanelOutStart = nil, nil
        end
    end

    self.Art.Text = self.Renderer:Frame(State)
end

--// Shows the first 4 and last 4 characters of the key, the rest stays hidden
function AsciiScreen:MaskedKey()
    local Text = self.KeyText or ""
    if #Text <= 8 then
        return Text
    end
    return string.sub(Text, 1, 4) .. string.rep("*", #Text - 8) .. string.sub(Text, -4)
end

--// Login: yields until the Validate handler accepts a key, then returns its result
function AsciiScreen:RunLogin(Handlers)
    assert(typeof(Handlers.Validate) == "function", "AsciiScreen: Handlers.Validate is required")

    self.Mode = "Login"
    self.KeyText = ""
    self.Panel = {
        Remember = Handlers.Remember ~= false,
        Message = "",
        Kind = "info",
        GetKeyEnabled = typeof(Handlers.GetKey) == "function",
    }

    local Panel = self.Panel
    local Busy = false
    local Result = nil

    local function Say(Kind, Message, Shake)
        Panel.Kind, Panel.Message = Kind, Message
        if Shake then
            Panel.ShakeUntil = self.Clock + 0.45
        end
    end

    local function Clean(Text)
        return (string.gsub(Text, "[^%a]", ""))
    end

    local function Submit(Key)
        if Busy or Panel.Accepted then
            return
        end

        Key = Clean(Key or self.KeyText)
        if #Key == 0 then
            Say("bad", "Type your key first", true)
            return
        end
        if #Key ~= 32 then
            Say("bad", "Invalid key format (32 letters)", true)
            return
        end

        Busy = true
        Panel.Busy = true
        Panel.Info = nil
        Say("busy", "Verifying key...")
        task.spawn(function()
            local Success, Answer = pcall(Handlers.Validate, Key)
            if not Success then
                Answer = { Ok = false, Message = "Unexpected error, try again" }
            end

            if Answer.Ok then
                Panel.Accepted = true
                Say("ok", Answer.Message or "Key accepted")
                Panel.Info = Answer.Summary
                Answer.Key = Key
                Answer.Remember = Panel.Remember
                if Handlers.OnAccepted then
                    pcall(Handlers.OnAccepted, Answer, Key, Panel.Remember)
                end
                task.wait(1.4)
                Result = Answer
            else
                Panel.Busy = false
                Busy = false
                Say("bad", Answer.Message or "Key rejected", true)
            end
        end)
    end

    self.KeyBox.Visible = true
    table.insert(
        self.Connections,
        self.KeyBox:GetPropertyChangedSignal("Text"):Connect(function()
            local Cleaned = string.sub(Clean(self.KeyBox.Text), 1, 64)
            if Cleaned ~= self.KeyBox.Text then
                self.KeyBox.Text = Cleaned
            end
            self.KeyText = Cleaned
            if Panel.Kind == "bad" then
                Say("info", "")
            end
        end)
    )
    table.insert(
        self.Connections,
        self.KeyBox.FocusLost:Connect(function(EnterPressed)
            if EnterPressed then
                Submit()
            end
        end)
    )

    self:AddHit("Verify", function()
        Submit()
    end)
    self:AddHit("GetKey", function()
        if typeof(Handlers.GetKey) ~= "function" then
            return
        end
        local Success, Done, Message = pcall(Handlers.GetKey)
        if Success and Done then
            Say("ok", Message or "Link copied to your clipboard")
        else
            Say("bad", (Success and Message) or "Could not copy the link", true)
        end
    end)
    self:AddHit("Remember", function()
        Panel.Remember = not Panel.Remember
    end)

    if Handlers.SavedKey and #Handlers.SavedKey == 32 then
        self.KeyBox.Text = Handlers.SavedKey
        Say("info", "Checking your saved key...")
        task.delay(0.8, function()
            Submit(Handlers.SavedKey)
        end)
    else
        task.defer(function()
            if not self.Destroyed then
                self.KeyBox:CaptureFocus()
            end
        end)
    end

    while Result == nil and not self.Destroyed do
        task.wait(0.1)
    end

    for _, Name in ipairs({ "Verify", "GetKey", "Remember" }) do
        if self.Hits[Name] then
            self.Hits[Name]:Destroy()
            self.Hits[Name] = nil
        end
    end
    self.KeyBox.Visible = false
    self.KeyBox.Text = ""
    self.KeyText = ""
    return Result
end

--// Loading
function AsciiScreen:StartLoading()
    self.Mode = "Loading"
    self.Progress, self.Target, self.Error = 0, 0, nil
    self.PanelOutStart = self.Clock
end

function AsciiScreen:SetProgress(Percent, Status)
    self.Target = math.max(self.Target, Clamp(Percent, 0, 100))
    if Status then
        self.Status = Status
    end
end

function AsciiScreen:SetStatus(Status)
    self.Status = Status
end

function AsciiScreen:Fail(Message)
    self.Error = Message
end

--// Runs the touch -> vortex -> logo -> title sequence, then calls OnMenu (show your real menu there)
function AsciiScreen:Finish(OnMenu)
    self.OnMenu = OnMenu
    self.Finishing = true
    self.Target = 100
end

function AsciiScreen:Destroy()
    if self.Destroyed then
        return
    end
    self.Destroyed = true
    for _, Connection in ipairs(self.Connections) do
        Connection:Disconnect()
    end
    if self.Gui then
        self.Gui:Destroy()
    end
end

return AsciiScreen
