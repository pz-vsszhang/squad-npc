-- Exercise the real client tick handler with the game-specific actor and grid calls stubbed.
local callbacks = {}
Events = {}
for _, name in ipairs({ "OnInitGlobalModData", "OnMainMenuEnter", "OnTick", "OnSave", "OnPlayerDeath" }) do
    local handlers = {}
    callbacks[name] = handlers
    Events[name] = { Add = function(handler) handlers[#handlers + 1] = handler end }
end
local function emit(name, ...)
    for _, handler in ipairs(callbacks[name]) do handler(...) end
end

local data, blocked, checkedSquares, failName
local square = {
    isFree = function() checkedSquares = checkedSquares + 1; return not blocked end,
    getMovingObjects = function() return { isEmpty = function() return true end } end,
    getX = function() return 10 end,
    getY = function() return 20 end,
    getZ = function() return 0 end,
}
local origin = {
    getAdjacentSquare = function(_, index) return index == 0 and square or nil end,
    canReachTo = function() return true end,
}
local player = { isDead = function() return false end, getCurrentSquare = function() return origin end }
local queued = {}
local addList = {
    add = function(_, actor) queued[actor] = true end,
    remove = function(_, actor) queued[actor] = nil end,
    contains = function(_, actor) return queued[actor] == true end,
}
local cell = {
    getObjectList = function() return { contains = function() return false end } end,
    getAddList = function() return addList end,
}
ModData = { getOrCreate = function() return data end }
IsoDirections = { fromIndex = function(index) return index end }
SurvivorFactory = { CreateSurvivor = function()
    return {
        setForename = function(desc, name) desc.name = name end,
        setSurname = function() end,
        setCharacterProfession = function() end,
        setProfessionSkills = function() end,
    }
end }
IsoPlayer = {
    getInstance = function() return player end,
    new = function(_, desc)
        if desc.name == failName then return nil end
        local modData = {}
        local function noop() end
        return {
            setNpc = noop, Dressup = noop, setSceneCulled = noop,
            setCurrent = function(actor, current) actor.square = current end,
            getCurrentSquare = function(actor) return actor.square end,
            getModData = function() return modData end,
            getX = square.getX, getY = square.getY, getZ = square.getZ,
            isDead = function() return false end,
        }
    end,
}
function isClient() return false end
function isServer() return false end
function getCell() return cell end
function getSpecificPlayer(i) return i == 0 and player or nil end

for _, name in ipairs({ "ISCoordConversion", "TimedActions/WalkToTimedAction", "TimedActions/ISTimedActionQueue" }) do
    package.preload[name] = function() return {} end
end
package.preload.NPCSquadProfile = function()
    return {
        resolve = function(id)
            if id == "missing" then return nil, "invalid_profession" end
            return { profession = { getType = function() return id end }, points = 0 }
        end,
        initialize = function() end,
    }
end
package.preload.NPCSquadSnapshot = function()
    return { capture = function() return { "mock" } end }
end
package.path = "NPCSquad/42/media/lua/client/?.lua;" .. package.path
require "NPCSquadControl"

local function enter(profiles)
    emit("OnMainMenuEnter")
    data, blocked, checkedSquares, failName, queued = {}, false, 0, nil, {}
    emit("OnInitGlobalModData", true)
    return assert(NPCSquad.prepareOpening(profiles))
end
local function step(count)
    for _ = 1, count do emit("OnTick") end
end
local invalid = { name = "Invalid", professionId = "missing", traitIds = {} }
local valid = { name = "Valid", professionId = "doctor", traitIds = {} }
local first, second = "companion-1", "companion-2"

local pending = enter({ invalid, valid })
step(10)
assert(not data.companions[first] and data.companions[second].name == "Valid")
assert(next(pending) == nil and data.squad.openingApplied)

pending = enter({ valid })
blocked = true
step(10)
assert(pending[first] and not data.companions[first] and not data.squad.openingApplied)
local originalChecks = checkedSquares
blocked = false
step(50)
assert(checkedSquares == originalChecks and pending[first], "temporarily blocked requests must back off")
step(10)
assert(data.companions[first].name == "Valid" and data.squad.openingApplied)

pending = enter({ { name = "Try later", professionId = "doctor", traitIds = {} }, valid })
failName = "Try later"
step(10)
assert(pending[first] and pending[second] and not data.squad.openingApplied)
step(10)
assert(pending[first] and data.companions[second].name == "Valid")
print("PASS: invalid opening profiles do not block others, and transient failures back off")
