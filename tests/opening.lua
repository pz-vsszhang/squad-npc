-- Install as a client script in a test mod requiring NPCSquad, with a fresh debug cache.
local primary, other = "NPC_Squad_T04_A", "NPC_Squad_T04_B"
local first, second, third, fourth = "companion-1", "companion-2", "companion-3", "companion-4"
local spawnX, spawnY = 10656, 10635
local stageFile = "npc-squad-t04-stage.txt"
local recruitFile = "npc-squad-t06-recruit.txt"
local progressFile = "npc-squad-t10-progress.txt"
local recruitedProfession = "base:mechanics"
local selectedTraits = { "base:handy", "base:smoker" }
local budgetSamples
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

local function selectData(combo, id)
    for i = 1, combo:getOptionCount() do
        if combo:getOptionData(i) == id then
            combo.selected = i
            if combo.onChange then combo.onChange(combo.target, combo) end
            return
        end
    end
    error("Missing option " .. id)
end

local function addTrait(editor, id)
    selectData(editor.available, id)
    editor.addButton:forceClick()
end

local function findDefinition(list, id)
    for i = 0, list:size() - 1 do
        local definition = list:get(i)
        if tostring(definition:getType()) == id then return definition end
    end
    error("Missing definition " .. id)
end

local function checkProfileInput(editor)
    local profession = findDefinition(CharacterProfessionDefinition.getProfessions(), recruitedProfession)
    assert(editor.chosen:size() == 1 and editor.chosen.items[1].item.granted)
    assert(editor.chosen.items[1].item.item:getType() == profession:getGrantedTraits():get(0))
    addTrait(editor, selectedTraits[1])
    addTrait(editor, selectedTraits[1])
    local trait = findDefinition(CharacterTraitDefinition.getTraits(), selectedTraits[1])
    assert(editor.feedback:getName() == getText("UI_NPCSquad_DuplicateTrait", trait:getLabel()))
    assert(#editor.traitIds == 1)
    addTrait(editor, "base:conspicuous")
    addTrait(editor, "base:inconspicuous")
    local conflict = findDefinition(CharacterTraitDefinition.getTraits(), "base:inconspicuous")
    assert(editor.feedback:getName() == getText("UI_NPCSquad_TraitConflict", conflict:getLabel(),
        findDefinition(CharacterTraitDefinition.getTraits(), "base:conspicuous"):getLabel()))
    assert(#editor.traitIds == 2)
    editor.chosen.selected = 3
    editor.removeButton:forceClick()
    addTrait(editor, selectedTraits[2])
    assert(#editor.traitIds == 2 and editor.yes:isEnabled())
end

local function checkBudgets(editor, vanilla)
    local originalTraits = editor.traitIds
    local extra = SandboxVars.CharacterFreePoints
    local option = getSandboxOptions():getOptionByName("NegativeTraitsPenalty")
    local previous = option:getValue()
    local cases = {
        { 0, 1, {}, -4 },
        { 0, 1, { "base:conspicuous" }, 0 },
        { 0, 1, { "base:conspicuous", "base:smoker" }, 3 },
        { 4, 1, { "base:handy" }, -8 },
        { 4, 1, {}, 0 },
        { 4, 1, { "base:smoker" }, 3 },
        { 4, 4, { "base:conspicuous", "base:smoker" }, 6 },
    }
    for i, case in ipairs(cases) do
        SandboxVars.CharacterFreePoints = case[1]
        option:setValue(case[2])
        editor.traitIds = case[3]
        local expected
        if vanilla then
            vanilla:resetBuild()
            local profession = findDefinition(CharacterProfessionDefinition.getProfessions(), recruitedProfession)
            vanilla:onSelectProf(profession)
            for _, id in ipairs(case[3]) do
                vanilla:addTrait(findDefinition(CharacterTraitDefinition.getTraits(), id))
            end
            expected = vanilla:PointToSpend()
            assert(expected == case[4])
            budgetSamples[i] = expected
        else
            expected = budgetSamples[i]
        end
        editor:refresh()
        assert(editor.points:getName() == getText("UI_NPCSquad_TraitPoints", tostring(expected)))
        assert(editor.yes:isEnabled() == (expected >= 0))
        if expected < 0 then assert(editor.feedback:getName() == getText("UI_NPCSquad_PointsShort")) end
    end
    SandboxVars.CharacterFreePoints = extra
    option:setValue(previous)
    editor.traitIds = originalTraits
    editor:refresh()
end

local function recruitFromPanel(checkInput)
    local panel = assert(NPCSquad.panel)
    panel.recruitButton:forceClick()
    local editor = assert(panel.traitDialog)
    if checkInput then
        selectData(editor.professions, "base:unemployed")
        addTrait(editor, "base:mechanics")
    end
    selectData(editor.professions, recruitedProfession)
    if checkInput then
        assert(#editor.traitIds == 0 and editor.feedback:getName() ==
            getText("UI_NPCSquad_TraitsRemoved", findDefinition(CharacterTraitDefinition.getTraits(), "base:mechanics"):getLabel()))
        checkBudgets(editor)
        checkProfileInput(editor)
        print("[A10] RECRUIT_EDITOR_PASS default/extra/penalty budget and invalid choices")
    else
        for _, id in ipairs(selectedTraits) do addTrait(editor, id) end
    end
    editor.yes:forceClick()
    assert(panel.feedback:getName() == getText("UI_NPCSquad_Recruited"))
end

local function openEditor(screen)
    assert(screen.npcSquadButton:isVisible())
    screen.npcSquadButton:forceClick()
    return assert(screen.npcSquadDialog)
end

local function configure(row, name, job)
    row.name:setText(name)
    selectData(row.profession, job)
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
    getSandboxOptions():getOptionByName("CharacterFreePoints"):setValue(20)
    SandboxVars.CharacterFreePoints = 20
    assert(screen.charCreationProfession:isVisible())
    local vanilla = screen.charCreationProfession
    if phase == "new-a" then
        vanilla:onSelectProf(findDefinition(CharacterProfessionDefinition.getProfessions(), recruitedProfession))
        for _, id in ipairs(selectedTraits) do
            vanilla:addTrait(findDefinition(CharacterTraitDefinition.getTraits(), id))
        end
    end
    vanilla.playButton:forceClick()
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
        local row = dialog.npcSquadRows[1]
        configure(row, " Avery ", "base:unemployed")
        row.traitsButton:forceClick()
        addTrait(assert(dialog.traitDialog), "base:mechanics")
        dialog.traitDialog.yes:forceClick()
        selectData(row.profession, recruitedProfession)
        assert(#row.traitIds == 0 and row.status:getName():find(getText("UI_NPCSquad_TraitsRemoved",
            findDefinition(CharacterTraitDefinition.getTraits(), "base:mechanics"):getLabel()), 1, true))
        row.traitsButton:forceClick()
        local editor = assert(dialog.traitDialog)
        budgetSamples = {}
        checkBudgets(editor, vanilla)
        vanilla:resetBuild()
        vanilla:onSelectProf(findDefinition(CharacterProfessionDefinition.getProfessions(), recruitedProfession))
        for _, id in ipairs(selectedTraits) do
            vanilla:addTrait(findDefinition(CharacterTraitDefinition.getTraits(), id))
        end
        checkProfileInput(editor)
        editor.yes:forceClick()
        assert(not dialog.traitDialog and row.traitIds[2] == selectedTraits[2])
        print("[A10] OPENING_EDITOR_PASS default/extra/penalty budget and invalid choices")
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

local function effects(actor)
    local values = {
        weight = math.floor(actor:getNutrition():getWeight() * 10 + 0.5),
    }
    local xp = actor:getXp()
    for i = 0, PerkFactory.PerkList:size() - 1 do
        local perk = PerkFactory.PerkList:get(i)
        local id = perk:getId()
        values["level:" .. id] = actor:getPerkLevel(perk)
        values["boost:" .. id] = xp:getPerkBoost(perk)
        values["xp:" .. id] = xp:getXP(perk)
    end
    local definitions = CharacterTraitDefinition.getTraits()
    for i = 0, definitions:size() - 1 do
        local trait = definitions:get(i):getType()
        if actor:hasTrait(trait) then values["trait:" .. tostring(trait)] = true end
    end
    local recipes = actor:getKnownRecipes()
    for i = 0, recipes:size() - 1 do
        local id = "recipe:" .. recipes:get(i)
        values[id] = (values[id] or 0) + 1
    end
    return values
end

local function compareEffects(expected, actor)
    local actual = effects(actor)
    for key, value in pairs(expected) do
        assert(actual[key] == value, key .. " expected " .. tostring(value) .. " got " .. tostring(actual[key]))
    end
    for key in pairs(actual) do assert(expected[key] ~= nil, "Unexpected " .. key) end
end

local function writeProgress(values)
    local file = getFileWriter(progressFile, true, false)
    for key, value in pairs(values) do file:write(key .. "\t" .. tostring(value) .. "\n") end
    file:close()
end

local function readProgress()
    local file = assert(getFileReader(progressFile, false))
    local values = {}
    local line = file:readLine()
    while line do
        local key, value = line:match("^([^\t]+)\t(.+)$")
        values[key] = value == "true" or assert(tonumber(value))
        line = file:readLine()
    end
    file:close()
    return values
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
        local actorA = checkActor(a, "Avery", recruitedProfession)
        local actorB = checkActor(b, "Casey", "base:carpenter")
        assert(actorA:getCurrentSquare() ~= actorB:getCurrentSquare())
        assert(actorA:DistToSquared(player) <= 4 and actorB:DistToSquared(player) <= 4)
        assert(store.squad.openingApplied and not NPCSquad.prepareOpening())
        assert(not recruit and store.nextCompanionId == 3)
        checkRoster(a, b)
        log("OPENING_PASS " .. getWorld():getWorld())
        assert(a.traitIds[1] == selectedTraits[1] and a.traitIds[2] == selectedTraits[2])
        assert(player:getPerkLevel(Perks.Mechanics) == 4 and player:getKnownRecipes():contains("Advanced Mechanics"))
        compareEffects(effects(player), actorA)
        local invalid, reason = NPCSquad.recruitNearby(player, recruitedProfession, { selectedTraits[1], selectedTraits[1] })
        assert(not invalid and reason == "duplicate_trait" and store.nextCompanionId == 3 and not store.companions[third])
        local profile = require "NPCSquadProfile"
        local initialize = profile.initialize
        local rejectedActor
        profile.initialize = function(actor)
            rejectedActor = actor
            return false
        end
        local failed, failure = NPCSquad.recruitNearby(player, recruitedProfession, selectedTraits)
        profile.initialize = initialize
        assert(not failed and failure == "spawn_failed" and rejectedActor and store.nextCompanionId == 3)
        assert(not store.companions[third] and not getCell():getObjectList():contains(rejectedActor)
            and not getCell():getAddList():contains(rejectedActor))
        print("[A10] REJECTED_INITIALIZATION_PASS roster and ID intact")
        recruitFromPanel(true)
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
        assert(recruit.traitIds[1] == selectedTraits[1] and recruit.traitIds[2] == selectedTraits[2])
        compareEffects(effects(player), actor)
        print("[A09] VANILLA_EFFECTS_PASS start and recruit, perks/XP/boosts/granted/selected traits/recipes/weight")
        actor:setPerkLevelDebug(Perks.Mechanics, 5)
        actor:getXp():setXPToLevel(Perks.Mechanics, 5)
        actor:getXp():AddXP(Perks.Mechanics, 17, false, false, false, false)
        actor:getKnownRecipes():remove("Advanced Mechanics")
        local progress = effects(actor)
        assert(progress["level:Mechanics"] == 5 and not progress["recipe:Advanced Mechanics"])
        assert(actor:getXp():getXP(Perks.Mechanics) > Perks.Mechanics:getTotalXpForLevel(5))
        writeProgress(progress)
        assert(actor:getCurrentSquare() ~= checkActor(a, "Avery", recruitedProfession):getCurrentSquare())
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
        checkActor(a, "Avery", recruitedProfession)
        checkActor(b, "Casey", "base:carpenter")
        compareEffects(readProgress(), checkActor(recruit, recruitedName(), recruitedProfession))
        assert(recruit.traitIds[1] == selectedTraits[1] and recruit.traitIds[2] == selectedTraits[2])
        print("[A10] SAVE_RELOAD_EFFECTS_PASS exact progressed XP and removed recipe")
        assert(store.nextCompanionId == 4)
        checkRoster(a, b, recruit)
        print("[T06] MIXED_RESTORE_PASS opening=" .. first .. "," .. second .. " recruit=" .. third)
        log("A02_PASS saved IDs restored")
        log("A06_PASS both left panels showed their own roster and the original roster was restored")
        kill(checkActor(a, "Avery", recruitedProfession))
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
            local actor = checkActor(recruit, recruitedName(), recruitedProfession)
            compareEffects(readProgress(), actor)
            print("[A10] CHUNK_RECOVERY_EFFECTS_PASS")
            kill(actor)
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
