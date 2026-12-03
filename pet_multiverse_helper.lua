-- Pet Multiverse helper. Built from the inspected client export.
-- Game state and the server decide eligibility, costs and rewards.
local env = (getgenv and getgenv()) or _G
if type(env.PetMultiverseHelper) == "table" then
    local previousStop = env.PetMultiverseHelper.stop or env.PetMultiverseHelper.Stop
    if type(previousStop) == "function" then pcall(previousStop) end
end
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local WS = game:GetService("Workspace")
local Http = game:GetService("HttpService")
local player = assert(Players.LocalPlayer, "Run this helper on the game client")
local alive, connections = true, {}
local cleanupHooks = {}
local session = {}
local function stop()
    if not alive then return end
    alive = false
    for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
    for i = #cleanupHooks, 1, -1 do pcall(cleanupHooks[i]) end
    if env.PetMultiverseHelper == session then env.PetMultiverseHelper = nil end
end
session.Stop = stop
session.stop = stop
env.PetMultiverseHelper = session
local previousStatus = player:WaitForChild("PlayerGui"):FindFirstChild("PetMultiverseHelperStatus")
if previousStatus then previousStatus:Destroy() end
local function connect(signal, callback)
    local c = signal:Connect(function(...)
        if alive then callback(...) end
    end); table.insert(connections, c); return c
end
local gui = Instance.new("ScreenGui")
gui.Name = "PetMultiverseHelperStatus"; gui.ResetOnSpawn = false
gui.DisplayOrder = 10000; gui.Parent = player:WaitForChild("PlayerGui")
table.insert(cleanupHooks, function() gui:Destroy() end)
local popup = Instance.new("TextLabel")
popup.Size = UDim2.fromOffset(360, 92); popup.Position = UDim2.fromOffset(10, 10)
popup.BackgroundColor3 = Color3.fromRGB(18, 20, 29); popup.BackgroundTransparency = 0.12
popup.TextColor3 = Color3.fromRGB(238, 240, 248); popup.Font = Enum.Font.Code
popup.TextSize = 13; popup.TextWrapped = true; popup.TextXAlignment = Enum.TextXAlignment.Left
popup.TextYAlignment = Enum.TextYAlignment.Top; popup.Parent = gui
local corner=Instance.new("UICorner"); corner.CornerRadius=UDim.new(0,8); corner.Parent=popup
local latest, objective = "Starting", "Quest automation off"
local function display() if popup.Parent then popup.Text = "Pet Multiverse\n" .. objective .. "\n" .. latest end end
local function status(s) latest = tostring(s); print("[Pet Multiverse] " .. latest); display() end
local flags = {drops=false, areas=false, quest=false, hatch=false, equip=false,
    gifts=false, daily=false, chests=false, wheel=false, antiAfk=false, items=false,
    keyChests=false, petSpeed=false}
local options = {egg="", hatchCount="1", quest="Auto", hatchMode="Nearby", chestMode="Nearby", wheelMode="Nearby",
    dropMode="Global magnet", speed=1, radius=25, interval=5, dropInterval=1,
    reserve=0, item="", wheel="", popup=true}
local settingsPath = "PetMultiverseSettings.json"
local saved = env.PetMultiverseSettings
if type(readfile)=="function" then
    local ok, s = pcall(readfile, settingsPath)
    if ok then local decoded, v = pcall(Http.JSONDecode, Http, s); if decoded then saved=v end end
end
if type(saved)=="table" then
    for k,v in pairs(type(saved.flags)=="table" and saved.flags or {}) do if flags[k]~=nil and type(v)=="boolean" then flags[k]=v end end
    for k,v in pairs(type(saved.options)=="table" and saved.options or {}) do if type(v)==type(options[k]) then options[k]=v end end
end
local function number(v, default, lo, hi)
    v=tonumber(v); if not v or v~=v or math.abs(v)==math.huge then return default end
    return math.clamp(v,lo,hi)
end
options.speed=number(options.speed,1,0.1,10); options.radius=number(options.radius,25,5,100)
options.interval=number(options.interval,5,3,60); options.reserve=number(options.reserve,0,0,1e18)
options.dropInterval=number(options.dropInterval,1,0.5,5)
popup.Visible=options.popup
local fileWarning=false
local function save()
    local snapshot={flags=table.clone(flags),options=table.clone(options)}
    env.PetMultiverseSettings=snapshot
    if type(writefile)=="function" then
        local ok, err=pcall(function() writefile(settingsPath,Http:JSONEncode(snapshot)) end)
        if not ok then status("Settings save failed: "..tostring(err)) end
    elseif not fileWarning then fileWarning=true; status("File saving unavailable; settings last for this game session") end
end
local function main()
local server=RS:WaitForChild("Server",15); assert(server,"Server folder missing")
local functions=assert(server:WaitForChild("Functions",10),"Functions missing")
local events=assert(server:WaitForChild("Events",10),"Events missing")
local configFolder=assert(server:WaitForChild("Modules",10),"Config modules missing")
local requestBusy={}
local function request(name,...)
    if not alive then return nil,"stopped" end
    local r=functions:FindFirstChild(name)
    if not r or not r:IsA("RemoteFunction") then return nil,"Missing "..name end
    if requestBusy[name] then return nil,"busy" end
    requestBusy[name]=true
    local args=table.pack(...); local done,result,err=false,nil,nil
    task.spawn(function()
        local ok,a,b=pcall(r.InvokeServer,r,table.unpack(args,1,args.n))
        if ok then result,err=a,b else err=a end
        done=true; requestBusy[name]=nil
    end)
    local deadline=os.clock()+12
    while alive and not done and os.clock()<deadline do task.wait(0.05) end
    if not alive then return nil,"stopped" end
    if not done then return nil,name.." request timed out" end
    return result,err
end
local function fire(name,...)
    if not alive then return false end
    local r=events:FindFirstChild(name)
    if not r or not r:IsA("RemoteEvent") then return false end
    return pcall(r.FireServer,r,...)
end
local function config(name)
    local m=configFolder:FindFirstChild(name)
    if not m then return {} end
    local ok,result=pcall(require,m)
    if ok and type(result)=="table" then return result end
    status("Config unavailable: "..name); return {}
end
local zones=config("Zones")
local eggs=config("EggModule")
local shop=config("ShopConfig")
local gifts=config("FreeGiftsConfig")
local wheels=config("SpinWheelConfig")
local rune=config("RuneQuestConfig")
local ranks=config("RankSettings")
local rankQuests=config("RankQuests")
local seasonConfig=config("SeasonPassConfig")
local seasonState,seasonAt={},-math.huge
if events:FindFirstChild("SeasonPassUpdated") then connect(events.SeasonPassUpdated.OnClientEvent,function(v)
    if type(v)=="table" and type(v.Points)=="number" then seasonState=v end
end) end
local data={}
local dataAt=os.clock()
local function receive(v)
    if type(v)=="table" then
        data=type(v.Data)=="table" and table.clone(v.Data) or {}
        for k,value in pairs(v) do if k~="Data" then data[k]=value end end
        dataAt=os.clock()
    end
