local onWorldInit, onMainMenu
local currentData, player
local multiplayer = false

local function empty(entries)
    for _ in pairs(entries) do
        return false
    end
    return true
end

local function copy(value)
    if type(value) ~= "table" then
        return value
    end
    local result = {}
    for key, item in pairs(value) do
        result[key] = copy(item)
    end
    return result
end

local saves = {}
local store = NPCSquadTestStore or {
    load = function(name) return copy(saves[name] or {}) end,
    save = function(name, data) saves[name] = copy(data) end,
}

Events = {
    OnInitGlobalModData = { Add = function(callback) onWorldInit = callback end },
    OnMainMenuEnter = { Add = function(callback) onMainMenu = callback end },
}
ModData = { getOrCreate = function(key)
    assert(key == "NPCSquad")
    return currentData
end }
function isClient() return multiplayer end
function isServer() return false end
function getSpecificPlayer(index)
    assert(index == 0)
    return player
end

dofile("NPCSquad/42/media/lua/client/NPCSquad.lua")

local function enter(name, isNew)
    onMainMenu()
    currentData = store.load(name)
    onWorldInit(isNew)
    return currentData
end

local function refused(reason, result, actual)
    assert(result == nil and actual == reason, tostring(actual))
end

store.save("legacy", { schemaVersion = 1, companions = {} })
local legacy = enter("legacy", false)
assert(legacy.schemaVersion == 2 and empty(legacy.companions))
assert(not legacy.squad.openingApplied and legacy.squad.state == nil)
onWorldInit(false)
refused("not_new_world", NPCSquad.prepareOpening())
store.save("legacy", legacy)
assert(enter("legacy", false).schemaVersion == 2)

store.save("legacy-members", {
    schemaVersion = 1,
    companions = { original = { id = "original", state = "alive", order = "follow", x = 5 } },
})
local migrated = enter("legacy-members", false)
assert(migrated.squad.state == "active" and migrated.squad.openingApplied)
assert(migrated.companions.original.order == "follow" and migrated.companions.original.x == 5)

local profiles = {
    { name = "Avery", professionId = "base:doctor" },
    { name = "Casey", professionId = "base:carpenter" },
}
local firstWorld = enter("world-a", true)
refused("invalid_profiles", NPCSquad.prepareOpening({ profiles[1], {} }))
assert(firstWorld.nextCompanionId == 1)
onWorldInit(false)
local pending = assert(NPCSquad.prepareOpening(profiles))
local first, second = "companion-1", "companion-2"
assert(pending[first].name == "Avery" and pending[second].name == "Casey")
refused("invalid_position", NPCSquad.confirmOpeningSpawn(first, 4))
local member = assert(NPCSquad.confirmOpeningSpawn(first, 4.5, 6, 0))
assert(member.id == first and member.order == "stay" and member.professionId == "base:doctor")
assert(NPCSquad.confirmOpeningSpawn(first, 9, 9, 0) == member and member.x == 4.5)
assert(pending[first] == nil and pending[second] and not firstWorld.squad.openingApplied)
store.save("world-a", firstWorld)

local otherWorld = enter("world-b", true)
assert(empty(otherWorld.companions) and empty(otherWorld.squad.openingPending))
assert(NPCSquad.prepareOpening({ { name = "River", professionId = "base:doctor" } }))
assert(NPCSquad.confirmOpeningSpawn(first).name == "River")
store.save("world-b", otherWorld)

local reopened = enter("world-a", false)
assert(reopened.companions[first].name == "Avery")
local retry = assert(NPCSquad.prepareOpening(profiles))
assert(retry[first] == nil and retry[second].name == "Casey")
assert(NPCSquad.confirmOpeningSpawn(second, 5, 6, 0).id == second)
assert(reopened.squad.openingApplied and empty(reopened.squad.openingPending))
refused("opening_closed", NPCSquad.prepareOpening(profiles))

local initialPlayer = { isDead = function(self) return self.dead end }
player = initialPlayer
assert(NPCSquad.canCommand(initialPlayer))
initialPlayer.dead = true
assert(not NPCSquad.canCommand(initialPlayer) and reopened.squad.state == "active")
assert(not NPCSquad.confirmDeath("not-a-companion"))
assert(NPCSquad.confirmDeath(first) and reopened.squad.state == "active")
player = { isDead = function() return false end }
assert(NPCSquad.canCommand(player) and not NPCSquad.canCommand(initialPlayer))
assert(NPCSquad.confirmDeath(second) and reopened.squad.state == "disbanded")
assert(NPCSquad.confirmDeath(second) and not NPCSquad.canCommand(player))
assert(NPCSquad.confirmOpeningSpawn(second).state == "dead")
store.save("world-a", reopened)

local dissolved = enter("world-a", false)
assert(dissolved.squad.state == "disbanded" and dissolved.companions[first].state == "dead")
refused("spawn_failed", NPCSquad.recruitCompanion(player, "base:doctor", function(id)
    assert(id == "companion-3")
end))
assert(dissolved.squad.state == "disbanded" and dissolved.nextCompanionId == 3)
local recruit = assert(NPCSquad.recruitCompanion(player, "base:doctor", function(id)
    assert(id == "companion-3")
    return "Riley", 4.5, 6, 0
end))
assert(dissolved.squad.state == "active" and dissolved.nextCompanionId == 4)
assert(recruit.name == "Riley" and recruit.professionId == "base:doctor" and recruit.order == "stay")
assert(dissolved.companions[first].state == "dead" and dissolved.companions[second].state == "dead")
store.save("world-a", dissolved)
assert(enter("world-a", false).companions[recruit.id].name == "Riley")

store.save("legacy-ids", {
    schemaVersion = 1, companions = { [first] = { id = first, name = "Preserved", state = "alive" } },
})
local legacyIds = enter("legacy-ids", false)
assert(NPCSquad.recruitCompanion(player, "base:doctor", function(id)
    assert(id == second)
    return "New companion", 4.5, 6, 0
end))
assert(legacyIds.companions[first].name == "Preserved" and legacyIds.nextCompanionId == 3)

local independent = enter("world-b", false)
assert(independent.squad.state == "active" and independent.companions[first].name == "River")
assert(independent.companions[second] == nil and NPCSquad.canCommand(player))
onMainMenu()
assert(not NPCSquad.canCommand(player))
multiplayer = true
onWorldInit(true)
refused("world_unavailable", NPCSquad.prepareOpening(profiles))
multiplayer = false
store.save("future-schema", { schemaVersion = 3, marker = "preserve" })
local future = enter("future-schema", true)
refused("world_unavailable", NPCSquad.prepareOpening(profiles))
assert(future.schemaVersion == 3 and future.marker == "preserve")

print("PASS: schema 1 migration, opening retries, successor, death archive, recruitment, world isolation")
return true
