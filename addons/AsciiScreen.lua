--// AsciiScreen
--// Animated ASCII loading screen for the Kyo UI lib.
--// The renderer (pure Lua, no Roblox instances) builds one RichText string per frame, the GUI wrapper shows it
--// inside a modal sized to fit the art.
--//
--// Flow: AsciiScreen.new -> SetProgress (real work) -> Finish(OnMenu)
--//   * the hands get closer with the real progress, a galaxy grows between the fingertips,
--//   * at 100% the hands swirl into the Kyo Hub logo, the title grows and OnMenu is called so you can show the real menu.
--//   * colors come from the UI lib scheme (ThemeFromLibrary), so every theme recolors the screen.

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
local FingerFps = 12
local MenuDelay = 4.6
local FadeTime = 0.55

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
    Text = "e9ddff",
    Bad = "ff6e82",
    Background = "0a090c",
    Outline = "2a1f3d",
}

function AsciiScreen.ThemeFromHex(Input)
    Input = Input or {}
    local function Pick(Name)
        return HexToRgb(Input[Name] or Palette[Name])
    end

    local Accent, AccentAlt, Background = Pick("Accent"), Pick("AccentAlt"), Pick("Background")
    local White = { 255, 255, 255 }
    return {
        Background = Background,
        Outline = Mix(Background, Accent, 0.35),
        Accent = Accent,
        Hand = { Mix(Background, Accent, 0.3), AccentAlt, Accent, Mix(Accent, White, 0.55), White },
        Glow = Mix(Accent, White, 0.45),
        Title = { Accent, Mix(Accent, White, 0.6) },
        Bar = { AccentAlt, Mix(Accent, White, 0.5) },
        Dim = Mix(Background, Accent, 0.5),
        Text = Pick("Text"),
        Bad = Pick("Bad"),
    }
end

--// Builds the theme from the live UI lib scheme (background, accent and the automatic gradient color)
function AsciiScreen.ThemeFromLibrary(Library)
    local Scheme = Library.Scheme
    local Success, Color1, Color2 = pcall(function()
        return Library:GetGradientColors()
    end)
    if not Success then
        Color1, Color2 = Scheme.AccentColor, Scheme.AccentColor
    end

    return AsciiScreen.ThemeFromHex({
        Accent = Color1:ToHex(),
        AccentAlt = Color2:ToHex(),
        Background = Scheme.BackgroundColor:ToHex(),
        Text = Scheme.FontColor:ToHex(),
    })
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

