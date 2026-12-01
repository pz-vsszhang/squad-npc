-- Install as a client script in a test mod requiring NPCSquad, with a fresh debug cache.
local primary, other = "NPC_Squad_T04_A", "NPC_Squad_T04_B"
local first, second = "companion-1", "companion-2"
local spawnX, spawnY = 10656, 10635
local stageFile = "npc-squad-t04-stage.txt"
local started, ticks, travel, homeX, homeY, homeZ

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

local function kill(actor)
    actor:getBodyDamage():ReduceGeneralHealth(1000)
    actor:setHealth(0)
end

Events.OnTickEvenPaused.Add(function()
    if not ticks then return end
    ticks = ticks + 1
    if ticks < 150 then return end
    local player = assert(getSpecificPlayer(0))
    local store = ModData.getOrCreate("NPCSquad")
    local a, b = store.companions[first], store.companions[second]
    assert(getWorld():getWorld() == (phase == "new-b" and other or primary))

    if phase == "new-a" then
        local actorA = checkActor(a, "Avery", "base:doctor")
        local actorB = checkActor(b, "Casey", "base:carpenter")
        assert(actorA:getCurrentSquare() ~= actorB:getCurrentSquare())
        assert(actorA:DistToSquared(player) <= 4 and actorB:DistToSquared(player) <= 4)
        assert(store.squad.openingApplied and not NPCSquad.prepareOpening())
        log("OPENING_PASS " .. getWorld():getWorld())
        leave("new-b")
    elseif phase == "new-b" then
        checkActor(a, "River", "base:fisherman")
        assert(not b and store.nextCompanionId == 2 and NPCSquad.canCommand(player))
        log("WORLD_B_PASS " .. getWorld():getWorld())
        leave("reopen-a")
    elseif phase == "reopen-a" then
        checkActor(a, "Avery", "base:doctor")
        checkActor(b, "Casey", "base:carpenter")
        log("A02_PASS saved IDs restored")
        log("A06_PASS isolated rosters in both worlds and restored original")
        kill(checkActor(b, "Casey", "base:carpenter"))
        kill(player)
        phase = "player-death"
        ticks = 0
    elseif phase == "player-death" then
        assert(b.state == "dead" and a.state == "alive" and player:isDead())
        assert(not NPCSquad.canCommand(player) and store.squad.state == "active")
        log("PLAYER_DEATH_PASS")
        leave("successor")
    elseif phase == "successor" then
        assert(player:getDescriptor():getForename() == "Successor" and NPCSquad.canCommand(player))
        assert(b.state == "dead" and store.squad.state == "active")
        if not travel then
            local actor = checkActor(a, "Avery", "base:doctor")
            local x, y = ISCoordConversion.ToScreen(actor:getX(), actor:getY(), actor:getZ())
            local zoom = getCore():getZoom(0)
            ISObjectClickHandler.doRClick(actor, math.floor(x / zoom), math.floor((y - 50) / zoom))
            local context = getPlayerContextMenu(0)
            local order = assert(context:getOptionFromName(getText("ContextMenu_NPCSquad_Follow")))
            assert(order.target == actor)
            order.onSelect(order.target, order.param1, order.param2)
            assert(a.order == "follow")
            context:hideAndChildren()
            local stayMenu = ISWorldMenuElements.NPCSquad()
            stayMenu.createMenu({ player = player, object = actor, context = context })
            local stay = assert(context:getOptionFromName(getText("ContextMenu_NPCSquad_Stay")))
            stay.onSelect(stay.target, stay.param1, stay.param2)
            assert(a.order == "stay")
            log("SUCCESSOR_COMMAND_PASS")
            homeX, homeY, homeZ = player:getX(), player:getY(), player:getZ()
            player:teleportTo(homeX + 500, homeY, homeZ)
            travel, ticks = "away", 0
        elseif travel == "away" then
            assert(not getCell():getGridSquare(math.floor(a.x), math.floor(a.y), a.z))
            assert(a.state == "alive" and store.squad.state == "active")
            log("CHUNK_UNLOAD_PASS")
            player:teleportTo(homeX, homeY, homeZ)
            travel, ticks = "return", 0
        else
            kill(checkActor(a, "Avery", "base:doctor"))
            log("CHUNK_RETURN_PASS")
            phase, ticks = "last-death", 0
        end
    elseif phase == "last-death" then
        assert(a.state == "dead" and b.state == "dead" and store.squad.state == "disbanded")
        leave("disbanded")
    elseif phase == "disbanded" then
        assert(a.state == "dead" and b.state == "dead" and store.squad.state == "disbanded")
        assert(not NPCSquad.canCommand(player))
        log("A04_PASS successor, chunk reload, disbanded reread")
        ticks = nil
        getCore():quitToDesktop()
    end
end)
