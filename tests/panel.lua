-- Install as a client script in a test mod requiring NPCSquad. Enable DebugScenario.ForceLaunch.
local player, panel, ticks, records, recruited
local first, second, third = "companion-1", "companion-2", "companion-3"

local function log(message)
    print("[T05] " .. message)
end

local function row(id)
    for _, item in ipairs(panel.roster.items) do
        if item.id == id then return item end
    end
end

local function checkRow(record, status, order)
    local item = assert(row(record.id))
    local list, lines = panel.roster, {}
    local drawText, drawBorder = list.drawText, list.drawRectBorder
    list.drawText = function(_, text) table.insert(lines, text) end
    list.drawRectBorder = function() end
    list:doDrawItem(-list:getYScroll(), item)
    list.drawText, list.drawRectBorder = drawText, drawBorder
    assert(lines[1] == record.name and lines[2] == panel.professionNames[record.professionId])
    assert(lines[3] == (order and getText(status) .. "  ·  " .. getText(order) or getText(status)))
end

local function chooseOccupation(id)
    panel.recruitButton:forceClick()
    local editor = assert(panel.traitDialog)
    local combo = editor.professions
    assert(combo:getOptionCount() == CharacterProfessionDefinition.getProfessions():size())
    for i = 1, combo:getOptionCount() do
        if combo:getOptionData(i) == id then
            combo.selected = i
            editor:changeProfession(combo)
            return editor
        end
    end
    error("Unknown test occupation " .. id)
end

local function actorFor(record)
    local square = assert(getCell():getGridSquare(math.floor(record.x), math.floor(record.y), record.z))
    local objects = square:getMovingObjects()
    for i = 0, objects:size() - 1 do
        local actor = objects:get(i)
        if instanceof(actor, "IsoPlayer") and actor:getModData().npcSquadId == record.id then return actor end
    end
    error("Missing companion " .. record.id)
end

Events.OnGameStart.Add(function()
    if SurvivalGuide.instance and SurvivalGuide.instance:isVisible() then SurvivalGuide.instance:onClose() end
    getCore():setOptionPauseOnFocusloss(false)
    setGameSpeed(1)
    player, panel, ticks = getSpecificPlayer(0), NPCSquad.panel, 0
    records = assert(NPCSquad.getCompanions())
end)

Events.OnTick.Add(function()
    if not ticks then return end
    ticks = ticks + 1
    local data = ModData.getOrCreate("NPCSquad")
    if ticks == 60 then
        assert(panel and panel:isVisible() and panel:getX() < getCore():getScreenWidth() / 2)
        assert(panel.roster:size() == 0 and panel.empty:isVisible() and panel.recruitButton:isEnabled())
        chooseOccupation("base:carpenter").yes:forceClick()
        assert(records[first] and data.squad.state == "active")
        log("EMPTY_START_RECRUIT_PASS")
    elseif ticks == 120 then
        assert(panel.roster:size() == 1 and not panel.empty:isVisible())
        checkRow(records[first], "UI_NPCSquad_Alive", "ContextMenu_NPCSquad_Stay")
        log("FIRST_ROW_PASS")

        chooseOccupation("base:doctor").yes:forceClick()
        recruited = assert(records[second])
        assert(recruited.professionId == "base:doctor" and data.nextCompanionId == 3)
        assert(panel.roster:size() == 2 and row(second).item == recruited)
        assert(panel.feedback:getName() == getText("UI_NPCSquad_Recruited"))
    elseif ticks == 160 then
        local actor = actorFor(recruited)
        assert(tostring(actor:getDescriptor():getCharacterProfession()) == "base:doctor")
        assert(actor:getDescriptor():getForename() == recruited.name and actor:DistToSquared(player) <= 4)
        checkRow(recruited, "UI_NPCSquad_Alive", "ContextMenu_NPCSquad_Stay")
        log("RECRUIT_PASS profession=base:doctor id=" .. recruited.id)

        local tiles, origin = {}, player:getCurrentSquare()
        for i = 0, 7 do
            local square = origin:getAdjacentSquare(IsoDirections.fromIndex(i))
            if square then
                local objects = square:getMovingObjects()
                assert(not objects:contains(player))
                objects:add(player)
                table.insert(tiles, objects)
            end
        end
        chooseOccupation("base:doctor").yes:forceClick()
        for _, objects in ipairs(tiles) do objects:remove(player) end
        assert(panel.feedback:getName() == getText("UI_NPCSquad_NoSquare"))
        assert(not records[third] and data.nextCompanionId == 3 and panel.roster:size() == 2)
        log("BLOCKED_PASS count=2 nextId=3")

        chooseOccupation("base:fisherman").yes:forceClick()
        assert(records[third] and records[third].professionId == "base:fisherman")
        assert(panel.roster:size() == 3 and data.nextCompanionId == 4)
        log("RETRY_PASS id=" .. third)

        local menu = ISWorldMenuElements.NPCSquad()
        local context = {}
        function context:addOption(label, target, action, arg1, arg2)
            if label == getText("ContextMenu_NPCSquad_Follow") then action(target, arg1, arg2) end
        end
        menu.createMenu({ player = player, object = actor, context = context })
        checkRow(recruited, "UI_NPCSquad_Alive", "ContextMenu_NPCSquad_Follow")
        actor:removeFromWorld()
        actor:removeFromSquare()
        checkRow(recruited, "UI_NPCSquad_Unloaded", "ContextMenu_NPCSquad_Follow")
    elseif ticks == 220 then
        local actor = actorFor(recruited)
        actor:getBodyDamage():ReduceGeneralHealth(1000)
        actor:setHealth(0)
    elseif ticks == 270 then
        assert(recruited.state == "dead" and data.squad.state == "active")
        checkRow(recruited, "UI_NPCSquad_Dead")
        log("STATUS_PASS follow, unloaded, dead")
        save(true)
        log("A05_PASS world=" .. getWorld():getWorld())
    elseif ticks == 310 then
        ticks = nil
        getCore():quitToDesktop()
    end
end)

debugScenarios = debugScenarios or {}
debugScenarios.NPCSquadT05 = {
    name = "NPC Squad T05",
    forceLaunch = true,
    startLoc = { x = 10656, y = 10635, z = 0 },
    setSandbox = function()
        getWorld():setGameMode(GameMode.SANDBOX)
        ActiveMods.getById("currentGame"):copyFrom(ActiveMods.getById("default"))
        SandboxVars.Zombies = 6
        SandboxVars.CharacterFreePoints = 20
    end,
}
