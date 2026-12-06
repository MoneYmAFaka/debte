-- Dragon Fishing helper for Delta / Android, built from the exported client source.
-- Run after joining the live game. Server rules still decide rewards.
-- A small startup panel stays visible so silent executor failures can be diagnosed.
local diagnosticGui
local diagnosticText
local diagnosticLines = {}
local activeStop
local function diagnostic(message)
	local line = tostring(message)
	print("[Dragon Fishing] " .. line)
	local displayLine = string.gsub(line, "[\r\n]+", " ")
	table.insert(diagnosticLines, string.sub(displayLine, 1, 150))
	if #diagnosticLines > 6 then table.remove(diagnosticLines, 1) end
	if diagnosticText then
		pcall(function() diagnosticText.Text = table.concat(diagnosticLines, "\n") end)
	end
end
local overlayOk, overlayError = pcall(function()
	local playerGui = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui", 10)
	assert(playerGui, "PlayerGui not available")
	diagnosticGui = Instance.new("ScreenGui")
	diagnosticGui.Name = "DragonFishingDiagnostics"
	diagnosticGui.ResetOnSpawn = false
	diagnosticGui.DisplayOrder = 10000
	local parent = playerGui
    if type(gethui) == "function" then
        local ok, hidden = pcall(gethui)
        if ok and typeof(hidden) == "Instance" then parent = hidden end
    end
    local old = parent:FindFirstChild("DragonFishingDiagnostics")
    if old then old:Destroy() end
	diagnosticGui.Parent = parent
	local panel = Instance.new("Frame")
	panel.Size = UDim2.fromOffset(330, 142)
	panel.Position = UDim2.fromOffset(8, 8)
	panel.BackgroundColor3 = Color3.fromRGB(15, 22, 32)
	panel.BackgroundTransparency = 0.1
	panel.Active = true
	panel.Draggable = true
	panel.Parent = diagnosticGui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = panel
	diagnosticText = Instance.new("TextLabel")
	diagnosticText.Size = UDim2.new(1, -12, 1, -10)
	diagnosticText.Position = UDim2.fromOffset(6, 5)
	diagnosticText.BackgroundTransparency = 1
	diagnosticText.TextColor3 = Color3.fromRGB(235, 245, 255)
	diagnosticText.TextSize = 12
	diagnosticText.Font = Enum.Font.Code
	diagnosticText.TextWrapped = true
	diagnosticText.TextXAlignment = Enum.TextXAlignment.Left
	diagnosticText.TextYAlignment = Enum.TextYAlignment.Top
	diagnosticText.Text = ""
	diagnosticText.Parent = panel
end)
if not overlayOk then diagnostic("Startup panel unavailable: " .. tostring(overlayError)) end
diagnostic("Script started")

local function runScript()
local env = (getgenv and getgenv()) or _G
if type(env.DragonFishingHelper) == "table" and type(env.DragonFishingHelper.stop) == "function" then
	pcall(env.DragonFishingHelper.stop)
end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local WS = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")
local CollectionService = game:GetService("CollectionService")
local player = Players.LocalPlayer
diagnostic("Waiting for game Source")
local source = RS:WaitForChild("Source", 15)
diagnostic(source and "Source found" or "Source missing after 15 seconds")
local packages = RS:WaitForChild("Packages", 15)
diagnostic(packages and "Packages found" or "Packages missing after 15 seconds")
local alive = true
local flags = {fish = false, hotspot = false, kraken = false, drops = false, rods = false, upgrades = false,
	index = false, quest = false, bounty = false, trial = false, codes = false,
	hatch = false, placeEggs = false, eggFreckle = false, eggScaled = false,
	eggCrystal = false, eggGolden = false, eggRadiant = false,
	boosts = false, boostLuck = false, boostUltraLuck = false, boostSpeed = false,
	boostCoins = false, saddles = false, race = false, specialCasts = false,
	warden = false, wardenGive = false, altar = false, charms = false, rings = false}
local settingsFile = "DragonFishingSettings.json"
local savedSettings = env.DragonFishingSettings
if type(readfile) == "function" then
	local readOk, content = pcall(readfile, settingsFile)
	if readOk and type(content) == "string" then
		local decodeOk, decoded = pcall(HttpService.JSONDecode, HttpService, content)
		if decodeOk and type(decoded) == "table" then savedSettings = decoded end
	end
end
if type(savedSettings) ~= "table" then savedSettings = {} end
if type(savedSettings.flags) == "table" then
	for key, enabled in pairs(savedSettings.flags) do
		if flags[key] ~= nil then flags[key] = enabled == true end
	end
end
local trialTravelSpeed = math.clamp(tonumber(savedSettings.trialTravelSpeed) or 25, 10, 60)
local saddleMaxPrice = math.clamp(tonumber(savedSettings.saddleMaxPrice) or 500, 0, 4000)
local saddleReserve = math.clamp(tonumber(savedSettings.saddleReserve) or 0, 0, 10000)
local raceTravelSpeed = math.clamp(tonumber(savedSettings.raceTravelSpeed) or 45, 15, 60)
local altarRelic = tostring(savedSettings.altarRelic or "broken")
local settingsWarningShown = false
local function saveSettings()
	local copiedFlags = {}
	for key, enabled in pairs(flags) do copiedFlags[key] = enabled == true end
	local settings = {flags = copiedFlags, trialTravelSpeed = trialTravelSpeed,
		saddleMaxPrice = saddleMaxPrice, saddleReserve = saddleReserve,
		raceTravelSpeed = raceTravelSpeed, altarRelic = altarRelic}
	env.DragonFishingSettings = settings
	if type(writefile) == "function" then
		local encoded = HttpService:JSONEncode(settings)
		local ok, err = pcall(writefile, settingsFile, encoded)
		if not ok and not settingsWarningShown then
			settingsWarningShown = true
			diagnostic("Settings file could not be saved: " .. tostring(err))
		end
	elseif not settingsWarningShown then
		settingsWarningShown = true
		diagnostic("writefile unavailable; settings only last until this game closes")
	end
end
local last = {}
local statusDisplay
local dropConnection
local Rayfield
local session = {}
local function stop(keepDiagnostic)
    if not alive then return end
    alive = false
    for key in pairs(flags) do flags[key] = false end
    if dropConnection then dropConnection:Disconnect() end
    if Rayfield then pcall(Rayfield.Destroy, Rayfield) end
    if not keepDiagnostic and diagnosticGui then diagnosticGui:Destroy() end
    if env.DragonFishingHelper == session then env.DragonFishingHelper = nil end
end
session.stop, session.flags = stop, flags
env.DragonFishingHelper = session
activeStop = stop
local function status(message)
	diagnostic(message)
	if statusDisplay then pcall(statusDisplay.Set, statusDisplay, tostring(message)) end
end
diagnostic("Preparing live game discovery")
local data, rodsGame, upgradesUtils, upgradeTrees, zonesSlice
local tutorialUtils, indexUtils, questsGame, bountyBoards, bountyUtils
local liveServices = {}
local questService, bountyService, fishingService, rodsService, trialService
local ridingService, skyService, luckService, luckTargetSlice, dropService, fishingSlice, krakenService
local raceService, raceSlice, raceUtils, wardenService, wardenUtils, wardenGame, tradeUpUtils
local altarService, charmService, charmUtils, charmsGame, relicsGame, inventoryUtils, boostRingService
local gearPuzzleUtils
local liveServiceCount, catalogCount = 0, 0
local discoveryBusy, discoveryAt, discoveryError = false, -math.huge, nil
local discoverySummary
-- DataServiceTyped exposes callable Value TABLES, not ordinary functions.
-- Read fields without executing arbitrary __index functions while scanning GC.
local function field(candidate, key)
    for _ = 1, 4 do
        if type(candidate) ~= "table" then return nil end
        local value = rawget(candidate, key)
        if value ~= nil then return value end
        local ok, mt = pcall(getmetatable, candidate)
        if not ok or type(mt) ~= "table" then return nil end
        candidate = rawget(mt, "__index")
    end
end
local function callable(value)
    if type(value) == "function" then return true end
    if type(value) ~= "table" then return false end
    local ok, mt = pcall(getmetatable, value)
    return ok and type(mt) == "table" and type(rawget(mt, "__call")) == "function"
end
local function hasMethods(candidate, ...)
    for i = 1, select("#", ...) do
        if type(field(candidate, select(i, ...))) ~= "function" then return false end
    end
    return true
end
local function playerData(candidate)
    if type(candidate) ~= "table" then return nil end
    -- This is the root schema stored by DataServiceTyped.Value.new.
    local snapshot = rawget(candidate, "___X")
    if callable(candidate) and rawget(candidate, "___P") == nil and type(snapshot) == "table"
        and type(rawget(snapshot, "coins")) == "number" and type(rawget(snapshot, "rods")) == "table"
        and type(rawget(snapshot, "bounties")) == "table" then return candidate end
    -- Retain support for a game version exposing plain accessor functions.
    if hasMethods(candidate, "coins", "rods", "bounties") then return candidate end
