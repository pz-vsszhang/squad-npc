require "NPCSquad"
require "ISCoordConversion"
require "TimedActions/WalkToTimedAction"
require "TimedActions/ISTimedActionQueue"

local Profile = require "NPCSquadProfile"
local Snapshot = require "NPCSquadSnapshot"
local companions
local bindings = {}
local openingRetryAt = {}
local openingRetryTicks = 60
local tick = 0

local function syncWorld()
    local records = NPCSquad.getCompanions()
    if records ~= companions then
        companions = records
        bindings = {}
        openingRetryAt = {}
    end
    return records
end

local function companionId(actor)
    if actor and instanceof(actor, "IsoPlayer") then
        return actor:getModData().npcSquadId
    end
end

local function spawnActor(id, name, profession, square, profile, snapshot)
    local cell, player = getCell(), IsoPlayer.getInstance()
    local actor, initialSnapshot
    local ok, reason = pcall(function()
        local desc = SurvivorFactory.CreateSurvivor()
        name = name or (desc:getForename() .. " " .. desc:getSurname())
        desc:setForename(name)
        desc:setSurname("")
        if profession then desc:setCharacterProfession(profession:getType()) end
        if profile then desc:setProfessionSkills(profession) end
        actor = IsoPlayer.new(cell, desc, square:getX(), square:getY(), square:getZ())
        if not actor then return end
        if snapshot then
            Snapshot.restore(actor, snapshot, id)
            actor:setX(square:getX() + 0.5)
            actor:setY(square:getY() + 0.5)
            actor:setZ(square:getZ())
        end
        actor:setNpc(true)
        actor:getModData().npcSquadId = id
        if not snapshot then actor:Dressup(desc) end
        if profile and Profile.initialize(actor, profile) == false then return "profile initialization failed" end
        actor:setCurrent(square)
        actor:setSceneCulled(false)
        if profile then initialSnapshot = Snapshot.capture(actor) end
        if not cell:getObjectList():contains(actor) then
            cell:getAddList():add(actor)
        end
    end)
    if IsoPlayer.getInstance() ~= player then IsoPlayer.setInstance(player) end
    if not ok or reason then
        if actor then
            cell:getAddList():remove(actor)
            actor:removeFromWorld()
            actor:removeFromSquare()
        end
        print("[NPC Squad] Could not create " .. id .. " (" .. tostring(reason) .. ")")
        return nil
    end
    return actor, name, initialSnapshot
end

local function isSpawnSquareFree(square)
    if not square or not square:isFree(false) or not square:getMovingObjects():isEmpty() then return false end
    -- Include actors queued to enter the cell on the next update.
    for _, binding in pairs(bindings) do
        local actor = binding.actor
        if actor and actor:getCurrentSquare() == square and not actor:isDead() then return false end
    end
    return true
end

local function findSpawnSquare(player)
    local origin = player and not player:isDead() and player:getCurrentSquare()
    if not origin then return nil end
    for i = 0, 7 do
        local square = origin:getAdjacentSquare(IsoDirections.fromIndex(i))
        if isSpawnSquareFree(square) and origin:canReachTo(square) then return square end
    end
end

function NPCSquad.spawnOpeningCompanion(id, square)
    if not syncWorld() then return nil end
    if bindings[id] and bindings[id].actor then return bindings[id].actor end
    local pending = NPCSquad.prepareOpening()
    local profile = pending and pending[id]
    if not profile then return nil, "not_pending" end

    local setup, reason = Profile.resolve(profile.professionId, profile.traitIds or {})
    -- Opening requests already pending in older saves used the original budget.
    if not setup or (profile.traitIds and setup.points < 0) then
        if NPCSquad.rejectOpeningSpawn(id) then
            print("[NPC Squad] Skipped opening companion " .. id .. " (" .. (reason or "points_short") .. ")")
        end
        return nil, "invalid_profile"
    end
    if not isSpawnSquareFree(square) then return nil, "no_square" end
    local actor, _, snapshot = spawnActor(id, profile.name, setup.profession, square, setup)
    if not actor then return nil, "spawn_failed" end
    local record = NPCSquad.confirmOpeningSpawn(id, actor:getX(), actor:getY(), actor:getZ())
    record.snapshot = snapshot
    bindings[id] = { actor = actor }
    return actor
end

