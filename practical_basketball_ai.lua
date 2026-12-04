-- Practical Basketball AI prototype for the inspected Plaza client (Delta / Android).
-- Uses the game's normal movement vector and input remotes; starts disabled.
local env = (type(getgenv) == "function" and getgenv()) or _G
if type(env.PracticalBasketballAI) == "table" and type(env.PracticalBasketballAI.stop) == "function" then
    pcall(env.PracticalBasketballAI.stop)
end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local WS = game:GetService("Workspace")
local player = assert(Players.LocalPlayer, "Run this on the client")
local inputs = assert(RS:WaitForChild("Aero", 15):WaitForChild("AeroRemoteServices", 10):WaitForChild("InputService", 10), "InputService missing")
local characters = assert(WS:WaitForChild("Characters", 15), "Characters folder missing")
local basketballs = WS:WaitForChild("Basketballs", 15)
local alive, enabled = true, false
local mobile, controls, originalMobileVector, originalControlsVector
local shootBusy, nextShoot, nextPass, nextSteal, nextSprint = false, 0, 0, 0, 0
local statusText, lastStatus, lastStatusAt = nil, "Starting", 0
local sprinting = false
local gui, toggle
local session = {}

local function status(message)
    if message == lastStatus or os.clock() - lastStatusAt < 0.5 then return end
    lastStatus = message
    lastStatusAt = os.clock()
    if statusText and statusText.Parent then statusText.Text = message end
    print("[Practical Basketball AI] " .. message)
end

local function fire(name, ...)
    local remote = inputs:FindFirstChild(name)
    if remote and remote:IsA("RemoteEvent") then
        local ok = pcall(remote.FireServer, remote, ...)
        return ok
    end
    return false
end

local function setSprint(wanted)
    if sprinting == wanted then return end
    if fire("Sprint", wanted) then sprinting = wanted end
end

local function neutral()
    if mobile and mobile.MoveVector ~= nil then mobile.MoveVector = Vector3.zero end
    if controls and type(controls.activeController) == "table" then
        controls.activeController.moveVector = Vector3.zero
    end
    setSprint(false)
end

local function stop()
    if not alive then return end
    alive, enabled = false, false
    if shootBusy then fire("Shoot", {Shoot = false}) end
    neutral()
    if mobile and originalMobileVector then mobile.MoveVector = originalMobileVector end
    if controls and type(controls.activeController) == "table" and originalControlsVector then
        controls.activeController.moveVector = originalControlsVector
    end
    if gui then gui:Destroy() end
    if env.PracticalBasketballAI == session then env.PracticalBasketballAI = nil end
end
session.stop = stop
env.PracticalBasketballAI = session

local function discoverControls()
    if mobile or controls or type(getgc) ~= "function" then return end
    local ok, objects = pcall(getgc, true)
    if not ok or type(objects) ~= "table" then return end
    local count = 0
    for _, value in pairs(objects) do
        if not alive then return end
        if type(value) == "table" then
            if typeof(rawget(value, "MoveVector")) == "Vector3"
                and type(rawget(value, "Combo")) == "table"
                and type(rawget(value, "Tap")) == "table"
                and type(rawget(value, "Input")) == "table"
                and rawget(value, "Offense") ~= nil then
                mobile = value
                originalMobileVector = value.MoveVector
            end
            local class = getmetatable(value)
            if type(rawget(value, "activeController")) == "table"
                and type(class) == "table" and type(rawget(class, "GetMoveVector")) == "function" then
                controls = value
                originalControlsVector = value.activeController.moveVector
            end
        end
        count += 1
        if count % 2000 == 0 then task.wait() end
    end
end

local function flat(v) return Vector3.new(v.X, 0, v.Z) end
local function unit(v)
    v = flat(v)
    return v.Magnitude > 0.01 and v.Unit or Vector3.zero
end
local function positionOf(value)
    if typeof(value) == "Vector3" then return value end
    if typeof(value) == "CFrame" then return value.Position end
    if typeof(value) == "Instance" then
        if value:IsA("BasePart") then return value.Position end
        if value:IsA("Model") then return value:GetPivot().Position end
    end
end
-- The game's Attributes controller reads ValueBase children first, then model attributes.
local function attr(model, name)
    if not model then return nil end
    local folder = model:FindFirstChild("Attributes")
    local value = folder and folder:FindFirstChild(name)
    if value and value:IsA("ValueBase") then return value.Value end
    return model:GetAttribute(name)
