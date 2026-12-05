-- SideStrike AI for the inspected SideStrike Soccer client.
-- Drives through the game's normal input remote. Starts paused.
local env = (type(getgenv) == "function" and getgenv()) or _G
if type(env.SideStrikeAI) == "table" and type(env.SideStrikeAI.stop) == "function" then
    pcall(env.SideStrikeAI.stop)
end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local player = assert(Players.LocalPlayer, "SideStrike AI must run on the client")
local scripts = player:WaitForChild("PlayerScripts", 15)
local stateModule = scripts and scripts:WaitForChild("ClientState", 15)
assert(stateModule and stateModule:IsA("ModuleScript"), "SideStrike ClientState was not found")
local state = require(stateModule)
local controlsModule = scripts:WaitForChild("Controls", 15)
local controls = controlsModule and require(controlsModule)
assert(controls and type(controls.sample) == "function", "SideStrike controls were not found")
local remotes = RS:WaitForChild("Remotes", 15)
local input = remotes and remotes:WaitForChild("Input", 10)
assert(input and input:IsA("RemoteEvent"), "SideStrike input remote was not found")

local alive, enabled, minimized = true, false, false
local difficulty = "Pro"
local profiles = {
    Smart = {look = 0.42, boostGap = 23, jumpGap = 7, defend = 0.56},
    Pro = {look = 0.72, boostGap = 17, jumpGap = 8, defend = 0.66},
    Elite = {look = 0.95, boostGap = 13, jumpGap = 9, defend = 0.73},
    Supersonic = {look = 1.12, boostGap = 11, jumpGap = 10, defend = 0.78}
}
local lastBall, lastBallAt, ballVelocity = nil, nil, Vector2.zero
local lastSendAt, lastMove, lastBoost, lastJump = 0, Vector2.zero, false, false
local lastStatus, lastStatusAt = "", 0
local gui, panel, statusLabel, toggle, modeButton, collapse
local session = {}
local localMove, localBoost, localJump, localJumpPulse = Vector2.zero, false, false, false
local originalSample = controls.sample
local function localPractice()
    local match = state.session
    return match and match.kind == "freeplay" and match.phase == "match"
end
local sampleWrapper = function(...)
    local original = table.pack(originalSample(...))
    if alive and enabled and localPractice() then
        local jump = localJumpPulse
        localJumpPulse = false
        return localMove.X, localMove.Y, jump, localJump, localBoost, false, false, false
    end
    return table.unpack(original, 1, original.n)
end
controls.sample = sampleWrapper

local function send(kind, value)
    local ok = pcall(input.FireServer, input, kind, value)
    return ok
end
local function release()
    send("s", {0, 0}); send("b", false); send("jh", false)
    lastMove, lastBoost, lastJump = Vector2.zero, false, false
    localMove, localBoost, localJump, localJumpPulse = Vector2.zero, false, false, false
end
local function stop()
    if not alive then return end
    alive, enabled = false, false
    release()
    if controls.sample == sampleWrapper then controls.sample = originalSample end
    if gui then gui:Destroy() end
    if env.SideStrikeAI == session then env.SideStrikeAI = nil end
end
session.stop = stop
env.SideStrikeAI = session

local function status(text)
    if text == lastStatus or os.clock() - lastStatusAt < 0.4 then return end
    lastStatus, lastStatusAt = text, os.clock()
    if statusLabel and statusLabel.Parent then statusLabel.Text = text end
end
local function vec(x, y) return Vector2.new(x, y) end
local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end
local function drive(direction, boost, jump)
    local now = os.clock()
    local move = direction.Magnitude > 0.03 and direction.Unit or Vector2.zero
    if localPractice() then
        localMove, localBoost = move, boost
        if jump and not localJump then localJumpPulse = true end
        localJump = jump
        return
    end
    local changed = (move - lastMove).Magnitude > 0.06 or boost ~= lastBoost or jump ~= lastJump
    if not changed and now - lastSendAt < 0.26 then return end
    if now - lastSendAt < 0.085 then return end
    if changed or now - lastSendAt > 0.26 then
        send("s", {math.round(move.X * 50) / 50, math.round(move.Y * 50) / 50})
        lastMove = move
    end
    if boost ~= lastBoost then send("b", boost); lastBoost = boost end
    if jump ~= lastJump then
        if jump then send("j", nil) end
        send("jh", jump); lastJump = jump
    end
    lastSendAt = now
