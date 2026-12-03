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
assert(legacy.schemaVersion == 3 and empty(legacy.companions))
assert(not legacy.squad.openingApplied and legacy.squad.state == nil)
onWorldInit(false)
refused("not_new_world", NPCSquad.prepareOpening())
store.save("legacy", legacy)
assert(enter("legacy", false).schemaVersion == 3)

store.save("legacy-members", {
    schemaVersion = 1,
    companions = { original = { id = "original", state = "alive", order = "follow", x = 5 } },
})
local migrated = enter("legacy-members", false)
assert(migrated.squad.state == "active" and migrated.squad.openingApplied)
assert(migrated.companions.original.order == "stay" and migrated.companions.original.x == 5)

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
assert(not NPCSquad.confirmDeath(second) and not NPCSquad.canCommand(player))
refused("opening_not_pending", NPCSquad.confirmOpeningSpawn(second))
store.save("world-a", reopened)

local dissolved = enter("world-a", false)
assert(dissolved.squad.state == "disbanded" and empty(dissolved.companions))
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
assert(not dissolved.companions[first] and not dissolved.companions[second])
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

local legacyRoster = { [first] = { state = "dead" }, [second] = { state = "alive", order = "follow" } }
store.save("v2-active", {
    schemaVersion = 2, companions = legacyRoster, nextCompanionId = 7,
    squad = { state = "active", openingApplied = true, openingPending = {} },
})
local v2Active = enter("v2-active", false)
assert(v2Active.schemaVersion == 3 and v2Active.squad.state == "active" and v2Active.nextCompanionId == 7)
assert(v2Active.companions[first].state == "dead" and v2Active.companions[second].order == "stay")

store.save("v2-disbanded", {
    schemaVersion = 2, companions = { [first] = { state = "dead" } }, nextCompanionId = 8,
    squad = { state = "disbanded", openingPending = { ["companion-7"] = profiles[1] } },
})
local v2Disbanded = enter("v2-disbanded", false)
assert(v2Disbanded.schemaVersion == 3 and v2Disbanded.squad.state == "disbanded" and v2Disbanded.nextCompanionId == 8)
assert(empty(v2Disbanded.companions) and empty(v2Disbanded.squad.openingPending))
onWorldInit(false)
assert(NPCSquad.getCompanions() == v2Disbanded.companions and v2Disbanded.squad.openingApplied)

local emptyStart = enter("empty-start", true)
assert(empty(emptyStart.companions) and NPCSquad.canRecruit(player))
assert(NPCSquad.recruitCompanion(player, "base:doctor", function(id)
    assert(id == first)
    return "First recruit", 4.5, 6, 0
end))
assert(emptyStart.squad.state == "active" and NPCSquad.canCommand(player))

local independent = enter("world-b", false)
assert(independent.squad.state == "active" and independent.companions[first].name == "River")
assert(independent.companions[second] == nil and NPCSquad.canCommand(player))
onMainMenu()
assert(not NPCSquad.canCommand(player))
multiplayer = true
onWorldInit(true)
refused("world_unavailable", NPCSquad.prepareOpening(profiles))
multiplayer = false
store.save("future-schema", { schemaVersion = 4, marker = "preserve" })
local future = enter("future-schema", true)
refused("world_unavailable", NPCSquad.prepareOpening(profiles))
assert(future.schemaVersion == 4 and future.marker == "preserve")

-- Repeated initialization in a live session must not clear follow. Reopening the save must.
local live = enter("world-a", false)
live.companions[recruit.id].order = "follow"
onWorldInit(false)
assert(live.companions[recruit.id].order == "follow")
store.save("world-a", live)
local reloaded = enter("world-a", false)
assert(reloaded.companions[recruit.id].order == "stay")
assert(reloaded.companions[recruit.id].name == recruit.name)

print("PASS: legacy migration, opening retries, succession, disbanding, recruitment, world isolation")
return true