end
local function moveWorld(direction)
    local camera = WS.CurrentCamera
    if not camera then return end
    direction = unit(direction)
    local forward = unit(camera.CFrame.LookVector)
    local right = unit(camera.CFrame.RightVector)
    local vector = Vector3.new(direction:Dot(right), 0, -direction:Dot(forward))
    if mobile and mobile.Enabled then mobile.MoveVector = vector end
    if controls and type(controls.activeController) == "table" then
        controls.activeController.moveVector = vector
    end
end

local function localCharacter()
    local model = characters:FindFirstChild(player.Name)
    local root = model and model:FindFirstChild("HumanoidRootPart")
    if root and root:IsA("BasePart") then return model, root end
end

local function nearby(model, root)
    local nearestOpponent, opponentDistance, carrier = nil, math.huge, nil
    local nearestTeammate, teammateDistance = nil, math.huge
    local ownTeam, ownCourt = attr(model, "Team"), attr(model, "Court")
    for _, other in ipairs(characters:GetChildren()) do
        if other ~= model and other:IsA("Model") then
            local part = other:FindFirstChild("HumanoidRootPart")
            if part and part:IsA("BasePart") then
                local distance = (flat(part.Position) - flat(root.Position)).Magnitude
                local sameCourt = ownCourt == nil or attr(other, "Court") == ownCourt
                if sameCourt and attr(other, "InGame") and distance < 75 then
                    local sameTeam = ownTeam ~= nil and ownTeam ~= 0 and attr(other, "Team") == ownTeam
                    if sameTeam then
                        if distance < teammateDistance then nearestTeammate, teammateDistance = other, distance end
                    elseif distance < opponentDistance then
                        nearestOpponent, opponentDistance = other, distance
                    end
                    if not sameTeam and attr(other, "Basketball") and (not carrier or distance < (flat(carrier.HumanoidRootPart.Position) - flat(root.Position)).Magnitude) then
                        carrier = other
                    end
                end
            end
        end
    end
    return nearestOpponent, opponentDistance, carrier, nearestTeammate
end

local function nearestBall(point)
    if not basketballs then return nil end
    local best, bestDistance
    for _, item in ipairs(basketballs:GetDescendants()) do
        if item:IsA("BasePart") then
            local d = (flat(item.Position) - flat(point)).Magnitude
            if not bestDistance or d < bestDistance then best, bestDistance = item, d end
        end
    end
    return best
end

local function decide()
    local model, root = localCharacter()
    if not model or not attr(model, "InGame") then
        neutral(); status("Waiting for your player to enter a game"); return
    end
    if attr(model, "CanMove") == false or attr(model, "WatchingReplay")
        or attr(model, "Action") == "Shooting" or attr(model, "Action") == "Dunking" then
        neutral(); status("Waiting for the current play"); return
    end
    local goal = positionOf(attr(model, "Goal"))
    if not goal then neutral(); status("Waiting for court goal data"); return end
    local rival, rivalDistance, carrier, teammate = nearby(model, root)
    local here = flat(root.Position)
    local now = os.clock()

    if attr(model, "Basketball") then
        local toGoal = flat(goal) - here
        local distance = toGoal.Magnitude
        if rival and rivalDistance < 3.5 and teammate and now >= nextPass then
            local mateRoot = teammate:FindFirstChild("HumanoidRootPart")
            if mateRoot and (flat(mateRoot.Position) - flat(goal)).Magnitude + 6 < distance then
                if fire("Pass", {Player = teammate.Name, PassType = 1}) then
                    nextPass = now + 2
                    moveWorld(Vector3.zero)
                    status("Passed to a closer teammate")
                    return
                end
            end
        end
        if distance < 15 and (not rival or rivalDistance > 4.5) and not shootBusy and now >= nextShoot then
            shootBusy, nextShoot = true, now + 3
            moveWorld(Vector3.zero)
            status("Taking an open shot")
            task.spawn(function()
                local started = fire("Shoot", {Shoot = true, Input = "E"})
                task.wait(0.48)
                if started then fire("Shoot", {Shoot = false}) end
                shootBusy = false
            end)
            return
        end
        local target = flat(goal) - unit(toGoal) * 10
        if rival and rivalDistance < 6 then
            local rivalRoot = rival:FindFirstChild("HumanoidRootPart")
            if rivalRoot then
                local away = unit(here - flat(rivalRoot.Position))
                local side = Vector3.new(-unit(toGoal).Z, 0, unit(toGoal).X)
                target += side * (side:Dot(away) >= 0 and 4 or -4)
            end
        end
        moveWorld(target - here)
        if now >= nextSprint then setSprint(true); nextSprint = now + 1 end
        status("Driving | hoop " .. math.floor(distance) .. " | defender " .. (rival and math.floor(rivalDistance) or "none") .. " studs")
    elseif carrier then
        local enemyRoot = carrier:FindFirstChild("HumanoidRootPart")
        if not enemyRoot then return end
        local enemy = flat(enemyRoot.Position)
        local target = enemy + unit(here - enemy) * 2.5
        moveWorld(target - here)
        local gap = (enemy - here).Magnitude
        if gap < 3.5 and now >= nextSteal then
            fire("Steal"); nextSteal = now + 2.5
        end
        status("Defending ball carrier | " .. math.floor(gap) .. " studs")
    else
        local ball = nearestBall(root.Position)
        if ball then
            moveWorld(ball.Position - root.Position)
            status("Chasing loose ball")
        else
            moveWorld(Vector3.zero)
            status("Waiting for ball possession")
        end
    end
