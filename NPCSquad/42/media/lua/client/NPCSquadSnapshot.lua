local Snapshot = {}
local scratch = "npc-squad-profile.bin"
local chunkSize = 4096

local function scratchPath()
    -- getFileInput/getFileOutput use the Lua cache. Keep the native bytes in world ModData.
    return getAbsoluteSaveFolderName(""):gsub("[^/\\\\]+$", "Lua") .. "/" .. scratch
end

local function emptyScratch()
    getFileOutput(scratch)
    endFileOutput()
end

function Snapshot.capture(actor)
    actor:save(scratchPath())
    local reader = getFileInput(scratch)
    local ok, chunks = pcall(function()
        local result = {}
        local remaining = reader:available()
        assert(remaining > 0, "empty companion snapshot")
        while remaining > 0 do
            local bytes = {}
            local count = math.min(remaining, chunkSize)
            for i = 1, count do bytes[i] = string.char(reader:readUnsignedByte()) end
            table.insert(result, table.concat(bytes))
            remaining = remaining - count
        end
        return result
    end)
    endFileInput()
    emptyScratch()
    if not ok then error(chunks) end
    return chunks
end

function Snapshot.restore(actor, snapshot, id)
    local writer = getFileOutput(scratch)
    local ok, reason = pcall(function()
        for _, chunk in ipairs(snapshot) do
            for i = 1, #chunk do writer:writeByte(string.byte(chunk, i)) end
        end
    end)
    endFileOutput()
    if ok then
        ok, reason = pcall(function()
            actor:load(scratchPath())
            local data = actor:getModData()
            assert(data.npcSquadId == id, "invalid companion snapshot")
        end)
    end
    emptyScratch()
    if not ok then error(reason) end
end

return Snapshot