end
if events:FindFirstChild("SendData") then connect(events.SendData.OnClientEvent,receive) end
if events:FindFirstChild("UpdateData") then connect(events.UpdateData.OnClientEvent,function(k,v)
    if type(k)=="string" then data[k]=v end
    if k=="FreeGiftsPlaytime" then dataAt=os.clock() end
end) end
receive(request("RequestInitialData"))
if not alive then return end
if events:FindFirstChild("Zones") then connect(events.Zones.OnClientEvent,function(v)
    if type(v)=="string" then data.Zones=data.Zones or {}; data.Zones[v]=true end
end) end
local function root() return player.Character and player.Character:FindFirstChild("HumanoidRootPart") end
local function position(v)
    if typeof(v)=="Vector3" then return v end
    if typeof(v)~="Instance" then return nil end
    if v:IsA("BasePart") then return v.Position end
    if v:IsA("Attachment") then return v.WorldPosition end
    if v:IsA("Model") then return v:GetPivot().Position end
end
local travelUntil,travelOwner=0,nil
local hatchBusy=false
local activeQuest,questOrigin,questCharacter=nil,nil,nil
local questStayPosition,questStayCharacter=nil,nil
local questResumeAt=0
local function approach(target,mode,owner,range)
    if not alive or hatchBusy then return false end
    local character=player.Character
    local p,part=position(target),root(); if not p or not part then return false end
    if travelOwner and travelOwner~=owner and os.clock()<travelUntil then return false end
    if (part.Position-p).Magnitude<=(range or options.radius) then return true end
    if mode~="Teleport" then return false end
    if owner=="quest" and activeQuest and not questOrigin then
        questOrigin=part.CFrame
        questCharacter=character
    end
    travelOwner,travelUntil=owner,os.clock()+2
    part.CFrame=CFrame.new(p+Vector3.new(0,3,0)); part.AssemblyLinearVelocity=Vector3.zero
    task.wait(0.5)
    return alive and player.Character==character and root()==part
        and (part.Position-p).Magnitude<=(range or options.radius)
end
local clientTables={}
local eggDiscoveryError=nil
-- Client modules carry mutable state. Requiring them from another execution
-- environment can create a second, uninitialized copy of EggHandler.
local function upvalues(fn)
    local reader=(debug and debug.getupvalues) or getupvalues
    if type(reader)=="function" then
        local ok,values=pcall(reader,fn)
        if ok and type(values)=="table" then return values end
    end
    local single=(debug and debug.getupvalue) or getupvalue
    if type(single)~="function" then return nil end
    local values={}
    for i=1,32 do
        local ok,value,second=pcall(single,fn,i)
        if not ok then break end
        -- Some environments return a value; others return name, value.
        if second~=nil then value=second end
        if value~=nil then values[i]=value end
    end
    return values
end
local function eggGuiFor(handler)
    if type(handler)~="table" or type(rawget(handler,"InvokeHatch"))~="function"
        or type(rawget(handler,"HatchEgg"))~="function" then return nil end
    local values=upvalues(handler.HatchEgg)
    local playerGui=player:FindFirstChild("PlayerGui")
    if not values or not playerGui then return nil end
    for _,value in pairs(values) do
        if typeof(value)=="Instance" and value.Name=="EggGui"
            and value:IsDescendantOf(playerGui) then return value end
    end
end
local discoveryAt=-math.huge
local function discover()
    if not alive or os.clock()-discoveryAt<5 then return end
    discoveryAt=os.clock()
    if not eggGuiFor(clientTables.eggs) then clientTables.eggs=nil end
    if type(getgc)~="function" then
        eggDiscoveryError="Live module discovery requires getgc; no uninitialized module will be invoked"
        return
    end
    local ok,objects=pcall(getgc,true)
    if not ok or type(objects)~="table" then
        eggDiscoveryError="Live module discovery failed: "..tostring(objects)
        return
    end
    local itemScore=-1
    local visited=0
    for _,value in pairs(objects) do
        if not alive then return end
        if type(value)=="table" then
            if eggGuiFor(value) then
                clientTables.eggs=value
                eggDiscoveryError=nil
            end
            if type(rawget(value,"GetItemAmount"))=="function"
                and type(rawget(value,"FindItem"))=="function" then
                local score=0
                for _,items in pairs(upvalues(value.GetItemAmount) or {}) do
                    if type(items)=="table" then
                        for _,item in pairs(items) do
                            if type(item)=="table" and type(rawget(item,"Amount"))=="number" then score=score+1 end
                        end
                    end
                end
                if score>itemScore then clientTables.items=value; itemScore=score end
            end
            if type(rawget(value,"Owns"))=="table" and rawget(value,"Run")==true
                and type(rawget(value,"UnlockZone"))=="function" then clientTables.zones=value end
            if type(rawget(value,"LoadBreakable"))=="function"
                and type(rawget(value,"BreakableAction"))=="function" then
                local values=upvalues(value.LoadBreakable)
                for _,records in pairs(values or {}) do
                    if type(records)=="table" then
                        for _,record in pairs(records) do
                            if type(record)=="table" and type(rawget(record,"id"))=="string"
                                and type(rawget(record,"origin"))=="string" then
                                clientTables.breakableRecords=records; break
                            end
                        end
                    end
                end
            end
        end
        visited=visited+1
        if visited%2000==0 then task.wait() end
    end
    if not clientTables.eggs then
        eggDiscoveryError="Waiting for the game's initialized EggHandler (EggGui upvalue unavailable)"
    end
end
discover()
local function amount(name)
    local items=clientTables.items
    if items then local ok,v=pcall(items.GetItemAmount,name); if ok then return tonumber(v) or 0 end end
    return 0
end
local function ownsZone(k)
    return k=="" or (type(data.Zones)=="table" and data.Zones[k]==true)
        or (clientTables.zones and clientTables.zones.Owns[k]==true)
end
local function bestZone()
    local best={Folder="Area1",EggName="Starter Egg",Order=1}
    for k,v in pairs(zones) do if type(v)=="table" and ownsZone(k) and (tonumber(v.Order) or 0)>best.Order then best=v end end
    return best
end
local function currencyBalance(name)
    local scripts=player:FindFirstChild("PlayerScripts")
    local modules=scripts and scripts:FindFirstChild("Modules")
    local counters=modules and modules:FindFirstChild("Counters")
    local value=counters and counters:GetAttribute(name)
    if type(value)=="number" then return value end
    return tonumber(data[name]) or 0