--// Galaxy: spiral arms with differential rotation (the center spins faster than the edge)
function Renderer:DrawGalaxy(Context, On, Speed, Squeeze)
    local Theme = self.Theme
    local White = { 255, 255, 255 }
    local Arms = 3
    local Count = Round(70 + 190 * On)
    local MaxRadius = (1.4 + 6.4 * On) * Squeeze
    local Tilt = 0.86

    --// Soft core
    local Sigma = (0.6 + 1.3 * On) * Squeeze
    for Dy = -4, 4 do
        for Dx = -10, 10 do
            local Dist = math.sqrt((Dx / 2) * (Dx / 2) + Dy * Dy)
            local Intensity = math.exp(-(Dist * Dist) / (2 * Sigma * Sigma + 0.01)) * (0.4 + 0.6 * On)
            local Row, Col = Round(Context.Cy + Dy), Round(Context.Cx + Dx)
            if Intensity > 0.3 and self:IsEmpty(Row, Col) then
                local Char = Intensity > 0.75 and "@" or (Intensity > 0.5 and "#" or "*")
                self:Put(Row, Col, Char, Mix(Theme.Glow, White, Clamp(Intensity - 0.2, 0, 1)))
            end
        end
    end

    for Index = 1, Count do
        local Arm = Index % Arms
        local Fraction = Noise(Index, 1) ^ 0.75
        local Radius = Fraction * MaxRadius
        local Spin = Context.T * Speed * 1.1 / (0.35 + Fraction)
        local Angle = Arm * Tau / Arms + Fraction * 3.4 + Spin + (Noise(Index, 2) - 0.5) * (0.5 + 0.9 * Fraction)
        local X = Context.Cx + 2 * Radius * math.cos(Angle)
        local Y = Context.Cy + Tilt * Radius * math.sin(Angle)
        if self:IsEmpty(Y, X) then
            local Char = "."
            if Fraction < 0.18 then
                Char = "@"
            elseif Fraction < 0.38 then
                Char = "#"
            elseif Fraction < 0.6 then
                Char = Noise(Index, 3) < 0.5 and "*" or "+"
            elseif Fraction < 0.82 then
                Char = ":"
            end

            local Color = Gradient({ White, Theme.Glow, Theme.Hand[3], Theme.Hand[2] }, Fraction)
            local Twinkle = 0.75 + 0.25 * math.sin(Context.T * 6 + Index)
            self:Put(Y, X, Char, Mix(Theme.Hand[1], Color, Twinkle))
        end
    end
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
    local Loading = true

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

    --// Galaxy between the fingertips: grows with the progress, spins faster and collapses when the hands touch
    local GalaxyOn = math.max(Context.Amt, Done and 1 or 0) * (1 - Smooth(Clamp((U - 1.9) / 0.8, 0, 1)))
    if GalaxyOn > 0.02 then
        local Collapse = Smooth(Clamp((U - 1.0) / 1.2, 0, 1))
        self:DrawGalaxy(Context, GalaxyOn, 1 + (Done and U * 2.5 or 0), 1 - 0.75 * Collapse)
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

    --// Faint star dust so the background is never flat
    local Dust = (S.Dust ~= false)
    if Dust then
        for Row = 2, self.BarY - 2 do
            for Col = 0, self.Cols - 1 do
                if self.Chars[Row + 1][Col + 1] == " " then
                    local Seed = Noise(Col * 1.7, Row * 2.3)
                    if Seed < 0.022 then
                        local Twinkle = 0.5 + 0.5 * math.sin(T * (0.8 + Seed * 40) + Seed * 300)
                        self:Put(
                            Row,
                            Col,
                            Twinkle > 0.88 and "+" or ".",
                            Mix(Theme.Background, Theme.Accent, 0.22 + 0.4 * Twinkle)
                        )
                    end
                end
            end
        end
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

--// Options: Theme, Data or DataUrl (+ CachePath), Width (default 820), MenuSize (size of the real menu, default 660x460)
function AsciiScreen.new(Options)
    Options = Options or {}
    local RunService = GetService("RunService")
    local HttpService = GetService("HttpService")

    local Self = setmetatable({}, AsciiScreen)
    Self.Theme = Options.Theme or AsciiScreen.ThemeFromHex({})
    Self.Data = Options.Data or AsciiScreen.LoadData(Options)
    Self.Renderer = Renderer.new(Self.Data, Self.Theme)
    Self.Width = Options.Width or 820
    Self.MenuSize = Options.MenuSize or Vector2.new(660, 460)
    Self.Clock = 0
    Self.Progress = 0
    Self.Target = 0
    Self.Status = "Initializing"
    Self.Connections = {}
    Self.Destroyed = false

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
    Window.Size = UDim2.fromOffset(Self.Width, 400)
    Window.BorderSizePixel = 0
    Window.ClipsDescendants = true
    Window.Parent = Gui

    local Corner = Instance.new("UICorner")
    Corner.CornerRadius = UDim.new(0, 10)
    Corner.Parent = Window

    local Stroke = Instance.new("UIStroke")
    Stroke.Thickness = 1
    Stroke.Parent = Window

    --// The label fills the window and centers the text, so the art is always centered no matter the font metrics
    local Art = Instance.new("TextLabel")
    Art.Name = "Art"
    Art.BackgroundTransparency = 1
    Art.Size = UDim2.fromScale(1, 1)
    Art.Font = Enum.Font.Code
    Art.RichText = true
    Art.Text = ""
    Art.TextColor3 = Color3.new(1, 1, 1)
    Art.TextXAlignment = Enum.TextXAlignment.Center
    Art.TextYAlignment = Enum.TextYAlignment.Center
    Art.TextWrapped = false
    Art.LineHeight = 1
    Art.Parent = Window

    Self.Gui, Self.Window, Self.Stroke, Self.Art = Gui, Window, Stroke, Art
    Self:SetTheme(Self.Theme)
    Self:Fit()

    table.insert(
        Self.Connections,
        RunService.Heartbeat:Connect(function(Delta)
            Self:Step(Delta)
        end)
    )

    return Self
