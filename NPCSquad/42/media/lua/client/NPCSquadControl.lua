require "NPCSquad"
require "ISCoordConversion"
require "TimedActions/WalkToTimedAction"
require "TimedActions/ISTimedActionQueue"

local companions
local bindings = {}
local tick = 0

local function syncWorld()
    local records = NPCSquad.getCompanions()
    if records ~= companions then
        companions = records
        bindings = {}
    end
    return records
end

local function companionId(actor)
    if actor and instanceof(actor, "IsoPlayer") then
        return actor:getModData().npcSquadId
    end
end

local function spawnActor(id, profile, square)
    local cell = getCell()
    local player = IsoPlayer.getInstance()
    local desc = SurvivorFactory.CreateSurvivor()
    desc:setForename(profile.name or desc:getForename())
    if profile.name then desc:setSurname("") end
    if profile.professionId then
        local professions = CharacterProfessionDefinition.getProfessions()
        for i = 0, professions:size() - 1 do
            local kind = professions:get(i):getType()
            if tostring(kind) == profile.professionId then
                desc:setCharacterProfession(kind)
                break
            end
        end
    end
    local actor = IsoPlayer.new(cell, desc, square:getX(), square:getY(), square:getZ())
    if IsoPlayer.getInstance() ~= player then IsoPlayer.setInstance(player) end
    actor:setNpc(true)
    actor:getModData().npcSquadId = id
    actor:Dressup(desc)
    actor:setCurrent(square)
    actor:setSceneCulled(false)
    if not cell:getObjectList():contains(actor) then
        cell:getAddList():add(actor)
    end
    return actor
end

function NPCSquad.spawnOpeningCompanion(id, square)
    if not syncWorld() then return nil end
    if bindings[id] and bindings[id].actor then return bindings[id].actor end
    local pending = NPCSquad.prepareOpening()
    if not pending or not pending[id] or not square or not square:isFree(false) then return nil end

    local actor = spawnActor(id, pending[id], square)
    NPCSquad.confirmOpeningSpawn(id, actor:getX(), actor:getY(), actor:getZ())
    bindings[id] = { actor = actor }
    return actor
end

local function spawnPending(player)
    local origin = player and not player:isDead() and player:getCurrentSquare()
    if not origin then return end
    local pending = NPCSquad.prepareOpening()
    if not pending then return end

    -- ponytail: try one companion per update at a reachable adjacent square; retry as the player moves.
    for id in pairs(pending) do
        for i = 0, 7 do
            local square = origin:getAdjacentSquare(IsoDirections.fromIndex(i))
            if square and square:getMovingObjects():isEmpty() and origin:canReachTo(square)
                and NPCSquad.spawnOpeningCompanion(id, square) then
                return
            end
        end
        return
    end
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
    if square:isFree(false) then return spawnActor(id, record, square) end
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
            elseif not cell:getObjectList():contains(actor) then
                if not cell:getAddList():contains(actor) then
                    stop(binding)
                    binding.actor = nil
                end
            else
                local square = actor:getCurrentSquare()
                if square and cell:getGridSquare(square:getX(), square:getY(), square:getZ()) == square then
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
    end
    return menu
end

Events.OnTick.Add(update)
Events.OnMainMenuEnter.Add(syncWorld)
