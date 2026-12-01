# ASCII login + loading screen

Animated ASCII login panel and loading screen for the Kyo UI lib, with real key validation through Luarmor.

Files:
- `addons/AsciiScreen.lua`: renderer, login panel, loading bar, hands -> logo vortex and title morph.
- `addons/KeyGate.lua`: Luarmor key check, tier text, optional saved key, free key link, lockout.
- `assets/ascii/KyoAscii.json`: frame data for the hands and the logo (cached in `KyoHub/KyoAscii.json`).
- `ExampleAscii.lua`: demo with the Carbon Purple theme.

## Configure (nothing private lives in the repo)

```lua
getgenv().KyoConfig = {
    PaidScriptId = "hash at the end of your paid loader url",
    FreeScriptId = "hash at the end of your free loader url",
    GetKeyUrl = "your luarmor free key link", -- optional
    Repo = "https://raw.githubusercontent.com/zKiroNany/idk-anymore/ascii-loading/", -- optional
}
loadstring(game:HttpGet("https://raw.githubusercontent.com/zKiroNany/idk-anymore/ascii-loading/ExampleAscii.lua"))()
```

## Flow

1. `Screen:RunLogin(Gate:Handlers())` shows the ASCII panel and yields until Luarmor says `KEY_VALID`.
2. `Screen:StartLoading()` then `Screen:SetProgress(Percent, Status)` after each real step.
3. `Screen:Finish(OnMenu)` plays the touch, vortex, logo and big title sequence, then calls `OnMenu`.
4. `Gate:LoadScript()` asks Luarmor for the protected script that matches the key.

## Security notes

- The key is checked by Luarmor, the protected script is only delivered after `KEY_VALID`.
- The script ids (the hash in the loader url) are public by design. The Luarmor admin API key must never be in client code.
- The tier shown in the panel is cosmetic. Gate paid features inside the protected script with `LRM_IsUserPremium`.
- The key is masked in the panel, never printed or logged. Saving it to `KyoHub/Key.txt` is opt-in.
- 5 wrong attempts lock the panel for 30 seconds.