end
local function eggPart(model)
    if not model or not model:IsA("Model") then return nil end
    local egg=model:FindFirstChild("Egg")
    if egg then
        if egg:IsA("BasePart") then return egg end
        if egg:IsA("Model") then
            if egg.PrimaryPart and egg.PrimaryPart:IsDescendantOf(egg) then return egg.PrimaryPart end
            local part=egg:FindFirstChild("Egg")
            if part and part:IsA("BasePart") then return part end
            local nested=egg:FindFirstChildWhichIsA("BasePart",true)
            if nested then return nested end
        end
    end
    if model.PrimaryPart and model.PrimaryPart:IsDescendantOf(model) then return model.PrimaryPart end
    return model:FindFirstChildWhichIsA("BasePart",true)
end
local function eggUnlocked(name)
    if not eggs.GetEgg or not eggs.GetEgg(name) then return false end
    if eggs.HasEnded and eggs.HasEnded(name,WS:GetServerTimeNow()) then return false end
    if eggs.IsZoneFree and eggs.IsZoneFree(name) then return true end
    for zone,info in pairs(zones) do
        if type(info)=="table" and info.EggName==name and ownsZone(zone) then return true end
    end
    return false
end
local function hatchLimit()
    local pass=(shop.Gamepasses or {}).OctupleHatch or {}
    local base=tonumber(pass.BaseHatchAmount) or 1
    local cap=tonumber(pass.MaxHatchAmount) or base
    local bonus=tonumber(player:GetAttribute("HatchBonus")) or 0
    return math.max(1,math.min(cap,math.floor(base+math.max(0,bonus))))
end
local function hatchChoices()
    local limit=hatchLimit()
    local choices={"1"}
    if limit>=3 then table.insert(choices,"3") end
    if limit>3 then table.insert(choices,tostring(limit)) end
    return choices
end
local function findEgg(name)
    local f=WS:FindFirstChild("Eggs"); local part=root(); if not f or not part then return nil end
    local best,bestPart,dist
    for _,v in ipairs(f:GetChildren()) do
        if v.Name==name then local egg=eggPart(v); if egg then local d=(egg.Position-part.Position).Magnitude
            if not dist or d<dist then best,bestPart,dist=v,egg,d end end end
    end
    return best,bestPart,dist
end
local hatchReportAt=-math.huge
local hatchNextAt=0
local function hatch(name,mode,owner)
    if not alive or hatchBusy or os.clock()<hatchNextAt then return end
    -- Let the built-in auto-hatch loop own its requests and presentation state.
    if player:GetAttribute("AutoHatch")==true or player:GetAttribute("InTrade")==true
        or player:GetAttribute("AutoReconnecting")==true or player:GetAttribute("ServerRestarting")==true then return end
    if clientTables.eggs and not eggGuiFor(clientTables.eggs) then clientTables.eggs=nil end
    if not clientTables.eggs and os.clock()-hatchReportAt>15 then discover() end
    local handler=clientTables.eggs
    if not handler then
        if os.clock()-hatchReportAt>15 then
            hatchReportAt=os.clock()
            status("Egg handler unavailable: "..tostring(eggDiscoveryError or "module not loaded"))
        end
        return
    end
    local model,target,distance
    if mode=="Nearby" then
        local f=WS:FindFirstChild("Eggs"); local part=root()
        if f and part then for _,v in ipairs(f:GetChildren()) do
            local egg=eggPart(v)
            local d=egg and (egg.Position-part.Position).Magnitude
            if d and d<=24 and (not distance or d<distance) and eggUnlocked(v.Name) then
                model,target,distance=v,egg,d
            end
        end end
    else
        model,target,distance=findEgg(name)
    end
    if not model or not target then
        if os.clock()-hatchReportAt>15 then
            hatchReportAt=os.clock()
            status(mode=="Nearby" and "No unlocked egg within 24 studs" or "Selected egg is not loaded")
        end
        return
    end
    name=model.Name
    if not eggUnlocked(name) then
        if os.clock()-hatchReportAt>15 then
            hatchReportAt=os.clock(); status("Egg is locked or expired: "..name)
        end
        return
    end
    if not approach(target,mode,owner,24) then return end
    local count=math.clamp(math.floor(tonumber(options.hatchCount) or 1),1,hatchLimit())
    hatchBusy=true
    hatchNextAt=os.clock()+3
    task.spawn(function()
        local ok,err=pcall(function()
            local result=handler.InvokeHatch("BuyEggData",{name,count},name)
            if alive and type(result)=="table" and type(result[3])=="table" then
                -- InvokeHatch may already present normal pets and return only
                -- the remaining huge pets. Keep the original indices and count.
                if #result[3]>0 then
                    local remaining=tonumber(result[2]) or #result[3]
                    handler.HatchEgg(player,{name,remaining,"Normal",nil,
                        result.PresentationId,result.PresentationIndices},result[3])
                end
                if alive then status("Hatched "..tostring(result.HatchAmount or count).." from "..name) end
            elseif os.clock()-hatchReportAt>15 then
                hatchReportAt=os.clock()
                status("Hatch rejected: "..name.." x"..count.." (check coins and inventory)")
            end
        end)
        hatchBusy=false
        hatchNextAt=os.clock()+2
        if not ok and alive then
            clientTables.eggs=nil
            hatchNextAt=os.clock()+15
            status("Hatch failed; waiting before retry: "..tostring(err))
        end
    end)
end
local function buyArea()
    local list={}
    for k,v in pairs(zones) do
        if type(v)=="table" and type(v.Price)=="table" and not ownsZone(k) and ownsZone(v.Requires or "") then
            table.insert(list,{id=k,info=v})
        end
    end
    table.sort(list,function(a,b) return (a.info.Order or 0)<(b.info.Order or 0) end)
    local nextArea=list[1]
    if nextArea and currencyBalance(nextArea.info.Price[1])-options.reserve>=nextArea.info.Price[2] then
        fire("Zones",nextArea.id); status("Requested area: "..nextArea.id)
    end
end
local dropReportAt=-math.huge
local originalUltraMagnet=player:GetAttribute("UltraMagnet")
local appliedUltraMagnet=false
local function setGlobalMagnet(enabled)
    if enabled then
        if not appliedUltraMagnet and player:GetAttribute("UltraMagnet")~=true then
            originalUltraMagnet=player:GetAttribute("UltraMagnet")
            player:SetAttribute("UltraMagnet",true)
            appliedUltraMagnet=true
            status("Global magnet enabled locally; verify that rewards increase")
        end
    elseif appliedUltraMagnet then
        if player:GetAttribute("UltraMagnet")==true then
            player:SetAttribute("UltraMagnet",originalUltraMagnet)
        end
        appliedUltraMagnet=false
    end