end

local function playerDistances(point, team)
    local closest, teammate = math.huge, math.huge
    if type(state.carRootOf) ~= "function" then return closest, teammate end
    for slot, entry in pairs(state.roster or {}) do
        if entry and slot ~= state.mySlot then
            local root = state.carRootOf(slot)
            if root and root:IsA("BasePart") and root.Position.Y > -100 then
                local gap = (vec(root.Position.X, root.Position.Y) - point).Magnitude
                if entry.team == team then
                    if gap < teammate then teammate = gap end
                elseif gap < closest then
                    closest = gap
                end
            end
        end
    end
    return closest, teammate
end

local function tickAI()
    local match = state.session
    local view, ball = state.view, state.ballView
    local matchState = state.state
    local phase = matchState and matchState.phase
    if state.paused or state.replaying or (match and match.replay)
        or phase == "Goal" or phase == "Countdown" or phase == "End" then
        drive(Vector2.zero, false, false); status("Waiting for kickoff or replay to end"); return
    end
    if not state.mySlot or not view or not ball then
        drive(Vector2.zero, false, false)
        status("Waiting for car/ball data (slot " .. tostring(state.mySlot or "none")
            .. ", phase " .. tostring(phase or (match and match.phase) or "unknown") .. ")")
        return
    end
    local mode = (matchState and matchState.mode) or state.mode
    if mode ~= "soccar" and mode ~= "heatseeker" then
        drive(Vector2.zero, false, false); status("This arena mode needs a different strategy"); return
    end
    local arena = state.arenaStuds and state.arenaStuds()
    local goalLine = arena and (arena.goalLine or arena.W)
    local height = arena and ((arena.extent and arena.extent.top) or arena.H)
    local goalBottom = arena and (arena.goalBottom or arena.GB)
    local goalTop = arena and (arena.goalTop or arena.GT)
    if type(goalLine) ~= "number" or goalLine <= 0
        or type(height) ~= "number" or height <= 4
        or type(goalBottom) ~= "number" or type(goalTop) ~= "number" then
        drive(Vector2.zero, false, false); status("Waiting for arena dimensions"); return
    end

    local now = os.clock()
    local here, ballPoint = vec(view.x, view.y), vec(ball.x, ball.y)
    if lastBall and lastBallAt and now > lastBallAt then
        local dt = now - lastBallAt
        if dt > 0.04 and dt < 0.5 then
            local observed = (ballPoint - lastBall) / dt
            if observed.Magnitude < 220 then ballVelocity = ballVelocity:Lerp(observed, 0.42) end
        end
    end
    lastBall, lastBallAt = ballPoint, now
    local team = state.myTeam and state.myTeam() or 1
    local attack = team == 2 and -1 or 1
    local goalY = (goalBottom + goalTop) / 2
    local enemyGoal, homeGoal = vec(attack * goalLine, goalY), vec(-attack * goalLine, goalY)
    local gap = (ballPoint - here).Magnitude
    local profile = profiles[difficulty]
    local interceptTime = clamp(gap / 75, 0.12, profile.look)
    local predicted = ballPoint + ballVelocity * interceptTime
    predicted = vec(clamp(predicted.X, -goalLine - 8, goalLine + 8), clamp(predicted.Y, 2, height - 2))
    local goalDirection = (enemyGoal - predicted).Magnitude > 0.1 and (enemyGoal - predicted).Unit or vec(attack, 0)
    local strikePoint = predicted - goalDirection * clamp(gap * 0.17, 3.2, 8)
    local pressure, teammateGap = playerDistances(ballPoint, team)
    local danger = (ballPoint - homeGoal).Magnitude < goalLine * profile.defend
    local teammateFirst = teammateGap + 4 < gap

    local target, label
    if danger and gap > 10 then
        local goalToBall = ballPoint - homeGoal
        target = homeGoal + goalToBall * 0.67
        label = "Covering our goal"
    elseif teammateFirst and not danger then
        target = vec(clamp(predicted.X + attack * 17, -goalLine + 5, goalLine - 5),
            clamp(predicted.Y + (here.Y < predicted.Y and -10 or 10), 4, height - 4))
        label = "Supporting teammate"
    elseif gap < 11 and pressure > 12 then
        target = predicted + goalDirection * 6
        label = "Taking the shot"
    else
        target = strikePoint
        label = danger and "Clearing danger" or "Intercepting the ball"
    end
    local delta = target - here
    local direction = delta.Magnitude > 1.8 and delta.Unit or vec(attack, 0)
    local facing = vec(math.cos(view.a or 0) * (view.dir or 1), math.sin(view.a or 0))
    local boost = (view.boost or 0) > 8 and gap > profile.boostGap
        and (not danger or gap > 18) and facing:Dot(direction) > 0.65
    local jump = gap < profile.jumpGap and ball.y > view.y + 4 and (view.flags or 0) % 4 >= 2
    drive(direction, boost, jump)
    status(label .. "  •  Ball " .. math.floor(gap) .. " studs  •  Rival " .. (pressure == math.huge and "—" or math.floor(pressure)))