end

function AsciiScreen:SetTheme(Theme)
    self.Theme = Theme
    self.Renderer.Theme = Theme
    self.Window.BackgroundColor3 = ToColor3(Theme.Background)
    self.Stroke.Color = ToColor3(Theme.Outline)
end

--// Picks the biggest TextSize whose real rendered size fits the screen, then wraps the window around the art
function AsciiScreen:Fit()
    if self.Destroyed then
        return
    end

    local Camera = workspace.CurrentCamera
    local Viewport = Camera and Camera.ViewportSize or Vector2.new(1280, 720)
    local MaxWidth = math.min(self.Width, Viewport.X - 32)
    local MaxHeight = Viewport.Y - 48
    local Rows, Cols = self.Renderer.Rows, self.Renderer.Cols
    local Line = string.rep("M", Cols)
    local Sample = string.rep(Line .. "\n", Rows - 1) .. Line

    local Art = self.Art
    Art.RichText = false
    Art.Text = Sample

    local Bounds = Vector2.new(0, 0)
    local Size = 40
    while Size > 4 do
        Art.TextSize = Size
        Bounds = Art.TextBounds
        if Bounds.X <= MaxWidth - 28 and Bounds.Y <= MaxHeight - 24 then
            break
        end
        Size = Size - 1
    end
    Art.TextSize = Size
    Art.RichText = true
    Art.Text = ""

    self.TextSize = Size
    self.FitSize = Vector2.new(math.ceil(Bounds.X) + 28, math.ceil(Bounds.Y) + 24)
    self.Window.Size = UDim2.fromOffset(self.FitSize.X, self.FitSize.Y)
end

--// Main loop
function AsciiScreen:Step(Delta)
    if self.Destroyed then
        return
    end

    self.Clock = self.Clock + Delta
    self.Accumulator = (self.Accumulator or 0) + Delta

    --// The shown progress follows the real one, never going backwards
    if self.Error == nil then
        self.Progress = math.min(self.Target, self.Progress + Delta * 38)
        if self.Progress >= 100 and self.DoneAt == nil and self.Finishing then
            self.DoneAt = self.Clock
        end
    end

    --// Menu hand-off: the window shrinks to the size of the real menu while both cross-fade
    local Fade = 0
    if self.MenuAt then
        local Step = Clamp((self.Clock - self.MenuAt) / FadeTime, 0, 1)
        Fade = Smooth(Step)
        local Size = Vector2.new(self.FitSize.X, self.FitSize.Y):Lerp(self.MenuSize, Fade)
        self.Window.Size = UDim2.fromOffset(Size.X, Size.Y)
        self.Window.BackgroundTransparency = Fade
        self.Stroke.Transparency = Fade
        self.Art.TextTransparency = Fade
        if Step >= 1 then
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

    self.Art.Text = self.Renderer:Frame({
        T = self.Clock,
        Mode = "Loading",
        P = self.Progress,
        U = U,
        Status = self.Status,
        Error = self.Error,
    })
end

--// Progress and status follow the real work, call it after every step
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