local function spawnPending(player)
    if not player or player:isDead() then return end
    local pending = NPCSquad.prepareOpening()
    if not pending then return end

    local ids = {}
    for id in pairs(pending) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        if tick >= (openingRetryAt[id] or 0) then
            local actor, reason = NPCSquad.spawnOpeningCompanion(id, findSpawnSquare(player))
            if actor or reason == "invalid_profile" or reason == "not_pending" then
                openingRetryAt[id] = nil
            else
                openingRetryAt[id] = tick + openingRetryTicks
            end
            -- Keep at most one actual spawn attempt per update. Invalid profiles do not block it.
            if actor or reason == "spawn_failed" then return end
        end
    end
end

function NPCSquad.recruitNearby(player, professionId, traitIds)
    if not syncWorld() or not NPCSquad.canRecruit(player) then return nil, "unavailable" end
    if traitIds == nil then traitIds = {} end
    local setup, reason, label, other = Profile.resolve(professionId, traitIds)
    if not setup then return nil, reason, label, other end
    if setup.points < 0 then return nil, "points_short" end
    local square = findSpawnSquare(player)
    if not square then return nil, "no_square" end

    return NPCSquad.recruitCompanion(player, professionId, function(id)
        local actor, name, snapshot = spawnActor(id, nil, setup.profession, square, setup)
        if not actor then return nil end
        bindings[id] = { actor = actor }
        return name, actor:getX(), actor:getY(), actor:getZ(), snapshot
    end, setup.traitIds)
end

local function getLoadedSquare(actor, cell)
    local square = actor:getCurrentSquare()
    if square and cell:getGridSquare(square:getX(), square:getY(), square:getZ()) == square then return square end
end

function NPCSquad.isCompanionLoaded(id)
    if not syncWorld() then return false end
    local binding, cell = bindings[id], getCell()
    local actor = binding and binding.actor
    return cell and actor and cell:getObjectList():contains(actor) and getLoadedSquare(actor, cell) ~= nil
end

local function restoreActor(id, record, cell)
    if not record.x or not record.y or not record.z then return nil end
    local square = cell:getGridSquare(math.floor(record.x), math.floor(record.y), record.z)
    if not square then return nil end
    local objects = square:getMovingObjects()
    for i = 0, objects:size() - 1 do
        local actor = objects:get(i)
        if companionId(actor) == id then return actor end
    end
    if square:isFree(false) then
        return spawnActor(id, record.name, Profile.findProfession(record.professionId), square, nil, record.snapshot)
    end
end

local function saveActor(record, actor)
    local ok, snapshot = pcall(Snapshot.capture, actor)
    if ok then
        record.snapshot = snapshot
    else
        print("[NPC Squad] Could not save " .. record.id .. " (" .. tostring(snapshot) .. ")")
    end
    return ok
end

local function saveCompanions()
    if not syncWorld() then return end
    for id, binding in pairs(bindings) do
        local record, actor = companions[id], binding.actor
        if record and record.state == "alive" and actor and not actor:isDead() then saveActor(record, actor) end
    end
end

local function stop(binding)
    if not binding.action then return end
    local actor = binding.actor
    ISTimedActionQueue.clear(actor)
    local path = actor:getPathFindBehavior2()
    path:cancel()
    path:reset()
    actor:setPath2(nil)
    actor:setMoving(false)
    actor:setJustMoved(false)
    binding.action = nil
end

local function onPlayerDeath(player)
    if player ~= getSpecificPlayer(0) or not syncWorld() then return end
    for id, record in pairs(companions) do
        if record.state == "alive" and record.order == "follow" then
            record.order = "stay"
            local binding = bindings[id]
            if binding then
                binding.target = nil
                stop(binding)
            end
        end
    end
end

local function follow(binding, player)
    local actor = binding.actor
    local destination = player:getCurrentSquare()
    local dx, dy = player:getX() - actor:getX(), player:getY() - actor:getY()
    if not destination or actor:getZ() ~= player:getZ() or dx * dx + dy * dy <= 4 then
        stop(binding)
        return
    end
    if tick < (binding.retryAt or 0) then return end
    if ISTimedActionQueue.hasAction(binding.action) then
        local goal = binding.action.location
        if math.abs(goal:getX() - destination:getX()) + math.abs(goal:getY() - destination:getY()) < 2 then
            return
        end
        stop(binding)
    end
    binding.action = ISWalkToTimedAction:new(actor, destination)
    ISTimedActionQueue.add(binding.action)
    binding.retryAt = tick + 30
end

