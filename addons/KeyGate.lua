--// KeyGate
--// Luarmor key validation for the ASCII login panel. Nothing secret is stored here:
--//   * the script id is public by design in Luarmor and comes from getgenv().KyoConfig (or Options)
--//   * the key is checked by Luarmor's servers and the protected script is only delivered after KEY_VALID
--//   * never put your Luarmor admin API key in client code
--//
--// Usage:
--//   getgenv().KyoConfig = { PaidScriptId = "<paid script id>", FreeScriptId = "<free script id>", GetKeyUrl = "<free key link>" }
--//   (the script id is the hash at the end of the loader url: .../loaders/<ScriptId>.lua)
--//   local Gate = KeyGate.new({})
--//   local Result = AsciiScreen:RunLogin(Gate:Handlers())
--//   Gate:LoadScript()  --// runs the protected script that matches the key (free or paid)

local KeyGate = {}
KeyGate.__index = KeyGate

local SdkUrl = "https://sdkapi-public.luarmor.net/library.lua"
local KeyLength = 32

--// Messages shown in the login panel for each Luarmor status code
local Messages = {
    KEY_VALID = "Key accepted",
    KEY_EXPIRED = "This key has expired",
    KEY_BANNED = "This key is blacklisted",
    KEY_HWID_LOCKED = "Key locked to another device (use /resethwid)",
    KEY_INCORRECT = "Key not found, check for typos",
    KEY_INVALID = "Invalid key format",
    SCRIPT_ID_INCORRECT = "Script is not configured correctly",
    SCRIPT_ID_INVALID = "Script is not configured correctly",
    INVALID_EXECUTOR = "This executor is not supported",
    SECURITY_ERROR = "Security check failed, try again",
    TIME_ERROR = "Your system clock is wrong, fix it and retry",
    UNKNOWN_ERROR = "Unknown error, try again in a moment",
}

--// Codes that mean the saved key is dead and should not be retried automatically
local DeadCodes = {
    KEY_EXPIRED = true,
    KEY_BANNED = true,
    KEY_INCORRECT = true,
    KEY_INVALID = true,
}

local function Config(Name)
    local Env = nil
    if getgenv then
        local Success, Result = pcall(getgenv)
        if Success then
            Env = Result
        end
    end
    local Table = Env and Env.KyoConfig
    if typeof(Table) == "table" then
        return Table[Name]
    end
    return nil
end

local function FormatDuration(Seconds)
    if Seconds <= 0 then
        return "expired"
    end
    local Days = math.floor(Seconds / 86400)
    local Hours = math.floor((Seconds % 86400) / 3600)
    local Minutes = math.floor((Seconds % 3600) / 60)
    if Days > 0 then
        return string.format("%dd %dh", Days, Hours)
    elseif Hours > 0 then
        return string.format("%dh %dm", Hours, Minutes)
    end
    return string.format("%dm", math.max(Minutes, 1))
end

function KeyGate.new(Options)
    Options = Options or {}
    local Self = setmetatable({}, KeyGate)
    --// One Luarmor script per tier. A key is tried against the paid script first, then the free one
    Self.Scripts = {
        { Tier = "Premium", Id = Options.PaidScriptId or Config("PaidScriptId") },
        {
            Tier = "Free",
            Id = Options.FreeScriptId or Config("FreeScriptId") or Options.ScriptId or Config("ScriptId"),
        },
    }
    Self.ScriptId = nil
    Self.GetKeyUrl = Options.GetKeyUrl or Config("GetKeyUrl")
    Self.SavePath = Options.SavePath or "KyoHub/Key.txt"
    Self.MaxAttempts = Options.MaxAttempts or 5
    Self.LockSeconds = Options.LockSeconds or 30
    Self.Attempts = 0
    Self.LockedUntil = 0
    Self.Result = nil
    Self.Api = nil
    return Self
end

--// Luarmor SDK
function KeyGate:LoadApi()
    if self.Api then
        return true
    end
    local Configured = false
    for _, Script in ipairs(self.Scripts) do
        if typeof(Script.Id) == "string" and #Script.Id >= 8 then
            Configured = true
        end
    end
    if not Configured then
        return false, "Script ids are missing (set getgenv().KyoConfig.PaidScriptId / FreeScriptId)"
    end

    local Success, Api = pcall(function()
        return loadstring(game:HttpGet(SdkUrl))()
    end)
    if not Success or typeof(Api) ~= "table" then
        return false, "Could not reach the key server"
    end

    self.Api = Api
    return true
end

--// Saved key (opt-in, stored only on the player's own machine)
function KeyGate:ReadSavedKey()
    if not (isfile and readfile) then
        return nil
    end
    local Success, Content = pcall(function()
        if isfile(self.SavePath) then
            return readfile(self.SavePath)
        end
        return nil
    end)
    if Success and typeof(Content) == "string" then
        Content = string.gsub(Content, "[^%a]", "")
        if #Content == KeyLength then
            return Content
        end
    end
    return nil
end

function KeyGate:SaveKey(Key)
    if not writefile then
        return
    end
    pcall(function()
        if makefolder and isfolder then
            local Folder = string.match(self.SavePath, "^(.*)/[^/]+$")
            if Folder and not isfolder(Folder) then
                makefolder(Folder)
            end
        end
        writefile(self.SavePath, Key)
    end)
