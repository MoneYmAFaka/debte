-- Codex game router for Dragon Fishing, Turbo Soccer, Practical Basketball, and SideStrike.
-- Paste the same main.lua loadstring in any supported game.
local BASE_URL = "https://raw.githubusercontent.com/MoneYmAFaka/debte/refs/heads/main/"
local env = (type(getgenv) == "function" and getgenv()) or _G
if env.CodexGameLoaderBusy then
    warn("[Game Loader] A load is already in progress.")
    return
end
local token = {}
env.CodexGameLoaderBusy = token

local function notify(message)
    warn("[Game Loader] " .. tostring(message))
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", {
            Title = "Game Loader", Text = tostring(message), Duration = 8
        })
    end)
end

local function identifyGame()
    if game.PlaceId == 81115050123039 then
        return "Dragon Fishing", "dragon_fishing.lua", "-- Dragon Fishing helper for Delta / Android", "DragonFishingHelper"
    end
    local storage = game:GetService("ReplicatedStorage")
    local strikeRemotes = storage:FindFirstChild("Remotes")
    local strikeScripts = game:GetService("StarterPlayer"):FindFirstChild("StarterPlayerScripts")
    if storage:FindFirstChild("CarBallConfig") and storage:FindFirstChild("SS2D")
        and strikeRemotes and strikeRemotes:FindFirstChild("Input") and strikeRemotes:FindFirstChild("Snapshot")
        and strikeScripts and strikeScripts:FindFirstChild("ClientState") then
        return "SideStrike", "sidestrike_ai.lua", "-- SideStrike AI for the inspected SideStrike Soccer client.", "SideStrikeAI"
    end
    local aero = storage:FindFirstChild("Aero")
    local remotes = aero and aero:FindFirstChild("AeroRemoteServices")
    local input = remotes and remotes:FindFirstChild("InputService")
    local sharedConfig = aero and aero:FindFirstChild("Shared")
    local config = sharedConfig and sharedConfig:FindFirstChild("Config")
    local gameConfig = config and config:FindFirstChild("Game")
    if input and input:FindFirstChild("Shoot") and input:FindFirstChild("MoveDirection")
        and gameConfig and gameConfig:FindFirstChild("Basketball") then
        return "Practical Basketball", "practical_basketball_ai.lua",
            "-- Practical Basketball AI prototype", "PracticalBasketballAI"
    end
    local source = storage:FindFirstChild("Source")
    local features = source and source:FindFirstChild("Features")
    local trials = features and features:FindFirstChild("TimeTrials")
    if trials and trials:FindFirstChild("TimeTrialServiceClient") then
        return "Dragon Fishing", "dragon_fishing.lua", "-- Dragon Fishing helper for Delta / Android", "DragonFishingHelper"
    end
    local shared = storage:FindFirstChild("Shared")
    local simulation = shared and shared:FindFirstChild("Sim")
    if shared and shared:FindFirstChild("Bot") and simulation and simulation:FindFirstChild("World") then
        return "Turbo Soccer", "uuu", "-- Turbo Soccer bot helper", "TurboSoccerBot"
    end
end

local function download(path, marker)
    local done, success, body = false, false, nil
    task.spawn(function()
        success, body = pcall(function()
            return game:HttpGet(BASE_URL .. path .. "?t=" .. tostring(os.time()))
        end)
        done = true
    end)
    local deadline = os.clock() + 20
    while not done and os.clock() < deadline do task.wait(0.1) end
    assert(done, "GitHub download timed out after 20 seconds.")
    assert(success, "GitHub download failed: " .. tostring(body))
    assert(type(body) == "string" and #body > 0, "GitHub returned an empty file.")
    assert(string.find(string.sub(body, 1, 256), marker, 1, true),
        "The selected GitHub file did not match this game.")
    return body
end

local function traceback(err)
    local message = tostring(err)
    if debug and type(debug.traceback) == "function" then
        return debug.traceback(message, 2)
    end
    return message
end

local ok, err = xpcall(function()
    assert(type(loadstring) == "function", "loadstring is unavailable.")
    if not game:IsLoaded() then game.Loaded:Wait() end
    local name, path, marker, sessionKey
    local deadline = os.clock() + 25
    repeat
        name, path, marker, sessionKey = identifyGame()
        if name then break end
        task.wait(0.25)
    until os.clock() >= deadline
    assert(name, "Unsupported game (PlaceId " .. tostring(game.PlaceId) .. ").")
    print("[Game Loader] Detected " .. name .. "; downloading " .. path)
    local source = download(path, marker)
    local chunk, syntaxError = loadstring(source, path)
    assert(chunk, name .. " script could not compile: " .. tostring(syntaxError))
    chunk()
    local helper = env[sessionKey]
    assert(type(helper) == "table" and type(helper.stop) == "function",
        name .. " did not initialize; check its diagnostic panel.")
    print("[Game Loader] " .. name .. " helper started.")
end, traceback)

if env.CodexGameLoaderBusy == token then env.CodexGameLoaderBusy = nil end
if not ok then notify(err) end
