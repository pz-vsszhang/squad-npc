-- Run as a test mod requiring NPCSquad in a fresh Build 42 debug cache. Enable DebugScenario.ForceLaunch.
-- Run twice in the same cache to test inventory persistence across independent processes.
require "NPCSquadControl"
require "NPCSquadInventory"

local marker = "npc-squad-v2-inventory-world.txt"
local probe, resumeAttempted

local function log(message) print("[V2-INVENTORY] " .. message) end

local function savedWorld()
    local file = getFileReader(marker, false)
    if not file then return end
    local name = file:readLine()
    file:close()
    return name
end

local function waitFor(check, description)
    for _ = 1, 900 do
        local result = check()
        if result then return result end
        coroutine.yield()
    end
    error("Timed out: " .. description)
end

local function actorFor(record)
    return waitFor(function()
        if not NPCSquad.isCompanionLoaded(record.id) then return end
        local square = getCell():getGridSquare(math.floor(record.x), math.floor(record.y), record.z)
        local objects = square:getMovingObjects()
        for i = 0, objects:size() - 1 do
            local actor = objects:get(i)
            if instanceof(actor, "IsoPlayer") and actor:getModData().npcSquadId == record.id then return actor end
        end
    end, record.id)
end

local function open(actor, player)
    local context = getPlayerContextMenu(0)
    context:clear()
    ISWorldMenuElements.NPCSquad().createMenu({ context = context, object = actor, player = player })
    local option = assert(context:getOptionFromName(getText("ContextMenu_NPCSquad_ViewInventory")))
    option.onSelect(option.target, option.param1)
    context:hideAndChildren()
    return assert(NPCSquad.inventoryWindow)
end

local function selectContainer(window, target)
    for i, container in ipairs(window.containers) do
        if target == container then
            window.selector.selected = i
            window:refresh()
            return
        end
    end
    error("Container not listed")
end

local function queuedEdit(window)
    for action in pairs(window.actions) do return action end
    error("No timed action queued: " .. tostring(window.feedback.name))
end

local function nextEdit(window)
    local action = queuedEdit(window)
    waitFor(function() return not ISTimedActionQueue.hasAction(action) end, action.kind)
    return action
end

local function dress(window, item)
    local menu = ISInventoryPaneContextMenu.createMenu(0, true, { item }, 100, 100)
    local option = assert(menu:getOptionFromName(getText("ContextMenu_NPCSquad_Dress")))
    option.onSelect(option.target, option.param1, option.param2, option.param3)
    menu:hideAndChildren()
    return queuedEdit(window)
end

local function moveTo(player, square)
    player:setX(square:getX() + 0.5)
    player:setY(square:getY() + 0.5)
    player:setZ(square:getZ())
    player:setCurrent(square)
end

local function checkSaved(player, actor, ids)
    local root = actor:getInventory()
    local cap = assert(root:getItemWithID(ids.cap))
    local bag = assert(root:getItemWithID(ids.bag))
    local hammer = assert(bag:getInventory():getItemWithID(ids.hammer))
    assert(hammer:getContainer() == bag:getInventory() and hammer:getCondition() == 4)
    assert(actor:getWornItem(cap:getBodyLocation()) == cap)
    assert(actor:getWornItem(bag:canBeEquipped()) == bag)
    assert(not player:getInventory():containsID(ids.cap) and not player:getInventory():containsID(ids.hammer))
end

local function checkCorpse(data)
    local square = getCell():getGridSquare(data.x, data.y, data.z)
    if not square then return end
    local bodies = square:getStaticMovingObjects()
    local matches = 0
    for i = 0, bodies:size() - 1 do
        local body = bodies:get(i)
        if instanceof(body, "IsoDeadBody") and body:getContainer():containsID(data.item) then
            matches = matches + 1
        end
    end
    assert(matches <= 1, "Corpse item duplicated")
    return matches == 1
end

