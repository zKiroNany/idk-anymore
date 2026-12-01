# ASCII loading screen

Animated ASCII loading screen for the Kyo UI lib. Colors come from the UI lib scheme, so every theme recolors it.

Files:
- `addons/AsciiScreen.lua`: renderer and modal (hands, spinning galaxy, vortex into the logo, big title, progress bar).
- `assets/ascii/KyoAscii.json`: frame data for the hands and the logo (cached in `KyoHub/KyoAscii.json`).
- `ExampleAscii.lua`: demo with the Carbon Purple theme and a "Replay animation" button.
- `addons/KeyGate.lua`: Luarmor key check (free + paid scripts). Not used by the example for now, the login panel was removed from the screen.

## Usage

```lua
local Screen = AsciiScreen.new({
    DataUrl = Repo .. "assets/ascii/KyoAscii.json",
    CachePath = "KyoHub/KyoAscii.json",
    Theme = AsciiScreen.ThemeFromHex({ Accent = "8b4dff", AccentAlt = "5a2bd6", Background = "0a090c" }),
})

Screen:SetProgress(30, "Loading addons") --// after every real step
Screen:SetTheme(AsciiScreen.ThemeFromLibrary(Library)) --// once the lib theme is applied
Screen:Finish(function() --// at 100%: touch, vortex, logo, title, then this callback opens the menu
    Library:Toggle(true)
end)
```

## Notes

- The art is centered and sized from the real rendered text size, so it fits any viewport without clipping.
- The window shrinks to the menu size and cross-fades with the menu opening, there is no pop.
- The login panel code is in git history (commits `43617a2` and `0e29091`) if it comes back later.
