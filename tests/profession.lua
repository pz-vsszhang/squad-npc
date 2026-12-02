-- Install as a client script in a test mod requiring NPCSquad. Enable DebugScenario.ForceLaunch.
local professionId = "base:mechanics"
local chosenTraits = { "base:handy", "base:smoker" }
local profession, traits, female
local ticks

local function findDefinition(definitions, id)
    for i = 0, definitions:size() - 1 do
        local definition = definitions:get(i)
        if tostring(definition:getType()) == id then return definition end
    end
    error("Unknown vanilla definition: " .. id)
end

local function log(message)
    print("[T09] " .. message)
end

local function makeDescriptor(name, withSkills)
    local desc = SurvivorFactory.CreateSurvivor()
    desc:setForename(name)
    desc:setFemale(female)
    desc:setCharacterProfession(profession:getType())
    if withSkills then desc:setProfessionSkills(profession) end
    return desc
end

Events.OnInitWorld.Add(function()
    profession = findDefinition(CharacterProfessionDefinition.getProfessions(), professionId)
    local definitions = CharacterTraitDefinition.getTraits()
    traits = ArrayList.new(profession:getGrantedTraits())
    for _, id in ipairs(chosenTraits) do traits:add(findDefinition(definitions, id):getType()) end
    female = true
    getWorld():setLuaPlayerDesc(makeDescriptor("Vanilla reference", true))
    getWorld():getLuaTraits():clear()
    for i = 0, traits:size() - 1 do getWorld():addLuaTrait(traits:get(i)) end
end)

local function makeActor(player, withSkills)
    local actor = IsoPlayer.new(getCell(), makeDescriptor("NPC probe", withSkills),
        math.floor(player:getX()), math.floor(player:getY()), player:getZ())
    IsoPlayer.setInstance(player)
    actor:setNpc(true)
    return actor
end

local function applyStartingEffects(actor)
    actor:applyTraits(traits)
    actor:applyProfessionRecipes()
    actor:applyCharacterTraitsRecipes()
    getScriptManager():checkAutoLearn(actor)
    getScriptManager():checkMetaRecipes(actor)
end

local function snapshot(actor)
    local values = {
        profession = tostring(actor:getDescriptor():getCharacterProfession()),
        weight = math.floor(actor:getNutrition():getWeight() * 10 + 0.5),
    }
    local xp = actor:getXp()
    for i = 0, PerkFactory.PerkList:size() - 1 do
        local perk = PerkFactory.PerkList:get(i)
        local key = tostring(perk:getId())
        values["level:" .. key] = actor:getPerkLevel(perk)
        values["boost:" .. key] = xp:getPerkBoost(perk)
        values["xp:" .. key] = xp:getXP(perk)
    end
    local definitions = CharacterTraitDefinition.getTraits()
    for i = 0, definitions:size() - 1 do
        local trait = definitions:get(i):getType()
        if actor:hasTrait(trait) then values["trait:" .. tostring(trait)] = true end
    end
    local recipes = actor:getKnownRecipes()
    for i = 0, recipes:size() - 1 do
        local key = "recipe:" .. recipes:get(i)
        values[key] = (values[key] or 0) + 1
    end
    return values
end

local function compare(expected, actual)
    for key, value in pairs(expected) do
        assert(actual[key] == value, key .. " expected " .. tostring(value) .. " got " .. tostring(actual[key]))
    end
    for key in pairs(actual) do assert(expected[key] ~= nil, "Unexpected " .. key) end
end

Events.OnGameStart.Add(function()
    if SurvivalGuide.instance and SurvivalGuide.instance:isVisible() then SurvivalGuide.instance:onClose() end
    getCore():setOptionPauseOnFocusloss(false)
    setGameSpeed(1)
    ticks = 0
end)

Events.OnTick.Add(function()
    if not ticks then return end
    ticks = ticks + 1
    if ticks == 20 then
        local player = assert(getSpecificPlayer(0))
        local expected = snapshot(player)
        assert(expected.profession == professionId and player:getPerkLevel(Perks.Mechanics) == 4)
        assert(player:hasTrait(profession:getGrantedTraits():get(0)) and player:hasTrait(traits:get(traits:size() - 1)))
        assert(player:getKnownRecipes():contains("Advanced Mechanics"))
        local bare = makeActor(player, false)
        assert(bare:getPerkLevel(Perks.Mechanics) < player:getPerkLevel(Perks.Mechanics))
        bare:removeFromWorld()
        bare:removeFromSquare()
        log("DESCRIPTOR_ONLY_GAP")

        local actor = makeActor(player, true)
        applyStartingEffects(actor)
        compare(expected, snapshot(actor))
        log("INITIALIZATION_PASS mechanics=" .. actor:getPerkLevel(Perks.Mechanics)
            .. " boost=" .. actor:getXp():getPerkBoost(Perks.Mechanics)
            .. " recipes=" .. actor:getKnownRecipes():size())

        local xp = actor:getXp()
        local initialXP = xp:getXP(Perks.Mechanics)
        xp:AddXP(Perks.Mechanics, 17)
        assert(xp:getXP(Perks.Mechanics) == initialXP)
        log("NPC_SHORT_ADD_XP_HAS_NO_EFFECT")
        actor:setPerkLevelDebug(Perks.Mechanics, 5)
        xp:setXPToLevel(Perks.Mechanics, 5)
        assert(actor:getPerkLevel(Perks.Mechanics) == 5 and xp:getXP(Perks.Mechanics) > initialXP)
        local progress = snapshot(actor)
        local path = getAbsoluteSaveFolderName("Sandbox/" .. getWorld():getWorld()) .. "/npc-squad-t09.bin"
        actor:save(path)
        actor:removeFromWorld()
        actor:removeFromSquare()

        local restored = makeActor(player, false)
        restored:load(path)
        IsoPlayer.setInstance(player)
        restored:setNpc(true)
        compare(progress, snapshot(restored))
        log("RESTORE_PASS preservedXP=" .. restored:getXp():getXP(Perks.Mechanics))
        applyStartingEffects(restored)
        assert(restored:getPerkLevel(Perks.Mechanics) ~= progress["level:" .. Perks.Mechanics:getId()]
            or restored:getKnownRecipes():size() ~= actor:getKnownRecipes():size())
        log("REAPPLY_CHANGES_STATE")
        restored:removeFromWorld()
        restored:removeFromSquare()
        log("T09_PASS world=" .. getWorld():getWorld())
        getCore():quitToDesktop()
    end
end)

debugScenarios = debugScenarios or {}
debugScenarios.NPCSquadT09 = {
    name = "NPC Squad T09",
    forceLaunch = true,
    startLoc = { x = 10656, y = 10635, z = 0 },
    setSandbox = function()
        getWorld():setGameMode(GameMode.SANDBOX)
        ActiveMods.getById("currentGame"):copyFrom(ActiveMods.getById("default"))
        SandboxVars.Zombies = 6
        SandboxVars.CharacterFreePoints = 20
    end,
}