local function exercise(player)
    local a = assert(NPCSquad.recruitNearby(player, "base:carpenter"))
    local b = assert(NPCSquad.recruitNearby(player, "base:doctor"))
    local actor, second = actorFor(a), actorFor(b)
    local inventory, own = actor:getInventory(), player:getInventory()
    local page = getPlayerInventory(0)
    page:setVisible(true)
    page:setPinned()
    page.isCollapsed = false
    page:setMaxDrawHeight(page:getHeight())
    page:refreshBackpacks()
    local window = open(second, player)
    assert(window.actor == second)
    window = open(actor, player)
    assert(window.actor == actor)
    local bag = assert(inventory:AddItem("Base.Bag_Schoolbag"))
    local nested = assert(bag:getInventory():AddItem("Base.Bag_FannyPackFront"))
    local spare = assert(inventory:AddItem("Base.Bag_Satchel"))
    actor:setWornItem(bag:canBeEquipped(), bag)
    actor:setSecondaryHandItem(spare)
    window:refresh()
    selectContainer(window, spare:getInventory())
    actor:setSecondaryHandItem(nil)
    window:refresh()
    assert(window.containers[window.selector.selected] == inventory)
    selectContainer(window, bag:getInventory())
    for _, container in ipairs(window.containers) do
        assert(container ~= nested:getInventory() and container ~= spare:getInventory())
    end
    log("WINDOW_PASS")

    local hammer = assert(own:AddItem("Base.Hammer"))
    hammer:setCondition(4)
    local back = assert(bag:getInventory():AddItem("Base.Bandage"))
    ISMouseDrag.dragging, ISMouseDrag.draggingFocus = { hammer }, page.inventoryPane
    window.list:onMouseUp(5, 10)
    nextEdit(window)
    assert(hammer:getContainer() == bag:getInventory(), "Incoming drag lost target container")
    window:refresh()
    for row, entry in ipairs(window.list.items) do
        if entry.item == back then window.list:onMouseDown(10, (row - 1) * window.list.itemheight + 1) end
    end
    assert(window.dragged == back, "NPC drag did not start")
    page.inventoryPane:onMouseUp(5, 5)
    nextEdit(window)
    assert(back:getContainer() == own, "Outgoing drag lost target container")
    log("DRAG_PASS")

    local existing = assert(inventory:AddItem("Base.Hat_BaseballCap"))
    actor:setWornItem(existing:getBodyLocation(), existing)
    local cap = assert(own:AddItem("Base.Hat_BaseballCap"))
    local action = dress(window, cap)
    assert(cap:getContainer() == own)
    nextEdit(window)
    assert(not action.reason and cap:getContainer() == inventory and actor:getWornItem(cap:getBodyLocation()) == cap)
    log("DRESS_PASS")

    local moved = assert(own:AddItem("Base.Hat_BaseballCap"))
    dress(window, moved)
    local playerBag = assert(own:AddItem("Base.Bag_Schoolbag"))
    own:DoRemoveItem(moved)
    playerBag:getInventory():AddItem(moved)
    nextEdit(window)
    assert(moved:getContainer() == playerBag:getInventory() and actor:getWornItem(cap:getBodyLocation()) == cap)
    log("MOVED_PASS")

    local failing = assert(own:AddItem("Base.Hat_BaseballCap"))
    local complete = ISWearClothing.complete
    ISWearClothing.complete = function(wear)
        local result = complete(wear)
        if wear.item == failing then return false end
        return result
    end
    dress(window, failing)
    nextEdit(window)
    ISWearClothing.complete = complete
    assert(failing:getContainer() == own and not inventory:contains(failing))
    assert(actor:getWornItem(cap:getBodyLocation()) == cap, "Rollback lost previous outfit")
    log("ROLLBACK_PASS")

    local original = player:getCurrentSquare()
    local far = assert(getCell():getGridSquare(original:getX() + 5, original:getY(), original:getZ()))
    dress(window, failing)
    moveTo(player, far)
    waitFor(function() return not NPCSquad.inventoryWindow end, "walk-away closes window")
    assert(failing:getContainer() == own and actor:getWornItem(cap:getBodyLocation()) == cap)
    moveTo(player, original)
    log("DISTANCE_PASS")

    local data = ModData.getOrCreate("NPCSquadV2InventoryTest")
    data.id, data.ids = a.id, { cap = cap:getID(), bag = bag:getID(), hammer = hammer:getID() }
    checkSaved(player, actor, data.ids)
    actor:removeFromWorld()
    actor:removeFromSquare()
    local rebuilt = actorFor(a)
    assert(rebuilt ~= actor)
    checkSaved(player, rebuilt, data.ids)
    log("REBUILD_PASS")

    local homeX, homeY, z = player:getX(), player:getY(), player:getZ()
    player:teleportTo(homeX + 500, homeY, z)
    waitFor(function()
        return not getCell():getGridSquare(math.floor(a.x), math.floor(a.y), a.z)
    end, "previous map chunk unloaded")
    assert(not NPCSquad.isCompanionLoaded(a.id) and a.state == "alive")
    player:teleportTo(homeX, homeY, z)
    checkSaved(player, actorFor(a), data.ids)
    log("CHUNK_PASS")

    second = actorFor(b)
    local corpseItem = assert(second:getInventory():AddItem("Base.Screwdriver"))
    data.corpse = {
        x = math.floor(second:getX()), y = math.floor(second:getY()), z = second:getZ(), item = corpseItem:getID(),
    }
    second:getBodyDamage():ReduceGeneralHealth(1000)
    second:setHealth(0)
    waitFor(function() return b.state == "dead" and not NPCSquad.isCompanionLoaded(b.id) end, "death was archived")
    waitFor(function() return checkCorpse(data.corpse) end, "corpse received companion inventory")
    data.dead = b.id
    log("DEATH_PASS")

    save(true)
    local file = getFileWriter(marker, true, false)
    file:write(getWorld():getWorld() .. "\n")
    file:close()
    log("SAVED world=" .. getWorld():getWorld())
