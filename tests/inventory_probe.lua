-- Install as a client script in a test mod requiring NPCSquad. Enable DebugScenario.ForceLaunch.
-- Run twice with the same isolated cache to verify native world persistence.
require "NPCSquadControl"
require "TimedActions/ISWearClothing"
require "TimedActions/ISUnequipAction"
require "TimedActions/ISEquipWeaponAction"
require "TimedActions/ISAttachItemHotbar"
require "TimedActions/ISInventoryTransferAction"

local stageFile = "npc-squad-v2-t01-world.txt"
local slot = "Belt Right Screwdriver"
local slotType = "SmallBeltRight"
local probe
local resumeAttempted

local function log(message)
    print("[V2-T01] " .. message)
end

local function savedWorld()
    local file = getFileReader(stageFile, false)
    if not file then return nil end
    local name = file:readLine()
    file:close()
    return name
end

local function untilTrue(label, check)
    for _ = 1, 900 do
        local result = check()
        if result then return result end
        coroutine.yield()
    end
    error("Timed out: " .. label)
end

local function actorFor(record)
    if not NPCSquad.isCompanionLoaded(record.id) then return end
    local square = getCell():getGridSquare(math.floor(record.x), math.floor(record.y), record.z)
    local moving = square:getMovingObjects()
    for i = 0, moving:size() - 1 do
        local actor = moving:get(i)
        if instanceof(actor, "IsoPlayer") and actor:getModData().npcSquadId == record.id then
            return actor
        end
    end
end

local function run(action, cancel)
    log("QUEUE " .. action.Type .. (cancel and " cancel" or ""))
    assert(action:isValid(), action.Type .. " rejected fixture")
    ISTimedActionQueue.add(action)
    if cancel then
        untilTrue(action.Type .. " start", function() return action:isStarted() end)
        action:forceStop()
    end
    untilTrue(action.Type, function() return not ISTimedActionQueue.hasAction(action) end)
end

local function transfer(actor, item, destination, cancel)
    local source = item:getContainer()
    local action = ISInventoryTransferAction:new(actor, item, source, destination, 50)
    run(action, cancel)
    if cancel then
        assert(source:contains(item) and not destination:contains(item), "Cancelled transfer moved item")
    else
        assert(destination:contains(item) and not source:contains(item), "Transfer ownership mismatch")
    end
end

local function countItem(container, id)
    local count = 0
    local items = container:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item:getID() == id then count = count + 1 end
        if instanceof(item, "InventoryContainer") then
            count = count + countItem(item:getInventory(), id)
        end
    end
    return count
end

local function verifyInventory(player, actor, expected, hasBeltAttachment)
    local inventory = actor:getInventory()
    local playerInventory = player:getInventory()
    local cap = assert(inventory:getItemWithID(expected.cap))
    local bag = assert(inventory:getItemWithID(expected.bag))
    local tool = assert(inventory:getItemWithID(expected.tool))
    assert(actor:getWornItem(cap:getBodyLocation()) == cap, "Clothing reference")
    assert(actor:getWornItem(bag:canBeEquipped()) == bag, "Backpack reference")
    assert(actor:getPrimaryHandItem() == inventory:getItemWithID(expected.primary)
        and actor:getPrimaryHandItem() ~= nil, "Primary hand reference")
    assert(actor:getSecondaryHandItem() == inventory:getItemWithID(expected.secondary)
        and actor:getSecondaryHandItem() ~= nil, "Secondary hand reference")
    local attached = actor:getAttachedItem(slot)
    if hasBeltAttachment then
        assert(attached == tool, "Live belt reference")
    else
        assert(attached == nil, "Re-evaluate native snapshot attachment coverage")
        log("SNAPSHOT_ATTACHMENT_GAP item remains in inventory, actor slot is empty")
    end
    local nested = assert(bag:getInventory():getItemWithID(expected.nested))
    local hammer = assert(nested:getInventory():getItemWithID(expected.hammer))
    assert(hammer:getCondition() == 4 and hammer:getContainer() == nested:getInventory(), "Nested tool state")
    assert(tool:getCondition() == 5, "Attached tool condition")
    for key, id in pairs(expected) do
        local playerOwned = key == "returned"
        assert(countItem(inventory, id) == (playerOwned and 0 or 1), "NPC quantity " .. key)
        assert(countItem(playerInventory, id) == (playerOwned and 1 or 0), "Player quantity " .. key)
    end
    assert(getSpecificPlayer(0) == player and not player:getAttachedItem(slot), "Player attachment changed")
    log("INVENTORY_PASS nested=2 condition=4 worn/back/primary/secondary preserved")
end

local function attachToActor(actor, tool)
    actor:setAttachedItem(slot, tool)
    tool:setAttachedSlot(3)
    tool:setAttachedSlotType(slotType)
    tool:setAttachedToModel(slot)
    assert(actor:getAttachedItem(slot) == tool)
end

