-- Beatball AI helper. Uses the inspected game's normal input pipeline.
local env=(type(getgenv)=="function" and getgenv()) or _G
if type(env.BeatballAI)=="table" and type(env.BeatballAI.stop)=="function" then pcall(env.BeatballAI.stop) end
local Players=game:GetService("Players")
local RS=game:GetService("ReplicatedStorage")
local UIS=game:GetService("UserInputService")
local player=assert(Players.LocalPlayer,"Run on the Beatball client")
local alive,enabled=true,false
local session,connections={},{}
local inputService,matchService,prediction,oldGet,wrappedGet
local gui,statusLabel,rivalLabel,toggleButton
local difficulty="Pro"
local profiles={
    Easy={period=0.10,noise=0.6,speed=0.7,kickChance=0.55},
    Medium={period=1/15,noise=0.32,speed=0.85,kickChance=0.8},
    Hard={period=1/30,noise=0.14,speed=1,kickChance=0.95},
    Pro={period=1/60,noise=0,speed=1,kickChance=1}
}
local lastStatus="Starting"
local held,nextDecision,lastState,lastMatch=nil,0,nil,nil
local lastTick,lastTickAt=nil,0
local lastErrorAt=-math.huge
local nearestSlot,nearestDistance,ballDistance=nil,nil,nil
local predictionReader,decisionState=nil,nil
local function status(message)
    if message~=lastStatus then print("[Beatball AI] "..message);lastStatus=message end
    if statusLabel and statusLabel.Parent then statusLabel.Text=message end
end
local function reset()
    held,nextDecision,lastState,lastMatch=nil,0,nil,nil
    lastTick,lastTickAt=nil,0
    nearestSlot,nearestDistance,ballDistance=nil,nil,nil
    decisionState=nil
end
local function stop()
    if not alive then return end
    alive=false;enabled=false
    if inputService and inputService.get==wrappedGet then pcall(function() inputService.get=oldGet end) end
    for _,c in ipairs(connections) do c:Disconnect() end
    if gui then gui:Destroy() end
    if env.BeatballAI==session then env.BeatballAI=nil end