end
table.insert(cleanupHooks,function() setGlobalMagnet(false) end)
local function collect(maxDistance,owner)
    if flags.drops and options.dropMode=="Global magnet" then return false end
    local part=root(); if not part then return false end
    local best,dist,total= nil,nil,0
    for _,name in ipairs({"Lootbags","Orbs"}) do local f=WS:FindFirstChild(name)
        if f then for _,v in ipairs(f:GetChildren()) do local p=position(v)
            if p then
                total=total+1
                local d=(p-part.Position).Magnitude
                if (not maxDistance or d<=maxDistance) and (not dist or d<dist) then best,dist=v,d end
            end
        end end
    end
    if not best then
        if os.clock()-dropReportAt>15 then
            dropReportAt=os.clock()
            status(total>0 and "Drops are outside the current quest area" or "No active lootbags or orbs found")
        end
        return false
    end
    local moved=dist>8
    if approach(best,"Teleport",owner or "drops",8) then
        -- The game's client collects after the orb or bag reaches the player.
        -- Give its Heartbeat pickup and server request time to run before moving again.
        if moved then task.wait(0.8) end
        if os.clock()-dropReportAt>15 then
            dropReportAt=os.clock()
            status("Drop pickup active: "..total.." visible")
        end
        return moved
    end
    return false
end
local chestState,chestFetched={},-math.huge
local cooldown={}
local function refreshChests()
    if os.clock()-chestFetched>30 then chestFetched=os.clock(); local s=request("RequestChestReward","Snapshot")
        if type(s)=="table" then chestState=s end end
end
local function openChests(mode,owner,keysOnly)
    refreshChests()
    for id,c in pairs(chestState.Chests or {}) do
        local key=c.Requirement=="Key"
        local eligible=not keysOnly or key
        eligible=eligible and (not key or flags.keyChests)
        if c.Requirement=="VIP" and not chestState.IsVIP then eligible=false end
        if c.Requirement=="Volcano" and not chestState.HasVolcano then eligible=false end
        local nextAt=math.max(tonumber((chestState.Cooldowns or {})[id]) or 0,cooldown[id] or 0)
        if eligible and c.Requirement~="Daily" and WS:GetServerTimeNow()>=nextAt then
            local target=WS:FindFirstChild(c.PartName or "",true)
            if target and approach(target,mode,owner,12) then
                if key then local n=request("RequestChestReward","KeyCount",id)
                    if type(n)=="table" then n=n.Amount or n.Count end
                    if type(n)~="number" or n<1 then cooldown[id]=WS:GetServerTimeNow()+60; return end
                end
                local result
                if key then
                    result=request("RequestChestReward","Claim",id,1)
                else
                    result=request("RequestChestReward","Claim",id)
                end
                cooldown[id]=WS:GetServerTimeNow()+30
                if type(result)=="table" then
                    cooldown[id]=result.NextClaimAt or cooldown[id]
                    status("Chest "..id..": "..tostring(result.Status))
                end
                return
            end
        end
    end
end
local function spin(mode,owner)
    local id=options.wheel; local c=(wheels.Wheels or {})[id]; if not c then return end
    local model=WS:FindFirstChild(c.ModelName,true)
    local target=model and (model:FindFirstChild(c.PadPartName,true) or model)
    if target and target:IsA("BasePart") then target=target.Position+target.CFrame.RightVector*10 end
    if not target or not approach(target,mode,owner,25) then return end
    local s=request("RequestSpinWheel","Enter",id)
    if type(s)=="table" and (tonumber(s.Tickets) or 0)>0 then
        local result=request("RequestSpinWheel","Spin",id,1)
        if type(result)=="table" then status("Wheel: "..tostring(result.Status)) end
    end
end
local function claimGifts()
    local played=(tonumber(data.FreeGiftsPlaytime) or 0)+(os.clock()-dataAt)*(1+(player:GetAttribute("MasteryGiftTimerPercent") or 0)/100)
    for i,v in ipairs(gifts.Gifts or {}) do
        if played>=v.Time and not (data.FreeGiftsClaimed or {})[tostring(i)] then fire("ClaimFreeGift",i); return end
    end
end
local function claimDaily()
    local result=request("RequestDailyReward","Get")
    local snapshot=type(result)=="table" and result.Snapshot
    if type(snapshot)~="table" or snapshot.Pending then return end
    local serverTime=tonumber(snapshot.ServerTime) or WS:GetServerTimeNow()
    local nextAt=tonumber(snapshot.NextClaimAt)
    if not nextAt or nextAt>serverTime then return end
    local claimed=request("RequestDailyReward","Claim",snapshot.Claims)
    if type(claimed)=="table" and claimed.Success and claimed.Claimed then
        status("Claimed daily reward day "..tostring(claimed.ClaimedDay or "?"))
    end
end
-- Keep the game's breakable origin; streamed zones may lack an Area part.
local breakableOrigins={}
local function rememberBreakable(record)
    if type(record)=="table" and type(record.id)=="string" and type(record.origin)=="string" then
        breakableOrigins[record.id]=record
    end
end
local breakableEvent=events:FindFirstChild("BreakableEvent")
if breakableEvent and breakableEvent:IsA("RemoteEvent") then
    connect(breakableEvent.OnClientEvent,function(action,payload)
        if action=="LoadArea" and type(payload)=="table" then
            for _,record in pairs(payload) do rememberBreakable(record) end
        elseif action=="LoadAreas" and type(payload)=="table" then
            for _,entry in pairs(payload) do
                if type(entry)=="table" and type(entry[2])=="table" then
                    for _,record in pairs(entry[2]) do rememberBreakable(record) end
                end
            end
        elseif action=="Respawn" then rememberBreakable(payload)
        elseif action=="Break" and type(payload)=="table" then
            breakableOrigins[payload[1]]=nil
        elseif action=="UnloadArea" or action=="UnloadAreas" then
            local removed={}
            if action=="UnloadArea" and type(payload)=="string" then removed[payload]=true
            elseif type(payload)=="table" then
                for _,entry in pairs(payload) do
                    if type(entry)=="table" and type(entry[1])=="string" then removed[entry[1]]=true end
                end
            end
            for id,record in pairs(breakableOrigins) do
                if removed[record.origin] then breakableOrigins[id]=nil end
            end
        end
    end)
end
local function areaFolder(area)
    return type(zones[area])=="table" and zones[area].Folder or area
end
local function breakableRecord(instance)
    local id=instance:GetAttribute("BreakableId") or instance.Name:gsub("_Stage","")
    local records=clientTables.breakableRecords
    return records and records[id] or breakableOrigins[id],id