end

local pg = assert(player:WaitForChild("PlayerGui", 15), "PlayerGui missing")
gui = Instance.new("ScreenGui")
gui.Name = "PracticalBasketballAI"; gui.ResetOnSpawn = false; gui.DisplayOrder = 10000; gui.Parent = pg
local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(320, 152); frame.Position = UDim2.new(1, -330, 0, 70)
frame.BackgroundColor3 = Color3.fromRGB(20, 24, 30); frame.Parent = gui
local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 10); corner.Parent = frame
local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -20, 0, 28); title.Position = UDim2.fromOffset(10, 5)
title.BackgroundTransparency = 1; title.Text = "PRACTICAL BASKETBALL AI · PRO"
title.TextColor3 = Color3.new(1, 1, 1); title.Font = Enum.Font.GothamBold; title.TextSize = 13; title.Parent = frame
toggle = Instance.new("TextButton")
toggle.Size = UDim2.new(1, -20, 0, 36); toggle.Position = UDim2.fromOffset(10, 38)
toggle.BackgroundColor3 = Color3.fromRGB(42, 75, 104); toggle.TextColor3 = Color3.new(1, 1, 1)
toggle.Font = Enum.Font.GothamBold; toggle.TextSize = 15; toggle.Text = "AI PLAYS FOR ME: OFF"; toggle.Parent = frame
statusText = Instance.new("TextLabel")
statusText.Size = UDim2.new(1, -20, 0, 42); statusText.Position = UDim2.fromOffset(10, 78)
statusText.BackgroundTransparency = 1; statusText.TextWrapped = true; statusText.Text = "Finding game controls"
statusText.TextColor3 = Color3.fromRGB(225, 230, 240); statusText.Font = Enum.Font.Gotham
statusText.TextSize = 12; statusText.Parent = frame
local close = Instance.new("TextButton")
close.Size = UDim2.new(1, -20, 0, 22); close.Position = UDim2.fromOffset(10, 123)
close.BackgroundColor3 = Color3.fromRGB(53, 57, 65); close.TextColor3 = Color3.new(1, 1, 1)
close.Font = Enum.Font.Gotham; close.TextSize = 12; close.Text = "Stop and close"; close.Parent = frame
toggle.Activated:Connect(function()
    if not alive then return end
    if not mobile and not controls then status("Controls not ready; Delta getgc required"); return end
    enabled = not enabled
    toggle.Text = "AI PLAYS FOR ME: " .. (enabled and "ON" or "OFF")
    if not enabled then neutral(); status("AI off; manual control") end
end)
close.Activated:Connect(stop)
pcall(function()
    local drag = Instance.new("UIDragDetector")
    drag.Parent = frame
end)
task.spawn(function()
    while alive do
        if not mobile and not controls then
            discoverControls()
            status(mobile or controls and "Controls ready; enable AI in a game" or "Waiting for Delta game controls")
            task.wait(3)
        else
            if enabled then
                local ok, err = pcall(decide)
                if not ok then neutral(); status("AI paused: " .. tostring(err)) end
            end
            task.wait(0.08)
        end
    end
end)
