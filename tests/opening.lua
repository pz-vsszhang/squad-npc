-- Install as a client script in a test mod requiring NPCSquad, with a fresh debug cache.
local primary, other = "NPC_Squad_T04_A", "NPC_Squad_T04_B"
local first, second, third, fourth = "companion-1", "companion-2", "companion-3", "companion-4"
local spawnX, spawnY = 10656, 10635
local stageFile = "npc-squad-t04-stage.txt"
local recruitFile = "npc-squad-t06-recruit.txt"
local recruitedProfession = "base:fisherman"
local started, ticks, travel, homeX, homeY, homeZ
local follower, startX, startY, stoppedX, stoppedY

local function log(message)
    print("[T04] " .. message)
end

local function stage()
    local file = getFileReader(stageFile, false)
    if not file then return "new-a" end
    local value = file:readLine()
    file:close()
    return value
end

local function leave(nextStage)
    local file = getFileWriter(stageFile, true, false)
    file:write(nextStage .. "\n")
    file:close()
    started, ticks = nil, nil
    save(true)
    getCore():exitToMenu()
end

local function recruitedName()
    local file = assert(getFileReader(recruitFile, false))
    local name = file:readLine()
    file:close()
    return assert(name)
end

local function checkRoster(...)
    local panel = assert(NPCSquad.panel)
    local expected = {}
    local records = { ... }
    for _, record in ipairs(records) do expected[record.id] = record end
    assert(panel:isVisible() and panel.roster:size() == #records)
    for _, item in ipairs(panel.roster.items) do
        assert(expected[item.id] == item.item and item.text == item.item.name)
        expected[item.id] = nil
    end
end

local function recruitFromPanel()
    local panel = assert(NPCSquad.panel)
    local combo = panel.professions
    for i = 1, combo:getOptionCount() do
        if combo:getOptionData(i) == recruitedProfession then
            combo.selected = i
            panel.recruitButton:forceClick()
            assert(panel.feedback:getName() == getText("UI_NPCSquad_Recruited"))
            return
        end
    end
    error("Missing recruitment occupation " .. recruitedProfession)
end

local function openEditor(screen)
    assert(screen.npcSquadButton:isVisible())
    screen.npcSquadButton:forceClick()
    return assert(screen.npcSquadDialog)
end

local function configure(row, name, job)
    row.name:setText(name)
    for i = 1, row.profession:getOptionCount() do
        if row.profession:getOptionData(i) == job then
            row.profession.selected = i
            return
        end
    end
    error("Missing occupation " .. job)
end

local function createWorldFromMenu(screen, phase)
    ActiveMods.getById("currentGame"):copyFrom(ActiveMods.getById("default"))
    local solo = screen.soloScreen
    solo:setVisible(true)
    for _, panel in ipairs(solo.panels) do
        if panel.data.mode == GameMode.SANDBOX:toString() then
            solo:onItemClick(panel, 0, 0)
            break
        end
    end
    assert(solo.selectedItem.data.mode == GameMode.SANDBOX:toString())
    solo:clickPlay()
    if screen.worldSelect:isVisible() then
        screen.worldSelect.listbox.selected = 1
        screen.worldSelect:clickNext()
    end
    local map = screen.mapSpawnSelect
    assert(map:isVisible())
    map.listbox.selected = 1
    map.textEntry:setText(phase == "new-a" and primary or other)
    map:clickNext()
    assert(screen.sandOptions:isVisible())
    screen.sandOptions.playButton:forceClick()
    SandboxVars.Zombies = 6
    assert(screen.charCreationProfession:isVisible())
    screen.charCreationProfession.playButton:forceClick()
    local character = screen.charCreationMain
    assert(character:isVisible())
    local dialog = openEditor(character)
    if phase == "new-a" then
        configure(dialog.npcSquadRows[1], "Discarded", "base:doctor")
        dialog.yes:forceClick()
        character.backButton:forceClick()
        screen.charCreationProfession.playButton:forceClick()
        dialog = openEditor(character)
        assert(dialog.npcSquadRows[1].name:getText() == "")
        configure(dialog.npcSquadRows[1], " Avery ", "base:doctor")
        configure(dialog.npcSquadRows[2], "Casey", "base:carpenter")
    else
        assert(dialog.npcSquadRows[1].name:getText() == "" and dialog.npcSquadRows[2].name:getText() == "")
        configure(dialog.npcSquadRows[2], "River", "base:fisherman")
    end
    dialog.yes:forceClick()
    dialog = openEditor(character)
    if phase == "new-a" then
        assert(dialog.npcSquadRows[1].name:getText() == "Avery")
        dialog.npcSquadRows[1].name:setText("Cancelled")
    end
    dialog.no:forceClick()
    character.forenameEntry:setText(phase == "new-a" and "Original" or "Other")
    log("CREATION_PASS " .. phase)
    character.playButton:forceClick()
end

local function loadPrimary(screen, successor)
    local load = screen.loadScreen
    load:setSaveGamesList()
    load:setVisible(true)
    for i, world in ipairs(load.listbox.items) do
        if world.item.saveName == primary then
            load.listbox.selected = i
            break
        end
    end
    assert(load.listbox.items[load.listbox.selected].item.saveName == primary)
    if not successor then
        load:clickPlay()
        return
    end
    load:showConfigPanel()
    load.configPanel.buttonNewPlayer:forceClick()
    local map = screen.mapSpawnSelect
    if map:isVisible() then
        map.listbox.selected = 1
        map:clickNext()
    end
    assert(screen.charCreationProfession:isVisible())
    screen.charCreationProfession.playButton:forceClick()
    local character = screen.charCreationMain
    assert(character:isVisible() and not character.npcSquadButton:isVisible())
    character.forenameEntry:setText("Successor")
    log("SUCCESSOR_CREATION_PASS")
    character.playButton:forceClick()
end

local phase
Events.OnFETick.Add(function()
    local screen = MainScreen.instance
    if started or not screen or screen.inGame or not screen.charCreationMain then return end
    started, phase = true, stage()
    if phase == "new-a" or phase == "new-b" then
        createWorldFromMenu(screen, phase)
    else
        loadPrimary(screen, phase == "successor")
    end
end)

Events.OnInitWorld.Add(function()
    phase = stage()
    if phase == "new-a" or phase == "new-b" or phase == "successor" then
        getWorld():setLuaPosX(spawnX)
        getWorld():setLuaPosY(spawnY)
        getWorld():setLuaPosZ(0)
    end
end)

Events.OnGameStart.Add(function()
    phase, ticks, travel = stage(), 0, nil
    if SurvivalGuide.instance and SurvivalGuide.instance:isVisible() then SurvivalGuide.instance:onClose() end
    getCore():setOptionPauseOnFocusloss(false)
    setGameSpeed(1)
end)

local function checkActor(record, name, job)
    assert(record and record.state == "alive" and record.name == name and record.professionId == job)
    local square = assert(getCell():getGridSquare(math.floor(record.x), math.floor(record.y), record.z))
    local objects, match = square:getMovingObjects(), nil
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        if instanceof(object, "IsoPlayer") and object:getModData().npcSquadId == record.id then
            assert(not match and not object:isDead())
            match = object
        end
    end
    assert(match and match:getDescriptor():getForename() == name)
    assert(tostring(match:getDescriptor():getCharacterProfession()) == job)
    return match
end

local function checkNoActor(record)
    assert(record.state == "dead" and not NPCSquad.isCompanionLoaded(record.id))
    local square = assert(getCell():getGridSquare(math.floor(record.x), math.floor(record.y), record.z))
    local objects = square:getMovingObjects()
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        assert(not instanceof(object, "IsoPlayer") or object:getModData().npcSquadId ~= record.id)
    end
end

local function kill(actor)
    actor:getBodyDamage():ReduceGeneralHealth(1000)
    actor:setHealth(0)
end

local function follow(actor, player)
    local context = {}
    function context:addOption(label, target, action, arg1, arg2)
        if label == getText("ContextMenu_NPCSquad_Follow") then action(target, arg1, arg2) end
    end
    ISWorldMenuElements.NPCSquad().createMenu({ player = player, object = actor, context = context })
end

Events.OnTickEvenPaused.Add(function()
    if not ticks then return end
    ticks = ticks + 1
    local faceRecruit = ticks == 100 and phase == "successor" and not travel
    if phase == "following" then
        if math.abs(follower:getX() - startX) + math.abs(follower:getY() - startY) > 0.25 then
            kill(assert(getSpecificPlayer(0)))
            phase, ticks = "player-death", 0
        else
            assert(ticks < 400, "The loaded follower must be walking before player death")
        end
        return
    elseif phase == "player-death" and ticks == 60 then
        stoppedX, stoppedY = follower:getX(), follower:getY()
    end
    if ticks < 150 and not faceRecruit then return end
    local player = assert(getSpecificPlayer(0))
    local store = ModData.getOrCreate("NPCSquad")
    local a, b, recruit = store.companions[first], store.companions[second], store.companions[third]
    if faceRecruit then
        local actor = checkActor(recruit, recruitedName(), recruitedProfession)
        player:faceLocation(actor:getX(), actor:getY())
        return
    end
    assert(getWorld():getWorld() == (phase == "new-b" and other or primary))

    if phase == "new-a" then
        local actorA = checkActor(a, "Avery", "base:doctor")
        local actorB = checkActor(b, "Casey", "base:carpenter")
        assert(actorA:getCurrentSquare() ~= actorB:getCurrentSquare())
        assert(actorA:DistToSquared(player) <= 4 and actorB:DistToSquared(player) <= 4)
        assert(store.squad.openingApplied and not NPCSquad.prepareOpening())
        assert(not recruit and store.nextCompanionId == 3)
        checkRoster(a, b)
        log("OPENING_PASS " .. getWorld():getWorld())
        recruitFromPanel()
        recruit = assert(store.companions[third])
        assert(store.nextCompanionId == 4 and recruit.order == "stay")
        checkRoster(a, b, recruit)
        local file = getFileWriter(recruitFile, true, false)
        file:write(recruit.name .. "\n")
        file:close()
        phase, ticks = "mixed-roster", 0
    elseif phase == "mixed-roster" then
        local actor = checkActor(recruit, recruitedName(), recruitedProfession)
        assert(actor:DistToSquared(player) <= 4)
        assert(actor:getCurrentSquare() ~= checkActor(a, "Avery", "base:doctor"):getCurrentSquare())
        assert(actor:getCurrentSquare() ~= checkActor(b, "Casey", "base:carpenter"):getCurrentSquare())
        print("[T06] MIXED_ROSTER_PASS opening=" .. first .. "," .. second .. " recruit=" .. third)
        leave("new-b")
    elseif phase == "new-b" then
        checkActor(a, "River", "base:fisherman")
        assert(not b and not recruit and store.nextCompanionId == 2 and NPCSquad.canCommand(player))
        checkRoster(a)
        log("WORLD_B_PASS " .. getWorld():getWorld())
        leave("reopen-a")
    elseif phase == "reopen-a" then
        checkActor(a, "Avery", "base:doctor")
        checkActor(b, "Casey", "base:carpenter")
        checkActor(recruit, recruitedName(), recruitedProfession)
        assert(store.nextCompanionId == 4)
        checkRoster(a, b, recruit)
        print("[T06] MIXED_RESTORE_PASS opening=" .. first .. "," .. second .. " recruit=" .. third)
        log("A02_PASS saved IDs restored")
        log("A06_PASS both left panels showed their own roster and the original roster was restored")
        kill(checkActor(a, "Avery", "base:doctor"))
        local unloaded = checkActor(b, "Casey", "base:carpenter")
        follow(unloaded, player)
        assert(b.order == "follow")
        -- Move the saved position outside the active chunks and detach the live entity.
        b.x, b.y = spawnX + 500.5, spawnY + 0.5
        assert(not getCell():getGridSquare(math.floor(b.x), math.floor(b.y), b.z))
        unloaded:removeFromWorld()
        unloaded:removeFromSquare()
        follower = checkActor(recruit, recruitedName(), recruitedProfession)
        follow(follower, player)
        assert(recruit.order == "follow")
        startX, startY = follower:getX(), follower:getY()
        player:teleportTo(10652.5, spawnY + 0.5, 0)
        phase, ticks = "following", 0
    elseif phase == "player-death" then
        assert(a.state == "dead" and b.state == "alive" and recruit.state == "alive" and player:isDead())
        assert(b.order == "stay" and recruit.order == "stay" and not NPCSquad.isCompanionLoaded(second))
        assert(math.abs(follower:getX() - stoppedX) < 0.05 and math.abs(follower:getY() - stoppedY) < 0.05)
        assert(not NPCSquad.canCommand(player) and store.squad.state == "active")
        checkRoster(a, b, recruit)
        log("PLAYER_DEATH_PASS")
        leave("successor")
    elseif phase == "successor" then
        assert(player:getDescriptor():getForename() == "Successor" and NPCSquad.canCommand(player))
        assert(a.state == "dead" and store.squad.state == "active" and store.nextCompanionId == 4)
        if not travel then
            checkNoActor(a)
            assert(b.state == "alive" and b.order == "stay" and recruit.order == "stay")
            assert(not NPCSquad.isCompanionLoaded(second))
            checkRoster(a, b, recruit)
            local actor = checkActor(recruit, recruitedName(), recruitedProfession)
            print("[T06] A01_RESTORE_PASS live=" .. third .. " archived=" .. first)
            local x, y = ISCoordConversion.ToScreen(actor:getX(), actor:getY(), actor:getZ())
            local zoom = getCore():getZoom(0)
            ISObjectClickHandler.doRClick(actor, math.floor(x / zoom), math.floor((y - 50) / zoom))
            local context = getPlayerContextMenu(0)
            local order = assert(context:getOptionFromName(getText("ContextMenu_NPCSquad_Follow")))
            assert(order.target == actor)
            order.onSelect(order.target, order.param1, order.param2)
            assert(recruit.order == "follow")
            local stay = assert(context:getOptionFromName(getText("ContextMenu_NPCSquad_Stay")))
            stay.onSelect(stay.target, stay.param1, stay.param2)
            assert(recruit.order == "stay")
            context:hideAndChildren()
            log("SUCCESSOR_COMMAND_PASS")
            homeX, homeY, homeZ = player:getX(), player:getY(), player:getZ()
            player:teleportTo(homeX + 500, homeY, homeZ)
            travel, ticks = "away", 0
        elseif travel == "away" then
            assert(not getCell():getGridSquare(math.floor(recruit.x), math.floor(recruit.y), recruit.z))
            assert(recruit.state == "alive" and store.squad.state == "active")
            assert(b.order == "stay")
            kill(checkActor(b, "Casey", "base:carpenter"))
            log("CHUNK_UNLOAD_PASS")
            player:teleportTo(homeX, homeY, homeZ)
            travel, ticks = "return", 0
        else
            assert(b.state == "dead" and recruit.order == "stay")
            kill(checkActor(recruit, recruitedName(), recruitedProfession))
            log("CHUNK_RETURN_PASS")
            phase, ticks = "last-death", 0
        end
    elseif phase == "last-death" then
        assert(not a and not b and not recruit and store.squad.state == "disbanded")
        assert(not NPCSquad.isCompanionLoaded(third))
        checkRoster()
        leave("disbanded")
    elseif phase == "disbanded" then
        assert(not a and not b and not recruit)
        checkRoster()
        assert(store.squad.state == "disbanded" and store.nextCompanionId == 4)
        assert(not NPCSquad.canCommand(player))
        log("A04_PASS successor, chunk reload, disbanded reread")
        log("A08_PASS loaded and unloaded followers stayed after death and reload")
        recruitFromPanel()
        local replacement = assert(store.companions[fourth])
        checkRoster(replacement)
        assert(store.nextCompanionId == 5 and store.squad.state == "active" and NPCSquad.canCommand(player))
        assert(not store.companions[first] and not store.companions[second] and not store.companions[third])
        log("A07_PASS cleared roster and recruited a new squad without reusing IDs")
        ticks = nil
        getCore():quitToDesktop()
    end
end)