end
local function matchesArea(instance,area)
    if not area then return true end
    local record=breakableRecord(instance)
    if record and type(record.origin)=="string" then
        return areaFolder(record.origin)==areaFolder(area)
    end
    local origin=instance:GetAttribute("Area") or instance:GetAttribute("Origin")
    if type(origin)=="string" then return areaFolder(origin)==areaFolder(area) end
    local folder=WS:FindFirstChild("Areas")
    local zone=folder and folder:FindFirstChild(areaFolder(area))
    local boundary=zone and zone:FindFirstChild("Area")
    local p=position(instance)
    if p and boundary and boundary:IsA("BasePart") then
        local relative=boundary.CFrame:PointToObjectSpace(p)
        return math.abs(relative.X)<=boundary.Size.X/2+10
            and math.abs(relative.Z)<=boundary.Size.Z/2+10
    end
    return false
end
local attackTarget,attackKind,attackId
local attackAt,lastAttackReportAt=0,-math.huge
local function attack(filter,area)
    local part=root(); if not part then return false end
    local signature=tostring(filter)..":"..tostring(area)
    if attackTarget and attackTarget.Parent and attackKind==signature and matchesArea(attackTarget,area) then
        if os.clock()-attackAt>30 and os.clock()-lastAttackReportAt>20 then
            lastAttackReportAt=os.clock(); status("Waiting for pets to finish the current breakable")
        end
        return true
    end
    attackTarget=nil
    local best,bestId,dist
    local seen={}
    for _,instance in ipairs(WS:GetChildren()) do
        local id=instance:GetAttribute("BreakableId")
        if type(id)=="string" and not seen[id] and matchesArea(instance,area) then
            local record=breakableRecord(instance)
            local text=string.lower(instance.Name.." "..tostring(instance:GetAttribute("BreakableCategory") or "")
                .." "..tostring(instance:GetAttribute("CurrentStageTemplate") or "")
                .." "..tostring(record and record.breakable or ""))
            local p=position(instance)
            if p and (not filter or text:find(string.lower(filter),1,true)) then
                seen[id]=true
                local d=(p-part.Position).Magnitude
                if not dist or d<dist then best,bestId,dist=instance,id,d end
            end
        end
    end
    if best and approach(best,"Teleport","quest",25) then
        if fire("BreakableEvent","ToggleAttack",bestId) then
            attackTarget=best; attackKind=signature; attackId=bestId; attackAt=os.clock()
            return true
        end
    elseif os.clock()-lastAttackReportAt>20 then
        lastAttackReportAt=os.clock(); status("Waiting for matching breakables to spawn")
    end
    return false
end
if breakableEvent and breakableEvent:IsA("RemoteEvent") then
    connect(breakableEvent.OnClientEvent,function(action,payload)
        if action=="Break" and type(payload)=="table" and payload[1]==attackId then
            attackTarget=nil; attackId=nil
        end
    end)
end
local function useItem(kind)
    if not flags.items then status("Quest needs an item; enable quest item use and select an item"); return end
    local name=options.item
    if name=="" or amount(name)<1 then status("Selected quest item unavailable"); return end
    local item,category
    if clientTables.items then item,category=clientTables.items.FindItem(name) end
    if not item then return end
    if kind:find("Potion") and category~="Potions" then status("Quest requires a potion"); return end
    if kind=="UseFruits" and category~="Fruits" then status("Quest requires a fruit"); return end
    if kind=="UseTNT" and name~="TNT" then status("Quest requires TNT"); return end
    local tier=kind:match("T(%d+)")
    if tier and not name:match(({["1"]=" I$",["2"]=" II$",["3"]=" III$",["4"]=" IV$",["5"]=" V$"})[tier] or "^$") then return end
    request("FireData","UseItem",name)
end
local bestAreaReportAt=-math.huge
local function questCompleted(previous,runeSnapshot)
    if previous.source=="rune" then
        return type(runeSnapshot)=="table" and
            (runeSnapshot.RewardClaimed==true or
                (type(runeSnapshot.QuestIndex)=="number" and runeSnapshot.QuestIndex~=previous.index))
    end
    local list
    if previous.source=="rank" then
        list=(data.RankRewards or {}).Quests
    elseif previous.source=="season" then
        local column=(seasonState.Quests or {})[previous.column]
        list=column and column.List
    end
    if type(list)~="table" then return false end
    local old=list[previous.index]
    if type(old)=="table" and tostring(old.Id or old.Type or old.Kind or "")==previous.id
        and tonumber(old.Target)==previous.target then
        return (tonumber(old.Progress) or 0)>=previous.target
    end
    for _,q in ipairs(list) do
        if tostring(q.Id or q.Type or q.Kind or "")==previous.id
            and tonumber(q.Target)==previous.target
            and (tonumber(q.Progress) or 0)<previous.target then return false end
    end
    return true
end
local function selectQuest(source,index,q,column,runeSnapshot)
    local id=q and tostring(q.Id or q.Type or q.Kind or "")
    local target=q and (tonumber(q.Target) or 0)
    local progress=q and (tonumber(q.Progress) or 0)
    local key=q and (source..":"..tostring(column or "")..":"..tostring(index)..":"..id..":"..tostring(target))
    if activeQuest and (key~=activeQuest.key or progress<activeQuest.progress) then
        local completed=(key==activeQuest.key and progress<activeQuest.progress)
            or questCompleted(activeQuest,runeSnapshot)
        local kind=activeQuest.kind
        local isBreak=kind:find("Break",1,true) or kind=="EarnDiamonds"
        local shouldReturn=completed and questOrigin and not isBreak
        if completed and hatchBusy and (shouldReturn or isBreak and questStayPosition) then return false end
        local returnPosition,returnCharacter=questOrigin,questCharacter
        local stayPosition,stayCharacter=questStayPosition,questStayCharacter
        activeQuest,questOrigin,questCharacter=nil,nil,nil
        questStayPosition,questStayCharacter=nil,nil
        if completed and isBreak then
            local part=root()
            if stayPosition and part and player.Character==stayCharacter then
                part.CFrame=stayPosition
                part.AssemblyLinearVelocity=Vector3.zero
            end
            travelOwner,travelUntil="quest-return",os.clock()+7
            questResumeAt=os.clock()+7
            status("Break quest complete; staying in the farming area")
            return false
        end
        if shouldReturn then
            local part=root()
            if part and player.Character==returnCharacter then
                part.CFrame=returnPosition
                part.AssemblyLinearVelocity=Vector3.zero
                travelOwner,travelUntil="quest-return",os.clock()+7
                questResumeAt=os.clock()+7
                status("Quest complete; returned to your previous area")
                return false
            end
        end
    end
    if q then
        activeQuest={key=key,source=source,index=index,column=column,id=id,
            kind=tostring(q.Type or q.Kind or q.Id or ""),target=target,progress=progress}
    end
    return true