end
local serviceMethods = {
    QuestService = {"getIslanderPosition", "getSpotPosition"},
    BountyService = {"getBoardPosition", "getStanding"},
    FishingService = {"cast"}, RodsService = {"buyRod"},
    TimeTrialService = {"start", "passRing"},
    RidingService = {"isInClouds"},
    SkyEventService = {}, LuckTargetService = {"isShowing", "press"}, DropService = {},
    KrakenFightService = {"travel"},
    RaceService = {"join", "startFlight", "stepRun"},
    WardenRodService = {"getSpares", "give", "claim", "forge"},
    RelicAltarService = {"getNearestAltar", "roll"},
    CharmService = {"wear", "storeOffer"},
    DataService = {}
}
local function acceptService(candidate)
    local networker = rawget(candidate, "networker")
    if type(networker) ~= "table" then return end
    local tag = rawget(networker, "networkTag")
    local required = serviceMethods[tag]
    if not required or not hasMethods(candidate, table.unpack(required)) then return end
    if tag == "TimeTrialService" and not hasMethods(rawget(candidate, "binder"), "getObjects") then return end
    if tag == "DataService" then
        local loaded = rawget(candidate, "hasLoaded") == true and playerData(rawget(candidate, "data"))
        if not loaded then return end
        data = loaded
    end
    liveServices[tag] = candidate
end
local function discoverLive(force)
    if not alive or discoveryBusy or (not force and os.clock() - discoveryAt < 10) then return end
    discoveryBusy = true
    discoveryAt = os.clock()
    local ok, err = pcall(function()
        assert(type(getgc) == "function", "getgc unavailable; live table discovery needs getgc(true)")
        local objects = getgc(true)
        assert(type(objects) == "table", "getgc(true) did not return a table")
        local visited, tableCount = 0, 0
        for _, candidate in pairs(objects) do
            if not alive then return end
            if type(candidate) == "table" then
                tableCount = tableCount + 1
                local foundData = playerData(candidate)
                if foundData then data = foundData end
                if not rodsGame and hasMethods(candidate, "getAll", "getForSale", "find") then rodsGame = candidate end
                if not upgradesUtils and hasMethods(candidate, "getAvailable", "meetsDependency", "getState") then upgradesUtils = candidate end
                if not upgradeTrees and type(rawget(candidate, "lookup")) == "table" and type(rawget(candidate, "tree")) == "table" and type(rawget(candidate, "islandList")) == "table" then upgradeTrees = candidate end
                if not zonesSlice and hasMethods(candidate, "zoneId", "level", "lastingLuck") then zonesSlice = candidate end
                if not tutorialUtils and hasMethods(candidate, "canBuyUpgrade", "getCurrentStep", "hasReached") then tutorialUtils = candidate end
                if not indexUtils and hasMethods(candidate, "getClaimableCount", "getIslands", "isDragon") then indexUtils = candidate end
                if not questsGame and hasMethods(candidate, "getList", "getRodQuest", "getSpotName") then questsGame = candidate end
                if not bountyBoards and hasMethods(candidate, "getIds", "getAll", "find") then bountyBoards = candidate end
                if not bountyUtils and hasMethods(candidate, "isComplete", "getCatchRate", "getHitRates") then bountyUtils = candidate end
                if not fishingSlice and hasMethods(candidate, "lines", "canFishHere", "latestCatch") then fishingSlice = candidate end
                if not luckTargetSlice and callable(rawget(candidate, "targets"))
                    and callable(rawget(candidate, "strike")) and callable(rawget(candidate, "bonus")) then
                    luckTargetSlice = candidate
                end
                if not raceSlice and callable(rawget(candidate, "race")) and callable(rawget(candidate, "phase"))
                    and callable(rawget(candidate, "startsAt")) then raceSlice = candidate end
                if not raceUtils and hasMethods(candidate, "toWorld", "generateCourse", "findRacer") then raceUtils = candidate end
                if not wardenGame and hasMethods(candidate, "getIslands", "findByAngler", "isFinished") then wardenGame = candidate end
                if not wardenUtils and hasMethods(candidate, "getGift", "getState", "getForgeError") then wardenUtils = candidate end
                if not tradeUpUtils and hasMethods(candidate, "countBestTaken", "getSpares", "getSpareOdds") then tradeUpUtils = candidate end
                if not charmUtils and hasMethods(candidate, "findEmptySlot", "getWornIn", "hasStorageRoom") then charmUtils = candidate end
                if not charmsGame and hasMethods(candidate, "getSlotCount", "getCharmShare", "getWorn") then charmsGame = candidate end
                if not relicsGame and hasMethods(candidate, "getAll", "getGradient") and rawget(candidate, "BUYABLE") == "warden" then relicsGame = candidate end
                if not inventoryUtils and hasMethods(candidate, "getOdds", "getUnequippedCount", "getDragon") then inventoryUtils = candidate end
                if not boostRingService and hasMethods(candidate, "getRider", "trySpawn", "passRing")
                    and rawget(candidate, "folder") ~= nil then boostRingService = candidate end
                if not gearPuzzleUtils and hasMethods(candidate, "readLayout", "findSolution", "solve")
                    and type(rawget(candidate, "RADII")) == "table" then gearPuzzleUtils = candidate end
                acceptService(candidate)
            end
            visited = visited + 1
            if visited % 500 == 0 then task.wait() end
        end
        assert(tableCount > 0, "getgc(true) returned no tables; table enumeration is required")
        questService, bountyService = liveServices.QuestService, liveServices.BountyService
        fishingService, rodsService = liveServices.FishingService, liveServices.RodsService
        trialService = liveServices.TimeTrialService
        ridingService = liveServices.RidingService
        skyService, luckService, dropService = liveServices.SkyEventService, liveServices.LuckTargetService, liveServices.DropService
        krakenService = liveServices.KrakenFightService
        raceService, wardenService = liveServices.RaceService, liveServices.WardenRodService
        altarService, charmService = liveServices.RelicAltarService, liveServices.CharmService
        liveServiceCount = 0
        for _ in pairs(liveServices) do liveServiceCount = liveServiceCount + 1 end
        catalogCount = (rodsGame and 1 or 0) + (upgradesUtils and 1 or 0)
            + (upgradeTrees and 1 or 0) + (zonesSlice and 1 or 0)
            + (tutorialUtils and 1 or 0) + (indexUtils and 1 or 0)
            + (questsGame and 1 or 0) + (bountyBoards and 1 or 0) + (bountyUtils and 1 or 0)
        local summary = tostring(liveServiceCount) .. " services; " .. tostring(catalogCount)
            .. "/9 feature tables; data " .. (data and "found" or "waiting")
            .. "; fishing state " .. (fishingSlice and "found" or "waiting")
        if alive and (force or discoverySummary ~= summary) then status(summary) end
        discoverySummary = summary
    end)
    discoveryBusy = false
    if not ok then
        local message = tostring(err)
        if alive and (force or discoveryError ~= message) then status("Discovery: " .. message) end
        discoveryError = message
    else
        discoveryError = nil
    end
end
local executor = "unknown"
local identify = identifyexecutor or getexecutorname
if type(identify) == "function" then
    local ok, name = pcall(identify)
    if ok then executor = tostring(name) end
end
diagnostic("Executor: " .. executor .. "; getgc: " .. type(getgc) .. "; gethui: " .. type(gethui))
local codeMessages = {
	success = "Code redeemed!", invalid = "Invalid code!", expired = "Code expired!",
	outOfUses = "Code out of uses!", alreadyRedeemed = "Already redeemed!",
	wrongUser = "Code not for this account!", busy = "Code service busy!", error = "Code error!"
}
diagnostic("Game table scan finished")

local remotes
local function resolveRemotes()
    if remotes and remotes.Parent then return remotes end
    -- Do not depend on the exact installed Networker package version.
    remotes = packages and packages:FindFirstChild("_remotes", true)
    return remotes
end
resolveRemotes()
local function serviceFolder(service)
    local instance = liveServices[service]
    local networker = instance and field(instance, "networker")
    local folder = type(networker) == "table" and rawget(networker, "remotes")
    if typeof(folder) == "Instance" and folder.Parent then return folder end
    resolveRemotes()
    return remotes and remotes:FindFirstChild(service)
end
local function fetch(service, action, ...)
    if not alive then return nil, "stopped" end
    local folder = serviceFolder(service)
	local remote = folder and folder:FindFirstChild("RemoteFunction")
	if not remote then return nil, "remote missing" end
	local ok, result, extra = pcall(remote.InvokeServer, remote, action, ...)
	if not ok then return nil, tostring(result) end
	return result, extra
end
local function fire(service, action, ...)
	if not alive then return false end
	local folder = serviceFolder(service)
	local remote = folder and folder:FindFirstChild("RemoteEvent")
	if not remote then return false end
	local ok = pcall(remote.FireServer, remote, action, ...)
	return ok
end
local function value(path)
    -- Indexing Value tables can throw before their parent data has loaded.
    local ok, result = pcall(function()
        local node = data
        for key in string.gmatch(path, "[^%.]+") do
            if node == nil then return nil end
            node = node[key]
        end
        if callable(node) then return node() end
    end)
    if ok then return result end
end
local function root()
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart")
end
local function tp(position, offset)
	local part = root()
	if not part or typeof(position) ~= "Vector3" then return false end
	local target = position + (offset or Vector3.new(0, 4, 0))
	part.CFrame = CFrame.new(target, target + part.CFrame.LookVector)
	return true
