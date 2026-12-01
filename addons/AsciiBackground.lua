--// AsciiBackground
--// Looping ASCII animation used as the window background of the Default theme of the Kyo UI lib.
--// The renderer (pure Lua, no Roblox instances) builds one RichText string per frame, the wrapper shows it in a
--// TextLabel that sits behind the whole menu.
--//
--// Loop: the Creation of Adam hands get closer while a galaxy grows between the fingertips, they touch,
--// swirl into the Kyo Hub logo, the logo shines, fades out and the loop starts again.
--// Colors follow the UI lib scheme (accent, gradient color, background), so every theme recolors it live.
--//
--// Usage (the lib does this for you when a theme uses BackgroundImage = "ascii"):
--//   local Background = AsciiBackground.new({
--//       Parent = MainFrame,
--//       DataUrl = Repo .. "assets/ascii/KyoAscii.json",
--//       CachePath = "KyoHub/KyoAscii.json",
--//       GetTheme = function() return AsciiBackground.ThemeFromLibrary(Library) end,
--//       IsActive = function() return MainFrame.Visible end,
--//       GetScale = function() return Library.DPIScale end,
--//   })
--//   Background:SetTransparency(0.5)
--//   Background:Destroy()

local cloneref = cloneref or clonereference or function(Value)
    return Value
end

local function GetService(Name)
    return cloneref(game:GetService(Name))
end

local AsciiBackground = {}
AsciiBackground.__index = AsciiBackground

local Renderer = {}
Renderer.__index = Renderer
AsciiBackground.Renderer = Renderer

--// Constants
local Ramp = " .:-=+*#%@"
local Tau = math.pi * 2
local HandsY = 1
local ApproachShift = 34
local FingerFps = 12
local White = { 255, 255, 255 }
local Escape = { ["<"] = "&lt;", [">"] = "&gt;", ["&"] = "&amp;" }
local Hex = "0123456789abcdef"

--// Seconds of one loop: approach, then the touch / vortex / logo sequence, then the fade out
local Timing = {
    Approach = 6,
    Vortex = 0.5,
    Hold = 0.2,
    Show = 6,
    Fade = 0.9,
}
Timing.Total = Timing.Approach + Timing.Show + Timing.Fade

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
    Background = "0a090c",
}

function AsciiBackground.ThemeFromHex(Input)
    Input = Input or {}
    local function Pick(Name)
        return HexToRgb(Input[Name] or Palette[Name])
    end

    local Accent, AccentAlt, Background = Pick("Accent"), Pick("AccentAlt"), Pick("Background")
    return {
        Key = (Input.Accent or Palette.Accent) .. (Input.AccentAlt or Palette.AccentAlt) .. (Input.Background or Palette.Background),
        Background = Background,
        Accent = Accent,
        Hand = { Mix(Background, Accent, 0.3), AccentAlt, Accent, Mix(Accent, White, 0.55), White },
        Glow = Mix(Accent, White, 0.45),
        Dim = Mix(Background, Accent, 0.5),
    }
end

--// Builds the theme from the live UI lib scheme (background, accent and the automatic gradient color)
function AsciiBackground.ThemeFromLibrary(Library)
    local Scheme = Library.Scheme
    local Success, Color1, Color2 = pcall(function()
        return Library:GetGradientColors()
    end)
    if not Success then
        Color1, Color2 = Scheme.AccentColor, Scheme.AccentColor
    end

    return AsciiBackground.ThemeFromHex({
        Accent = Color1:ToHex(),
        AccentAlt = Color2:ToHex(),
        Background = Scheme.BackgroundColor:ToHex(),
    })
end