end
session.stop=stop
env.BeatballAI=session
local function connect(signal,fn)
    local c=signal:Connect(function(...) if alive then fn(...) end end)
    connections[#connections+1]=c
    return c
end
local function values(fn)
    local many=(debug and debug.getupvalues) or getupvalues
    if type(many)=="function" then
        local ok,result=pcall(many,fn)
        if ok and type(result)=="table" then return result end
    end
    local single=(debug and debug.getupvalue) or getupvalue
    if type(single)~="function" then return {} end
    local result={}
    for i=1,96 do
        local ok,a,b=pcall(single,fn,i)
        if not ok then break end
        if b~=nil then a=b end
        if a~=nil then result[i]=a end
    end
    return result
end
local function has(t,...)
    if type(t)~="table" then return false end
    for _,key in ipairs({...}) do if type(rawget(t,key))~="function" then return false end end
    return true
end
local function stateFrom(pred)
    local roots=values(pred.getWorld)
    local confirmed
    for _,v in pairs(roots) do
        if type(v)=="table" and type(rawget(v,"discs"))=="table"
            and type(rawget(v,"ballIndex"))=="number" and type(rawget(v,"tick"))=="number"
            and not rawget(v,"predictNoGoal") then confirmed=v;break end
    end
    if not confirmed then return nil end
    -- computeWorld holds the game's already computed full prediction cache.
    -- Read it without calling getWorld, replaying inputs, or touching smoothing.
    local function cachedFrom(fn)
        for _,v in pairs(values(fn)) do
            if type(v)=="table" and rawget(v,"predictNoGoal")==true
                and type(rawget(v,"discs"))=="table" and type(rawget(v,"tick"))=="number"
                and v.ballIndex==confirmed.ballIndex and #v.discs==#confirmed.discs
                and v.tick>=confirmed.tick and v.tick<=confirmed.tick+72 then return v end
        end
    end
    local predicted=predictionReader and cachedFrom(predictionReader)
    if not predicted then
        for _,v in pairs(roots) do
            if type(v)=="function" then
                predicted=cachedFrom(v)
                if predicted then predictionReader=v;break end
            end
        end
    end
    return confirmed,predicted
end
local function decisionView(confirmed,predicted,slot,sim)
    if not predicted then return confirmed end
    -- Prediction deliberately suppresses rival kick cues. Keep their true
    -- server-confirmed readiness when estimating pressure and safe shot lanes.
    local view=decisionState and sim.copyStateInto(decisionState,predicted) or sim.copyState(predicted)
    decisionState=view
    for i,disc in ipairs(view.discs) do
        local auth=confirmed.discs[i]
        if not auth or disc.kind~=auth.kind or (disc.member and auth.member
            and disc.member.userId~=auth.member.userId) then return confirmed end
        if i~=slot and disc.kind=="player" then
            disc.kickCooldown=auth.kickCooldown
            disc.predNoTap=auth.predNoTap
            disc.predMargin=auth.predMargin
            disc.predMinRel=auth.predMinRel
        end
    end
    return view
end
local function distances(state,slot,team)
    local own=state.discs[slot]
    local ball=state.discs[state.ballIndex]
    local nearest,distance=nil,math.huge
    for index,disc in ipairs(state.discs) do
        if disc.kind=="player" and disc.member and disc.member.team~=team and not disc.out then
            local dx,dy=disc.x-own.x,disc.y-own.y
            local d=dx*dx+dy*dy
            if d<distance then nearest,distance=index,d end
        end
    end
    local dx,dy=ball.x-own.x,ball.y-own.y
    return nearest,nearest and math.sqrt(distance) or nil,math.sqrt(dx*dx+dy*dy)
end
local function applyProfile(action,profile)
    assert(type(action)=="table","AI returned no action")
    local x,y=tonumber(action.mx),tonumber(action.my)
    assert(x and y and x==x and y==y and math.abs(x)<math.huge and math.abs(y)<math.huge,"AI returned invalid movement")
    local angle=profile.noise>0 and (math.random()*2-1)*profile.noise or 0
    local c,s=math.cos(angle),math.sin(angle)
    x,y=(x*c-y*s)*profile.speed,(x*s+y*c)*profile.speed
    local length=math.sqrt(x*x+y*y)
    if length>1 then x,y=x/length,y/length end
    return {mx=x,my=y,kick=action.kick==true and (profile.kickChance==1 or math.random()<profile.kickChance)}
end
local function main()
    local pg=assert(player:WaitForChild("PlayerGui",15),"PlayerGui unavailable")
    if not alive then return end
    gui=Instance.new("ScreenGui")
    gui.Name="BeatballAI";gui.ResetOnSpawn=false;gui.DisplayOrder=10000;gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling
    gui.Parent=pg
    local panel=Instance.new("Frame")
    panel.Size=UDim2.fromOffset(300,236);panel.Position=UDim2.new(1,-316,0,72)
    panel.BackgroundColor3=Color3.fromRGB(19,24,35);panel.Parent=gui
    local panelCorner=Instance.new("UICorner")
    panelCorner.CornerRadius=UDim.new(0,10);panelCorner.Parent=panel
    local function label(text,y,height)
        local t=Instance.new("TextLabel")
        t.BackgroundTransparency=1;t.Position=UDim2.fromOffset(12,y);t.Size=UDim2.new(1,-24,0,height)
        t.Text=text;t.TextColor3=Color3.fromRGB(226,235,248);t.Font=Enum.Font.Gotham;t.TextSize=13
        t.TextWrapped=true;t.TextXAlignment=Enum.TextXAlignment.Left;t.Parent=panel
        return t
    end
    local function button(text,y)
        local b=Instance.new("TextButton")
        b.Position=UDim2.fromOffset(12,y);b.Size=UDim2.new(1,-24,0,34)
        b.BackgroundColor3=Color3.fromRGB(43,63,89);b.TextColor3=Color3.fromRGB(240,246,255)
        b.Text=text;b.Font=Enum.Font.GothamMedium;b.TextSize=14;b.Parent=panel
        local corner=Instance.new("UICorner")
        corner.CornerRadius=UDim.new(0,6);corner.Parent=b
        return b
    end
    label("BEATBALL AI",8,24)
    toggleButton=button("AI plays for me: OFF",40)
    local selectButton=button("Difficulty: Pro  v",82)
    statusLabel=label("Finding live game controls",122,36)
    rivalLabel=label("Opponent and ball distances appear in a live match",160,34)
    local close=button("Stop and close",198)
    local choices=Instance.new("Frame")
    choices.Position=UDim2.fromOffset(12,118);choices.Size=UDim2.new(1,-24,0,136)
    choices.BackgroundColor3=panel.BackgroundColor3;choices.Visible=false;choices.ZIndex=10;choices.Parent=panel
    for index,name in ipairs({"Easy","Medium","Hard","Pro"}) do
        local option=Instance.new("TextButton")
        option.Size=UDim2.new(1,0,0,34);option.Position=UDim2.fromOffset(0,(index-1)*34)
        option.Text=name;option.Font=Enum.Font.GothamMedium;option.TextSize=14
        option.TextColor3=Color3.fromRGB(240,246,255);option.BackgroundColor3=Color3.fromRGB(43,63,89)
        option.ZIndex=11;option.Parent=choices
        connect(option.Activated,function()
            difficulty=name;selectButton.Text="Difficulty: "..name.."  v";choices.Visible=false;reset()
        end)
    end
    connect(selectButton.Activated,function() choices.Visible=not choices.Visible end)
    connect(toggleButton.Activated,function()
        enabled=not enabled;reset();toggleButton.Text="AI plays for me: "..(enabled and "ON" or "OFF")
        status(enabled and "AI enabled; waiting for a live match" or "AI off; manual control")
    end)
    connect(close.Activated,stop)
    pcall(function() local drag=Instance.new("UIDragDetector");drag.Parent=panel end)
    local aiFolder=assert(RS:WaitForChild("Ai",15),"Beatball Ai folder unavailable")
    local football=require(assert(aiFolder:WaitForChild("FootballAi",10),"FootballAi unavailable"))
    local futsal=require(assert(aiFolder:WaitForChild("FutsalAi",10),"FutsalAi unavailable"))
    local simFolder=assert(RS:WaitForChild("Sim",10),"Beatball Sim folder unavailable")
    local sim=require(assert(simFolder:WaitForChild("Sim",10),"Beatball Sim unavailable"))
    assert(has(football,"decide") and has(futsal,"decide","isFutsal"),"Game AI API changed")
    assert(has(sim,"copyState","copyStateInto"),"Game prediction copy API changed")
    if not alive then return end
    local function chooseInput()
        if not enabled then return nil end
        if UIS:GetFocusedTextBox() then return {mx=0,my=0,kick=false} end
        local function positive(fn)
            return type(fn)=="function" and (tonumber(fn()) or 0)>0
        end
        if matchService.getLocalSlot() and (positive(matchService.getCelebrate)
            or positive(matchService.kickoffFreeze) or positive(matchService.introFreeze)
            or matchService.isInstantReplay() or matchService.isGoalClip()) then
            -- Check before reusing a held decision so a goal immediately
            -- releases both movement and kick, including during its replay.
            held=nil;nextDecision=0
            return {mx=0,my=0,kick=false}
        end
        if not matchService.isSeatedLive() or matchService.isInstantReplay()
            or matchService.isGoalClip() or matchService.isEditor() or matchService.isLocalMatch()
            or matchService.isInputParked() or matchService.isPanelOverlay() then
            held=nil;return nil
        end
        local now=os.clock()
        if now<nextDecision then return held end
        local confirmed,projected=stateFrom(prediction)
        local slot=matchService.getLocalSlot()
        local stadium=matchService.getStadium()
        local physics=matchService.getPhysics()
        if not confirmed or not slot or not stadium or not physics then held=nil;return nil end
        if (tonumber(confirmed.celebrate) or 0)>0 or (confirmed.kickoff
            and (tonumber(confirmed.kickoff.freeze) or 0)>0) then
            held=nil;nextDecision=0
            return {mx=0,my=0,kick=false}
        end
        if type(stadium.width)~="number" or type(stadium.height)~="number"
            or type(stadium.goalHeight)~="number" or type(stadium.playerRadius)~="number"
            or type(physics.kickRange)~="number" then held=nil;return nil end
        local id=matchService.getMatchId()
        if confirmed~=lastState or id~=lastMatch then
            reset();lastState,lastMatch=confirmed,id;projected=nil
        end
        if confirmed.tick~=lastTick then lastTick,lastTickAt=confirmed.tick,now end
        if now-lastTickAt>0.5 then held=nil;return {mx=0,my=0,kick=false} end
        local state=decisionView(confirmed,projected,slot,sim)
        local own,ball=state.discs[slot],state.discs[state.ballIndex]
        if not own or not ball or own.kind~="player" or own.out or not own.member then held=nil;return nil end
        if matchService.getTeam(slot)~=own.member.team or own.member.userId~=player.UserId then held=nil;return nil end
        local profile=profiles[difficulty]
        local action
        if futsal.isFutsal(stadium) then
            action=futsal.decide(state,stadium,slot,own.member.team,physics)
        else
            action=football.decide(state,stadium,slot,own.member.team,physics)
        end
        held=applyProfile(action,profile)
        nextDecision=now+profile.period
        nearestSlot,nearestDistance,ballDistance=distances(state,slot,own.member.team)
        return held
    end
    local function install(input,match,pred)
        if inputService then return end
        local previous=input.get
        local wrapper=function(...)
            local manual=previous(...)
            if not alive or not enabled then return manual end
            local ok,result=pcall(chooseInput)
            if ok then return result or manual end
            held=nil;nextDecision=os.clock()+1
            if os.clock()-lastErrorAt>5 then lastErrorAt=os.clock();status("AI paused on error: "..tostring(result)) end
            return manual
        end
        matchService,prediction=match,pred
        local ok,err=pcall(function() input.get=wrapper end)
        if not ok then matchService,prediction=nil,nil;status("Cannot install input hook: "..tostring(err));return end
        inputService,oldGet,wrappedGet=input,previous,wrapper
        status("Ready. Enable AI plays for me and join a match")
    end
    local function discover()
        if type(getgc)~="function" then status("Live control discovery requires getgc");return end
        local ok,objects=pcall(getgc,true)
        if not ok or type(objects)~="table" then status("Live control discovery unavailable");return end
        -- InputSendSystem.update holds the exact initialized service tables used
        -- for both outgoing input and local prediction. Never require a second copy.
        local visited=0
        for _,candidate in pairs(objects) do
            if not alive then return end
            if has(candidate,"update") then
                local input,match,pred
                for _,v in pairs(values(rawget(candidate,"update"))) do
                    if has(v,"get","beginTick","setTouchMove","setTouchKick") then input=v end
                    if has(v,"isSeatedLive","getLocalSlot","getTeam","getStadium","getMatchId") then match=v end
                    if has(v,"getWorld","recordInput","onSnapshot","getLocalKick") then pred=v end
                end
                if input and match and pred then install(input,match,pred);if inputService then return end end
            end
            visited+=1
            if visited%1000==0 then task.wait() end
        end
        status("Waiting for initialized Beatball controls; discovery will retry")
    end
    task.spawn(function()
        while alive do
            if not inputService then
                local ok,err=pcall(discover)
                if not ok then status("Discovery failed: "..tostring(err)) end
            elseif enabled and held then
                status("Playing: "..difficulty)
                local name=nearestSlot and matchService.getName(nearestSlot) or "Opponent"
                rivalLabel.Text=(nearestDistance and (tostring(name or "Opponent")..": "..string.format("%.1f",nearestDistance).." units") or "No opponent on pitch")
                    ..(ballDistance and (" | Ball: "..string.format("%.1f",ballDistance)) or "")
            elseif enabled then status("Waiting for live match state") end
            task.wait(inputService and 0.5 or 3)
        end
    end)
end
local ok,err=xpcall(main,function(e) return tostring(e) end)
if not ok then status("Startup error: "..tostring(err));warn(err);stop() end