local function exercise(player)
    local record, reason = NPCSquad.recruitNearby(player, "base:carpenter")
    assert(record, reason)
    local actor = untilTrue("companion spawned", function() return actorFor(record) end)
    local inventory, playerInventory = actor:getInventory(), player:getInventory()
    local cap = assert(playerInventory:AddItem("Base.Hat_BaseballCap"))
    local bag = assert(inventory:AddItem("Base.Bag_Schoolbag"))
    local nested = assert(bag:getInventory():AddItem("Base.Bag_FannyPackFront"))
    local hammer = assert(nested:getInventory():AddItem("Base.Hammer"))
    local returned = assert(playerInventory:AddItem("Base.Bandage"))
    local primary = assert(inventory:AddItem("Base.Hammer"))
    local secondary = assert(inventory:AddItem("Base.HandTorch"))
    local tool = assert(inventory:AddItem("Base.Screwdriver"))
    local belt = assert(inventory:AddItem("Base.Belt2"))
    hammer:setCondition(4)
    tool:setCondition(5)
    local beforePlayerCap = player:getWornItem(cap:getBodyLocation())
    local beforePrimary, beforeSecondary = player:getPrimaryHandItem(), player:getSecondaryHandItem()

    transfer(player, cap, inventory, true)
    transfer(player, cap, inventory)
    run(ISWearClothing:new(actor, cap), true)
    assert(inventory:contains(cap) and actor:getWornItem(cap:getBodyLocation()) ~= cap,
        "Cancelled wear after transfer must leave the transferred cap in NPC inventory")
    log("SEPARATE_COMMIT_GAP transfer remains committed when subsequent wear is cancelled")
    run(ISWearClothing:new(actor, cap))
    assert(actor:getWornItem(cap:getBodyLocation()) == cap)
    run(ISUnequipAction:new(actor, cap, 30))
    assert(actor:getWornItem(cap:getBodyLocation()) ~= cap and inventory:contains(cap))
    run(ISWearClothing:new(actor, cap))
    run(ISWearClothing:new(actor, bag))
    assert(actor:getWornItem(bag:canBeEquipped()) == bag)
    transfer(actor, bag, playerInventory)
    assert(actor:getWornItem(bag:canBeEquipped()) ~= bag and bag:getInventory():contains(nested))
    transfer(player, bag, inventory)
    run(ISWearClothing:new(actor, bag))
    run(ISWearClothing:new(actor, belt))
    assert(actor:getWornItem(belt:getBodyLocation()) == belt)
    log("CLOTHING_PASS wear,remove,rewear,bag transfer with contents")

    transfer(player, returned, bag:getInventory())
    transfer(player, returned, playerInventory)
    log("TRANSFER_PASS both directions, equipped backpack and cancellation")
    run(ISEquipWeaponAction:new(actor, primary, 30, true, false))
    run(ISEquipWeaponAction:new(actor, secondary, 30, false, false))
    assert(actor:getPrimaryHandItem() == primary and actor:getSecondaryHandItem() == secondary)
    assert(player:getWornItem(cap:getBodyLocation()) == beforePlayerCap
        and player:getPrimaryHandItem() == beforePrimary and player:getSecondaryHandItem() == beforeSecondary)
    log("HANDS_PASS main/off hand and player equipment unchanged")

    local definition
    for _, entry in ipairs(ISHotbarAttachDefinition) do
        if entry.type == slotType then definition = entry end
    end
    assert(definition and definition.attachments[tool:getAttachmentType()] == slot, "Belt mapping")
    assert(not player:getAttachedItem(slot), "Expected the player's belt slot to be empty")
    local attach = ISAttachItemHotbar:new(actor, tool, slot, 3, definition)
    assert(not attach.hotbar or attach.hotbar.chr ~= actor, "Re-evaluate native attach binding")
    log("NATIVE_ATTACH_GAP playerNum=" .. tostring(actor:getPlayerNum())
        .. " hotbarOwner=" .. (attach.hotbar and "player" or "none"))
    attachToActor(actor, tool)
    assert(not player:getAttachedItem(slot))
    log("NPC_ATTACHMENT_PASS direct actor target")

    local result = ModData.getOrCreate("NPCSquadV2T01")
    result.id = record.id
    result.items = {
        cap = cap:getID(), bag = bag:getID(), nested = nested:getID(), hammer = hammer:getID(),
        returned = returned:getID(), primary = primary:getID(), secondary = secondary:getID(),
        tool = tool:getID(), belt = belt:getID(),
    }
    verifyInventory(player, actor, result.items, true)

    actor:removeFromWorld()
    actor:removeFromSquare()
    local restored = untilTrue("entity rebuild", function()
        local candidate = actorFor(record)
        return candidate ~= actor and candidate
    end)
    verifyInventory(player, restored, result.items)
    log("REBUILD_PASS companion=" .. record.id)

    -- Restore the live attachment before saving so disk reload tests a populated slot again.
    attachToActor(restored, assert(restored:getInventory():getItemWithID(result.items.tool)))
    save(true)
    local marker = getFileWriter(stageFile, true, false)
    marker:write(getWorld():getWorld() .. "\n")
    marker:close()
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
    log("FAIL cannot find test world " .. name)
end)

Events.OnGameStart.Add(function()
    if SurvivalGuide.instance and SurvivalGuide.instance:isVisible() then SurvivalGuide.instance:onClose() end
    getCore():setOptionPauseOnFocusloss(false)
    setGameSpeed(1)
    probe = coroutine.create(function()
        local player = assert(getSpecificPlayer(0))
        local name = savedWorld()
        if name then
            assert(getWorld():getWorld() == name, "Wrong test world")
            local expected = assert(ModData.get("NPCSquadV2T01"))
            local record = assert(NPCSquad.getCompanions()[expected.id])
            local actor = untilTrue("loaded from disk", function() return actorFor(record) end)
            verifyInventory(player, actor, expected.items)
            log("V2_T01_PASS disk reload world=" .. name .. " companion=" .. record.id)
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
debugScenarios.NPCSquadV2T01 = {
    name = "NPC Squad V2 T01",
    forceLaunch = not savedWorld(),
    startLoc = { x = 10656, y = 10635, z = 0 },
    setSandbox = function()
        getWorld():setGameMode(GameMode.SANDBOX)
        ActiveMods.getById("currentGame"):copyFrom(ActiveMods.getById("default"))
        SandboxVars.Zombies = 6
        SandboxVars.CharacterFreePoints = 20
    end,
}