end
local pauseFishingUntil = 0
local function travelForAction(position)
	if typeof(position) ~= "Vector3" then return false end
	if not tp(position) then return false end
	pauseFishingUntil = os.clock() + 2
	task.wait(0.35)
	return alive
end
local function servicePosition(service, method, id)
	if not service or type(service[method]) ~= "function" then return nil end
	local ok, position = pcall(service[method], service, id)
	if ok then return position end
	return nil
end
local krakenCache, krakenCacheAt = {}, -math.huge
local joinedKrakenId
local function activeKraken()
	local now = WS:GetServerTimeNow()
	local fights = krakenService and krakenService.fights
	if type(fights) ~= "table" then
		if os.clock() - krakenCacheAt >= 4 then
			krakenCacheAt = os.clock()
			local response = fetch("KrakenFightService", "getFights")
			krakenCache = type(response) == "table" and type(response.fights) == "table" and response.fights or {}
		end
		fights = krakenCache
	end
	local joined = krakenService and krakenService.sides and krakenService.sides[player]
	local chosen, bestDistance
	local part = root()
	for _, fight in pairs(fights) do
		if type(fight) == "table" and fight.id and typeof(fight.position) == "Vector3"
			and type(fight.startsAt) == "number" and type(fight.endsAt) == "number"
			and now >= fight.startsAt - 4 and now < fight.endsAt
			and (type(fight.health) ~= "number" or fight.health > 0) then
			if joined and joined.fightId == fight.id then return fight end
			local distance = part and (part.Position - fight.position).Magnitude or 0
			if not chosen or distance < bestDistance then chosen, bestDistance = fight, distance end
		end
	end
	return chosen
end
local function autoKraken(fight)
	if not fight then return end
	local joined = krakenService and krakenService.sides and krakenService.sides[player]
	if joined and joined.fightId == fight.id then return end
	if not krakenService and joinedKrakenId == fight.id then return end
	local travelled, reason = fetch("KrakenFightService", "travel", fight.id)
	if travelled then
		joinedKrakenId = fight.id
		status("Joined Kraken fight " .. tostring(fight.tierId or fight.id))
	elseif tp(fight.position, Vector3.new(25, 8, 0)) then
		status("Moved near Kraken " .. tostring(fight.tierId or fight.id) .. "; checking fight range")
	elseif reason then
		status("Kraken travel failed: " .. tostring(reason))
	end
end
local krakenPriorityActive = false
local luckSpots, luckSpotsAt = {}, 0
local function hotspots()
	if os.clock() - luckSpotsAt < 8 then return luckSpots end
	luckSpotsAt = os.clock()
	luckSpots = {}
	local ordinary = fetch("HotspotService", "getHotspots")
	if type(ordinary) == "table" then
		for _, spot in pairs(ordinary) do
			if type(spot) == "table" and typeof(spot.position) == "Vector3" then
				table.insert(luckSpots, {position = spot.position, radius = spot.radius,
					zoneId = spot.zoneId, luck = tonumber(spot.luck) or 1.25, name = "Hotspot"})
			end
		end
	end
	local event = skyService and skyService.event
	if not event then event = fetch("SkyEventService", "getEvent") end
	local now = WS:GetServerTimeNow()
	if type(event) == "table" and event.eventId == "stormEye"
		and typeof(event.position) == "Vector3"
		and type(event.startsAt) == "number" and type(event.endsAt) == "number"
		and event.startsAt <= now and now < event.endsAt then
		table.insert(luckSpots, {position = event.position, radius = event.radius,
			zoneId = event.zoneId, luck = 1.5, name = "Storm Eye"})
	end
	return luckSpots
end
local function closestHotspot(zoneId)
	local part = root()
	if not part then return nil end
	local best, distance, bonus
	for _, spot in pairs(hotspots()) do
		if typeof(spot.position) == "Vector3" and (not zoneId or spot.zoneId == zoneId) then
			local d = (spot.position - part.Position).Magnitude
			local boost = tonumber(spot.luck) or 1
			if not best or boost > bonus or (boost == bonus and d < distance) then
				best, distance, bonus = spot, d, boost
			end
		end
	end
	return best
end
local function goHotspot(zoneId)
	if os.clock() < pauseFishingUntil then return false end
	local spot = closestHotspot(zoneId)
	if not spot then status("No active luck spot found") return false end
	local part = root()
	local horizontal = part and ((part.Position - spot.position) * Vector3.new(1, 0, 1)).Magnitude
	if horizontal and horizontal <= math.max(3, (tonumber(spot.radius) or 10) * 0.65) then return true end
	if tp(spot.position, Vector3.new(0, 4, 0)) then
		status("Moved to " .. tostring(spot.name) .. " (" .. tostring(spot.luck) .. "x luck)")
		return true
	end
	return false
end
local function fish(zoneId)
	if os.clock() < pauseFishingUntil then return end
	local part = root()
	if not part then return end
	if flags.hotspot and not zoneId then
		local best = closestHotspot()
		if best then
			local horizontal = ((part.Position - best.position) * Vector3.new(1, 0, 1)).Magnitude
			if horizontal > math.max(3, (tonumber(best.radius) or 10) * 0.65) then
				if not goHotspot() then return end
				task.wait(0.35)
				part = root()
				if not part then return end
			end
		end
	end
	local equipped = value("equippedRods")
	local lines = fishingSlice and type(fishingSlice.lines) == "function" and fishingSlice.lines()
	if type(equipped) == "table" and #equipped == 0 then return end
	if type(lines) == "table" and type(equipped) == "table" then
		local count = 0
		for _ in pairs(lines) do count = count + 1 end
		if count >= #equipped then return end
	end
	local spot = closestHotspot(zoneId)
	local direction
	if spot then
		local target = spot.position + part.CFrame.LookVector * math.min(8, (tonumber(spot.radius) or 10) * 0.3)
		direction = target - part.Position
	else
		direction = part.CFrame.LookVector * 75 + Vector3.new(0, -18, 0)
	end
	if fishingService and fishingService.networker and fishingService.cast then
		pcall(fishingService.cast, fishingService, direction)
	else
		fetch("FishingService", "cast", direction)
	end
end

local function autoLuckTarget()
	if not (luckService and luckTargetSlice and luckService.chain) then return end
	local showingOk, showing = pcall(luckService.isShowing, luckService)
	if not showingOk or not showing then return end
	local targetsOk, targets = pcall(luckTargetSlice.targets)
	if not targetsOk or type(targets) ~= "table" then return end
	local target = targets[luckService.targetCount]
	if type(target) ~= "table" or typeof(target.key) ~= "EnumItem" then return end
	local ok, err = pcall(luckService.press, luckService, target.key)
	if not ok then status("Luck target error: " .. tostring(err)) end
end
local observedDrops = {}
local completedDrops = {}
local dropFolder = remotes and remotes:FindFirstChild("DropService")
local dropEvent = dropFolder and dropFolder:FindFirstChild("RemoteEvent")
if dropEvent then
	dropConnection = dropEvent.OnClientEvent:Connect(function(action, owner, drop)
		if action == "place" and owner == player and type(drop) == "table" and drop.id then
			completedDrops[drop.id] = nil
			observedDrops[drop.id] = {drop = drop, seenAt = os.clock()}
		elseif action == "dropExpired" then
			observedDrops[owner] = nil
			completedDrops[owner] = true
		end
	end)
end
local function autoDrops()
	local part = root()
	if not part then return end
	local best, bestDistance
	local function consider(drop, ready)
		if not ready or type(drop) ~= "table" or not drop.id or completedDrops[drop.id] or typeof(drop.position) ~= "Vector3" then return end
		if type(drop.expiresAt) == "number" and drop.expiresAt <= WS:GetServerTimeNow() then return end
		local distance = (drop.position - part.Position).Magnitude
		if not bestDistance or distance < bestDistance then best, bestDistance = drop, distance end
	end
	if dropService and type(dropService.drops) == "table" then
		for _, clientDrop in pairs(dropService.drops) do
			consider(clientDrop.drop, clientDrop.isCollectible and clientDrop.phase == "rest")
		end
	end
	for _, record in pairs(observedDrops) do
		consider(record.drop, os.clock() - record.seenAt >= 1)
	end
	if not best then return end
	local passes = value("monetization.gamepasses")
	local hasPass = type(passes) == "table" and passes.autoCollect == true
	if not hasPass and bestDistance > 6 then
		if not tp(best.position, Vector3.new(0, 3, 0)) then return end
		task.wait(0.3)
		if not alive then return end
	end
	local collected, reason = fetch("DropService", "collect", best.id)
	if collected == true then
		observedDrops[best.id] = nil
		completedDrops[best.id] = true
		status("Collected drop: " .. tostring(best.definitionId or best.id))
	elseif reason ~= "far" and reason ~= "remote missing" then
		observedDrops[best.id] = nil
		completedDrops[best.id] = true
	end