--// Data (hands and logo frames), downloaded once and cached on disk
function AsciiBackground.LoadData(Options)
    local HttpService = GetService("HttpService")
    local Raw = Options.DataJson

    if Raw == nil and Options.CachePath and isfile and isfile(Options.CachePath) then
        local Success, Content = pcall(readfile, Options.CachePath)
        if Success and #Content > 1000 then
            Raw = Content
        end
    end

    if Raw == nil then
        assert(Options.DataUrl, "AsciiBackground: DataUrl is required")
        Raw = game:HttpGet(Options.DataUrl)
        if Options.CachePath and writefile then
            local Folder = string.match(Options.CachePath, "^(.+)/[^/]+$")
            if Folder and makefolder and isfolder and not isfolder(Folder) then
                pcall(makefolder, Folder)
            end
            pcall(writefile, Options.CachePath, Raw)
        end
    end

    local Data = HttpService:JSONDecode(Raw)
    assert(Data.cols and Data.rows and Data.k and Data.L and Data.R and Data.logo, "AsciiBackground: invalid data file")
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
    Self.Rows = HandsY + Data.rows + 1
    Self.HandShift = Round(Self.Cols / 2 - (Data.tipL[2] + Data.tipR[2] + 1) / 2)

    --// The logo is centered on the fingertips, where the galaxy spins
    local Logo = Data.logo
    Self.CenterY = HandsY + (Data.tipL[1] + Data.tipR[1]) / 2
    Self.LogoX = math.floor((Self.Cols - Logo.cols) / 2)
    Self.LogoY = math.max(0, Round(Self.CenterY - Logo.rows / 2))
    Self.LogoCenterX = Self.LogoX + Logo.cols / 2
    Self.LogoCenterY = Self.LogoY + Logo.rows / 2

    Self.Chars = {}
    Self.Colors = {}
    for Row = 1, Self.Rows do
        Self.Chars[Row] = {}
        Self.Colors[Row] = {}
    end

    Self.Brightness = 1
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
                Color = Mix(Color, White, Shimmer * 0.2)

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
--// S.T = running clock (finger animation, shimmer), S.L = time inside the loop, S.P = approach 0..100,
--// S.U = seconds since the hands touched (nil while approaching), S.Fade = 0..1 fade out at the end of the loop
function Renderer:Frame(S)
    local Theme = self.Theme
    local Data = self.Data
    local T, L = S.T, S.L
    self:Clear()
    self.Brightness = Clamp(L / 0.6, 0, 1) * (1 - (S.Fade or 0))

    local Progress = S.P or 0
    local Done = S.U ~= nil
    local U = S.U or 0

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

    local Intro = (1 - EaseOut(Clamp(L / 1.3, 0, 1))) * 40
    local Shift = Round(ApproachShift * (1 - Progress / 100) + Intro)
    local DxL, DxR = -Shift + self.HandShift, Shift + self.HandShift
    local TipL, TipR = Data.tipL[2] + DxL, Data.tipR[2] + DxR
    local Context = {
        T = T,
        Cx = (TipL + TipR) / 2 + 0.5,
        Cy = self.CenterY,
        Amt = Smooth(Clamp((Progress - 35) / 65, 0, 1)),
        Pulse = 0.5 + 0.5 * math.sin(T * 5.2),
        Flash = Done and math.exp(-U * 2) or 0,
    }
    local Glow = Theme.Glow

    --// Hands
    local Vortex = Done and U >= Timing.Vortex
    if not Vortex then
        self:DrawHand(Data.L[CurrentFrame + 1], DxL, Context)
        self:DrawHand(Data.R[CurrentFrame + 1], DxR, Context)

        if not Done then
            local Closeness = 1 - Clamp((TipR - TipL) / 40, 0, 1)
            for Col = math.ceil(TipL) + 1, math.floor(TipR) - 1 do
                local Chance = Context.Amt * (0.35 + 0.65 * Closeness) * 0.85
                if Noise(Col, math.floor(T * 16)) < Chance and self:IsEmpty(Context.Cy, Col) then
                    local Pick = math.floor(Noise(Col + 3, math.floor(T * 16)) * 5) + 1
                    self:Put(
                        Context.Cy,
                        Col,
                        string.sub("-~=.:", Pick, Pick),
                        Mix(Glow, White, Noise(Col, 7) * 0.6)
                    )
                end
            end
        end
    end

    --// Galaxy between the fingertips: grows with the approach, spins faster and collapses when the hands touch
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
                        self:Put(Row, Col, Noise(Dx + 9, Dy) < 0.5 and "*" or "+", Mix(Glow, White, 1 - U))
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
                    Part.Owner and Part.Owner.Color or White,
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
                            Mix(Glow, White, Intensity)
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
                    Mix(Cell.Color, White, Clamp(1 - Since / 0.3, 0, 1) * 0.9 + Shine)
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
                        if self:IsEmpty(Row, Col) then
                            self:Put(Row, Col, ".", Mix(Glow, Theme.Dim, Wave))
                        end
                    end
                end
            end
        end
    end

    --// Faint star dust so the background is never flat
    for Row = 0, self.Rows - 1 do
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

    return self:ToText()
