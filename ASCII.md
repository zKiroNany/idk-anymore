# ASCII background

The Default theme draws a looping ASCII animation behind the whole menu: the Creation of Adam hands get closer while a galaxy grows between the fingertips, they touch, swirl into the Kyo Hub logo, the logo shines and fades out, then it starts again (about 13 seconds per loop).

Colors follow the UI lib scheme (accent, the automatic gradient color and the background color), so every theme recolors it live. The animation is paused while the menu is hidden.

Files:
- `addons/AsciiBackground.lua`: renderer and the TextLabel wrapper, loaded by the lib the first time a theme asks for it.
- `assets/ascii/KyoAscii.json`: frame data for the hands and the logo (cached on disk in `KyoHub/KyoAscii.json`).

## Usage

A theme turns it on with the background image value `ascii`:

```lua
ThemeManager:SetFolder("MyScript")
ThemeManager:ApplyToTab(Tabs.Settings) --// the Default theme already uses it
Library:SetBackgroundImage("ascii")    --// or set it by hand
Library:SetBackgroundImageTransparency(0.5) --// the Background Opacity slider does the same
```

Any other background (image link, video, GIF) replaces it, and picking the Default theme again brings it back.

## Archive

The old ASCII loading screen (progress bar, big title, key login) is archived in the branch `archive/ascii-loading-screen` (the original work is also still on `ascii-loading`). It is not used anymore.
