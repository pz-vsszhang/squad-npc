-- Run as a client script in an isolated Build 42 debug sandbox with NPCSquad enabled.
local player, a, b, records, stage, ticks, startX, stopX, stopY, oldB
local first, second = "companion-1", "companion-2"

local function log(message)
    print("[T03] " .. message)
end

local function advance(nextStage)
    stage, ticks = nextStage, 0
end

local function pickedObject(x, y)
    local hit = IsoObjectPicker.Instance:ContextPick(x, y)
    if not hit then return nil end
    for i = 0, getNumClassFields(hit) - 1 do
        local field = getClassField(hit, i)
        if field:getName() == "tile" then return getClassFieldVal(hit, field) end
    end
end

local function openMenuAtActor(actor)
    local x, y = ISCoordConversion.ToScreen(actor:getX(), actor:getY(), actor:getZ())
    local zoom = getCore():getZoom(0)
    x, y = math.floor(x / zoom), math.floor(y / zoom)
    local follow = getText("ContextMenu_NPCSquad_Follow")
    local stay = getText("ContextMenu_NPCSquad_Stay")
    for _, height in ipairs({ 52, 40, 64, 28, 76 }) do
        local clickY = y - math.floor(height / zoom)
        local object = pickedObject(x, clickY)
        if object then
            getPlayerContextMenu(0):clear()
            ISObjectClickHandler.doRClick(object, x, clickY)
            local menu = getPlayerContextMenu(0)
            local followOption, stayOption = menu:getOptionFromName(follow), menu:getOptionFromName(stay)
            if followOption and stayOption and followOption.target == actor and stayOption.target == actor then
                log("PICK_PASS " .. actor:getModData().npcSquadId .. " " .. x .. "," .. clickY)
                return menu
            end
        end
    end
    error("Could not pick rendered companion " .. actor:getModData().npcSquadId .. " at " .. x .. "," .. y
        .. " zoom=" .. zoom .. " alpha=" .. actor:getAlpha(0) .. " culled=" .. tostring(actor:isSceneCulled())
        .. " canSee=" .. tostring(actor:getCurrentSquare():isCanSee(0)))
end

local function selectOrder(actor, key)
    local menu = openMenuAtActor(actor)
    local choice = assert(menu:getOptionFromName(getText(key)), key)
    assert(choice.target == actor)
    choice.onSelect(choice.target, choice.param1, choice.param2)
    menu:hideAndChildren()
end

Events.OnGameStart.Add(function()
    if SurvivalGuide.instance and SurvivalGuide.instance:isVisible() then SurvivalGuide.instance:onClose() end
    getCore():setOptionPauseOnFocusloss(false)
    setGameSpeed(1)
    player = assert(getSpecificPlayer(0))
    records = assert(NPCSquad.getCompanions())
    advance("spawn")
end)