end

function Renderer:ToText()
    local Lines = {}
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
                end
                table.insert(Parts, Escape[Char] or Char)
            else
                table.insert(Parts, " ")
            end
        end
        if Current then
            table.insert(Parts, "</font>")
        end
        table.insert(Lines, table.concat(Parts))
    end
    return table.concat(Lines, "\n")
end

--// GUI wrapper
--// Options: Parent (required), Data or DataUrl (+ CachePath), Theme or GetTheme, IsActive, GetScale,
--//          Fps (default 20), Transparency (0 = fully visible, default 0.5), Margin (default 10), ZIndex (default 0)
function AsciiBackground.new(Options)
    assert(Options and Options.Parent, "AsciiBackground: Parent is required")
    local RunService = GetService("RunService")

    local Self = setmetatable({}, AsciiBackground)
    Self.GetTheme = Options.GetTheme
    Self.Theme = Options.Theme or (Self.GetTheme and Self.GetTheme()) or AsciiBackground.ThemeFromHex({})
    Self.Data = Options.Data or AsciiBackground.LoadData(Options)
    Self.Renderer = Renderer.new(Self.Data, Self.Theme)
    Self.IsActive = Options.IsActive
    Self.GetScale = Options.GetScale
    Self.Interval = 1 / (Options.Fps or 20)
    Self.Margin = Options.Margin or 10
    Self.Clock = 0
    Self.Accumulator = 0
    Self.ThemeTimer = 0
    Self.Destroyed = false

    --// Clip frame: whatever happens to the text size, nothing is ever drawn outside the window
    local Clip = Instance.new("Frame")
    Clip.Name = "KyoAsciiBackgroundClip"
    Clip.Active = false
    Clip.BackgroundTransparency = 1
    Clip.BorderSizePixel = 0
    Clip.ClipsDescendants = true
    Clip.Position = UDim2.fromScale(0, 0)
    Clip.Size = UDim2.fromScale(1, 1)
    Clip.ZIndex = Options.ZIndex or 0
    Clip.Parent = Options.Parent
    Self.Clip = Clip

    --// The label fills the clip and centers the text, so the art stays centered whatever the window size is
    local Label = Instance.new("TextLabel")
    Label.Name = "KyoAsciiBackground"
    Label.Active = false
    Label.BackgroundTransparency = 1
    Label.Position = UDim2.fromScale(0, 0)
    Label.Size = UDim2.fromScale(1, 1)
    Label.ZIndex = Options.ZIndex or 0
    Label.Font = Enum.Font.Code
    Label.RichText = true
    Label.Text = ""
    Label.TextColor3 = Color3.new(1, 1, 1)
    Label.TextSize = 12
    Label.TextTransparency = Options.Transparency or 0.5
    Label.TextXAlignment = Enum.TextXAlignment.Center
    Label.TextYAlignment = Enum.TextYAlignment.Center
    Label.TextWrapped = false
    Label.LineHeight = 1
    Label.Parent = Clip
    Self.Label = Label

    Self:Fit()
    Self.Connections = {
        Options.Parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
            if Self.FitQueued or Self.Destroyed then
                return
            end
            Self.FitQueued = true
            task.defer(function()
                Self.FitQueued = false
                Self:Fit()
            end)
        end),
        RunService.Heartbeat:Connect(function(Delta)
            Self:Step(Delta)
        end),
    }

    --// First frame right away, so the label is never empty
    Self:Draw()
    return Self