end

local function corner(parent, radius)
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, radius); c.Parent = parent
end
local function stroke(parent, color, transparency)
    local s = Instance.new("UIStroke"); s.Color = color; s.Transparency = transparency or 0; s.Thickness = 1; s.Parent = parent
end
local function text(parent, value, size, bold, color, pos, dimensions)
    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1; label.Text = value; label.TextSize = size
    label.Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham
    label.TextColor3 = color; label.TextXAlignment = Enum.TextXAlignment.Left
    label.Position = pos; label.Size = dimensions; label.Parent = parent
    return label
end

gui = Instance.new("ScreenGui")
gui.Name = "SideStrikeAI"; gui.ResetOnSpawn = false; gui.DisplayOrder = 10000
gui.IgnoreGuiInset = false; gui.Parent = player:WaitForChild("PlayerGui")
panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(328, 224); panel.Position = UDim2.new(1, -342, 0, 76)
panel.BackgroundColor3 = Color3.fromRGB(15, 21, 32); panel.BorderSizePixel = 0; panel.Parent = gui
corner(panel, 16); stroke(panel, Color3.fromRGB(57, 76, 99), 0.12)
local gradient = Instance.new("UIGradient")
gradient.Color = ColorSequence.new(Color3.fromRGB(22, 34, 49), Color3.fromRGB(13, 18, 29))
gradient.Rotation = 90; gradient.Parent = panel
local stripe = Instance.new("Frame")
stripe.Size = UDim2.new(1, -28, 0, 3); stripe.Position = UDim2.fromOffset(14, 14)
stripe.BackgroundColor3 = Color3.fromRGB(78, 225, 180); stripe.BorderSizePixel = 0; stripe.Parent = panel
corner(stripe, 3)
text(panel, "SIDESTRIKE", 18, true, Color3.fromRGB(242, 248, 255), UDim2.fromOffset(16, 25), UDim2.fromOffset(190, 25))
text(panel, "AUTONOMOUS DRIVER", 9, true, Color3.fromRGB(111, 153, 170), UDim2.fromOffset(17, 52), UDim2.fromOffset(220, 17))
collapse = Instance.new("TextButton")
collapse.Size = UDim2.fromOffset(28, 27); collapse.Position = UDim2.new(1, -73, 0, 28)
collapse.Text = "−"; collapse.Font = Enum.Font.GothamBold; collapse.TextSize = 18
collapse.TextColor3 = Color3.fromRGB(213, 226, 236); collapse.BackgroundColor3 = Color3.fromRGB(37, 49, 64)
collapse.Parent = panel; corner(collapse, 8)
local close = Instance.new("TextButton")
close.Size = UDim2.fromOffset(28, 27); close.Position = UDim2.new(1, -40, 0, 28)
close.Text = "×"; close.Font = Enum.Font.GothamBold; close.TextSize = 18
close.TextColor3 = Color3.fromRGB(241, 198, 203); close.BackgroundColor3 = Color3.fromRGB(53, 42, 52)
close.Parent = panel; corner(close, 8)
local content = Instance.new("Frame")
content.BackgroundTransparency = 1; content.Size = UDim2.new(1, 0, 1, -79)
content.Position = UDim2.fromOffset(0, 76); content.Parent = panel
toggle = Instance.new("TextButton")
toggle.Size = UDim2.new(1, -32, 0, 42); toggle.Position = UDim2.fromOffset(16, 0)
toggle.BackgroundColor3 = Color3.fromRGB(37, 52, 66); toggle.TextColor3 = Color3.fromRGB(214, 228, 236)
toggle.Text = "START AI DRIVER"; toggle.TextSize = 13; toggle.Font = Enum.Font.GothamBold
toggle.Parent = content; corner(toggle, 10)
text(content, "DIFFICULTY", 10, true, Color3.fromRGB(129, 154, 170), UDim2.fromOffset(17, 56), UDim2.fromOffset(100, 20))
modeButton = Instance.new("TextButton")
modeButton.Size = UDim2.fromOffset(135, 30); modeButton.Position = UDim2.new(1, -151, 0, 50)
modeButton.BackgroundColor3 = Color3.fromRGB(32, 43, 60); modeButton.TextColor3 = Color3.fromRGB(238, 246, 250)
modeButton.Font = Enum.Font.GothamBold; modeButton.TextSize = 12; modeButton.Text = "PRO  ▾"
modeButton.Parent = content; corner(modeButton, 8); stroke(modeButton, Color3.fromRGB(73, 97, 113), 0.35)
local statusBox = Instance.new("Frame")
statusBox.Size = UDim2.new(1, -32, 0, 51); statusBox.Position = UDim2.fromOffset(16, 89)
statusBox.BackgroundColor3 = Color3.fromRGB(20, 29, 41); statusBox.Parent = content
corner(statusBox, 9); stroke(statusBox, Color3.fromRGB(56, 75, 93), 0.4)
text(statusBox, "LIVE STATUS", 9, true, Color3.fromRGB(81, 213, 175), UDim2.fromOffset(12, 6), UDim2.fromOffset(160, 13))
statusLabel = text(statusBox, "Paused • ready for a match", 11, false, Color3.fromRGB(221, 234, 239), UDim2.fromOffset(12, 22), UDim2.new(1, -24, 0, 22))
statusLabel.TextTruncate = Enum.TextTruncate.AtEnd
text(panel, "Native controls  •  Match aware", 9, false, Color3.fromRGB(91, 119, 138), UDim2.fromOffset(17, 203), UDim2.fromOffset(270, 14))
toggle.Activated:Connect(function()
    enabled = not enabled
    toggle.Text = enabled and "PAUSE AI DRIVER" or "START AI DRIVER"
    toggle.BackgroundColor3 = enabled and Color3.fromRGB(41, 137, 111) or Color3.fromRGB(37, 52, 66)
    if not enabled then release(); status("Paused • manual driving restored") end
end)
local order = {"Smart", "Pro", "Elite", "Supersonic"}
modeButton.Activated:Connect(function()
    local index = table.find(order, difficulty) or 1
    difficulty = order[index % #order + 1]
    modeButton.Text = string.upper(difficulty) .. "  ▾"
end)
collapse.Activated:Connect(function()
    minimized = not minimized
    content.Visible = not minimized
    panel.Size = UDim2.fromOffset(328, minimized and 75 or 224)
    collapse.Text = minimized and "+" or "−"
end)
close.Activated:Connect(stop)
pcall(function() local drag = Instance.new("UIDragDetector"); drag.Parent = panel end)
task.spawn(function()
    while alive do
        if enabled then
            local ok, err = pcall(tickAI)
            if not ok then release(); status("AI paused: " .. tostring(err)) end
        end
        task.wait(0.09)
    end
end)