end
local function questAction(q)
    local kind=q.Type or q.Kind or ""
    if kind:find("Hatch") then hatch(q.EggName or bestZone().EggName,"Teleport","quest")
    elseif kind=="UnlockArea" then buyArea()
    elseif kind=="SpinWheel" then spin("Teleport","quest")
    elseif kind=="OpenKeyChests" then openChests("Teleport","quest",true)
    elseif kind:find("Use") then useItem(kind)
    elseif kind=="BreakBreakablesBestArea" then
        local best=bestZone()
        if attack(nil,best.Folder) then return end
        local folder=WS:FindFirstChild("Areas")
        local zone=folder and folder:FindFirstChild(best.Folder)
        local destination=zone and (zone:FindFirstChild("Teleport") or zone:FindFirstChild("Area"))
            or findEgg(best.EggName)
        if not destination then
            status("Best area destination is not loaded: "..tostring(best.Folder)); return
        end
        local boundary=zone and zone:FindFirstChild("Area")
        local part=root()
        local destinationPosition=position(destination)
        local inBest=part and destinationPosition and (part.Position-destinationPosition).Magnitude<=100
        if part and boundary and boundary:IsA("BasePart") then
            local relative=boundary.CFrame:PointToObjectSpace(part.Position)
            inBest=math.abs(relative.X)<=boundary.Size.X/2+10
                and math.abs(relative.Z)<=boundary.Size.Z/2+10
        end
        if not inBest then
            if os.clock()-bestAreaReportAt>20 then
                bestAreaReportAt=os.clock()
                status("Traveling to best unlocked area: "..tostring(best.Folder))
            end
            if not approach(destination,"Teleport","quest",12) then return end
        end
        attack(nil,best.Folder)
    elseif kind:find("Break") or kind=="EarnDiamonds" or kind:find("Collect") then
        if kind:find("Collect") or kind=="EarnDiamonds" then
            if collect(nil,"quest") then return end
        end
        if q.Area then
            local folder=WS:FindFirstChild("Areas")
            local area=folder and folder:FindFirstChild(areaFolder(q.Area))
            local destination=area and (area:FindFirstChild("Teleport") or area:FindFirstChild("Area"))
            if destination and not approach(destination,"Teleport","quest",100) then return end
        end
        local filter=kind=="BreakBigChests" and "chest" or (kind=="BreakDiamonds" or kind=="EarnDiamonds") and "gems" or q.BreakablePath and "Blossom" or nil
        attack(filter,q.Area)
    else status("Objective needs manual play: "..kind) end
end
local function claimRank()
    local s=data.RankRewards; if type(s)~="table" then return end
    local c=ranks[s.Rank]; if not c then return end
    local index=(s.ClaimedIndex or 0)+1; local sum=0
    for i=1,index do sum=sum+((c.StarsRequirements or {})[i] or math.huge) end
    if (s.RankStars or 0)>=sum then request("FireData","ClaimRankReward",index) end
end
local function doQuest()
    claimRank()
    if os.clock()<questResumeAt then return end
    if options.quest:sub(1,7)=="Season:" then
        if os.clock()-seasonAt>15 then
            seasonAt=os.clock(); local s=request("RequestSeasonPass","GetState")
            if type(s)=="table" and type(s.Points)=="number" then seasonState=s end
        end
        local column=options.quest:sub(8)
        local configSeason=type(seasonState.Season)=="number" and seasonConfig.GetSeason and seasonConfig.GetSeason(seasonState.Season)
        if configSeason then
            for i in ipairs(configSeason.Tiers or {}) do
                if (seasonState.Points or 0)>=seasonConfig.GetTierThreshold(configSeason,i)
                    and (not table.find(seasonState.ClaimedFree or {},i)
                    or seasonState.Premium and not table.find(seasonState.ClaimedPremium or {},i)) then
                    request("RequestSeasonPass","Claim",i); seasonAt=-math.huge; break
                end
            end
        end
        local state=(seasonState.Quests or {})[column]
        for index,q in ipairs(state and state.List or {}) do
            if (q.Progress or 0)<(q.Target or 0) then
                if not selectQuest("season",index,q,column) then return end
                objective=column..": "..tostring(q.Text or q.Type or q.Id).." "..tostring(q.Progress or 0).."/"..tostring(q.Target)
                display(); questAction(q); return
            end
        end
        if not selectQuest("season",nil,nil,column) then return end
        objective=column.." challenges complete; waiting for reset"; display(); return
    end
    if options.quest=="Rune questline" then
        local target=WS:FindFirstChild(rune.TriggerName or "RuneQuestline",true)
        local s=request("RequestRuneQuest","GetSnapshot")
        if type(s)~="table" or not s.Ok then
            if target and approach(target,"Teleport","quest",14) then s=request("RequestRuneQuest","GetSnapshot") end
        end
        if type(s)~="table" or not s.Ok then status("Rune quest snapshot unavailable"); return end
        if s.RewardClaimed then
            if not selectQuest("rune",nil,nil,nil,s) then return end
            objective="Rune questline complete (one time)"; display(); return
        end
        if not s.Accepted then
            selectQuest("rune",nil,nil,nil,s)
            if target and approach(target,"Teleport","quest",14) then request("RequestRuneQuest","Accept") end
            return
        end
        local q=(rune.Quests or {})[s.QuestIndex]; if not q then return end
        if not selectQuest("rune",s.QuestIndex,q,nil,s) then return end
        objective=(q.Id or "Rune")..": "..tostring(s.Progress or 0).."/"..tostring(q.Target); display()
        if s.Complete then
            if activeQuest and (activeQuest.kind:find("Break",1,true) or activeQuest.kind=="EarnDiamonds")
                and not questStayPosition then
                local part=root()
                if part then questStayPosition,questStayCharacter=part.CFrame,player.Character end
            end
            if target and approach(target,"Teleport","quest",14) then request("RequestRuneQuest",s.FinalQuest and "Claim" or "Advance") end
        else questAction(q) end
        return
    end
    local quests=(data.RankRewards or {}).Quests or {}; local chosen,chosenIndex
    for index,q in ipairs(quests) do
        if (q.Progress or 0)<(q.Target or 0) and (options.quest=="Auto" or options.quest==(q.Type or q.Id)) then
            chosen,chosenIndex=q,index; break
        end
    end
    if chosen then
        if not selectQuest("rank",chosenIndex,chosen) then return end
        objective=tostring(chosen.Text or chosen.Type or chosen.Id).."  "..tostring(chosen.Progress or 0).."/"..tostring(chosen.Target or 0)
        display(); questAction(chosen)
    else
        if not selectQuest("rank",nil,nil) then return end
        objective="Waiting for matching rank quest"; display()
    end