end

--// Picks the biggest TextSize whose real rendered size fits inside the parent (the art is never clipped)
function AsciiBackground:Fit()
    if self.Destroyed then
        return
    end

    local Label = self.Label
    local Scale = self.GetScale and self.GetScale() or 1
    local Available = Vector2.new(
        Label.AbsoluteSize.X / Scale - self.Margin * 2,
        Label.AbsoluteSize.Y / Scale - self.Margin * 2
    )
    if Available.X <= 0 or Available.Y <= 0 then
        return
    end

    local Rows, Cols = self.Renderer.Rows, self.Renderer.Cols
    if self.RatioX == nil then
        --// Measures the real size of the monospace font once (linear in TextSize)
        local Line = string.rep("M", Cols)
        local Previous = Label.Text
        self.Measure = string.rep(Line .. "\n", Rows - 1) .. Line
        Label.RichText = false
        Label.TextSize = 100
        Label.Text = self.Measure
        local Bounds = Label.TextBounds
        Label.RichText = true
        Label.Text = Previous

        if Bounds.X > 0 and Bounds.Y > 0 then
            self.RatioX, self.RatioY = Bounds.X / 100, Bounds.Y / 100
        else
            self.RatioX, self.RatioY = Cols * 0.5, Rows
        end
    end

    local Size = Clamp(math.floor(math.min(Available.X / self.RatioX, Available.Y / self.RatioY)), 4, 100)
    Label.TextSize = Size

    --// The linear estimate is not exact: small sizes round every glyph to whole pixels, so the real text can come out wider.
    --// Measure it again at the chosen size and shrink until it really fits
    local Previous = Label.Text
    Label.RichText = false
    Label.Text = self.Measure
    while Size > 4 do
        local Bounds = Label.TextBounds
        if Bounds.X <= Available.X and Bounds.Y <= Available.Y then
            break
        end
        Size = Size - 1
        Label.TextSize = Size
    end
    Label.RichText = true
    Label.Text = Previous
end

function AsciiBackground:SetTheme(Theme)
    self.Theme = Theme
    self.Renderer.Theme = Theme
end

--// 0 = fully visible, 1 = hidden
function AsciiBackground:SetTransparency(Value)
    self.Label.TextTransparency = Clamp(Value, 0, 1)
end

function AsciiBackground:Draw()
    local Clock = self.Clock
    local Local = Clock % Timing.Total
    local Progress, U, Fade = 100, nil, 0

    if Local < Timing.Approach then
        Progress = 100 * Smooth(Local / Timing.Approach)
    else
        U = Local - Timing.Approach
        Fade = Clamp((U - Timing.Show) / Timing.Fade, 0, 1)
    end

    self.Label.Text = self.Renderer:Frame({
        T = Clock,
        L = Local,
        P = Progress,
        U = U,
        Fade = Fade,
    })
end

--// Main loop, paused while the menu is hidden
function AsciiBackground:Step(Delta)
    if self.Destroyed then
        return
    end
    if not self.Clip.Parent then
        self:Destroy()
        return
    end
    if self.IsActive and not self.IsActive() then
        return
    end

    self.Clock = self.Clock + Delta
    self.Accumulator = self.Accumulator + Delta
    if self.Accumulator < self.Interval then
        return
    end
    self.Accumulator = 0

    --// Follows the UI lib scheme, so a theme change recolors the art (checked a few times per second)
    self.ThemeTimer = self.ThemeTimer + 1
    if self.GetTheme and self.ThemeTimer >= 5 then
        self.ThemeTimer = 0
        local Success, Theme = pcall(self.GetTheme)
        if Success and Theme and Theme.Key ~= self.Theme.Key then
            self:SetTheme(Theme)
        end
    end

    self:Draw()
end

function AsciiBackground:Destroy()
    if self.Destroyed then
        return
    end
    self.Destroyed = true
    for _, Connection in ipairs(self.Connections or {}) do
        Connection:Disconnect()
    end
    if self.Clip then
        self.Clip:Destroy()
    end
end

return AsciiBackground