end

Events.OnFETick.Add(function()
    local screen = MainScreen.instance
    if resumeAttempted or not screen or screen.inGame or not screen.loadScreen then return end
    resumeAttempted = true
    local name = savedWorld()
    if not name then return end
    local load = screen.loadScreen
    load:setSaveGamesList()
    load:setVisible(true)
    for i, entry in ipairs(load.listbox.items) do
        if entry.item.saveName == name then
            load.listbox.selected = i
            load:clickPlay()
            return
        end
    end
    log("FAIL Cannot find " .. name)
end)

Events.OnGameStart.Add(function()
    if SurvivalGuide.instance and SurvivalGuide.instance:isVisible() then SurvivalGuide.instance:onClose() end
    getCore():setOptionPauseOnFocusloss(false)
    setGameSpeed(1)
    probe = coroutine.create(function()
        local player = assert(getSpecificPlayer(0))
        local name = savedWorld()
        if name then
            assert(getWorld():getWorld() == name)
            local data = assert(ModData.get("NPCSquadV2InventoryTest"))
            checkSaved(player, actorFor(assert(NPCSquad.getCompanions()[data.id])), data.ids)
            assert(NPCSquad.getCompanions()[data.dead].state == "dead" and not NPCSquad.isCompanionLoaded(data.dead))
            waitFor(function() return checkCorpse(data.corpse) end, "corpse inventory reloaded from disk")
            log("DISK_PASS world=" .. name)
        else
            exercise(player)
        end
    end)
end)

Events.OnTick.Add(function()
    if not probe then return end
    local success, reason = coroutine.resume(probe)
    if not success then
        probe = nil
        log("FAIL " .. tostring(reason))
    elseif coroutine.status(probe) == "dead" then
        probe = nil
        getCore():quitToDesktop()
    end
end)

debugScenarios = debugScenarios or {}
debugScenarios.NPCSquadV2Inventory = {
    name = "NPC Squad V2 inventory",
    forceLaunch = not savedWorld(),
    startLoc = { x = 10656, y = 10635, z = 0 },
    setSandbox = function()
        getWorld():setGameMode(GameMode.SANDBOX)
        ActiveMods.getById("currentGame"):copyFrom(ActiveMods.getById("default"))
        SandboxVars.Zombies = 6
        SandboxVars.CharacterFreePoints = 20
    end,
}
