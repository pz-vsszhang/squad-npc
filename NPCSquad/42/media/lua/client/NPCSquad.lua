NPCSquad = {}

local worldData
local newWorld = false

local function hasEntries(entries)
    for _ in pairs(entries) do
        return true
    end
    return false
end

local function hasLivingCompanion(companions)
    for _, companion in pairs(companions) do
        if companion.state == "alive" then
            return true
        end
    end
    return false
end

local function availableCompanionId()
    local serial = worldData.nextCompanionId
    local id = "companion-" .. serial
    while worldData.companions[id] or worldData.squad.openingPending[id] do
        serial = serial + 1
        id = "companion-" .. serial
    end
    return id, serial + 1
end

local function registerCompanion(id, profile, x, y, z)
    local companion = {
        id = id, name = profile.name, professionId = profile.professionId, traitIds = profile.traitIds,
        state = "alive", order = "stay", x = x, y = y, z = z,
    }
    worldData.companions[id] = companion
    worldData.squad.state = "active"
    return companion
end

local function clearWorldData()
    worldData = nil
    newWorld = false
end

local function disband(data)
    data.companions = {}
    data.squad.state = "disbanded"
    data.squad.openingPending = {}
    data.squad.openingApplied = true
end

local function initializeWorldData(isNewGame)
    if isClient() or isServer() then
        clearWorldData()
        return
    end

    local data = ModData.getOrCreate("NPCSquad")
    local version = data.schemaVersion
    if version == nil or version == 1 then
        data.companions = data.companions or {}
        data.squad = { openingApplied = hasEntries(data.companions), openingPending = {} }
        if hasLivingCompanion(data.companions) then
            data.squad.state = "active"
        elseif data.squad.openingApplied then
            data.squad.state = "disbanded"
        end
        data.nextCompanionId = 1
        for id in pairs(data.companions) do
            local serial = type(id) == "string" and tonumber(id:match("^companion%-(%d+)$"))
            if serial and serial >= data.nextCompanionId then data.nextCompanionId = serial + 1 end
        end
    elseif version ~= 2 and version ~= 3 then
        clearWorldData()
        print("[NPC Squad] Unsupported world data schema " .. tostring(version))
        return
    end

    if version ~= 3 then
        if data.squad.state == "disbanded" then disband(data) end
        data.schemaVersion = 3
    end
    if worldData ~= data then
        newWorld = isNewGame == true
        -- A follow target belongs to the previous session; no live binding survives a reload.
        for _, companion in pairs(data.companions) do
            if companion.state == "alive" and companion.order == "follow" then
                companion.order = "stay"
            end
        end
    end
    worldData = data
    print("[NPC Squad] World data ready (schema 3)")
end

-- Supply a nonempty array of profiles on the first call. Later calls can read the pending roster.
function NPCSquad.prepareOpening(profiles)
    if not worldData then
        return nil, "world_unavailable"
    end

    local squad = worldData.squad
    if squad.state == "disbanded" or squad.openingApplied then
        return nil, "opening_closed"
    end
    if hasEntries(squad.openingPending) then
        return squad.openingPending
    end
    if not newWorld then
        return nil, "not_new_world"
    end
    if type(profiles) ~= "table" or #profiles == 0 then
        return nil, "invalid_profiles"
    end

    local count, profileCount = #profiles, 0
    for index, profile in pairs(profiles) do
        if type(index) ~= "number" or index < 1 or index > count or index % 1 ~= 0
            or type(profile) ~= "table" or type(profile.name) ~= "string" or profile.name == ""
            or type(profile.professionId) ~= "string" or profile.professionId == ""
            or (profile.traitIds ~= nil and type(profile.traitIds) ~= "table") then
            return nil, "invalid_profiles"
        end
        profileCount = profileCount + 1
    end
    if profileCount ~= count then
        return nil, "invalid_profiles"
    end

    for _, profile in ipairs(profiles) do
        local id, nextId = availableCompanionId()
        local traitIds
        if profile.traitIds then
            traitIds = {}
            for index, trait in pairs(profile.traitIds) do traitIds[index] = trait end
        end
        squad.openingPending[id] = { name = profile.name, professionId = profile.professionId, traitIds = traitIds }
        worldData.nextCompanionId = nextId
    end
    return squad.openingPending
end

local function finishOpening(squad, id)
    squad.openingPending[id] = nil
    squad.openingApplied = not hasEntries(squad.openingPending)
end

function NPCSquad.rejectOpeningSpawn(id)
    local squad = worldData and worldData.squad
    if not squad or not squad.openingPending[id] then return false end
    finishOpening(squad, id)
    return true
end

-- Confirm only after the entity has spawned. A retry leaves an existing record intact.
function NPCSquad.confirmOpeningSpawn(id, x, y, z)
    if not worldData then
        return nil, "world_unavailable"
    end
    if worldData.companions[id] then
        return worldData.companions[id]
    end

    local squad = worldData.squad
    local profile = squad.openingPending[id]
    if squad.state == "disbanded" or not profile then
        return nil, "opening_not_pending"
    end
    if (x ~= nil or y ~= nil or z ~= nil) and (type(x) ~= "number" or type(y) ~= "number"
        or type(z) ~= "number" or x - x ~= 0 or y - y ~= 0 or z % 1 ~= 0) then
        return nil, "invalid_position"
    end

    local companion = registerCompanion(id, profile, x, y, z)
    finishOpening(squad, id)
    return companion
end

function NPCSquad.canRecruit(player)
    return worldData ~= nil and player ~= nil and player == getSpecificPlayer(0) and not player:isDead()
end

function NPCSquad.canCommand(player)
    return NPCSquad.canRecruit(player) and worldData.squad.state == "active"
end

-- Spawning is synchronous. A failure leaves the roster, state and next ID intact.
function NPCSquad.recruitCompanion(player, professionId, spawn, traitIds)
    if not NPCSquad.canRecruit(player) then return nil, "unavailable" end
    local id, nextId = availableCompanionId()
    local name, x, y, z, snapshot = spawn(id)
    if not name then return nil, "spawn_failed" end

    local companion = registerCompanion(id, { name = name, professionId = professionId, traitIds = traitIds }, x, y, z)
    companion.snapshot = snapshot
    worldData.nextCompanionId = nextId
    return companion
end

function NPCSquad.getCompanions()
    return worldData and worldData.companions
end

function NPCSquad.confirmDeath(id)
    local companion = worldData and worldData.companions[id]
    if not companion then
        return false
    end
    if companion.state == "alive" then
        companion.state = "dead"
        if not hasLivingCompanion(worldData.companions) then
            disband(worldData)
        end
    end
    return companion.state == "dead"
end

Events.OnInitGlobalModData.Add(initializeWorldData)
Events.OnMainMenuEnter.Add(clearWorldData)