end
local codeQueue = {}
local attemptedCodes = {}
local function setCodes(text)
	codeQueue = {}
	local seen = {}
	for piece in string.gmatch(tostring(text or ""), "[^,;\n\r]+") do
		local code = string.match(piece, "^%s*(.-)%s*$")
		local normalized = string.lower(code)
		if code ~= "" and not seen[normalized] and not attemptedCodes[normalized] then
			seen[normalized] = true
			table.insert(codeQueue, code)
		end
	end
	status("Queued " .. tostring(#codeQueue) .. " code(s)")
end
local function redeemNextCode()
	local code = table.remove(codeQueue, 1)
	if not code then return end
	local result, errorText = fetch("CodeService", "redeem", code)
	if not result then
		table.insert(codeQueue, 1, code)
		status("Code request failed: " .. tostring(errorText))
		return
	end
	if result == "busy" then
		table.insert(codeQueue, 1, code)
		return
	end
	attemptedCodes[string.lower(code)] = true
	local message = codeMessages[result] or tostring(result)
	status(code .. ": " .. tostring(message))
end
local function buyRod(id)
	if rodsService and rodsService.networker and rodsService.buyRod then
		return rodsService:buyRod(id)
	end
	return fetch("RodsService", "buyRod", id) == true
end
local function autoRods()
	if not rodsGame or not rodsGame.getAll then return end
	local owned, coins = value("rods"), value("coins")
	if type(owned) ~= "table" or type(coins) ~= "number" then return end
	for _, rod in pairs(rodsGame.getAll()) do
		if rod.id and not owned[rod.id] and not rod.packOnly and type(rod.price) == "number" and rod.price > 0 and rod.price <= coins then
			if buyRod(rod.id) then
				status("Bought rod: " .. tostring(rod.name or rod.id))
			end
			return
		end
	end
end
local function autoUpgrades()
	if not upgradesUtils or not zonesSlice or not tutorialUtils or not upgradeTrees then return end
	local owned, coins, discovered, step = value("upgrades"), value("coins"), value("discoveredZones"), value("tutorial.step")
	if type(owned) ~= "table" or type(coins) ~= "number" or type(discovered) ~= "table" or step == nil then return end
	local ok, available = pcall(upgradesUtils.getAvailable, owned, coins, discovered, zonesSlice.level())
	if not ok or type(available) ~= "table" then return end
	table.sort(available, function(a, b) return (a.cost and a.cost.amount or math.huge) < (b.cost and b.cost.amount or math.huge) end)
	for _, upgrade in ipairs(available) do
		if tutorialUtils.canBuyUpgrade(step, upgrade.id) then
			local bought
			if upgradeTrees.lookup[upgrade.id] and upgradesUtils.meetsDependency(upgrade, owned, discovered, zonesSlice.level()) then
				bought = fetch("UpgradeService", "requestUpgradePurchase", upgrade.id)
			end
			if bought == true then status("Bought upgrade: " .. tostring(upgrade.id)) end
			return
		end
	end
end
local function autoIndex()
	local index = value("index")
	if not index or not indexUtils or not indexUtils.getClaimableCount then return end
	local ok, count = pcall(indexUtils.getClaimableCount, index)
	if ok and type(count) == "number" and count > 0 then
		local result = fetch("IndexService", "claimSteps")
		if result then status("Claimed index steps") end
	end
end
local zoneLevels = {starterIsland = 1, emberIsle = 2, frostpeak = 10, oasis = 20, jungle = 30}
local eggChoices = {
	{id = "freckle", flag = "eggFreckle"}, {id = "scaled", flag = "eggScaled"},
	{id = "crystal", flag = "eggCrystal"}, {id = "golden", flag = "eggGolden"},
	{id = "radiant", flag = "eggRadiant"}
}
local nestRetry = {}
local noNestsWarned = false
local function nearestNest(states, ready)
	local part = root()
	if not part then return nil end
	local level = tonumber(zonesSlice and zonesSlice.level and zonesSlice.level()) or 1
	local now = WS:GetServerTimeNow()
	local best, distance
	local models = CollectionService:GetTagged("Nest")
	if #models == 0 and not noNestsWarned then status("No nest models loaded yet; approach a hatchery") end
	noNestsWarned = #models == 0
	for _, model in ipairs(models) do
		local id = model:GetAttribute("NestId")
		local state = states[id]
		local eligible
		if ready then
			eligible = type(state) == "table" and type(state.readyAt) == "number" and state.readyAt <= now
		else
			eligible = state == nil
		end
		if model:IsA("Model") and model:IsDescendantOf(WS) and type(id) == "string"
			and level >= (zoneLevels[id] or math.huge) and eligible
			and os.clock() >= (nestRetry[(ready and "hatch:" or "place:") .. id] or 0) then
			local point = model:FindFirstChild("EggPoint", true)
			local position = point and point:IsA("Attachment") and point.WorldPosition or model:GetPivot().Position
			local d = (position - part.Position).Magnitude
			if not distance or d < distance then best, distance = {id = id, position = position}, d end
		end
	end
	return best
end
local function autoHatch()
	local nests = value("nests")
	if type(nests) ~= "table" then return end
	local nest = nearestNest(nests, true)
	if not nest or not travelForAction(nest.position) then return end
	local result, reason = fetch("HatcheryService", "hatch", nest.id)
	if result then
		status("Hatched egg at " .. nest.id)
	else
		nestRetry["hatch:" .. nest.id] = os.clock() + 20
		status("Hatch failed at " .. nest.id .. ": " .. tostring(reason or "try again later"))
	end
end
local eggChoiceNotice = false
local function autoPlaceEggs()
	local eggs, nests = value("eggs"), value("nests")
	if type(eggs) ~= "table" or type(nests) ~= "table" then return end
	local selected = false
	local eggId
	for _, choice in ipairs(eggChoices) do
		if flags[choice.flag] then
			selected = true
			if not eggId and type(eggs[choice.id]) == "number" and eggs[choice.id] > 0 then eggId = choice.id end
		end
	end
	if not selected then
		if not eggChoiceNotice then status("Auto place eggs: choose allowed egg types below") end
		eggChoiceNotice = true
		return
	end
	eggChoiceNotice = false
	if not eggId then return end
	local nest = nearestNest(nests, false)
	if not nest or not travelForAction(nest.position) then return end
	local result, reason = fetch("HatcheryService", "placeEgg", nest.id, eggId)
	if result then
		status("Placed " .. eggId .. " egg at " .. nest.id)
	else
		nestRetry["place:" .. nest.id] = os.clock() + 20
		status("Egg placement failed at " .. nest.id .. ": " .. tostring(reason or "try again later"))
	end
end
local boostChoices = {
	{kind = "luck", flag = "boostLuck"}, {kind = "ultraLuck", flag = "boostUltraLuck"},
	{kind = "speed", flag = "boostSpeed"}, {kind = "coins", flag = "boostCoins"}
}
local lastBoostAttempt = {}
local boostChoiceNotice = false
local function autoBoosts()
	local boosts = value("boosts")
	if type(boosts) ~= "table" then return end
	local selected = false
	local now = WS:GetServerTimeNow()
	for _, choice in ipairs(boostChoices) do
		if flags[choice.flag] then
			selected = true
			local state = boosts[choice.kind]
			if type(state) == "table" and (tonumber(state.amount) or 0) > 0 then
				local expires = tonumber(state.expirationTime) or 0
				local remaining = expires > 0 and expires - now or tonumber(state.timeRemaining) or 0
				if remaining <= 0 and os.clock() >= (lastBoostAttempt[choice.kind] or 0) then
					lastBoostAttempt[choice.kind] = os.clock() + 15
					local used, reason = fetch("BoostService", "useBoost", choice.kind, 1)
					if used then
						status("Used " .. choice.kind .. " potion")
					else
						status("Potion failed: " .. tostring(reason or choice.kind))
					end
					return
				end
			end
		end
	end
	if not selected and not boostChoiceNotice then status("Auto boosts: choose potion types below") end
	boostChoiceNotice = not selected
end
local saddleCatalog = {
	{id = "leather", price = 80, speed = 0.1}, {id = "cloud", price = 200, speed = 0.15},
	{id = "traveler", price = 200, speed = 0.15}, {id = "knight", price = 500, speed = 0.2},
	{id = "frost", price = 500, speed = 0.2}, {id = "storm", price = 1200, speed = 0.3},
	{id = "sun", price = 2500, speed = 0.4}, {id = "star", price = 4000, speed = 0.5}
}
local saddleRetryAt = 0
local function nearestSaddleStall()
	local part = root()
	if not part then return nil end
	local best, distance
	for _, model in ipairs(CollectionService:GetTagged("SaddleStall")) do
		if model:IsA("Model") and model:IsDescendantOf(WS) then
			local stand = model:FindFirstChild("PlayerStand", true)
			local position = stand and stand:IsA("Attachment") and stand.WorldPosition or model:GetPivot().Position
			local d = (position - part.Position).Magnitude
			if not distance or d < distance then best, distance = position, d end
		end
	end
	return best
end
local function autoSaddles()
	if os.clock() < saddleRetryAt then return end
	local owned = value("saddles.owned")
	local diamonds = value("diamonds")
	if type(owned) ~= "table" or type(diamonds) ~= "number" then return end
	local bestOwned, bestSpeed
	for _, saddle in ipairs(saddleCatalog) do
		if owned[saddle.id] and (not bestOwned or saddle.speed > bestSpeed) then
			bestOwned, bestSpeed = saddle, saddle.speed
		end
	end
	local candidate
	for _, saddle in ipairs(saddleCatalog) do
		if not owned[saddle.id] and saddle.speed > (bestSpeed or 0)
			and saddle.price <= saddleMaxPrice and saddle.price <= diamonds - saddleReserve
			and (not candidate or saddle.speed > candidate.speed) then candidate = saddle end
	end
	if not candidate then return end
	local stall = nearestSaddleStall()
	if not stall then
		status("No saddle stall loaded; cannot buy yet")
		saddleRetryAt = os.clock() + 30
		return
	end
	if not travelForAction(stall) then return end
	local bought, reason = fetch("SaddleService", "buy", candidate.id)
	if bought then
		status("Bought " .. candidate.id .. " saddle for " .. candidate.price .. " diamonds")
		saddleRetryAt = os.clock() + 5
	else
		status("Saddle purchase failed: " .. tostring(reason or candidate.id))
		saddleRetryAt = os.clock() + 30
	end
end
local questCursor = 0
local runTrial
local gearSolutionCache = {}
local function autoGearPuzzle(id, state, step)
	if not gearPuzzleUtils or not step.view then
		status("Quest " .. id .. ": gear puzzle data unavailable")
		return
	end
	local view
	for _, model in ipairs(CollectionService:GetTagged("QuestSpot")) do
		if model:GetAttribute("spotId") == step.view then view = model; break end
	end
	if not view then status("Quest " .. id .. ": gear wall not loaded") return end
	local cached = gearSolutionCache[step.view]
	if not cached or cached.model ~= view then
		local layout = gearPuzzleUtils.readLayout(view, step.spots)
		if not layout then status("Quest " .. id .. ": gear layout unavailable") return end
		local solution = gearPuzzleUtils.findSolution(layout, step.spots, step.gears)
		if not solution then status("Quest " .. id .. ": no gear solution found") return end
		cached = {model = view, solution = solution}
		gearSolutionCache[step.view] = cached
	end
	local current, desired = state.gears or {}, cached.solution
	for _, spotId in ipairs(step.spots) do
		if current[spotId] and current[spotId] ~= desired[spotId] then
			local pos = servicePosition(questService, "getSpotPosition", spotId)
			if pos and not travelForAction(pos) then return end
			fetch("QuestService", "useSpot", spotId, nil)
			status("Quest " .. id .. ": clearing gear at " .. spotId)
			return
		end
	end
	for _, spotId in ipairs(step.spots) do
		local gear = desired[spotId]
		if gear and current[spotId] ~= gear then
			local pos = servicePosition(questService, "getSpotPosition", spotId)
			if pos and not travelForAction(pos) then return end
			fetch("QuestService", "useSpot", spotId, gear)
			status("Quest " .. id .. ": fitting " .. gear .. " at " .. spotId)
			return
		end
	end
end
local function autoQuest()
	local quests = value("quests")
	if type(quests) ~= "table" or not questsGame then return end
	local progress = quests.progress or {}
	local configs = questsGame.getList and questsGame.getList() or {}
	for id, state in pairs(progress) do
		local config = questsGame.get(id)
		local step = config and config.steps[state.step]
		if step then
			local kind = step.kind
			if kind == "talk" or kind == "deliver" then
				local pos = servicePosition(questService, "getIslanderPosition", step.npc or config.giver)
				if pos and not travelForAction(pos) then return end
				fetch("QuestService", kind == "talk" and "talk" or "deliver", id)
				status("Quest " .. id .. ": " .. kind)
			elseif kind == "inspect" then
				if step.gears then autoGearPuzzle(id, state, step); return end
				local spotId = step.spots and step.spots[1]
				if not step.turns and not step.gears then
					for _, candidate in ipairs(step.spots or {}) do
						if not (state.found and state.found[candidate]) then spotId = candidate; break end
					end
				end
				if type(step.turns) == "table" then
					local turns = type(state.turns) == "table" and state.turns or step.turns
					for _, candidate in ipairs(step.spots or {}) do
						if (tonumber(turns[candidate]) or 0) > 0 then spotId = candidate; break end
					end
				end
				local pos = spotId and servicePosition(questService, "getSpotPosition", spotId)
				if pos and not travelForAction(pos) then return end
				if spotId and (not step.view or step.turns) then fetch("QuestService", "useSpot", spotId) end
				status("Quest " .. id .. ": inspect " .. tostring(spotId))
			elseif kind == "carry" then
				local spotId = step.spots and step.spots[1]
				local pos = spotId and servicePosition(questService, "getSpotPosition", spotId)
				if pos and not travelForAction(pos) then return end
				if spotId then fetch("QuestService", "useSpot", spotId) end
				status("Quest " .. id .. ": carried item to " .. tostring(spotId))
			elseif kind == "buy" and step.rod then
				buyRod(step.rod)
		elseif kind == "fishUp" then
			if step.area then
				local area = WS:FindFirstChild(step.area, true)
				if area and area:IsA("BasePart") then tp(area.Position) end
				if area and area:IsA("Model") then tp(area:GetPivot().Position) end
			end
			fish(step.zone)
				status("Quest " .. id .. ": fishing for item")
			elseif kind == "timeTrial" then
				if runTrial then runTrial() end
			else
				status("Quest " .. id .. ": manual step " .. tostring(kind))
			end
			return
		end
	end
	if #configs == 0 then return end
	questCursor = questCursor % #configs + 1
	local config = configs[questCursor]
	if not quests.completed[config.id] then
		local pos = servicePosition(questService, "getIslanderPosition", config.giver)
		if pos and not travelForAction(pos) then return end
		local result = fetch("QuestService", "start", config.id)
		if result then status("Started quest: " .. config.id) end
	end
end
local function autoBounty()
	local state = value("bounties")
	if type(state) ~= "table" or not bountyBoards or not bountyUtils then return end
	for _, boardId in ipairs(bountyBoards.getIds()) do
		local active = state.active and state.active[boardId]
		local standing = bountyService and bountyService.networker and bountyService.getStanding and bountyService:getStanding(boardId)
		if active then
			if bountyUtils.isComplete(active) then
				local pos = servicePosition(bountyService, "getBoardPosition", boardId)
				if pos and not travelForAction(pos) then return end
				local reward = fetch("BountyService", "handIn", boardId)
				if reward then status("Handed in bounty: " .. boardId) end
			else
				local spot = closestHotspot(boardId)
				local part = root()
				if spot and part and (spot.position - part.Position).Magnitude > 120 then tp(spot.position, Vector3.new(0, 8, 0)) end
				fish(boardId)
				status("Bounty " .. boardId .. ": catching targets")
			end
			return
		elseif standing == "offer" then
			local pos = servicePosition(bountyService, "getBoardPosition", boardId)
			if pos and not travelForAction(pos) then return end
			local offer = fetch("BountyService", "requestOffer", boardId)
			if offer and fetch("BountyService", "accept", boardId) then status("Accepted bounty: " .. boardId) end
			return
		end
	end
end
local trialBusy = false
local function findTrialService()
    if trialService and trialService.networker and hasMethods(trialService, "start", "passRing")
        and hasMethods(trialService.binder, "getObjects") then return trialService end
    -- The background scanner retries all services after late game initialization.
    return nil
end
local function moveTrialTo(destination, flight)
	local part = root()
	if not part or typeof(destination) ~= "Vector3" then return false end
	local deadline = os.clock() + math.max(5, (destination - part.Position).Magnitude / trialTravelSpeed * 3 + 3)
	local lastStep = os.clock()
	while alive and not krakenPriorityActive and trialService.flight == flight and os.clock() < deadline do
		part = root()
		if not part then return false end
		local remaining = destination - part.Position
		local distance = remaining.Magnitude
		if distance <= 0.5 then return true end
		local now = os.clock()
		local stepTime = math.clamp(now - lastStep, 0.01, 0.1)
		lastStep = now
		local nextPosition = part.Position + remaining.Unit * math.min(distance, trialTravelSpeed * stepTime)
		flight.hoverPosition = nextPosition
		part.CFrame = CFrame.lookAt(nextPosition, nextPosition + remaining.Unit)
		part.AssemblyLinearVelocity = Vector3.zero
		task.wait(0.05)
	end
	return false
end
runTrial = function()
	if trialBusy then return end
	local service = findTrialService()
	if not service or not service.networker or not service.binder then
		status("Time trial client not found yet; automatic discovery will retry")
		return
	end
	if service.flight or service.isBusy then return end
	local part = root()
	if not part then status("Character not ready for time trial") return end
	local candidate, dist
	local currentLevel = tonumber(zonesSlice and zonesSlice.level and zonesSlice.level()) or 1
	for _, courseClient in pairs(service.binder:getObjects()) do
		local course = courseClient.course
		if course and course.perch and currentLevel >= (zoneLevels[course.id] or math.huge) then
			local d = (course.perch.Position - part.Position).Magnitude
			if not dist or d < dist then candidate, dist = courseClient, d end
		end
	end
	if not candidate then status("No unlocked time trial course is loaded") return end
	trialBusy = true
	task.spawn(function()
		local ok, err = pcall(function()
			local course = candidate.course
			local equipped = value("equipped")
			if type(equipped) ~= "table" then
				status("Player equipment data is still loading; trial will retry")
				return
			end
			if #equipped == 0 then
				status("Equip a dragon before starting a time trial")
				return
			end
			local perchPart = candidate.model and candidate.model:FindFirstChild("Perch")
			local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			local height = perchPart and humanoid and (perchPart.Size.Y / 2 + humanoid.HipHeight + part.Size.Y / 2) or 3
			if not tp(course.perch.Position, Vector3.new(0, height, 0)) then
				status("Could not travel to time trial start")
				return
			end
			status("At " .. tostring(course.id) .. " start; starting trial")
			local settleDeadline = os.clock() + 3
			repeat
				task.wait(0.1)
				part = root()
			until not alive or krakenPriorityActive or not part or not ridingService or not ridingService.isFloating or os.clock() >= settleDeadline
			if not alive or krakenPriorityActive then return end
			if not part or (part.Position - course.perch.Position).Magnitude > 40 then
				status("Trial travel did not hold near the perch; retry after landing")
				return
			end
			if ridingService and ridingService.isFloating then
				status("Still in clouds at trial perch; land on the island first")
				return
			end
			local ready = value("equipped")
			if type(ready) ~= "table" or #ready == 0 then
				status("Dragon became unequipped before the trial could start")
				return
			end
			if ridingService and not ridingService.mountKey then
				status("Riding client has no usable dragon mount; equip a dragon and retry")
				return
			end
			if krakenPriorityActive then return end
			service:start(course.id)
			local deadline = os.clock() + 12
			while alive and not krakenPriorityActive and os.clock() < deadline and not (service.flight and service.flight.mode == "flying") do task.wait(0.1) end
			if not alive or krakenPriorityActive then return end
			if not service.flight then
				status("Game declined trial start (" .. tostring(course.id) .. "); check the game's message and stand on the perch")
				return
			end
			if service.flight.mode ~= "flying" then
				status("Trial began, but flight stayed in " .. tostring(service.flight.mode) .. " mode")
				return
			end
			local flight = service.flight
			trialService = service
			flight.mode = "hover"
			local flightRoot = root()
			if not flightRoot then status("Character disappeared during trial") return end
			flight.hoverPosition = flightRoot.Position
			status("Trial started; moving through " .. tostring(#course.rings) .. " hoops")
			for i, ring in ipairs(course.rings) do
				if not alive or krakenPriorityActive or trialService.flight ~= flight then return end
				if trialService.nextRing <= i then
					local normal = ring.normal or Vector3.new(0, 0, 1)
					local before = ring.position - normal * 6
					local after = ring.position + normal * 6
					if not moveTrialTo(before, flight) then flight.mode = "flying"; status("Trial movement stopped before hoop " .. i) return end
					if trialService.nextRing <= i then
						if not moveTrialTo(after, flight) then flight.mode = "flying"; status("Trial movement stopped at hoop " .. i) return end
					end
					local crossingDeadline = os.clock() + 1.5
					while alive and trialService.flight == flight and trialService.nextRing <= i and os.clock() < crossingDeadline do task.wait(0.05) end
					if trialService.nextRing <= i then flight.mode = "flying"; status("Hoop " .. i .. " did not register; trial stopped") return end
				end
			end
			if trialService.flight == flight then flight.mode = "gliding" end
			status("All hoops crossed; waiting for the game result")
		end)
		if not ok then status("Trial error: " .. tostring(err)) end
		trialBusy = false
	end)
end

local raceBusy = false
local racePriorityActive = false
local function moveRaceTo(destination, flight)
	local part = root()
	if not part or typeof(destination) ~= "Vector3" then return false end
	local deadline = os.clock() + math.max(4, (destination - part.Position).Magnitude / raceTravelSpeed * 2.5 + 2)
	local previous = os.clock()
	while alive and flags.race and not krakenPriorityActive and raceService and raceService.flight == flight
		and raceSlice and raceSlice.phase() == "running" and os.clock() < deadline do
		part = root()
		if not part then return false end
		local remaining = destination - part.Position
		if remaining.Magnitude < 0.5 then return true end
		local now = os.clock()
		local stepTime = math.clamp(now - previous, 0.01, 0.1)
		previous = now
		local nextPosition = part.Position + remaining.Unit * math.min(remaining.Magnitude, raceTravelSpeed * stepTime)
		flight.hoverPosition = nextPosition
		part.CFrame = CFrame.lookAt(nextPosition, nextPosition + remaining.Unit)
		part.AssemblyLinearVelocity = Vector3.zero
		task.wait(0.05)
	end
	return false
end
local function autoRace()
	if not raceService or not raceSlice or not raceUtils or raceBusy or krakenPriorityActive then return end
	local race = raceSlice.race()
	if type(race) ~= "table" then return end
	local racer = raceUtils.findRacer(race, player.UserId)
	if not racer then
		if race.phase == "open" and (tonumber(zonesSlice and zonesSlice.level and zonesSlice.level()) or 0) >= 2 then
			raceService:join()
			status("Joining Sky Race")
		end
		return
	end
	racePriorityActive = true
	if not raceService.flight then
		local anchor = raceUtils.getAnchor and raceUtils.getAnchor()
		if typeof(anchor) == "CFrame" then
			local part = root()
			if part and (part.Position - anchor.Position).Magnitude > 40 then
				travelForAction(anchor.Position)
				status("At Sky Race starting area")
			end
		end
		return
	end
	if raceSlice.phase() ~= "running" or not raceService.course then return end
	raceBusy = true
	task.spawn(function()
		local ok, err = pcall(function()
			local flight = raceService.flight
			local course = raceService.course.course
			if not flight or not course or type(course.checkpoints) ~= "table" then return end
			flight.mode = "hover"
			status("Sky Race: flying through " .. tostring(#course.checkpoints) .. " checkpoints")
			for index, distance in ipairs(course.checkpoints) do
				if not alive or krakenPriorityActive or not flags.race or raceService.flight ~= flight then return end
				if raceService.nextCheckpoint <= index then
					local target = raceUtils.toWorld(0, 80, distance + 3)
					if not moveRaceTo(target, flight) then
						status("Sky Race movement stopped at checkpoint " .. tostring(index))
						return
					end
					local untilTime = os.clock() + 1
					while alive and raceService.flight == flight and raceService.nextCheckpoint <= index and os.clock() < untilTime do task.wait(0.05) end
					if raceService.nextCheckpoint <= index then
						status("Sky Race checkpoint " .. tostring(index) .. " did not register")
						return
					end
				end
			end
			status("Sky Race course crossed; waiting for result")
		end)
		if raceService and raceService.flight then raceService.flight.mode = "flying" end
		if not ok then status("Sky Race error: " .. tostring(err)) end
		raceBusy = false
	end)
end
local function autoSpecialCasts()
	if not flags.fish then return end
	local casts = value("mutationCasts")
	if type(casts) == "table" then
		for _, kind in ipairs({"shiny", "huge", "big"}) do
			if (tonumber(casts[kind]) or 0) > 0 then
				local ok, reason = fetch("FishingService", "useMutationCast", kind)
				if ok then status("Used earned " .. kind .. " cast") elseif reason then status("Special cast: " .. tostring(reason)) end
				return
			end
		end
	end
	if (tonumber(value("jackpotCasts")) or 0) > 0 then
		local ok, reason = fetch("FishingService", "useJackpotCast")
		if ok then status("Used earned jackpot cast") elseif reason then status("Jackpot cast: " .. tostring(reason)) end
	end
end
local function nearestTagged(tag)
	local part = root()
	if not part then return nil end
	local nearest, distance
	for _, model in ipairs(CollectionService:GetTagged(tag)) do
		local position = model:IsA("Model") and model:GetPivot().Position or model:IsA("BasePart") and model.Position
		if position then
			local d = (position - part.Position).Magnitude
			if not distance or d < distance then nearest, distance = position, d end
		end
	end
	return nearest, distance
end
local function autoWarden()
	if not wardenGame or not wardenUtils or not wardenService then return end
	local state, rods, index = value("wardenRods"), value("rods"), value("index")
	if type(state) ~= "table" or type(rods) ~= "table" or type(index) ~= "table" then return end
	for _, island in ipairs(wardenGame.getIslands()) do
		local zoneId = island.zoneId
		if (tonumber(zonesSlice and zonesSlice.level and zonesSlice.level()) or 0) >= (zoneLevels[zoneId] or math.huge) then
			local progress = wardenUtils.getState(state, rods, index, zoneId)
			if not progress.owned then
				if progress.left == 0 and progress.hasTrophy then
					local pos = servicePosition(questService, "getIslanderPosition", island.angler)
					if pos then travelForAction(pos) end
					local ok = fetch("WardenRodService", "claim", zoneId)
					if ok then status("Claimed " .. tostring(island.rodId)) end
					return
				elseif flags.wardenGive and progress.left > 0 and tradeUpUtils then
					local spares = wardenService:getSpares(zoneId)
					local first = type(spares) == "table" and spares[1]
					local inventory = value("inventory")
					if first and type(inventory) == "table" then
						local gift = wardenUtils.getGift(spares, first.odds, progress.left)
						local keys = {}
						for key, count in pairs(gift) do for _ = 1, count do table.insert(keys, key) end end
						local bestTaken = tradeUpUtils.countBestTaken(inventory, keys)
						if bestTaken == 0 then
							local pos = servicePosition(questService, "getIslanderPosition", island.angler)
							if pos then travelForAction(pos) end
							local ok = fetch("WardenRodService", "give", zoneId, first.odds)
							if ok then status("Gave spare dragons toward " .. tostring(island.rodId)) end
						end
					end
					return
				end
			end
		end
	end
	if wardenUtils.getForgeError(rods, state.forged or {}) == nil then
		local pos = nearestTagged("WardenForge")
		if pos then travelForAction(pos) end
		local ok = fetch("WardenRodService", "forge")
		if ok then status("Forged Elder Warden Rod") end
	end
end
local function autoAltar()
	if not altarService or not charmService then return end
	local charms = value("charms")
	if type(charms) ~= "table" then return end
	if charms.offer then
		if charmUtils and charmUtils.hasStorageRoom(charms) then
			local ok = fetch("CharmService", "storeOffer")
			if ok then status("Stored new charm") end
		end
		return
	end
	local relics, inventory, equipped, locked = value("relics"), value("inventory"), value("equipped"), value("lockedDragons")
	if type(relics) ~= "table" or (tonumber(relics[altarRelic]) or 0) < 1
		or type(inventory) ~= "table" or type(equipped) ~= "table" or type(locked) ~= "table"
		or not inventoryUtils or not tradeUpUtils or not charmUtils or not charmUtils.hasStorageRoom(charms) then return end
	local candidate, odds
	for key in pairs(inventory) do
		if not locked[key] and inventoryUtils.getUnequippedCount(inventory, equipped, key) > 0 then
			local count = tradeUpUtils.countBestTaken(inventory, {key})
			if count == 0 then
				local valueOdds = inventoryUtils.getOdds(key)
				if not odds or valueOdds < odds then candidate, odds = key, valueOdds end
			end
		end
	end
	if not candidate then return end
	local pos = nearestTagged("RelicAltar")
	if pos then travelForAction(pos) end
	local ok, reason = fetch("RelicAltarService", "roll", altarRelic, {candidate})
	if ok then status("Rolled " .. altarRelic .. " relic with one spare dragon")
	elseif reason then status("Relic altar: " .. tostring(reason)) end
end
local function autoCharms()
	if not charmUtils or not charmsGame then return end
	local state = value("charms")
	if type(state) ~= "table" or type(state.storage) ~= "table" then return end
	local slot = charmUtils.findEmptySlot(state)
	if not slot then return end
	local best, score
	for index, charm in ipairs(state.storage) do
		local ok, total = pcall(function()
			return charmsGame.getCharmShare(charm, "luck") + charmsGame.getCharmShare(charm, "hotspotLuck")
				+ charmsGame.getCharmShare(charm, "chainLuck") + charmsGame.getCharmShare(charm, "catchSpeed")
		end)
		if ok and (not score or total > score) then best, score = index, total end
	end
	if best and score > 0 then
		local ok = fetch("CharmService", "wear", best, slot)
		if ok then status("Equipped stored charm in slot " .. tostring(slot)) end
	end
end
local function autoRings()
	if not boostRingService or not boostRingService.ring or not boostRingService.getRider then return end
	local rider = boostRingService:getRider()
	local ring = boostRingService.ring
	if not rider or not ring or not ring.cframe then return end
	local target = ring.cframe.Position + ring.cframe.LookVector * 3
	local delta = target - rider.Position
	if delta.Magnitude < 1 then return end
	local nextPosition = rider.Position + delta.Unit * math.min(delta.Magnitude, 6)
	rider.CFrame = CFrame.lookAt(nextPosition, nextPosition + delta.Unit)
end

diagnostic("Downloading Arrayfield UI")
local uiOk, uiDone
task.spawn(function()
    local ok, result = pcall(function()
        local text = game:HttpGet("https://raw.githubusercontent.com/UI-Interface/CustomFIeld/main/RayField.lua")
        assert(type(loadstring) == "function", "loadstring unavailable")
        local chunk, err = loadstring(text)
        assert(chunk, err)
        return chunk()
    end)
    if not alive then
        if ok and type(result) == "table" and type(result.Destroy) == "function" then pcall(result.Destroy, result) end
        return
    end
    uiOk, Rayfield, uiDone = ok, result, true
end)
local uiDeadline = os.clock() + 20
while alive and not uiDone and os.clock() < uiDeadline do task.wait(0.1) end
if not alive then return end
if not uiDone then
    status("UI download timed out after 20 seconds")
    stop(true)
    return
end
if not uiOk or type(Rayfield) ~= "table" then
    status("Arrayfield UI error: " .. tostring(Rayfield))
    stop(true)
    return
end
diagnostic("Creating Arrayfield window")
local Window = Rayfield:CreateWindow({
	Name = "Dragon Fishing",
	LoadingTitle = "Dragon Fishing",
	LoadingSubtitle = "Delta helper",
	ConfigurationSaving = {Enabled = false, FileName = "DragonFishing"},
	KeySystem = false
})
local FishingTab = Window:CreateTab("Fishing", 4483362458)
local ProgressTab = Window:CreateTab("Progress")
local HatcheryTab = Window:CreateTab("Hatchery")
local BoostsTab = Window:CreateTab("Boosts")
local TrialsTab = Window:CreateTab("Time Trials")
local RacesTab = Window:CreateTab("Sky Races")
local CharmsTab = Window:CreateTab("Charms")
local CodesTab = Window:CreateTab("Codes")
local SettingsTab = Window:CreateTab("Settings")
local function addToggle(tab, key, label, info)
	tab:CreateToggle({
		Name = label,
		Info = info,
		CurrentValue = flags[key],
		Flag = "DragonFishing_" .. key,
		Callback = function(enabled) flags[key] = enabled == true; saveSettings() end
	})
end
local function addButton(tab, label, callback, info)
	tab:CreateButton({
		Name = label,
		Info = info,
		Callback = function()
			if not alive then return end
			local ok, err = pcall(callback)
			if not ok then status("Button error: " .. tostring(err)) end
		end
	})
end
FishingTab:CreateSection("Casting and bonuses", false)
addToggle(FishingTab, "fish", "Auto fish", "Casts free equipped lines and presses visible luck targets; the game handles catches and recasts.")
addToggle(FishingTab, "kraken", "Auto Kraken", "Uses the game's travel action, then moves into range if needed. Equipped dragons attack after joining.")
addToggle(FishingTab, "hotspot", "Auto TP to best luck spot", "Prioritizes active Storm Eye (1.5x), then ordinary hotspots (1.25x).")
addToggle(FishingTab, "drops", "Auto collect drops", "Moves within pickup range of your landed drops and collects them.")
addToggle(FishingTab, "specialCasts", "Auto use earned special casts", "Uses available Big, Huge, Shiny and jackpot casts while Auto fish is on. It never creates casts.")
ProgressTab:CreateSection("Purchases and claims", false)
addToggle(ProgressTab, "rods", "Auto buy rods", "Buys affordable coin rods.")
addToggle(ProgressTab, "upgrades", "Auto buy upgrades", "Buys affordable unlocked upgrades.")
addToggle(ProgressTab, "index", "Auto claim index", "Claims available index steps.")
ProgressTab:CreateSection("Saddles", false)
addToggle(ProgressTab, "saddles", "Auto buy better saddles", "Buys one faster saddle at a time with diamonds within your price and reserve limits.")
ProgressTab:CreateSlider({
	Name = "Maximum saddle price",
	Info = "Only buy saddles priced at or below this many diamonds.",
	Range = {0, 4000}, Increment = 10, Suffix = " diamonds",
	CurrentValue = saddleMaxPrice, Flag = "DragonFishing_SaddleMaxPrice",
	Callback = function(value) saddleMaxPrice = math.clamp(tonumber(value) or 500, 0, 4000); saveSettings() end
})
ProgressTab:CreateSlider({
	Name = "Keep at least this many diamonds",
	Info = "Never spend diamonds below this reserve when buying saddles.",
	Range = {0, 10000}, Increment = 100, Suffix = " diamonds",
	CurrentValue = saddleReserve, Flag = "DragonFishing_SaddleReserve",
	Callback = function(value) saddleReserve = math.clamp(tonumber(value) or 0, 0, 10000); saveSettings() end
})
ProgressTab:CreateSection("Tasks", false)
addToggle(ProgressTab, "quest", "Auto quest", "Handles supported steps and travels to known NPCs or spots.")
addToggle(ProgressTab, "bounty", "Auto bounty and exchange", "Accepts offers, fishes for targets, and hands in completed bounties.")
ProgressTab:CreateSection("Warden Rods", false)
addToggle(ProgressTab, "warden", "Auto claim and forge Warden Rods", "Claims eligible rods after their requirements are met, then forges the Elder Rod when ready.")
addToggle(ProgressTab, "wardenGive", "Give spare dragons to Wardens", "Uses only unequipped, unlocked dragons and skips any gift that would consume one of your ten best dragons. Requires Auto claim and forge.")
HatcheryTab:CreateSection("Nests", false)
addToggle(HatcheryTab, "hatch", "Auto hatch ready eggs", "Travels to a nest when its timer is ready and hatches the egg.")
addToggle(HatcheryTab, "placeEggs", "Auto place allowed eggs", "Fills open unlocked nests with the lowest-tier allowed egg you own.")
HatcheryTab:CreateSection("Eggs allowed for placement", false)
addToggle(HatcheryTab, "eggFreckle", "Freckle Egg", "Allow automatic placement of Freckle Eggs.")
addToggle(HatcheryTab, "eggScaled", "Scaled Egg", "Allow automatic placement of Scaled Eggs.")
addToggle(HatcheryTab, "eggCrystal", "Crystal Egg", "Allow automatic placement of Crystal Eggs.")
addToggle(HatcheryTab, "eggGolden", "Golden Egg", "Allow automatic placement of Golden Eggs.")
addToggle(HatcheryTab, "eggRadiant", "Radiant Egg", "Allow automatic placement of Radiant Eggs.")
HatcheryTab:CreateParagraph({
	Title = "Placement rule",
	Content = "Choose at least one egg type. Open nests get the lowest-tier allowed egg you own. Hatching works independently."
})
BoostsTab:CreateSection("Potion use", false)
addToggle(BoostsTab, "boosts", "Auto use selected potions", "Uses one owned potion when its effect has expired.")
addToggle(BoostsTab, "boostLuck", "Luck Potion", "Allow the 2x luck potion.")
addToggle(BoostsTab, "boostUltraLuck", "Ultra Luck Potion", "Allow the 3x luck potion.")
addToggle(BoostsTab, "boostSpeed", "Speed Potion", "Allow the fishing speed potion.")
addToggle(BoostsTab, "boostCoins", "Coin Potion", "Allow the treasure coin potion.")
BoostsTab:CreateParagraph({
	Title = "Potion rule",
	Content = "Select potion types, then enable Auto use selected potions. It uses one owned potion after that effect expires."
})
BoostsTab:CreateSection("Riding", false)
addToggle(BoostsTab, "rings", "Auto pass visible boost rings", "Steers through a spawned ring while riding in clouds. Rings appear after sustained riding speed.")
TrialsTab:CreateSection("Flight course", false)
addToggle(TrialsTab, "trial", "Auto time trial", "Teleports to the nearest unlocked course, starts it, then crosses its hoops at the selected speed.")
TrialsTab:CreateSlider({
	Name = "Trial travel speed",
	Info = "Movement pace through the course in studs per second.",
	Range = {10, 60},
	Increment = 5,
	Suffix = " studs/s",
	CurrentValue = trialTravelSpeed,
	Flag = "DragonFishing_TrialTravelSpeed",
	Callback = function(value) trialTravelSpeed = math.clamp(tonumber(value) or 25, 10, 60); saveSettings() end
})
RacesTab:CreateSection("Sky Race", false)
addToggle(RacesTab, "race", "Auto join and fly Sky Races", "Joins an open race when Ember Isle is unlocked, travels to its start and flies through checkpoints. Pauses other travel while racing.")
RacesTab:CreateSlider({
	Name = "Race travel speed", Info = "Movement speed through the race course in studs per second.",
	Range = {15, 60}, Increment = 5, Suffix = " studs/s",
	CurrentValue = raceTravelSpeed, Flag = "DragonFishing_RaceTravelSpeed",
	Callback = function(input) raceTravelSpeed = math.clamp(tonumber(input) or 45, 15, 60); saveSettings() end
})
CharmsTab:CreateSection("Relic Altar", false)
addToggle(CharmsTab, "altar", "Auto roll selected relic", "Consumes one selected relic and one lowest-odds spare dragon per roll. Skips locked, equipped and top-ten dragons; stores offers when room exists.")
CharmsTab:CreateInput({
	Name = "Relic ID", Info = "Enter broken, warden, carved, gilded or elder; saved between sessions.",
	PlaceholderText = altarRelic, OnEnter = true, RemoveTextAfterFocusLost = false,
	Callback = function(input)
		local id = string.lower(string.gsub(tostring(input or ""), "%s+", ""))
		if table.find({"broken", "warden", "carved", "gilded", "elder"}, id) then
			altarRelic = id; saveSettings(); status("Relic choice: " .. id)
		else status("Unknown relic ID: " .. id) end
	end
})
CharmsTab:CreateSection("Equipment", false)
addToggle(CharmsTab, "charms", "Equip stored charms in empty slots", "Fills open empty slots with stored charms that help fishing; never removes a worn charm.")
CodesTab:CreateSection("Redeem", false)
CodesTab:CreateInput({
	Name = "Codes to redeem",
	Info = "Paste codes separated by commas or semicolons, then press Enter.",
	PlaceholderText = "CODE1, CODE2",
	OnEnter = true,
	RemoveTextAfterFocusLost = false,
	Callback = setCodes
})
addToggle(CodesTab, "codes", "Auto redeem pasted codes", "Tries one queued code every three seconds; each code is attempted once.")
addButton(CodesTab, "Redeem next code now", redeemNextCode)
CodesTab:CreateParagraph({
	Title = "Code list",
	Content = "The exported client does not contain valid codes. Paste codes from the game's announcements here."
})
SettingsTab:CreateSection("Session", false)
addButton(SettingsTab, "Refresh game discovery", function()
    task.spawn(function() discoverLive(true); resolveRemotes() end)
end, "Rescan loaded client services and callable player data.")
statusDisplay = SettingsTab:CreateLabel("Ready. Enable the features you want.")
addButton(SettingsTab, "Stop and close", stop)
SettingsTab:CreateParagraph({
	Title = "Notes",
	Content = "Quest puzzles require their models to be loaded. Time trials and Sky Races depend on live flight registration. Settings save to DragonFishingSettings.json when the executor supports files."
})
-- Session cleanup was registered before discovery and UI loading.
local periods = {fish = 2.5, hotspot = 25, kraken = 4, drops = 2.5, rods = 8, upgrades = 8,
	index = 15, quest = 7, bounty = 10, trial = 80, codes = 3,
	hatch = 10, placeEggs = 15, boosts = 10, saddles = 15, luckTarget = 0.15,
	race = 2, specialCasts = 8, warden = 12, altar = 12, charms = 8, rings = 0.15}
local actions = {fish = fish, hotspot = goHotspot, drops = autoDrops, rods = autoRods,
	upgrades = autoUpgrades, index = autoIndex, quest = autoQuest, bounty = autoBounty,
	trial = runTrial, codes = redeemNextCode, hatch = autoHatch,
	placeEggs = autoPlaceEggs, boosts = autoBoosts, saddles = autoSaddles,
	specialCasts = autoSpecialCasts, warden = autoWarden, altar = autoAltar,
	charms = autoCharms, rings = autoRings}
local travelActions = {fish = true, hotspot = true, drops = true, quest = true,
	bounty = true, trial = true, hatch = true, placeEggs = true, saddles = true,
	warden = true, altar = true, rings = true}
task.spawn(function()
	while alive do
        if not discoveryBusy and os.clock() - discoveryAt >= 10 then
            task.spawn(function() discoverLive(false); resolveRemotes() end)
        end
		local fight = flags.kraken and activeKraken() or nil
		if fight then
			if not krakenPriorityActive then
				krakenPriorityActive = true
				last.kraken = nil
				status("Kraken spawned; joining fight before fishing")
			end
			if trialService and trialService.flight and not trialService.isBusy
				and type(trialService.quit) == "function" then
				local ok, err = pcall(trialService.quit, trialService)
				if not ok then status("Trial exit error: " .. tostring(err)) end
			end
			if last.kraken == nil or os.clock() - last.kraken >= periods.kraken then
				last.kraken = os.clock()
				local ok, err = pcall(autoKraken, fight)
				if not ok then status("Kraken error: " .. tostring(err)) end
			end
		elseif krakenPriorityActive then
			krakenPriorityActive = false
			joinedKrakenId = nil
			last.hotspot, last.fish = nil, nil
			status("Kraken ended; resuming fishing")
		end
		if flags.race and not krakenPriorityActive and (last.race == nil or os.clock() - last.race >= periods.race) then
			last.race = os.clock()
			local ok, err = pcall(autoRace)
			if not ok then status("race error: " .. tostring(err)) end
		end
		if not flags.race or not raceSlice or not raceSlice.race()
			or not raceService or not raceService.course then racePriorityActive = false end
		if flags.fish and not krakenPriorityActive and not racePriorityActive and not (trialBusy or trialService and trialService.flight)
			and (last.luckTarget == nil or os.clock() - last.luckTarget >= periods.luckTarget) then
			last.luckTarget = os.clock()
			autoLuckTarget()
		end
		for key, action in pairs(actions) do
			if flags[key] and (not krakenPriorityActive or not travelActions[key])
				and (not racePriorityActive or not travelActions[key])
				and (key == "trial" or not (trialBusy or trialService and trialService.flight))
				and (last[key] == nil or os.clock() - last[key] >= periods[key]) then
				last[key] = os.clock()
				local ok, err = pcall(action)
				if not ok then status(key .. " error: " .. tostring(err)) end
			end
		end
		task.wait(0.25)
	end
end)
status("Loaded. Discovering live game data; enable the features you want.")
if not remotes then
	status("Waiting for network remotes; discovery will retry automatically")
elseif not data or value("coins") == nil then
	status("Waiting for player data; discovery will retry automatically")
elseif catalogCount < 9 then
	status("Some feature tables unavailable; check the diagnostic count")
end
end

local ok, fatalError = xpcall(runScript, function(err)
	local message = tostring(err)
	if debug and type(debug.traceback) == "function" then
		local traceOk, traceback = pcall(debug.traceback, message, 2)
		if traceOk then message = traceback end
	end
	return message
end)
if not ok then
    diagnostic("FATAL: " .. tostring(fatalError))
    if activeStop then pcall(activeStop, true) end
end