end

function KeyGate:ForgetKey()
    if delfile and isfile then
        pcall(function()
            if isfile(self.SavePath) then
                delfile(self.SavePath)
            end
        end)
    end
end

--// Check: returns { Ok, Code, Message, Tier, Summary, Expire }
function KeyGate:Check(Key)
    local Now = os.clock()
    if Now < self.LockedUntil then
        return {
            Ok = false,
            Code = "LOCKED",
            Message = string.format("Too many attempts, wait %ds", math.ceil(self.LockedUntil - Now)),
        }
    end

    local Loaded, Reason = self:LoadApi()
    if not Loaded then
        return { Ok = false, Code = "NO_API", Message = Reason }
    end

    self.Attempts = self.Attempts + 1
    if self.Attempts >= self.MaxAttempts then
        self.Attempts = 0
        self.LockedUntil = Now + self.LockSeconds
    end

    --// Ask Luarmor about every configured script, the first one that accepts the key decides the tier
    local Best = nil
    local Accepted, AcceptedTier, AcceptedId = nil, nil, nil
    for _, Script in ipairs(self.Scripts) do
        if typeof(Script.Id) == "string" and #Script.Id >= 8 then
            self.Api.script_id = Script.Id
            local Success, Status = pcall(self.Api.check_key, Key)
            if Success and typeof(Status) == "table" then
                local Code = Status.code or "UNKNOWN_ERROR"
                if Code == "KEY_VALID" then
                    Accepted, AcceptedTier, AcceptedId = Status, Script.Tier, Script.Id
                    break
                end

                --// KEY_INCORRECT on one script just means the key belongs to the other one, so it is the weakest answer
                if Best == nil or Best.Code == "KEY_INCORRECT" or Best.Code == "KEY_INVALID" then
                    Best = { Code = Code, Message = Status.message }
                end
            elseif Best == nil then
                Best = { Code = "UNKNOWN_ERROR" }
            end
        end
    end

    if Accepted == nil then
        local Code = Best and Best.Code or "UNKNOWN_ERROR"
        return {
            Ok = false,
            Code = Code,
            Message = Messages[Code] or Best.Message or Messages.UNKNOWN_ERROR,
            Dead = DeadCodes[Code] == true,
        }
    end

    self.ScriptId = AcceptedId
    local Code = "KEY_VALID"
    local Data = Accepted.data or {}
    local Tier = AcceptedTier

    local Expire = tonumber(Data.auth_expire) or 0
    local Summary = nil
    if Expire > 0 then
        Summary = string.format("%s key - expires in %s", Tier, FormatDuration(Expire - os.time()))
    else
        Summary = string.format("%s key - lifetime", Tier)
    end

    self.Attempts = 0
    self.Result = {
        Ok = true,
        Code = Code,
        Message = Messages.KEY_VALID,
        Tier = Tier,
        Summary = Summary,
        Expire = Expire,
        Executions = Data.total_executions,
    }
    return self.Result
end

--// Copies the free key link (Luarmor ad system) to the clipboard
function KeyGate:CopyGetKey()
    if typeof(self.GetKeyUrl) ~= "string" or #self.GetKeyUrl < 8 then
        return false, "Free key link is not configured"
    end
    if setclipboard then
        local Success = pcall(setclipboard, self.GetKeyUrl)
        if Success then
            return true, "Link copied, open it in your browser"
        end
    end
    return false, "Clipboard not supported on this executor"
end

--// Handlers table for AsciiScreen:RunLogin
function KeyGate:Handlers()
    --// Remembering the key is opt-in: it starts ON only when the player already saved one before
    local SavedKey = self:ReadSavedKey()
    local Handlers = {
        Remember = SavedKey ~= nil,
        SavedKey = SavedKey,
        Validate = function(Key)
            return self:Check(Key)
        end,
        OnAccepted = function(Result, Key, Remember)
            self.Key = Key
            if Remember then
                self:SaveKey(Key)
            else
                self:ForgetKey()
            end
        end,
    }

    if typeof(self.GetKeyUrl) == "string" and #self.GetKeyUrl >= 8 then
        Handlers.GetKey = function()
            return self:CopyGetKey()
        end
    end

    --// A dead saved key should not be retried on every execution
    local Validate = Handlers.Validate
    Handlers.Validate = function(Key)
        local Result = Validate(Key)
        if not Result.Ok and Result.Dead and Key == Handlers.SavedKey then
            self:ForgetKey()
        end
        return Result
    end

    return Handlers
end

--// Runs the protected script that Luarmor delivers for this key (free and paid keys get their own script)
function KeyGate:LoadScript()
    assert(self.Key and self.Api and self.ScriptId, "KeyGate: validate a key before loading the script")

    --// Free and paid keys load different scripts, so the id of the script that accepted the key is used
    self.Api.script_id = self.ScriptId

    getgenv().script_key = self.Key
    local Success, Error = pcall(self.Api.load_script)

    --// The protected script reads script_key while it boots, so it is only cleared a bit later
    task.delay(8, function()
        getgenv().script_key = nil
    end)

    if not Success then
        return false, tostring(Error)
    end
    return true
end

return KeyGate