end
status("Loading Arrayfield UI")
local uiDone,Rayfield,uiError=false,nil,nil
task.spawn(function()
    local ok,result=pcall(function()
        return loadstring(game:HttpGet("https://raw.githubusercontent.com/UI-Interface/CustomFIeld/main/RayField.lua"))()
    end)
    if ok then
        if alive then Rayfield=result
        elseif type(result)=="table" and type(result.Destroy)=="function" then pcall(result.Destroy,result) end
    else uiError=result end
    uiDone=true
end)
local uiDeadline=os.clock()+20
while alive and not uiDone and os.clock()<uiDeadline do task.wait(0.1) end
if not alive then return end
assert(uiDone and Rayfield,"UI download failed: "..tostring(uiError or "20 second timeout"))
table.insert(cleanupHooks,function() pcall(Rayfield.Destroy,Rayfield) end)
local Window=Rayfield:CreateWindow({Name="Pet Multiverse",LoadingTitle="Pet Multiverse",LoadingSubtitle="Game helper",
    ConfigurationSaving={Enabled=false,FileName="PetMultiverse"},KeySystem=false})
local Farming=Window:CreateTab("Farming",4483362458)
local Quests=Window:CreateTab("Quests")
local Pets=Window:CreateTab("Eggs & Pets")
local Rewards=Window:CreateTab("Rewards")
local Settings=Window:CreateTab("Settings")
local function toggle(tab,key,name,info)
    tab:CreateToggle({Name=name,Info=info,CurrentValue=flags[key],Flag="PM_"..key,
        Callback=function(v)
            flags[key]=v==true
            if key=="quest" and not flags.quest then
                activeQuest,questOrigin,questCharacter=nil,nil,nil
                questStayPosition,questStayCharacter=nil,nil
                questResumeAt=0
            end
            save()
        end})
end
local function input(tab,key,name,lo,hi)
    tab:CreateInput({Name=name,PlaceholderText=tostring(options[key]),OnEnter=true,RemoveTextAfterFocusLost=false,
        Callback=function(v) options[key]=number(v,options[key],lo,hi); save(); status(name..": "..options[key]) end})
end
local function dropdown(tab,key,name,list)
    if not table.find(list,options[key]) then options[key]=list[1] end
    local choices=table.clone(list)
    local function create()
        return tab:CreateDropdown({Name=name,Options=choices,CurrentOption={options[key]},MultipleOptions=false,
            Flag="PM_"..key,Callback=function(v)
                local value=type(v)=="table" and v[1] or v
                if type(value)=="string" and options[key]~=value then options[key]=value; save() end
            end})
    end
    local control=create()
    return {Refresh=function(_,newOptions,selectedOptions)
        if type(newOptions)~="table" or #newOptions==0 then return end
        local selected=type(selectedOptions)=="table" and selectedOptions[1] or selectedOptions
        if not table.find(newOptions,selected) then selected=newOptions[1] end
        local changed=#choices~=#newOptions
        if not changed then
            for i,v in ipairs(newOptions) do if choices[i]~=v then changed=true; break end end
        end
        local selectionChanged=options[key]~=selected
        options[key]=selected
        if changed then
            -- This Arrayfield version has no dropdown Refresh method. Recreate only
            -- when the available choices change, keeping its place in the tab.
            local oldElement=tab.Elements and tab.Elements[name] and tab.Elements[name].element
            local oldOrder
            if oldElement then
                local parent=oldElement.Parent
                local layout=parent and parent:FindFirstChildOfClass("UIListLayout")
                if layout then
                    local index=0
                    for _,child in ipairs(parent:GetChildren()) do
                        if child:IsA("GuiObject") then index=index+1; child.LayoutOrder=index end
                    end
                    layout.SortOrder=Enum.SortOrder.LayoutOrder
                end
                oldOrder=oldElement.LayoutOrder
            end
            control:Destroy()
            choices=table.clone(newOptions)
            control=create()
            local newElement=tab.Elements and tab.Elements[name] and tab.Elements[name].element
            if newElement and oldOrder then newElement.LayoutOrder=oldOrder end
        elseif selectionChanged then
            control:Set({selected})
        end
    end}
end
Farming:CreateSection("Farming",false)
toggle(Farming,"drops","Auto collect drops","Global magnet uses the game's client magnet. Teleport uses normal pickup. Confirm distant rewards in game.")
dropdown(Farming,"dropMode","Drop collection mode",{"Global magnet","Teleport"})
input(Farming,"dropInterval","Drop scan interval in seconds (0.5–5)",0.5,5)
toggle(Farming,"areas","Auto buy areas","Buys the next affordable area in its required order.")
input(Farming,"reserve","Keep this much area currency",0,1e18)
toggle(Farming,"petSpeed","Apply pet speed","Changes the client pet movement boost. This affects visual movement.")
input(Farming,"speed","Pet movement multiplier (0.1–10)",0.1,10)
Quests:CreateSection("Quest automation",false)
toggle(Quests,"quest","Auto quest","Prioritizes the selected rank objective or Rune questline. Rank objectives repeat when the game assigns them again.")
local questNames={"Auto","Rune questline","Season:Hourly","Season:Daily","Season:Weekly"}
for _,q in ipairs(rankQuests) do local name=q.Type or q.Id
    if name and not table.find(questNames,name) then table.insert(questNames,name) end
end
for _,q in ipairs((data.RankRewards or {}).Quests or {}) do
    local name=q.Type or q.Id; if name and not table.find(questNames,name) then table.insert(questNames,name) end
end
local questControl=dropdown(Quests,"quest","Priority quest",questNames)
toggle(Quests,"items","Allow quest item use","Uses only the item entered below, one at a time.")
Quests:CreateInput({Name="Allowed quest item name",PlaceholderText=options.item~="" and options.item or "Exact item name",OnEnter=true,
    RemoveTextAfterFocusLost=false,Callback=function(v) options.item=tostring(v):match("^%s*(.-)%s*$"); save() end})
Quests:CreateParagraph({Title="Objectives",Content="After a quest that needed travel, return to your previous spot. Break quests leave you in the farming area. Minigames and pet conversion need manual play."})
Pets:CreateSection("Eggs",false)
toggle(Pets,"hatch","Auto hatch","Nearby uses the closest unlocked egg within 24 studs. Teleport uses the selected egg; both can run alongside quests.")
dropdown(Pets,"hatchMode","Hatch mode",{"Nearby","Teleport"})
local hatchCountControl=dropdown(Pets,"hatchCount","Eggs per hatch",hatchChoices())
local lastHatchLimit=hatchLimit()
local initialEggs={}; local eggSeen={}
local eggFolder=WS:FindFirstChild("Eggs")
if eggFolder then for _,v in ipairs(eggFolder:GetChildren()) do
    if not eggSeen[v.Name] then eggSeen[v.Name]=true; table.insert(initialEggs,v.Name) end