local function update()
    tick = tick + 1
    -- ponytail: check the small squad every ten ticks. Only loaded, same-floor paths are driven here.
    if tick % 10 ~= 0 or not syncWorld() then return end
    local cell, player = getCell(), getSpecificPlayer(0)
    if not cell then return end
    local canCommand = NPCSquad.canCommand(player)
    for id, record in pairs(companions) do
        local binding = bindings[id]
        if record.state == "alive" then
            if not binding then
                binding = {}
                bindings[id] = binding
            end
            local actor = binding.actor
            if not actor then
                binding.actor = restoreActor(id, record, cell)
            elseif actor:isDead() then
                NPCSquad.confirmDeath(id)
                stop(binding)
                bindings[id] = nil
                if NPCSquad.getCompanions() ~= companions then
                    syncWorld()
                    return
                end
            elseif not cell:getObjectList():contains(actor) then
                if not cell:getAddList():contains(actor) then
                    stop(binding)
                    if saveActor(record, actor) then binding.actor = nil end
                end
            else
                if getLoadedSquare(actor, cell) then
                    record.x, record.y, record.z = actor:getX(), actor:getY(), actor:getZ()
                    -- A follow target is set by a command, so a successor never inherits it implicitly.
                    if record.order == "follow" and canCommand and binding.target == player then
                        follow(binding, player)
                    else
                        stop(binding)
                    end
                else
                    stop(binding)
                end
            end
        elseif binding then
            stop(binding)
            bindings[id] = nil
        end
    end
    spawnPending(player)
end

local function getCommandable(actor, player)
    local id = companionId(actor)
    if not id or not syncWorld() or not NPCSquad.canCommand(player) then return nil end
    local record, binding = companions[id], bindings[id]
    if record and record.state == "alive" and binding and binding.actor == actor
        and not actor:isDead() and getCell():getObjectList():contains(actor) then
        return record, binding
    end
end

function NPCSquad.getInventoryTarget(id, player)
    if not syncWorld() then return end
    local binding = bindings[id]
    local actor = binding and binding.actor
    local record = getCommandable(actor, player)
    if not record then return end

    local origin = player:getCurrentSquare()
    local square = getLoadedSquare(actor, getCell())
    if not origin or not square or origin:getZ() ~= square:getZ() then return end
    if math.abs(player:getX() - actor:getX()) > 1.6 or math.abs(player:getY() - actor:getY()) > 1.6 then return end
    if square ~= origin and not origin:canReachTo(square) then return end
    return actor, record
end

local function issueOrder(actor, player, order)
    local record, binding = getCommandable(actor, player)
    if not record then return end
    record.order = order
    if order == "stay" then
        binding.target = nil
        stop(binding)
    else
        binding.target = player
        binding.retryAt = tick
    end
end

local function pickCompanion(data)
    if data.object and instanceof(data.object, "IsoPlayer") then return data.object end
    if not syncWorld() or not NPCSquad.canCommand(data.player) then return nil end

    -- The FBO picker returns static objects here. Check the visible companion's body above its feet.
    local zoom = getCore():getZoom(0)
    local x, y = data.context.requestX * zoom, data.context.requestY * zoom
    local hit, front, nearest
    for _, binding in pairs(bindings) do
        local actor = binding.actor
        local square = actor and actor:getCurrentSquare()
        if square and square:isCanSee(0) and actor:getZ() == data.player:getZ()
            and actor:hasActiveModel() and not actor:isSceneCulled() and actor:getAlpha(0) > 0.1
            and getCommandable(actor, data.player) then
            local sx, sy = ISCoordConversion.ToScreen(actor:getX(), actor:getY(), actor:getZ())
            local dx, height = math.abs(x - sx), sy - y
            if dx <= 18 and height >= 12 and height <= 90
                and (not hit or sy > front or (sy == front and dx < nearest)) then
                hit, front, nearest = actor, sy, dx
            end
        end
    end
    return hit
end

ISWorldMenuElements = ISWorldMenuElements or {}
function ISWorldMenuElements.NPCSquad()
    local menu = ISMenuElement.new()
    function menu.createMenu(data)
        if data.test then return end
        local actor = pickCompanion(data)
        if not getCommandable(actor, data.player) then return end
        data.context:addOption(getText("ContextMenu_NPCSquad_Stay"), actor, issueOrder, data.player, "stay")
        data.context:addOption(getText("ContextMenu_NPCSquad_Follow"), actor, issueOrder, data.player, "follow")
        local id = companionId(actor)
        if NPCSquad.getInventoryTarget(id, data.player) then
            data.context:addOption(getText("ContextMenu_NPCSquad_ViewInventory"), id, NPCSquad.openInventory, data.player)
        end
    end
    return menu
end

Events.OnTick.Add(update)
Events.OnSave.Add(saveCompanions)
Events.OnPlayerDeath.Add(onPlayerDeath)
Events.OnMainMenuEnter.Add(syncWorld)
