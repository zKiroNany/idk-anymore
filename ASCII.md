# ASCII background

The Default theme draws a looping ASCII animation behind the whole menu: the Creation of Adam hands get closer while a galaxy grows between the fingertips, they touch, swirl into the Kyo Hub logo, the logo shines and fades out, then it starts again (about 13 seconds per loop).

Colors follow the UI lib scheme (accent, the automatic gradient color and the background color), so every theme recolors it live. The animation is paused while the menu is hidden.

Files:
- `addons/AsciiBackground.lua`: renderer and the TextLabel wrapper, loaded by the lib the first time a theme asks for it.
- `assets/ascii/KyoAscii.json`: frame data for the hands and the logo (cached on disk in `KyoHub/KyoAscii.json`).

## Usage

A theme turns it on with the flag `AsciiBackground = true`. Nothing has to be typed in the Background Image box: while it is empty and the theme has the flag, the animation plays. A link, video or GIF typed there replaces it, and clearing the box brings it back.

```lua
local Theme = { FontColor = "ffffff", MainColor = "331a47", AccentColor = "8a50f0", BackgroundColor = "170f1c", OutlineColor = "4b316b", AsciiBackground = true }
ThemeManager:ApplyThemeData(Theme)
```

The built-in Default theme has the flag and loads when no other default theme is saved. The Background Opacity slider controls the animation.

## Archive

The old ASCII loading screen (progress bar, big title, key login) is archived in the branch `archive/ascii-loading-screen` (the original work is also still on `ascii-loading`). It is not used anymore.