end end
table.sort(initialEggs); if #initialEggs==0 then initialEggs={"Waiting for eggs"} end
local eggControl=dropdown(Pets,"egg","Selected egg",initialEggs)
toggle(Pets,"equip","Auto equip best pets","Uses the game's best-pet selection after catches or hatches.")
Rewards:CreateSection("Available rewards",false)
toggle(Rewards,"gifts","Auto claim gifts","Claims playtime gifts when ready.")
toggle(Rewards,"daily","Auto claim daily reward","Claims the available daily reward through the game's daily reward request.")
toggle(Rewards,"chests","Auto open chests","Claims eligible reward chests after checking cooldowns.")
dropdown(Rewards,"chestMode","Chest mode",{"Nearby","Teleport"})
toggle(Rewards,"keyChests","Allow key chest spending","Allows one key per chest opening, including quest objectives.")
toggle(Rewards,"wheel","Auto spin wheel","Uses available tickets, one spin per request.")
dropdown(Rewards,"wheelMode","Wheel mode",{"Nearby","Teleport"})
local wheelNames={}; for id in pairs(wheels.Wheels or {}) do table.insert(wheelNames,id) end; table.sort(wheelNames)
if #wheelNames>0 then dropdown(Rewards,"wheel","Selected wheel",wheelNames) end
Rewards:CreateParagraph({Title="Jobs",Content="No player jobs or job reward system was found in this export. Rank quest rewards are claimed by Auto quest."})
Settings:CreateSection("Session",false)
toggle(Settings,"antiAfk","Anti AFK","Uses virtual input when Roblox reports you idle.")
input(Settings,"radius","Nearby distance",5,100)
input(Settings,"interval","Action interval in seconds",3,60)
Settings:CreateToggle({Name="Quest progress popup",CurrentValue=options.popup,Callback=function(v) options.popup=v==true; popup.Visible=options.popup; save() end})
local function refresh()
    discover()
    if not alive then return end
    local limit=hatchLimit()
    local selectedCount=options.hatchCount
    if selectedCount==tostring(lastHatchLimit) and limit~=lastHatchLimit then
        selectedCount=tostring(limit)
    end
    local counts=hatchChoices()
    if not table.find(counts,selectedCount) then selectedCount=counts[#counts] end
    hatchCountControl:Refresh(counts,{selectedCount})
    options.hatchCount=selectedCount
    lastHatchLimit=limit
    local names,seen={},{}
    local f=WS:FindFirstChild("Eggs")
    if f then for _,v in ipairs(f:GetChildren()) do if not seen[v.Name] then seen[v.Name]=true; table.insert(names,v.Name) end end end
    table.sort(names)
    if #names>0 then
        local selected=options.egg
        if not table.find(names,selected) then selected=names[1] end
        if type(eggControl.Refresh)=="function" then eggControl:Refresh(names,{selected}) end
        options.egg=selected
    end
    local list=table.clone(questNames); local found={}
    for _,name in ipairs(list) do found[name]=true end
    for _,q in ipairs((data.RankRewards or {}).Quests or {}) do local name=q.Type or q.Id
        if name and not found[name] then found[name]=true; table.insert(list,name) end end
    local selected=options.quest
    if not table.find(list,selected) then selected="Auto" end
    if type(questControl.Refresh)=="function" then questControl:Refresh(list,{selected}) end
    options.quest=selected
end
Settings:CreateButton({Name="Refresh game data",Callback=function() receive(request("RequestInitialData")); refresh(); status("Game data refreshed") end})
local originalSpeed=player:GetAttribute("PetSpeedBoost")
local appliedSpeed=nil
local function setPetSpeed(enabled)
    if enabled then
        if appliedSpeed==nil then originalSpeed=player:GetAttribute("PetSpeedBoost") end
        appliedSpeed=options.speed-1
        player:SetAttribute("PetSpeedBoost",appliedSpeed)
    elseif appliedSpeed~=nil then
        if player:GetAttribute("PetSpeedBoost")==appliedSpeed then
            player:SetAttribute("PetSpeedBoost",originalSpeed)
        end
        appliedSpeed=nil
    end
end
table.insert(cleanupHooks,function() setPetSpeed(false) end)
Settings:CreateButton({Name="Stop and close",Callback=stop})
connect(player.Idled,function()
    if alive and flags.antiAfk then local ok,err=pcall(function()
        local vu=game:GetService("VirtualUser"); vu:CaptureController(); vu:ClickButton2(Vector2.zero,WS.CurrentCamera.CFrame)
    end); if not ok then status("Anti AFK unavailable: "..tostring(err)) end end
end)
local tasks={
    {key="hatch",period=5,run=function() hatch(options.egg,options.hatchMode,"hatch") end},
    {key="quest",period=5,run=doQuest},
    {key="drops",period=1,run=function()
        if options.dropMode=="Teleport" then collect(flags.quest and 40 or nil,"drops") end
    end},
    {key="areas",period=10,run=buyArea},
    {key="equip",period=15,run=function() request("FireData","EquipBestPets","") end},
    {key="gifts",period=5,run=claimGifts},
    {key="daily",period=30,run=claimDaily},
    {key="chests",period=15,run=function() if not flags.quest then openChests(options.chestMode,"chests") end end},
    {key="wheel",period=15,run=function() if not flags.quest then spin(options.wheelMode,"wheel") end end}
}
refresh(); status("Loaded. Select features and enable their toggles.")
local refreshAt=0
local refreshBusy=false
task.spawn(function()
    while alive do
        if os.clock()-refreshAt>30 and not refreshBusy then
            refreshAt=os.clock(); refreshBusy=true
            task.spawn(function()
                local ok,err=pcall(refresh)
                refreshBusy=false
                if not ok and alive then status("Refresh failed: "..tostring(err)) end
            end)
        end
        setGlobalMagnet(flags.drops and options.dropMode=="Global magnet")
        setPetSpeed(flags.petSpeed)
        if not flags.quest then objective="Quest automation off"; display() end
        for _,job in ipairs(tasks) do
            local period=job.key=="drops" and options.dropInterval or math.max(job.period,options.interval)
            if job.key=="hatch" and flags.quest and options.hatchMode=="Teleport" then
                period=math.max(period,15)
            end
            -- Each feature has one worker. Travel stays paused during a hatch;
            -- other movement uses the ownership lease in approach().
            local busy=hatchBusy and job.key=="hatch"
            if alive and not busy and flags[job.key] and (not job.at or os.clock()-job.at>=period) then
                if not job.busy then
                    job.at=os.clock(); job.busy=true
                    task.spawn(function()
                        local ok,err=pcall(job.run)
                        job.busy=false
                        if not ok and alive then status(job.key..": "..tostring(err)) end
                    end)
                end
            end
        end
        task.wait(0.25)
    end
end)
end
local ok,err=xpcall(main,function(e) return debug.traceback(tostring(e),2) end)
if not ok then status("Startup error: "..tostring(err)); warn(err); stop() end