Events.OnTick.Add(function()
    if not stage then return end
    ticks = ticks + 1
    local cell = getCell()
    if stage == "spawn" and ticks == 120 then
        assert(NPCSquad.prepareOpening({
            {name = "Avery", professionId = "base:doctor"},
            {name = "Casey", professionId = "base:carpenter"},
        }))
        a = assert(NPCSquad.spawnOpeningCompanion(first, cell:getGridSquare(10652,10635,0)))
        b = assert(NPCSquad.spawnOpeningCompanion(second, cell:getGridSquare(10651,10635,0)))
        assert(b and b ~= a and getSpecificPlayer(0) == player)
        player:faceLocation(a:getX(), a:getY())
        advance("follow-a")
    elseif stage == "follow-a" and ticks == 90 then
        assert(a:hasActiveModel() and b:hasActiveModel())
        local x, y = ISCoordConversion.ToScreen(a:getX(), a:getY(), a:getZ())
        local zoom = getCore():getZoom(0)
        x, y = math.floor(x / zoom), math.ceil(y / zoom)
        local ground = assert(pickedObject(x, y + 4))
        getPlayerContextMenu(0):clear()
        ISObjectClickHandler.doRClick(ground, x, y + 4)
        assert(not getPlayerContextMenu(0):getOptionFromName(getText("ContextMenu_NPCSquad_Follow")))
        log("GROUND_PASS")
        selectOrder(a, "ContextMenu_NPCSquad_Follow")
        assert(records[first].order == "follow" and records[second].order == "stay")
        startX = a:getX()
        advance("stay-a")
    elseif stage == "stay-a" and ticks > 10 then
        if a:getX() - startX >= 1.5 then
            log("FOLLOW_A_PASS movement=" .. (a:getX() - startX))
            selectOrder(a, "ContextMenu_NPCSquad_Stay")
            assert(records[first].order == "stay")
            stopX, stopY = a:getX(), a:getY()
            advance("move-player")
        else
            assert(ticks < 360, "A did not follow")
        end
    elseif stage == "move-player" and ticks == 25 then
        local dx, dy = a:getX() - stopX, a:getY() - stopY
        local brake = math.sqrt(dx * dx + dy * dy)
        assert(brake <= 0.5, "A moved too far after Stay: " .. brake)
        stopX, stopY = a:getX(), a:getY()
        log("STAY_A_PASS brake=" .. brake)
        startX = player:getX()
        ISTimedActionQueue.add(ISWalkToTimedAction:new(player, cell:getGridSquare(10658,10635,0)))
        advance("follow-b")
    elseif stage == "follow-b" and ticks >= 100 and ticks < 140 then
        player:faceLocation(b:getX(), b:getY())
    elseif stage == "follow-b" and ticks == 140 then
        assert(player:getX() - startX >= 1.25, "Fixture player did not walk away")
        assert(math.abs(a:getX() - stopX) <= 0.05 and math.abs(a:getY() - stopY) <= 0.05, "A did not stay")
        selectOrder(b, "ContextMenu_NPCSquad_Follow")
        assert(records[first].order == "stay" and records[second].order == "follow")
        startX = b:getX()
        advance("verify-b")
    elseif stage == "verify-b" and ticks > 10 then
        if b:getX() - startX >= 1.5 then
            assert(math.abs(a:getX() - stopX) <= 0.05 and math.abs(a:getY() - stopY) <= 0.05)
            log("FOLLOW_B_PASS movement=" .. (b:getX() - startX) .. " A_drift=" .. math.abs(a:getX() - stopX))
            selectOrder(b, "ContextMenu_NPCSquad_Stay")
            oldB = b
            oldB:removeFromWorld()
            oldB:removeFromSquare()
            advance("unloaded")
        else
            assert(ticks < 360, "B did not follow")
        end
    elseif stage == "unloaded" and ticks == 80 then
        assert(not cell:getObjectList():contains(oldB) and not oldB:isDead())
        assert(records[second].state == "alive")
        local record = records[second]
        local square = cell:getGridSquare(math.floor(record.x), math.floor(record.y), record.z)
        local objects, matches = assert(square):getMovingObjects(), 0
        for i = 0, objects:size()-1 do
            local actor = objects:get(i)
            if instanceof(actor, "IsoPlayer") and actor:getModData().npcSquadId == second then
                matches = matches + 1
                b = actor
            end
        end
        assert(matches == 1 and b ~= oldB and not b:isDead(), "Expected one rebound live companion")
        log("UNLOAD_PASS B alive and rebound exactly once")
        a:getBodyDamage():ReduceGeneralHealth(1000)
        a:setHealth(0)
        advance("death")
    elseif stage == "death" and ticks == 70 then
        assert(a:isDead() and records[first].state == "dead" and records[second].state == "alive")
        save(true)
        log("DEATH_PASS A dead, B alive")
        log("A03_PASS world=" .. getWorld():getWorld())
        advance("exit")
    elseif stage == "exit" and ticks == 40 then
        getCore():quitToDesktop()
    end
end)

debugScenarios = debugScenarios or {}
debugScenarios.NPCSquadT03 = {
    name = "NPC Squad T03",
    forceLaunch = true,
    startLoc = { x=10656, y=10635, z=0 },
    setSandbox = function()
        getWorld():setGameMode(GameMode.SANDBOX)
        ActiveMods.getById("currentGame"):copyFrom(ActiveMods.getById("default"))
        SandboxVars.Zombies = 6
    end,
}
